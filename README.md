# vivo / iQOO bootloader unlock notes

**A documented unlock on the iQOO Neo 7 Pro (I2217), with the failures included.**

This started as an attempt to get Android 16's Linux Terminal working. The bootloader was unlocked successfully, but KVM remained unavailable. Later, restoring the original lock metadata made fastboot report a locked device, followed by a bootloop. That distinction matters: this is a record of one device and firmware, not a universal vivo unlock tool.

<a href="https://t.me/Deadgroupchat2"><img src="https://upload.wikimedia.org/wikipedia/commons/8/83/Telegram_2019_Logo.svg" width="28" height="28" alt="Telegram"></a> **[Community support on Telegram](https://t.me/Deadgroupchat2)** · [Report a reproducible result](https://github.com/harkirat970/VIVO-IQOO-Bootloader-unlock-guide/issues/new?template=compatibility-report.md)

> **Read before trying anything:** unlocking required a reset in this test. Relocking caused a bootloop and recovery is not yet confirmed. Do not follow this as a relocking guide. Keep your own original partition backups off the phone. Never flash another person's `devinfo`, bootloader, or patched boot image.

## What actually worked

| Operation | Result on this phone |
| --- | --- |
| Root access before unlocking | Available; owner identified the method as RootMyVivo. Exact app version/payload was not recorded. |
| Changing the two inspected `devinfo` unlock flags | Written and verified; Android subsequently reported unlocked/orange after the owner completed recovery/setup. |
| Fastboot access | Working after assigning a Windows bootloader driver. |
| KernelSU 3.3.1 boot patch | Image generated and flashed; original kernel bytes preserved. Owner reported recovery afterward. Persistent root was **not verified**. |
| Magisk ZIP sideload | Not performed: no ADB sideload connection was available. The supplied ZIP was Magisk Delta. |
| Native Android Linux Terminal / KVM | **Not working.** No `/dev/kvm` or usable AVF VM support was observed. |
| Custom recovery | No verified I2217-specific image was found in the sources checked. |
| Relocking | Fastboot reported `unlocked:no`, then the owner reported a bootloop. **Not a successful recovery or supported procedure.** |

## Compatibility

Only the following device/build was directly investigated here:

| Field | Recorded value |
| --- | --- |
| Device | iQOO Neo 7 Pro, Indian variant |
| Model | `I2217` |
| Platform | Qualcomm SM8475 / `taro` |
| Android | 16 |
| Firmware identifier | `PD2232BF_EX_A_16.3.13.0.W30.V000L1` |
| Build fingerprint | `iQOO/I2217/I2217:16/BP2A.250605.031.A3/compiler260710173526:user/release-keys` |
| Kernel | `5.10.246-android12-9-00010-g8ca7f39b1d84-ab14517425` |
| Boot layout | Separate `boot`, `vendor_boot`, `recovery`, `vbmeta`, and `devinfo` partitions; boot image header v4 |
| Observation dates | 27–28 November 2026 |

A matching processor, model name, or `ANDROID-BOOT!` header does **not** establish compatibility. Firmware updates can change the bootloader and its metadata handling. Other vivo/iQOO models, other regions, and other firmware revisions are untested here.

The [iQOO 9T research by DemonKingSwarn](https://github.com/DemonKingSwarn/vivo-iqoo-9t-bootloader-unlock) provided the lead. Its results belong to a different device/build; they are not additional tests of this guide.

## Requirements and downloads

- A device you own and can afford to reset, with a working recovery path and sufficient battery charge.
- A reliable USB data cable and PC. Confirm both ADB and fastboot connectivity **before** modifying metadata.
- [Android SDK Platform-Tools](https://developer.android.com/tools/releases/platform-tools) for `adb` and `fastboot`.
- On Windows, a compatible signed bootloader USB driver. See [Google USB Driver](https://developer.android.com/studio/run/win-usb) and [OEM driver instructions](https://developer.android.com/studio/run/oem-usb). Google's package is not a promise of support for every vivo USB ID.
- Existing, working root for the method investigated here. [RootMyVivo](https://github.com/zenyxx-xd/RootMyVivo) was the owner's reported source of root, but this repository does not verify its current release, payload, or vulnerability compatibility with I2217.
- Your own original firmware and off-device backups, including boot, recovery, vendor_boot, vbmeta and devinfo as applicable. A partition backup is not a backup of photos, accounts or app data.
- For bootloader analysis: [Python](https://www.python.org/downloads/), [Capstone](https://www.capstone-engine.org/) and [pefile](https://github.com/erocarrera/pefile). These are analysis tools, not unlock programs.

Optional, separate rooting projects: [KernelSU installation](https://kernelsu.org/guide/installation.html) · [Official Magisk installation](https://topjohnwu.github.io/Magisk/install.html). Neither is necessary to keep a bootloader unlocked, and neither enables KVM by itself.

## Workflow: establish compatibility first

### 1. Record the current state

These commands read information only:

```sh
adb devices -l
adb shell getprop ro.product.device
adb shell getprop ro.build.fingerprint
adb shell uname -a
adb shell getprop ro.boot.flash.locked
adb shell getprop ro.boot.vbmeta.device_state
adb shell getprop ro.boot.verifiedbootstate
adb shell su -c id
adb shell su -c 'ls -l /dev/block/by-name'
```

Root must actually return `uid=0`. Having a manager app installed is not proof of root. Redact serial numbers before sharing command output.

Check fastboot separately, then return to Android:

```sh
adb reboot bootloader
fastboot devices
fastboot getvar all
fastboot reboot
```

`getvar all` can expose identifiers. Do not post its unedited output. Some individual queries were unsupported; that does not establish that the corresponding operation is safe or available.

### 2. Back up before changing anything

Use a binary-safe transfer for partition images. In particular, do not pipe a binary `adb exec-out` stream through Windows PowerShell 5 text redirection.

For example, after confirming the partition name on **your own** device, copy it to a new file on the phone and pull that file:

```sh
adb shell su -c 'test ! -e /data/local/tmp/devinfo-original.img && dd if=/dev/block/by-name/devinfo of=/data/local/tmp/devinfo-original.img bs=4096 && chmod 0644 /data/local/tmp/devinfo-original.img'
adb pull /data/local/tmp/devinfo-original.img ./devinfo-original.img
adb shell su -c 'sha256sum /dev/block/by-name/devinfo'
```

Compare the phone's hash with the PC copy. On PowerShell:

```powershell
Get-FileHash -Algorithm SHA256 -LiteralPath .\devinfo-original.img
```

Use distinct filenames for original and modified images. Keep a second off-device copy. A reset removes backups stored in Android user data. Repeat the backup process for the relevant stock firmware partitions; do not assume a fixed block number from another phone.

### 3. Inspect the actual bootloader

In this test, the backed-up ABL was unpacked offline and the LinuxLoader ARM64 code was inspected. Its unlock predicates read offsets `0x0d` and `0x0e` from the metadata buffer. This was checked before the write, rather than inferred from the chip model.

See [technical findings](docs/technical-findings.md) for the observed layout and function addresses. Those addresses are build-specific. If you cannot establish the same behavior in your own firmware, stop at the backup/analysis stage.

### 4. Understand the change that was tested

On this particular device, the tested change set bytes `0x0d` and `0x0e` of `devinfo` from `00` to `01`. The second flag concerns critical-partition unlocking, so this is broader than changing a display label. The complete file was read back and compared with the expected modified hash before rebooting.

This repository intentionally provides no universal one-click writer. The [upstream research and implementation](https://github.com/DemonKingSwarn/vivo-iqoo-9t-bootloader-unlock/blob/main/docs/guide.md) explain the original method. Review it together with your own bootloader analysis; do not run its device-specific root payload on a different build.

### 5. Verify the result after booting

Following recovery/reset and Android setup, re-enable USB debugging and read:

```sh
adb shell getprop ro.boot.flash.locked
adb shell getprop ro.boot.vbmeta.device_state
adb shell getprop ro.boot.verifiedbootstate
```

Observed values were `0`, `unlocked`, and `orange`. Fastboot later reported `unlocked:yes`. Android properties can be spoofed by root modules, so use bootloader-reported state as an additional check. An `OKAY` from a write alone is not proof of a working unlock or a bootable system.

## Windows: ADB works, fastboot does not

USB debugging and the fastboot driver are separate. In this test, Windows showed **Android** with a yellow warning under **Other devices** while the phone was in fastboot. Its hardware ID was `USB\VID_18D1&PID_D00D`, with device problem code 28.

The working driver-selection sequence was:

1. Leave the phone in fastboot and open Device Manager.
2. Right-click **Android** → **Update driver**.
3. Choose **Browse my computer** → **Let me pick** → **Show All Devices** → **Have Disk**.
4. Point to `android_winusb.inf` in the downloaded Google USB driver folder.
5. Select **Android Bootloader Interface**, complete installation, and check `fastboot devices` again.

Treat this as an observed workaround for this setup, not a universal driver recipe. Do not edit signed INF files or disable driver-signature enforcement to force installation. If the device ID or driver is different, consult the vendor's instructions.

## Common errors and limits

### “Fetching super … unknown command” before a boot flash

The fastboot client attempted a read that this bootloader did not implement. In the captured output, the subsequent `Sending 'boot'` and `Writing 'boot'` both returned `OKAY`. The fetch failure did not prevent that write. Successful writing still says nothing about whether the image will boot.

### Patched boot image returns to recovery

This happened after the KernelSU experiment. The patch preserved the original kernel, but persistent root and a normal boot were not confirmed. Do not call a patched image “compatible” based on its size, KMI, or successful flash alone. Diagnose the recovery message and use your own stock firmware for restoration.

### Relocking is not an undo button

**Do not use this repository as a relock procedure.** In this session, the owner reported restoring stock boot. Restoring the original devinfo later changed fastboot's state to `unlocked:no`, but the phone then bootlooped. The final recovery outcome remains unconfirmed.

Possible data-state or verified-boot causes were discussed, but neither was established. A stock boot image alone is not proof that all verified partitions and metadata are suitable for relocking. No tested, complete relock-and-recovery workflow is claimed here.

### Unlocking did not enable KVM

`CONFIG_KVM=y` was already present. `/dev/kvm` was absent, Gunyah-related vendor components were loaded, and Android's VM utility reported that VMs were unsupported. The Terminal app reported: `Non-protected VMs are not supported on this device.`

A firmware/hypervisor integration problem remains; changing the bootloader lock flag or spoofing a VM-support property does not fix it. See [Android AVF use cases](https://source.android.com/docs/core/virtualization/usecases) and [Qualcomm virtualization documentation](https://docs.qualcomm.com/bundle/publicresource/topics/80-70022-3/virtualization.html).

## Contributing a result

Open a [compatibility report](https://github.com/harkirat970/VIVO-IQOO-Bootloader-unlock-guide/issues/new?template=compatibility-report.md) with the model, region, full firmware build, kernel, method used, and actual post-reboot outcome. Include failures as well as successes. Distinguish your own test from a report you found elsewhere.

Never upload IMEI/serial numbers, account information, private keys, full bugreports, raw partitions, or another person's firmware backups. This repository contains documentation only; there are no bundled root exploits or prepatched images.

## Credits

- [DemonKingSwarn's iQOO 9T bootloader research](https://github.com/DemonKingSwarn/vivo-iqoo-9t-bootloader-unlock) — the original reference for the devinfo method used in this investigation.
- [Android Platform-Tools](https://developer.android.com/tools/releases/platform-tools), [KernelSU](https://github.com/tiann/KernelSU), and [Magisk](https://github.com/topjohnwu/Magisk) — their respective maintainers.
- Telegram artwork: [Telegram 2019 Logo on Wikimedia Commons](https://commons.wikimedia.org/wiki/File:Telegram_2019_Logo.svg). Used as a link to the community group; no affiliation with Telegram or vivo is implied.

Maintained by [harkirat970](https://github.com/harkirat970). Last updated: 28 November 2026.
