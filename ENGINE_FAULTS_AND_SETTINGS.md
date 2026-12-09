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

The app captures this page and displays the verified bytes. For the 115-byte RCT2 record, it also decodes the verified pit-limiter engine-speed word at record bytes 7–8. Static inspection shows that the original program labels this item `nmax_lnc`, reads it as a big-endian unsigned 16-bit value, and applies a 0.25 RPM/count conversion. The observed `7D 00` word is therefore shown as 8,000 RPM.

The adjacent `vlim_lnc` speed word is exposed as raw data only. The observed `23 00` word does not reconcile with the original program's declared speed descriptor and range, so the app deliberately does not invent a km/h value.

## Service interval

Service-interval reset remains disabled. It is a state-changing operation, no corresponding verified job was found in the supplied HP Race Calibration program, and the service reminder normally belongs to a different motorcycle control unit than the engine ECU used by these requests.
