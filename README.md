# vivo / iQOO bootloader unlock notes

**unlock the bootloader on my iQOO Neo 7 Pro (I2217) or other vivo/IQOO phones.**

This uses dirty frag exploit to get root access first to unlock my I2217 on Android 16. This guide covers the firmware I tested, I have only tested the device 

<a href="https://t.me/Deadgroupchat2"><img src="https://upload.wikimedia.org/wikipedia/commons/8/83/Telegram_2019_Logo.svg" width="28" height="28" alt="Telegram"></a> **[Community support on Telegram](https://t.me/Deadgroupchat2)** · [Report a reproducible result](https://github.com/harkirat970/VIVO-IQOO-Bootloader-unlock-guide/issues/new?template=compatibility-report.md)

> **Read before trying anything:** unlocking required a reset in this test. Do not follow this as a relo> **Read before trying anything:** unlocking required a reset in this test. Relocking caused a bootloop and recovery is not yet confirmed. Do not follow this as a relocking guide. Keep your own original partition backups off the phone. Never flash another person's `devinfo`, bootloader, or patched boot image.cking guide. Keep your own original partition backups off the phone. Never flash another person's `devinfo`, bootloader, or patched boot image.

## Table of contents

- [What actually worked](#what-actually-worked)
- [Screenshots](#screenshots)
- [Compatibility](#compatibility)
- [Requirements and downloads](#requirements-and-downloads)
- [Unlock workflow](#workflow-establish-compatibility-first)
- [Windows launcher](#windows-unlock-launcher-experimental)
- [Credits](#credits)

## What actually worked

| Operation | Result on this phone |
| --- | --- |
| Root access before unlocking | use [RootMyVivo](https://github.com/zenyxx-xd/RootMyVivo). |
| Changing the two inspected `devinfo` unlock flags | Written and verified; my phone reported unlocked/orange after recovery/setup. |

## Screenshots

These are screenshots from my phone.

| --- | --- | --- |
| <img src="assets/screenshots/bootloader-unlocked.png" width="230" alt="Developer options: Bootloader is already unlocked"> | <img src="assets/screenshots/play-integrity.png" width="230" alt="Basic integrity passes; device and strong integrity fail"> | <img src="assets/screenshots/root-app-profile.png" width="230" alt="Magisk Delta app profile with Superuser permission enabled"> |

The integrity screenshot shows **basic integrity passing**, with **device and strong integrity failing**. make sure to find a fix if you intend to use banking apps

## Compatibility

This is the device and firmware I tested:

| Field | Recorded value |
| --- | --- |
| Device | iQOO Neo 7 Pro, Indian variant |
| Model | `I2217` |
| Platform | Qualcomm SM8475 / `taro` |
| Android | 16 |
| Firmware identifier | `PD2232BF_EX_A_16.3.13.0.W30.V000L1` |
| Kernel | `5.10.246-android12-9-00010-g8ca7f39b1d84-ab14517425` |
| Boot layout | Separate `boot`, `vendor_boot`, `recovery`, `vbmeta`, and `devinfo` partitions; boot image header v4 |

A matching processor, model name, or `ANDROID-BOOT!` header does **not** establish compatibility. Firmware updates can change the bootloader and its metadata handling. Other vivo/iQOO models, other regions, and other firmware revisions are untested here.

The [iQOO 9T research by DemonKingSwarn](https://github.com/DemonKingSwarn/vivo-iqoo-9t-bootloader-unlock) provided the lead. Its results belong to a different device/build; they are not additional tests of this guide.

## Requirements and downloads

- A device you own and can afford to reset, with a working recovery path and sufficient battery charge.
- A reliable USB data cable and PC. Confirm both ADB and fastboot connectivity **before** modifying metadata.
- [Android SDK Platform-Tools](https://developer.android.com/tools/releases/platform-tools) for `adb` and `fastboot`.
- On Windows, a compatible signed bootloader USB driver. See [Google USB Driver](https://developer.android.com/studio/run/win-usb) and [OEM driver instructions](https://developer.android.com/studio/run/oem-usb).
- Existing, working root. use [RootMyVivo — GitHub repository](https://github.com/zenyxx-xd/RootMyVivo). Check that project's current device/build support before trying it; my exact app version and payload were not recorded.
- Your own original firmware and off-device backups, including boot, recovery, vendor_boot, vbmeta and devinfo as applicable. A partition backup is not a backup of photos, accounts or app data.
- For bootloader analysis: [Python](https://www.python.org/downloads/), [Capstone](https://www.capstone-engine.org/) and [pefile](https://github.com/erocarrera/pefile). These are analysis tools, not unlock programs.


## Workflow: establish compatibility first

### 1. Record the current state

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

Root must actually return `uid=0`. 

Or check from fastboot then return to Android:

```sh
adb reboot bootloader
fastboot devices
fastboot getvar all
fastboot reboot
```

### 2. Back up before changing anything

Use a binary-safe transfer for partition images. In particular, do not pipe a binary `adb exec-out` stream through Windows PowerShell 5 text redirection.

For example, after confirming the partition name on **your own** device, copy it to a new file on the phone and pull that file:

```sh
adb shell su -c 'test ! -e /data/local/tmp/devinfo-original.img && dd if=/dev/block/by-name/devinfo of=/data/local/tmp/devinfo-original.img bs=4096 && chmod 0644 /data/local/tmp/devinfo-original.img'
adb pull /data/local/tmp/devinfo-original.img ./devinfo-original.img
adb shell su -c 'sha256sum /dev/block/by-name/devinfo'
```

Compare the phone's hash with the PC copy. On PowerShell:


### 3. Inspect the actual bootloader

In this test, the backed-up ABL was unpacked offline and the LinuxLoader ARM64 code was inspected. Its unlock predicates read offsets `0x0d` and `0x0e` from the metadata buffer. This was checked before the write, rather than inferred from the chip model.

***The main unlock command***

```powershell
[System.IO.File]::WriteAllBytes("$PWD\unlock-flags.bin", [byte[]]@(1,1))
```
```shell
adb push unlock-flags.bin /data/local/tmp/unlock-flags.bin
```
```bash
adb shell su -c "dd if=/data/local/tmp/unlock-flags.bin of=/dev/block/by-name/devinfo bs=1 seek=13 count=2 conv=notrunc"
```
```shell
adb shell su -c sync
```
```shell
adb reboot
```
reboot the device 

### 4. Understand the change that was tested

On this particular device, the tested change set bytes `0x0d` and `0x0e` of `devinfo` from `00` to `01`. The second flag concerns critical-partition unlocking, so this is broader than changing a display label. The complete file was read back and compared with the expected modified hash before rebooting.

The [Windows launcher](#windows-unlock-launcher-experimental) supports general inspection and backups, but restricts writes to exact reviewed profiles and requires explicit confirmation; it is not a universal one-click writer. The [upstream research and implementation](https://github.com/DemonKingSwarn/vivo-iqoo-9t-bootloader-unlock/blob/main/docs/guide.md) explain the original method. Review it together with your own bootloader analysis; do not run its device-specific root payload on a different build.

### 5. Verify the result after booting

Following recovery/reset and Android setup, re-enable USB debugging and read:

```sh
adb shell getprop ro.boot.flash.locked
adb shell getprop ro.boot.vbmeta.device_state
adb shell getprop ro.boot.verifiedbootstate
```

Observed values were `0`, `unlocked`, and `orange`. Fastboot later reported `unlocked:yes`. Android properties can be spoofed by root modules, so use bootloader-reported state as an additional check. An `OKAY` from a write alone is not proof of a working unlock or a bootable system.

## Credits

- [DemonKingSwarn's iQOO 9T bootloader research](https://github.com/DemonKingSwarn/vivo-iqoo-9t-bootloader-unlock) — the original reference for the devinfo method used in this investigation.
- [RootMyVivo](https://github.com/zenyxx-xd/RootMyVivo) — the project I used for root access.
- [Android Platform-Tools](https://developer.android.com/tools/releases/platform-tools) — ADB and fastboot.
Maintained by [harkirat970](https://github.com/harkirat970). Last updated: 28 November 2026.

## Windows unlock launcher (experimental)

Double-click `unlock.bat` to open an interactive menu. The launcher can inspect Android devices from any manufacturer through authorized ADB, and can back up recognized firmware partitions when root and the expected partition interface are available. This is broader diagnostic support, not a claim of universal unlocking. Normal unlocking is profile-gated: **the only tested model/build is the I2217 documented above.** Menu option 7 adds an explicitly experimental path for other vivo/iQOO devices with identical ABL and original devinfo hashes. The automation remains untested end-to-end on a phone.

| Command | Behavior |
| --- | --- |
| `unlock.bat` | Open the menu: inspect, back up, list profiles, unlock, connection checks, help or exit. |
| `unlock.bat -ListProfiles` | List supported profiles offline, without ADB. |
| `unlock.bat -Backup` | Back up recognized partitions with before/after hash verification. Requires root. |
| `unlock.bat -Unlock` | Require an exact profile and original partition hashes, back up, then request typed confirmation before writing. |

When more than one authorized ADB device is connected, inspection/backup/unlock prompts you to select one. You can also pass `-Serial YOUR_DEVICE_SERIAL` from the command line. Use `-Help` for help. Install ADB on PATH and authorize USB debugging. Backup and unlock modes require existing root and at least 50 percent battery.

Backup mode recognizes unsuffixed and `_a`/`_b` names for `devinfo`, `abl`, `boot`, `init_boot`, `vbmeta`, `vendor_boot` and `recovery`. It never guesses block numbers. These backups are not necessarily a complete recovery package for every model. Unknown layouts stop without writes.

Unlock mode refuses unknown builds, ambiguous profiles, modified stock partitions, unexpected metadata layouts and mismatched candidate hashes. It does not infer compatibility from the brand, chipset or metadata header. There is no force option.

The confirmation phrase includes the selected model, for example `UNLOCK I2217 ERASE DATA`. The current algorithm changes normal and critical unlock flags. After syncing and verifying the complete modified partition hash, the script automatically sends `adb reboot` to the selected phone. A failed write or hash check stops without rebooting. A successful reboot request does not confirm a successful boot or unlock; check Android/fastboot state afterward. If the reboot request fails after verification, check the connection and reboot manually rather than rerunning the unlock write.

Backups and a device report are stored locally under `backups/`, excluded from Git. Keep a second copy. Do not upload raw partitions or personal device information. The launcher requests `RemoteSigned` for its child PowerShell process only. It does not persistently change CurrentUser or LocalMachine policy, and organization Group Policy still takes precedence.

### Adding another model

See [profile contribution requirements](profiles/README.md). A new model needs its own firmware analysis and documented results before writes are supported. Copying a device name or current hashes into the catalog does not establish compatibility.

The menu does not reboot devices to switch modes. Phones without ADB, working root, or recognizable `/dev/block/by-name` partitions may only support connection checks or identification. Samsung download mode and vendor-specific unlock approval tools are not implemented. The regular Unlock option still requires an exact profile. Experimental mode requires identical reference bootloader and metadata hashes; there is no arbitrary-device write mode.

### Experimental other-model option

Menu **7**, or `unlock.bat -Unlock -ExperimentalSharedBootloader`, allows a different vivo/iQOO model or firmware **only if its complete ABL and original devinfo hashes match the inspected I2217 reference**. It does not accept merely the same chipset, header or similar-looking bootloader. Normal mode keeps its existing exact-model/build checks.

**Other models are untested. Matching ABL/devinfo does not guarantee a successful boot, intact data, or recoverability. A reset or bootloop is possible.** This option still requires root, at least 50 percent battery, all six required partition backups, a candidate metadata hash check and an explicit model-specific warning confirmation. It preserves the other device's own boot/vbmeta images rather than requiring the I2217 versions, and verifies they have not changed before writing.

If ABL/devinfo differs, the script stops without writing. Do not disable those checks. This option does not add support for A/B layouts without the required unsuffixed partitions or for unrelated unlock schemes. It reboots automatically only after the write is verified; it never relocks. No successful other-model result is claimed.

### Optional standard fastboot commands

Menu **8** offers `fastboot flashing unlock` and `fastboot flashing unlock_critical` separately. The launcher also offers this menu after a verified profile-based write. These commands are optional, not an additional requirement after an already successful unlock. Put the phone in **bootloader fastboot mode** before using the menu; it does not switch modes automatically.

The menu lists connected fastboot devices, asks you to select one if necessary, and requires a command-specific confirmation including the selected serial and `ERASE DATA`. Back up first: unlocking can erase data, and the phone may require physical confirmation. Critical unlock concerns bootloader-critical partitions. See the [Android bootloader unlocking documentation](https://source.android.com/docs/core/architecture/bootloader/locking_unlocking).

This sends standard bootloader commands; it does not apply the I2217 partition patch or claim compatibility with every vivo/iQOO device. An unsupported command or nonzero fastboot exit stops the operation without trying another unlock command. Verify the lock state afterward; command acceptance alone is not proof of success.

### Windows says “running scripts is disabled”

Update `unlock.bat` to the latest version and restart it. Each script invocation now uses `powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File ...`; this applies only to that process. No administrator access or permanent execution-policy change is needed.

If an unsigned file downloaded from the Internet is still blocked, review the script first, then use **Properties → Unblock** on that trusted script if Windows offers it. Do not unblock unknown scripts or recursively unblock unrelated downloads. If your organization enforces a policy, contact its administrator instead of trying to override it.
