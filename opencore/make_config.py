#!/usr/bin/env python3
"""Build config.plist from OpenCore's Sample.plist for chainloading native macOS on a Mac Pro 7,1."""
import plistlib
import sys

src, dst = sys.argv[1], sys.argv[2]
with open(src, "rb") as f:
    c = plistlib.load(f)

GUID = "7C436110-AB2A-4BBB-A880-FE41995C9F82"
BOOT_ARGS = ("nvfb=1 nvaccel=1 nvfbheads=4 -nvkmsnosmooth "
             "amfi_get_out_of_my_way=0x1 amfi=0x80 ipc_control_port_options=0 "
             "nmxaudio=2")

# ACPI: no sample tables/patches (nothing in ACPI/)
c["ACPI"]["Add"] = []
c["ACPI"]["Delete"] = []
c["ACPI"]["Patch"] = []

# Booter: no sample patches; keep quirks (incl. ResizeAppleGpuBars) as sampled
c["Booter"]["MmioWhitelist"] = []
c["Booter"]["Patch"] = []

# DeviceProperties: no sample injections
c["DeviceProperties"]["Add"] = {}
c["DeviceProperties"]["Delete"] = {}

# Kernel
def kext(name):
    return {
        "Arch": "Any",
        "BundlePath": f"{name}.kext",
        "Comment": name,
        "Enabled": True,
        "ExecutablePath": f"Contents/MacOS/{name}",
        "MaxKernel": "",
        "MinKernel": "",
        "PlistPath": "Contents/Info.plist",
    }

c["Kernel"]["Add"] = [kext("Lilu"), kext("AMFIPass")]
# No IONDRVSupport block: the Vega II stays the primary display, and AGPM/AppleGFXHDA depend on it
c["Kernel"]["Block"] = []
c["Kernel"]["Force"] = []
# Not DisableIoMapper: on this T2 Mac it panics at boot (IOBufferCopyController "firmware or bridge unresponsive")
c["Kernel"]["Patch"] = []

# Misc
boot = c["Misc"]["Boot"]
boot["LauncherOption"] = "Disabled"
boot["ShowPicker"] = True
boot["PickerMode"] = "Builtin"
boot["Timeout"] = 10
boot["HideAuxiliary"] = True

sec = c["Misc"]["Security"]
sec["SecureBootModel"] = "Disabled"
sec["Vault"] = "Optional"
sec["ScanPolicy"] = 0

c["Misc"]["Entries"] = []
c["Misc"]["Tools"] = []

# NVRAM
# Only our two variables under the Apple boot GUID; drops sample-only values
# (ru-RU prev-lang:kbd, SystemAudioVolume, run-efi-updater, ForceDisplayRotationInEFI)
c["NVRAM"]["Add"][GUID] = {
    "csr-active-config": bytes([0x43, 0x0A, 0x00, 0x00]),
    "boot-args": BOOT_ARGS,
}
# nullmoth-remove keeps NullMoth off on native boots (set by local.nvoff-native); OpenCore boots clear it
c["NVRAM"]["Delete"][GUID] = ["csr-active-config", "boot-args", "nullmoth-remove"]
# Volatile only: native (non-OpenCore) boots must not inherit SIP/AMFI/driver settings
c["NVRAM"]["WriteFlash"] = False

# PlatformInfo: real Mac Pro, no SMBIOS spoofing
pi = c["PlatformInfo"]
pi["Automatic"] = False
pi["UpdateDataHub"] = False
pi["UpdateNVRAM"] = False
pi["UpdateSMBIOS"] = False

# UEFI: only OpenRuntime; quirks (incl. ResizeGpuBars) left as sampled
c["UEFI"]["Drivers"] = [{
    "Arguments": "",
    "Comment": "",
    "Enabled": True,
    "HideVerbose": False,
    "LoadEarly": False,
    "Path": "OpenRuntime.efi",
}]

with open(dst, "wb") as f:
    plistlib.dump(c, f, sort_keys=False)
