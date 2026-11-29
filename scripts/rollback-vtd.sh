#!/bin/bash
# rollback-vtd.sh <backup dir>: puts back the NVRM.kext, NMXAudio.kext and Auxiliary Kernel Collection that
# install-vtd.sh saved. Run as root, then restart.
set -euo pipefail
B=${1:?backup dir from install-vtd.sh}
[ "$(id -u)" = 0 ] || { echo "run as root"; exit 1; }
rm -rf /Library/Extensions/NVRM.kext; ditto "$B/NVRM.kext" /Library/Extensions/NVRM.kext
chown -R root:wheel /Library/Extensions/NVRM.kext; chmod -R 755 /Library/Extensions/NVRM.kext
if [ -d "$B/NMXAudio.kext" ]; then
  rm -rf /Library/Extensions/NMXAudio.kext; ditto "$B/NMXAudio.kext" /Library/Extensions/NMXAudio.kext
  chown -R root:wheel /Library/Extensions/NMXAudio.kext; chmod -R 755 /Library/Extensions/NMXAudio.kext
fi
cp "$B/AuxiliaryKernelExtensions.kc" /Library/KernelCollections/AuxiliaryKernelExtensions.kc
chown root:wheel /Library/KernelCollections/AuxiliaryKernelExtensions.kc
echo "restored; restart to take effect"
