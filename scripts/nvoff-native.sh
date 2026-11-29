#!/bin/bash
# Keeps the NullMoth NVIDIA driver off on native (non-OpenCore) boots of this Mac Pro.
# Leaves two switches in NVRAM for the next boot, both read by NullMoth's kexts at start:
#   boot-args=-nvoff  - only settable on a native boot (on an OpenCore boot macOS cannot replace OpenCore's boot-args)
#   nullmoth-remove=1 - settable on any boot; OpenCore deletes it before macOS starts (config.plist NVRAM > Delete)
# On an OpenCore boot the flag is written only once the driver has started (the kexts read it in probe/start), and again
# at shutdown. A native boot that directly follows an OpenCore boot that never got that far may still run the driver once.
# Undo: sudo launchctl bootout system/local.nvoff-native; sudo rm /Library/LaunchDaemons/local.nvoff-native.plist \
#       "/Library/Application Support/local.nvoff-native/nvoff-native.sh"; sudo nvram -d boot-args; sudo nvram -d <V>:nullmoth-remove
PATH=/usr/bin:/bin:/usr/sbin:/sbin
LOG=/var/log/nvoff-native.log
V=7C436110-AB2A-4BBB-A880-FE41995C9F82

note() { echo "$(date) $*" >> "$LOG"; }
# nvram exits 1 here even on success (its IONVRAM-SYNCNOW request fails on this Mac), so every write is read back
set_flag() {
  nvram "$V:nullmoth-remove=1" 2>/dev/null
  if nvram "$V:nullmoth-remove" >/dev/null 2>&1; then note "nullmoth-remove set for the next boot ($1)"
  else note "FAILED to set nullmoth-remove ($1)"; fi
}

if nvram 4D1FDA02-38C7-4A6A-9CC6-4BCCA8B30102:opencore-version >/dev/null 2>&1; then
  note "OpenCore boot (boot-args: $(sysctl -n kern.bootargs)); flag deferred until the driver has started"
  trap 'set_flag "shutdown"; exit 0' TERM INT
  boot=$(sysctl -n kern.boottime | sed -E 's/.*sec = ([0-9]+),.*/\1/')
  while [ $(( $(date +%s) - boot )) -lt 180 ]; do sleep 5 & wait $!; done
  set_flag "3 min after an OpenCore boot"
  while :; do sleep 3600 & wait $!; done   # stay alive so the TERM trap runs at shutdown
else
  nvram boot-args=-nvoff 2>/dev/null
  if [ "$(nvram boot-args 2>/dev/null | cut -f2-)" = "-nvoff" ]; then note "boot-args=-nvoff set for the next native boot (this boot: $(sysctl -n kern.bootargs))"
  else note "FAILED to set boot-args=-nvoff"; fi
  set_flag "native boot"
fi
