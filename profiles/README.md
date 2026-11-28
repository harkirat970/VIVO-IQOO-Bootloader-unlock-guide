# Device profiles

`devices.json` is reviewed configuration, not an automatic compatibility detector. The current catalog contains one profile: I2217 on the exact documented Android 16 build. Do not advertise other devices as supported merely because diagnostics or backup mode works.

To propose a profile, provide:

- Exact model, region, firmware fingerprint and kernel version.
- Original ABL, boot, vbmeta and devinfo SHA-256 hashes, kept separately from raw backups.
- Analysis of that build's bootloader proving the flag meanings and metadata validation behavior. Do not infer offsets from a shared chipset or header.
- Partition layout and the required backup set, including the relevant recovery path.
- A documented first-hand manual test and post-reboot verification, including resets and failures.
- A specific algorithm review. The current implementation supports only `devinfo-two-flags-v1`: 4096-byte metadata with the known header, locked bytes at offsets 13/14, and a full pinned output hash. Other layouts need code review and a separate implementation, not relaxed guards.

Profiles are matched by device plus fingerprint, then by partition hashes. Unsupported/ambiguous profiles fail closed. Review the entire script and catalog from a trusted revision before executing it; local files are not cryptographically signed.

Never submit raw partition images, serials, IMEIs, account information or root payloads. The existing profile records a manually observed unlock; its automation remains untested on a live phone. Relocking is not implemented.

Experimental shared-bootloader mode is a separate opt-in route for an unlisted vivo/iQOO build with byte-identical reference ABL and devinfo. It is not a verified compatibility profile. Document any results independently; matching hashes alone do not prove boot compatibility.
