# Engine fault memory and current-settings snapshot

The Windows executable was inspected statically and was not launched. All commands below target ECU address `12` from tester `F1` and are read-only.

## Engine fault memory

The original `CKwp2000JobReadDfpmBmskp` job constructs KWP service `18` with request bytes `02 FF FF`:

```text
84 12 F1 18 02 FF FF 9F
```

Relevant shipped-artifact locations:

- RTTI name `CKwp2000JobReadDfpmBmskp`: file offset `0x1FDBC4`
- `0x494456`: target address `0x12`
- `0x494476`: service `0x18`
- `0x49448C`: request length three
- `0x4944AE`: first request byte `0x02`
- `0x4944C4` and `0x4944CE`: remaining request bytes `FF FF`
- `0x4943C0` onward: the positive response parser reads a count byte, then records containing a big-endian 16-bit fault code and an 8-bit status

The macOS app verifies the checksum, addresses, positive service `58`, and record boundary before displaying the codes. It does not use the separate `CKwp2000JobDeleteDfpmEntries` erase job.

## Current settings snapshot

The original `CKwp2000JobMiscRead` job constructs KWP service `21` with local identifier `6E`:

```text
82 12 F1 21 6E 14
```

Relevant shipped-artifact locations:

- RTTI name `CKwp2000JobMiscRead`: file offset `0x1FD880`
- `0x438182`: target address `0x12`
- `0x4381C6`: service `0x21`
- `0x4381DC`: request length one
- `0x4381F6`: request identifier `0x6E`
- `0x437B04` through `0x437B15`: parser selects and enforces a 7- or 115-byte record, depending on the ECU data version

The app shows the complete verified reply and decodes these big-endian unsigned words. Offsets are zero-based, with the identifier `6E` at offset zero. Each value requires its feature bit and both bytes.

| Setting | Original field | Record bytes | Feature bit | Conversion | Captured value |
| --- | --- | --- | --- | --- | --- |
| Shift assistant torque build-up factor | `sass_corr` | 3–4 | 0 | Raw ÷ 100 | 0.90× |
| Pit-lane limiter engine speed | `nmax_esstart` | 5–6 | 1 | Raw ÷ 4 RPM | 4,500 RPM |
| Launch control engine-speed limit | `nmax_lnc` | 7–8 | 2 | Raw ÷ 4 RPM | 8,000 RPM |
| Launch control speed threshold | `vlim_lnc` | 9–10 | 3 | Raw ÷ 128 km/h | 70 km/h |

In the extracted `work/msi-en-cab/HP_Race_Calibration` executable, the read job starts parsing at record offset 3 (`0x437BBC`). It reads the shift and pit-lane words before dispatching to the launch control parser at `0x484A04`. The latter reads `nmax_lnc` followed by `vlim_lnc`. The descriptor initializers reference conversion coefficients at `0x558700` for the shift factor, `0x558520` for both RPM values, and `0x558640` for the speed threshold. The original English manual (`work/msi-en-cab/help_en`, printed pages 45 and 47) describes the launch control speed threshold and the pit-lane limiter's first-gear RPM setting.

For `RCKCore` clients, `pitLimiterEngineSpeedRPM` now reads the pit-lane setting at bytes 5–6 with feature bit 1. Older versions used bytes 7–8 with bit 2, which can be read with `launchEngineSpeedRPM`. Reinterpret saved raw replies to compare readings across versions. The deprecated `pitLimiterSpeed…` names are aliases for the corresponding `launchSpeedThreshold…` members and continue to expose the same raw word and feature bit.

## Service interval

Service-interval reset remains disabled. It is a state-changing operation, no corresponding verified job was found in the supplied HP Race Calibration program, and the service reminder normally belongs to a different motorcycle control unit than the engine ECU used by these requests.
