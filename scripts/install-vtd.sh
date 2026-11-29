#!/bin/bash
# install-vtd.sh <NVRM-vtd.kext> <backup dir>
# Replaces NullMoth's installed NVRM.kext with the VT-d build, removes NMXAudio, and rebuilds the Auxiliary Kernel
# Collection the way NullMoth's install.sh does. The previous NVRM.kext, NMXAudio.kext and collection go to <backup dir>.
# Run as root, after NullMoth 3.1's own install.sh. Undo: rollback-vtd.sh <backup dir>
set -euo pipefail
PATH=/usr/bin:/bin:/usr/sbin:/sbin
F=$(cd "$(dirname "${1:?NVRM-vtd.kext}")" && pwd)/$(basename "$1")
BK=${2:?backup dir}
[ "$(id -u)" = 0 ] || { echo "run as root"; exit 1; }
EXT=/Library/Extensions; KC=/Library/KernelCollections/AuxiliaryKernelExtensions.kc; K=/System/Library/KernelCollections
codesign --verify --strict "$F"
[ -d "$EXT/NVRM.kext" ] || { echo "NullMoth's NVRM.kext is not installed: run NullMoth's install.sh first"; exit 1; }
mkdir -p "$BK"
[ -e "$BK/NVRM.kext" ] || ditto "$EXT/NVRM.kext" "$BK/NVRM.kext"
[ -e "$BK/AuxiliaryKernelExtensions.kc" ] || cp "$KC" "$BK/AuxiliaryKernelExtensions.kc"
[ ! -d "$EXT/NMXAudio.kext" ] || [ -e "$BK/NMXAudio.kext" ] || ditto "$EXT/NMXAudio.kext" "$BK/NMXAudio.kext"
rm -rf "$EXT/NMXAudio.kext"  # NVIDIA HDMI/DP audio: not needed headless, and it ignores nullmoth-remove
rm -rf "$EXT/NVRM.kext"; ditto "$F" "$EXT/NVRM.kext"
chown -R root:wheel "$EXT/NVRM.kext"; chmod -R 755 "$EXT/NVRM.kext"
codesign --verify --strict "$EXT/NVRM.kext"
# as NullMoth's install.sh does: keep an existing approval matched to the new code hash
DB=/var/db/SystemPolicyConfiguration/KextPolicy
ch=$(codesign -dvvv "$EXT/NVRM.kext" 2>&1 | awk -F= '/^CDHash=/{print $2; exit}')
if [ "$(sqlite3 "$DB" "select allowed from kext_policy where ifnull(team_id,'')='' and bundle_id='com.nullmoth.NVRM'")" = 1 ]; then
  sqlite3 "$DB" "update kext_load_history_v3 set cdhash='$ch' where path='$EXT/NVRM.kext' and bundle_id='com.nullmoth.NVRM' and ifnull(team_id,'')=''" && echo "approval record updated"
fi
NEW="$KC.vtd-new"; rm -f "$NEW"
kmutil create -n aux --volume-root / --allow-missing-kdk --kernel /System/Library/Kernels/kernel -B $K/BootKernelExtensions.kc \
  -S $K/SystemKernelExtensions.kc --repository "$EXT" -A "$NEW" -z >/var/tmp/kmutil-vtd.log 2>&1
for id in NVRM NVAccel NVRMFB NVRMAGDC; do
  kmutil inspect -a x86_64 -A "$NEW" | grep -q "com.nullmoth.$id" || { echo "missing $id"; rm -f "$NEW"; exit 1; }
done
mv -f "$NEW" "$KC"; echo "AuxKC published; restart to load"
