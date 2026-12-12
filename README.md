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
- A checksum-validated current-settings snapshot with decoded pit-lane limiter, launch control, and shift assistant values
- An on-demand OBD-II sample of coolant temperature and battery voltage at the ECU, with a copyable diagnostic capture
- Locked security access, fault clearing, service reset, calibration writes, and every other unverified operation
- Unit tests for map indexing, validation, reset behaviour, and project-file round trips

This is an independent technical prototype, not BMW software. It does not contain BMW code, logos, calibration data, protocols, or security material, and it must not be used to write settings to a real motorcycle.

## Requirements

- macOS 14 or later
- Full Xcode with Swift 6.2 or later for building and testing

## Open and run in Xcode

1. Open `Package.swift` in Xcode.
2. Select the `RaceCalibrationStudio` scheme and **My Mac**.
3. Press **Run**.

The app starts with a 2011 BMW S 1000 RR vehicle profile and fictional conservative sample values. The profile is not imported motorcycle calibration data.

When you close the last application window, the process now exits completely so the next launch always creates a fresh window.

## Build a reusable macOS app

Double-click `Build App.command`. It uses your selected Xcode installation or falls back to `/Applications/Xcode.app` when the standalone Command Line Tools are selected. The script compiles and signs the app, then reveals `dist/Race Calibration Studio.app` in Finder.

Double-click the app to run it. Re-running `Build App.command` updates the same bundle.

## Build and test from Terminal

Set `DEVELOPER_DIR` to the `Contents/Developer` directory inside your installed Xcode app. Replace `/path/to/Xcode.app` with its actual path, including any custom app name or location.

```sh
cd /path/to/rck2formac
export DEVELOPER_DIR="/path/to/Xcode.app/Contents/Developer"
xcrun swift test
xcrun swift build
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

**Read current settings** sends the original program's read-only miscellaneous calibration request (service `21`, identifier `6E`, frame `82 12 F1 21 6E 14`). It validates the known 7- or 115-byte record length and shows the complete reply. The app displays the shift assistant torque build-up factor, pit-lane RPM limit, and launch control RPM limit and speed threshold when the record includes those fields and their feature bits are set.

### Capture coolant temperature and voltage

1. Connect the same BMW FTDI cable and leave the motorcycle stationary with the engine off, ignition on, and kill switch in **RUN**.
2. In **Vehicle connection**, scan for the cable if needed. Select **Live values**, click **Read live values**, and confirm.
3. Use **Copy live capture** after the read finishes, even if a reading is unavailable. The capture shows the planned OBD-II frames, how many bytes the Mac accepted and drained from its serial output, and any reply bytes received.
4. For a first hardware check, note whether the engine was cold or recently run. Include the dashboard temperature if it displays one and the battery-terminal voltage if you already have a measurement under the same conditions.

The feature takes one sample per click. It uses a separate [ISO 14230-4 fast-init session](https://law.resource.org/pub/us/cfr/ibr/004/iso.14230-4.2000.pdf#page=8) and checks the ECU's advertised standard Mode 01 PIDs before requesting coolant temperature (`05`) or ECU supply voltage (`42`). [ISO 15031-5 PID definitions](https://studylib.net/doc/25827573/iso-15031-5-2006)

The voltage is the supply measured at the ECU and can differ slightly from a measurement across the battery terminals. The decoder has been tested with simulated replies. Availability and timing on the 2011 S 1000 RR need confirmation from a bike capture. [ISO 15031-5, Annex B](https://studylib.net/doc/25827573/iso-15031-5-2006)

## Safety boundary

The original tool can alter engine, traction-control, suspension, and braking behaviour. This counterpart limits hardware access to session start/stop, the listed BMW read-only requests recovered through static inspection, and the OBD-II reads above. The service-interval reset stays disabled: it changes stored vehicle data, appears to belong to a different control unit, and no verified reset job was found in the supplied calibration program. Broader ECU support requires a separately verified protocol implementation and hardware validation. Write support must not be enabled merely because the ECU answers.
