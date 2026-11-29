# RTX 5070 on a real Mac Pro 7,1 (2019) with the NullMoth driver: a VT-d fix

**Unofficial.** This is not from NullMoth and is not supported by them. Please do not file NullMoth issues about it.
**AI-assisted:** the diagnosis, patch and scripts here were developed with an AI assistant (Claude, by Anthropic),
and tested by the repository owner on their own Mac Pro.

## What this does

[NullMoth's NVIDIA macOS driver](https://github.com/nullmoth/nvidia-macos-driver) (3.1) loads on a genuine Mac Pro 7,1,
but the card never starts: NVIDIA's GPU firmware (GSP) fails on every boot, including cold boots. With the patch in
this repository, an **RTX 5070 starts under macOS 26 (Tahoe) on a real Mac Pro 7,1**:

- the GSP firmware boots (`RmInitAdapter succeeded!` / `GSP-RM is running on the card under macOS`);
- the card appears as a Metal device and as a Vulkan device (NVK), with its 12 GB of VRAM;
- **the card's own firmware now manages it, so its fans spin down to idle when it is cool and not in use.** Without the
  driver running the card, its fans did not idle.

The setup tested here keeps the AMD Radeon Pro Vega II as the display GPU. The 5070 runs headless (no monitor), for
compute and for idle fan control.

## The cause

A genuine Mac keeps Intel VT-d (the IOMMU) on: macOS runs `AppleVTD`, and PCIe devices can only reach memory through
IOMMU-mapped (IOVA) addresses. NullMoth's driver gives NVIDIA's resource manager raw CPU physical addresses
(`nv_dma_map_alloc` is an identity no-op, `nv_requires_dma_remap` returns false). That works on most PCs running macOS,
where VT-d is off. On a real Mac, the card's security processor (FSP) cannot read the GSP boot image from system memory,
so the boot fails with:

```
kfspProcessCommandResponse_GH100: FSP response reported error. Task ID: 0x00000001 Command type: 0x00000014 Error code: 0x00000177
_kgspBootGspRm: unexpected WPR2 already up, cannot proceed with booting GSP
RmInitAdapter: Cannot initialize GSP firmware RM
```

The same card works on the same Mac under Windows and Linux, whose drivers use the OS's DMA mapping.

### Do not use OpenCore `DisableIoMapper` on a Mac Pro 7,1

Turning VT-d off with OpenCore's `Kernel > Quirks > DisableIoMapper` panics a T2 Mac about 19 seconds into boot:

```
panic: "IOBCC: timed out - firmware or bridge unresponsive" @IOBufferCopyController.cpp:269
```

The T2 (bridgeOS) depends on VT-d, so the driver has to work with VT-d on. That is what this patch does.

## The patch

`patches/0001-NVRM-map-sysmem-through-VT-d-IOMMU.patch` (against NullMoth commit `45040e9`, the v3.1 release), in
`kexts/NVRM/os-xnu2.cpp`:

- `nv_requires_dma_remap` returns true when the GPU has an IOMMU mapper: the device's own mapper
  (`IOMapper::copyMapperForDevice`) or else the system mapper (`IOMapper::gSystem`). On a Mac Pro 7,1 the 5070 uses
  the system mapper.
- `nv_dma_map_alloc` / `nv_dma_unmap_alloc` map the memory through `IODMACommand` with that mapper and rewrite RM's
  page array from physical to device addresses, as `dma_map_*` does on Linux. They accept only memory the driver
  allocated itself (`nv_alloc_pages`) or registered user pages (`nv_register_user_pages`); anything else is refused
  and logged rather than guessed at.
  - Driver allocations are mapped through their own `IOBufferMemoryDescriptor`.
  - User pages are mapped through a private physical-range `IOMemoryDescriptor` over the same pages. RM unpins user
    pages before it unmaps them, so preparing the pin's own descriptor panics the Mac (`complete() while dma active`).
- Without a mapper (VT-d off, as on most PCs), nothing changes.
- The installed kext also sets `IOPCIUseDeviceMapper = true` on the NVRM personality, as Apple's GPU and HDA drivers do.

`patches/0002-build-kms620-strip-return-thunk.patch` is a build fix only. Newer Xcode clang makes NVIDIA's modeset
Makefile add `-mfunction-return=thunk-extern`, which imports `___x86_return_thunk`. NullMoth's releases are built
without it. With this patch, an unpatched build matches the shipped 3.1 `NVRM` byte for byte in code.

### Tested

| | |
|---|---|
| Machine | Mac Pro 7,1 (2019), genuine SMBIOS, macOS 26.7.3 (25G342) |
| GPUs | AMD Radeon Pro Vega II (display) + MSI GeForce RTX 5070 (`10de:2c09`, subsystem `1462:5323`), headless |
| Boot | rEFInd -> OpenCore 1.0.8 (chainloaded) -> macOS |
| Driver | NullMoth 3.1 (`install.sh`) + this patch |
| Result | GSP boots, Metal and Vulkan devices present, user pages mapped (0 refusals), card fans idle, no GPU errors (Xid) or panics, LLM inference works (below) |

**History, and an update if you tried an earlier commit:**

- The first user-pages version **panicked at boot** (`complete() while dma active`).
- The next one used a physical-range descriptor for driver allocations too, and the FSP boot failed again (error
  `0x33`). It is not clear whether that was the descriptor type or a card still stuck after the panic.
- The current patch is the combination booted and tested above.

**If GSP fails with `unexpected WPR2 already up` after a crash:** a panic while GSP was running leaves the card's
firmware region set up. Restarts, and even holding the power button, did not clear it here, because the PCIe slots
keep standby power. Shut down and unplug the Mac for about 30 seconds.

Display paths in NullMoth that still use physical addresses (surface paging, hybrid laptops, framebuffer setup) are
untouched. They are not used with a headless card, and may need the same treatment for a 5070 that drives a monitor.

## Setup used

1. **OpenCore** chainloaded from rEFInd (`opencore/refind-stanza.conf`), with only Lilu, AMFIPass and OpenRuntime.
   `opencore/make_config.py` builds `config.plist` from OpenCore's `Docs/Sample.plist`:
   - NullMoth's boot-args and `csr-active-config` `0x0A43`, `SecureBootModel` `Disabled`;
   - no SMBIOS spoofing (`PlatformInfo` updates off), since this is a real Mac;
   - `NVRAM > WriteFlash = false`, so OpenCore's boot-args stay with OpenCore boots;
   - no `IONDRVSupport` block (it lives in the System KC on Tahoe and is not excluded anyway; the Vega's AGPM and HDMI
     audio depend on it);
   - `nullmoth-remove` in `NVRAM > Delete` (see step 4).
2. **NullMoth 3.1** installed with its `install.sh`.
3. **This patch**: `scripts/build-nvrm-vtd.sh <work dir> <NullMoth 3.1 pkgroot>` builds `NVRM-vtd.kext` with NullMoth's
   own build scripts (needs Xcode). Then, as root, `scripts/install-vtd.sh NVRM-vtd.kext <backup dir>`. That also
   removes `NMXAudio.kext` (HDMI/DP audio on the NVIDIA card is not needed headless, and on non-OpenCore boots it took
   over the Vega's HDMI audio). Undo with `scripts/rollback-vtd.sh <backup dir>`.
4. **Driver off on plain macOS boots** (optional). Without OpenCore, NullMoth's kexts would still load and start the
   card. `scripts/nvoff-native.sh` (LaunchDaemon `scripts/local.nvoff-native.plist`, script at
   `/Library/Application Support/local.nvoff-native/`) leaves `-nvoff` and NullMoth's `nullmoth-remove` flag in NVRAM
   for the next boot. OpenCore deletes the flag, so the driver runs only on OpenCore boots. On an OpenCore boot macOS
   cannot replace OpenCore's boot-args, so the flag is the switch that works after one.

## LLMs on the 5070

llama.cpp (tag `v1.1.0`) built with its Vulkan backend (`-DGGML_VULKAN=ON -DGGML_METAL=OFF`, linked to NullMoth's
loader `/Library/GPUBundles/nvmtl/libvulkan.1.dylib`) runs on the card through NullMoth's NVK. `llm/llama-5070` runs a
llama.cpp tool on it, with `VK_DRIVER_FILES` pointing at NVK only.

```
ggml_vulkan: 0 = NVIDIA GeForce RTX 5070 (NVK GB203-A) (NVK) | uma: 0 | fp16: 1 | warp size: 32 | matrix cores: KHR_coopmat
| model                  |       size | backend | ngl |  test |              t/s |
| qwen2 1B Q4_K - Medium | 462.96 MiB | Vulkan  |  99 | pp512 | 14180.33 ± 22.82 |
| qwen2 1B Q4_K - Medium | 462.96 MiB | Vulkan  |  99 |  tg64 |    245.37 ± 0.02 |
```

The output is correct ("The capital of France is Paris, and the river that runs through it is the Seine."), with no
GPU errors logged. The card has 12 GB of VRAM. Metal reports a recommended working set of about 8.5 GB, which is
Metal's usual ~70% guidance, not a limit.

## Logs

NullMoth's kexts log through `IOLog`. In zsh, `log` is a shell builtin, so call `/usr/bin/log`:

```
/usr/bin/log show --last 10m --style compact --predicate 'process == "kernel" AND (eventMessage CONTAINS "NVRM" OR eventMessage CONTAINS "NVAccel")'
```

Look for `NVRM-xnu: dma: IOMMU mapper for the GPU: ...` and `RmInitAdapter succeeded!`.
