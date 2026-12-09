# 2011 BMW S 1000 RR — read-only ECU identity request

## Implemented operation

The app now performs one ECU data query after the already verified KWP2000 link start:

```text
82 12 F1 21 30 D6
```

- `82`: short KWP2000 header with two payload bytes
- `12`: ECU target address
- `F1`: tester source address
- `21`: read-data service used by the original program
- `30`: RCT1 VIN/identity local identifier
- `D6`: additive checksum

The app accepts only a checksum-valid reply from source `12` to tester `F1` with positive service `61` and echoed identifier `30`. It also recognizes KWP negative responses (`7F 21 xx`) and reports the response code without retrying.

## Static evidence from the supplied BMW program

The supplied Windows executable was inspected statically and was not launched.

- Original binary: `work/msi-en-cab/HP_Race_Calibration`
- SHA-256: `ee0078b4b2df7c9c9c36dd5a01f6f62c436ccfeb19d07d75b23428963de6f657`
- RTTI name: `CKwp2000JobGetRct1Vin`
- At virtual address `0x51A013`, the RCT1 VIN job stores service identifier `0x21`.
- At `0x51A4AC`, it sets the request-data length to one byte.
- At `0x51A4B6`, it stores request byte `0x30`.
- The same job is initialized with ECU target address `0x12` at `0x519FD4`.
- Its KWP frame builder uses tester address `0xF1`, the same address already validated by the successful link check.

REA's PE inventory evidence remains in the accompanying evidence bundle. Deep native-provider reads were unavailable on this Mac, so the exact instruction addresses above were confirmed with the shipped-artifact `objdump` inspection exposed through REA and the local Xcode toolchain.

## Safety boundary

Only Start Communication, the read-only RCT1 VIN/identity request, and Stop Communication are enabled. The app does not request security access, change diagnostic session, read calibration memory, erase data, or write to the ECU. The write button remains disabled.

Use the feature with the engine off, ignition on, kill switch in RUN, and a well-charged battery. The app always attempts Stop Communication before closing the serial port after a started session.

## Verification

- 11 automated tests pass.
- Tests cover the exact request bytes, checksum handling, cable echoes, valid identity responses, and ECU negative responses.
- The packaged macOS app passes strict code-signature verification.
- The app was not launched during this build, and no motorcycle communication was performed during development.
