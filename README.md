# rck2formac

Race Calibration Studio is a native SwiftUI macOS counterpart inspired by the statically inspected HP Race Calibration 2 distribution. It recreates the useful offline workflow without executing or embedding any software from the archive.

## Included

- Project library with motorcycle metadata and notes
- Injection, ignition, traction, launch/shift, damping, and ABS workspaces
- Editable two-dimensional calibration maps with range and smoothness checks
- Factory-reset workflow
- JSON project import/export using the `.rck2project` extension
- BMW HPRC cable discovery for the FTDI USB identities declared by the supplied Windows driver
- A deliberately narrow ECU connection for a 2011 BMW S 1000 RR using verified read-only requests recovered from the original program
- RCT1 VIN/identity and RCT2 universal-information reads
- BMS-KP engine fault-memory reading without fault clearing
- A checksum-validated current-settings snapshot with pit-limiter engine speed decoded from the 115-byte record
- Locked security access, fault clearing, service reset, calibration writes, and every other unverified operation
- Unit tests for map indexing, validation, reset behaviour, and project-file round trips

This is an independent technical prototype, not BMW software. It does not contain BMW code, logos, calibration data, protocols, or security material, and it must not be used to write settings to a real motorcycle.

## Requirements

- macOS 14 or later
- Xcode with Swift 6.2 or later, or a compatible Swift 6.2+ toolchain

## Open and run in Xcode

1. Open `Package.swift` in Xcode.
2. Select the `RaceCalibrationStudio` scheme and **My Mac**.
3. Press **Run**.

The app starts with a 2011 BMW S 1000 RR vehicle profile and fictional conservative sample values. The profile is not imported motorcycle calibration data.

When you close the last application window, the process now exits completely so the next launch always creates a fresh window.

## Build a reusable macOS app

Double-click `Build App.command`. It compiles, ad-hoc signs, and reveals this application in Finder:

`dist/Race Calibration Studio.app`

You can then double-click that `.app` whenever you want to run the program. Re-running `Build App.command` updates the same bundle.

## Build and test from Terminal

```sh
cd /path/to/rck2formac
swift test
swift build
```

## Project files

Choose **File > Export Project…** to save a readable JSON document. Choose **File > Import Project…** to load it again. The exported format is intentionally original to this prototype and is not compatible with the archive's `.bmwrc` files.

## Check the BMW USB cable

The attached Windows package is an FTDI CDM driver, not a motorcycle-specific macOS driver. Its configuration declares these standard FTDI USB identities:

- `0403:6001` — single-port FTDI device
- `0403:6010` — dual-port FTDI device
- `0403:6011` — quad-port FTDI device

Connect only the USB cable to the Mac, open **Vehicle connection**, and choose **Scan USB ports**. A matching device should appear with a path similar to `/dev/cu.usbserial-…`.

Do not install the supplied `.sys`, `.dll`, or `.inf` files on macOS. If the cable appears in System Information but no `/dev/cu.usbserial-…` port is created, use FTDI's current macOS VCP driver from <https://ftdichip.com/drivers/vcp-drivers/>. Do not install a driver until the cable has first been tested with the macOS-provided support.

Detection proves only that the Mac sees the cable. To check the physical ECU link, connect the cable to the motorcycle, keep the engine off, turn the ignition on, set the kill switch to **RUN**, and choose **Test ECU link**. The app asks for confirmation, opens the selected FTDI serial port, performs the recovered KWP2000 wake-up and Start Communication exchange, verifies the checksum and positive response, sends Stop Communication, and closes the port.

After the link check succeeds, **Read ECU identification** sends the exact read-only RCT1 request recovered from the original application: service `21`, identifier `30`, target `12`, tester `F1` (complete frame `82 12 F1 21 30 D6`). The app validates the response checksum and address pair, shows any printable identity text, always shows the verified raw reply, sends Stop Communication, and closes the serial port. It does not request security access or read calibration memory. **Write calibration** remains disabled.

**Read ECU details** sends the original application's RCT2 universal-information request: service `22`, identifier `62 90` (complete frame `83 12 F1 22 62 90 9A`). The app accepts both the original 32-byte record and the observed 2011 S 1000 RR form, which adds the four-byte record header `65 46 01 00`. It shows the VIN, record header, record format, data-version word, remaining identification bytes, and complete verified response.

**Read engine faults** sends the original program's BMS-KP fault-memory request: service `18`, data `02 FF FF` (complete frame `84 12 F1 18 02 FF FF 9F`). The positive reply begins with service `58`, followed by a record count and three bytes per record: a big-endian 16-bit code and one BMW status byte. The app displays those exact values and never sends the separate erase service.

**Read current settings** sends the original program's read-only miscellaneous calibration request (service `21`, identifier `6E`, frame `82 12 F1 21 6E 14`). It validates the known 7- or 115-byte record length and shows the complete reply. When the relevant feature bit is set in the long record, the app displays the pit-limiter engine-speed setting in RPM. The adjacent road-speed field is displayed as raw data pending verification of its conversion.

## Safety boundary

The original tool can alter engine, traction-control, suspension, and braking behaviour. This counterpart limits hardware access to session start/stop and explicitly listed read-only requests recovered through static inspection. The service-interval reset stays disabled: it changes stored vehicle data, appears to belong to a different control unit, and no verified reset job was found in the supplied calibration program. Broader ECU support requires a separately verified protocol implementation and hardware validation. Write support must not be enabled merely because the ECU answers.
