# BMW HPRC connection findings

## What the supplied driver proves

The supplied `BMW_FTDI_Driver_20600.zip` was inspected statically and was not installed or executed.

- Archive SHA-256: `68c5ffbbf7473dece84d267abe5ef7b1420c8d2694bce98fc16c933abd6f29f1`
- REA archive evidence: `ev_f20dc5d0e10f867bb41d6b2b516e51a5e5ee239db5dfbf9c31a1ba0092fc76ed`
- REA inventory manifest: `agm_d7d359857965ef84ed9620ed9f078d3545fee609aeb2cb6b3f263141f967ce6f`
- `BMW_FTDI_Driver_20600/ftdibus.inf` declares FTDI vendor ID `0403` and product IDs `6001`, `6010`, and `6011`.
- `BMW_FTDI_Driver_20600/ftdiport.inf` exposes those devices as serial ports and names them `BMW HPRC USB Serial Port`.
- The package contains Windows x86/x64 `ftdibus.sys`, `ftser2k.sys`, and `ftd2xx.dll` components. Those binaries are not usable as macOS drivers.
- The port configuration requests a 1 ms FTDI latency timer. This is a Windows driver setting, not proof of the motorcycle protocol or baud rate.

## Implemented macOS boundary

The application enumerates macOS serial services through IOKit and accepts only the three FTDI identities declared by the supplied BMW package. It displays the callout device path, USB identity, product name, and serial number when available.

## What static inspection of the BMW application proves

The English MSI was unpacked without launching the installer or application. REA identified the extracted application as a PE32 x86 binary and inventoried its imports. The import set includes the Windows virtual-COM functions `CreateFileW`, `GetCommState`, `SetCommState`, `SetupComm`, `SetCommTimeouts`, `ReadFile`, and `WriteFile`; it does not import the FTDI D2XX API. This is evidence for ordinary serial/VCP access rather than a new motorcycle-specific macOS driver.

- Extracted application SHA-256: `ee0078b4b2df7c9c9c36dd5a01f6f62c436ccfeb19d07d75b23428963de6f657`
- REA PE import evidence: `ev_16539eebd7bfc135ba87d4240ef08876f9770a6a104a7507fa0312308f63b278`
- REA PE resource evidence: `ev_7d4dc0e712183834ee8c80172dc718dbb81755811a6057c2b93f69e97eaa7535`
- `HP_Race_Calibration` address `0x499D54` passes `0x28A0` (10,400) to the KWP initialization routine at `0x434AC4`.
- The serial setup routine at `0x4370AC` configures 8 data bits, no parity, and one stop bit. Its DCB flags enable DTR and disable RTS/flow control.
- The link caller at `0x497009` passes two retries, keep-alive enabled, tester/source address `0xF1`, and a dynamic target address to `KWP2000OpenLink` at `0x435304`. The same caller treats target `0x12` specially at `0x496FDB`; the 2011 S 1000 RR engine profile therefore uses `0x12`, but this model-to-address association remains an evidence-backed implementation inference rather than a symbolically named constant.
- The state machine at `0x4368CC` changes the port to 240 baud, writes byte `0xE0`, waits a 58 ms window, and restores the saved 10,400 baud setting. This synthesizes the KWP2000 fast wake-up used by the original application.
- The original link state at `0x4350D1` sends service `0x81` (Start Communication). Its close-link state at `0x43501C` sends service `0x82` (Stop Communication).
- With target `0x12` and tester `0xF1`, the framed requests are `81 12 F1 81 05` and `81 12 F1 82 06`; the last byte is the additive checksum observed in the original framing code.

The original Windows application was never launched. No original executable, library, or driver is embedded in this macOS project.

## Implemented live boundary

The **Test ECU link** button is a deliberately minimal, user-confirmed operation. It sets the FTDI port to the recovered serial configuration, reproduces the wake-up, sends only Start Communication, accepts only a checksum-valid positive `0xC1` response from ECU address `0x12`, sends Stop Communication, and closes the port.

The application does not yet request ECU identification, diagnostic data, security access, memory reads, downloads, uploads, or calibration writes.

## Still unknown

- Whether this individual 2011 motorcycle has the expected HP Race Calibration-compatible ECU software
- The exact ECU-identification local identifiers and response schema for this ECU version
- Whether any identification service requires a different diagnostic session
- Model-specific keep-alive behaviour beyond the short link test
- Security access, memory layout, and all calibration read/write services

All calibration writes remain out of scope until the read-only path has been captured, reproduced, and validated on a bench setup with recovery procedures.
