#!/bin/bash
# build-nvrm-vtd.sh <work dir> <NullMoth release package root (pkgroot)>
# Builds NVRM.kext from NullMoth 3.1 (commit 45040e9) with the VT-d patch, against NVIDIA open-gpu-kernel-modules
# 620.70.06, using NullMoth's own build scripts. Output: <work dir>/NVRM-vtd.kext (ad-hoc signed).
# Needs Xcode (tested with Xcode 26.5) and network access. Nothing outside <work dir> is changed.
set -euo pipefail
W=$(mkdir -p "${1:?work dir}" && cd "$1" && pwd)
PKG=$(cd "${2:?NullMoth 3.1 pkgroot (from nullmoth-nvidia-3.1.tar.gz)}" && pwd)
HERE=$(cd "$(dirname "$0")/.." && pwd)
NM_COMMIT=45040e97f705e7de684f8dac45ff71ade72a31ba
OGKM_SHA256=bc9fa156dcdc5e0ed19c3c9ea70cfe2b8c9a0fdc415426af1ba5c3a1f9a7238d
cd "$W"

# 1. NullMoth source at the 3.1 release commit, with both patches
[ -d nullmoth ] || git clone https://github.com/nullmoth/nvidia-macos-driver.git nullmoth
git -C nullmoth checkout -q "$NM_COMMIT"
git -C nullmoth apply --check "$HERE"/patches/*.patch 2>/dev/null && git -C nullmoth apply "$HERE"/patches/*.patch \
  || echo "patches already applied (or do not apply: check 'git -C $W/nullmoth status')"

# 2. NVIDIA's open kernel modules 620.70.06, pristine
if [ ! -d pristine/open-gpu-kernel-modules-620.70.06 ]; then
  curl -fL --proto '=https' -o ogkm.tar.gz https://github.com/NVIDIA/open-gpu-kernel-modules/archive/refs/tags/620.70.06.tar.gz
  echo "$OGKM_SHA256  ogkm.tar.gz" | shasum -a 256 -c -
  mkdir -p pristine && tar -xzf ogkm.tar.gz -C pristine
fi

# 3. RM core, modeset library, then NVRM (NullMoth's scripts)
mkdir -p rm620
JOBS=${JOBS:-8} bash nullmoth/build/build_rm620.sh rm620 pristine/open-gpu-kernel-modules-620.70.06
JOBS=${JOBS:-8} bash nullmoth/build/build_kms620.sh rm620
bash nullmoth/build/build_nvrm.sh nullmoth/kexts/NVRM rm620/ogkm-620.70.06 out

# 4. Package: the release's Info.plist (version 3.1), plus IOPCIUseDeviceMapper on the NVRM personality
rm -rf NVRM-vtd.kext; cp -R out/NVRM.kext NVRM-vtd.kext
cp "$PKG/Library/Extensions/NVRM.kext/Contents/Info.plist" NVRM-vtd.kext/Contents/Info.plist
/usr/libexec/PlistBuddy -c 'Add :IOKitPersonalities:NVRM:IOPCIUseDeviceMapper bool true' NVRM-vtd.kext/Contents/Info.plist
codesign --force --sign - NVRM-vtd.kext && codesign --verify --strict NVRM-vtd.kext
echo "built $W/NVRM-vtd.kext"
