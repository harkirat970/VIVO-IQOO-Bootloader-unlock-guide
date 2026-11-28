# Technical findings: I2217

These are observations from one Android 16 build, not portable offsets or a compatibility guarantee. See the README for its full fingerprint and outcomes.

## Bootloader analysis

The ABL partition backup contained an ELF wrapper and a firmware volume. An LZMA stream at file offset `0x1078` unpacked to an inner firmware volume. The LinuxLoader PE image began at offset `0xb8` in that decompressed data. Its `.text` and `.data` sections had equal file offsets and RVAs in this image.

| Item | Observed location or value |
| --- | --- |
| Metadata header | `ANDROID-BOOT!` (13 bytes) |
| Metadata partition length | 4096 bytes |
| Unlock flag | Offset `0x0d` |
| Critical unlock flag | Offset `0x0e` |
| Charger-screen flag | Offset `0x0f` |
| Additional pre-existing byte | Offset `0x90`, value `01` |
| Metadata buffer in LinuxLoader | RVA `0xabc68` |
| Unlock predicate | RVA `0x49c78` |
| Critical-unlock predicate | RVA `0x49cc0` |
| Header-comparison call site | RVA `0x4a6ec` |

The unlock predicate loaded a byte at metadata-buffer + `0x0d`. If zero, it checked a RAM shadow flag. The critical-unlock predicate used buffer + `0x0e` and a second RAM shadow flag. The inspected initialization code compared the first 13 bytes with the header before following its existing-metadata path.

This supports the interpretation of these flags for the examined build. It is not a complete audit of the boot chain or a guarantee about every validation path. A matching header alone proves very little.

## Changes and outcomes

The original metadata was backed up to the PC. Only offsets `0x0d` and `0x0e` changed for the unlock attempt. A full SHA-256 comparison verified the expected modified contents before reboot. Android later reported the unlocked state, and fastboot independently reported `unlocked:yes`.

The stock boot image was 100663296 bytes (96 MiB), header v4. A KernelSU 3.3.1 patch used its `android12-5.10` module. Comparing the kernel payload hashes showed identical original and patched kernel bytes. The owner subsequently reported recovery, so the patch was not validated as a working persistent-root installation.

Later, `fastboot flashing lock` returned `unknown command`. Restoring the actual original devinfo backup and restarting the bootloader resulted in `unlocked:no`. Android then bootlooped. The original boot restoration was reported by the owner; the complete on-device verified partition set was not independently checked before relocking. This is an unresolved failure, not evidence of a safe relock procedure.

## Evidence limits

- No serial numbers, raw images, private device backups, or executable unlock payloads are published.
- Exact RootMyVivo version and exploit payload were not recorded. Do not infer that its current releases support this build.
- No successful KVM, custom recovery, Magisk sideload, or persistent KernelSU installation was established.
- No final successful boot after relocking was confirmed at publication time.
- Stock recovery was reachable through `fastboot reboot recovery`; its final UI and repair result were not captured.

A follow-up should document the precise recovery message, any intervention, and a verified Android boot before changing the public status.
