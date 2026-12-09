# 2011 BMW S 1000 RR — RCT2 universal ECU information

## Implemented read

The app now offers **Read ECU details**, which sends this exact KWP2000 frame:

```text
83 12 F1 22 62 90 9A
```

- `83`: short KWP2000 header with three payload bytes
- `12`: engine-ECU target address
- `F1`: tester source address
- `22`: read-data service used by the original program
- `62 90`: RCT2 universal-information identifier
- `9A`: additive checksum

The accepted positive response must come from source `12` to tester `F1`, use positive service `62`, echo identifier `62 90`, pass its additive checksum, and contain either the 32-byte record or a four-byte record header followed by that record. Negative responses (`7F 22 xx`) are reported once without retrying.

A 2011 S 1000 RR returned the second form. Its four-byte record header is `65 46 01 00`. The following 32 bytes contain format `02`, version `0200`, a 17-byte VIN, and twelve remaining identification bytes. The regression test uses the same reply layout with a placeholder VIN and a recomputed checksum.

## Static evidence from the supplied BMW application

The Windows executable was inspected statically and was never launched.

- Binary: `work/msi-en-cab/HP_Race_Calibration`
- SHA-256: `ee0078b4b2df7c9c9c36dd5a01f6f62c436ccfeb19d07d75b23428963de6f657`
- RTTI class name: `CKwp2000JobRct2UnivInfo` at file offset `0x1FDB1C`
- `0x519DD0`: initializes the job's ECU target as `0x12`
- `0x519DF1`: initializes the service identifier as `0x22`
- `0x51A42C`: fixes the request-data length at two bytes
- `0x51A433`: stores request byte `0x62`
- `0x51A439`: stores request byte `0x90`
- `0x48724B`: the response parser checks for echoed identifier `0x6290`
- `0x487E58`: the RCT2 record parser requires exactly `0x20` (32) bytes
- `0x487E8F`: the parser reads a 17-byte text field, consistent with the VIN returned by the motorcycle

The original parser also reads a format byte, a big-endian 16-bit data-version field, and twelve further binary identification/configuration bytes. The application displays the latter as hexadecimal because this artifact does not provide sufficiently reliable names for each individual byte.

REA Evidence record `ev_6ae8d3549e505373c65b52c8be5dad9ce76e46fe746a5901f6f75378af58b120` contains the shipped-artifact disassembly used for these findings.

## Safety boundary

Enabled ECU traffic remains limited to:

1. Start Communication
2. One selected read-only identification request
3. Stop Communication

The app does not request security access, change programming session, access calibration memory, erase data, or send write services. **Write calibration** remains disabled.

## Verification

- Tests cover the exact request checksum, strict response address/service/identifier matching, both verified record layouts, VIN extraction, malformed-record rejection, cable echoes, engine fault records, and the settings-page boundary.
- The app is built and ad-hoc signed without launching it.
