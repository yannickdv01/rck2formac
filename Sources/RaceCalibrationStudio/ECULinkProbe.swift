import Darwin
import Foundation
import RCKCore
import SerialSupport

struct ECULinkProbeReport: Sendable {
    var succeeded: Bool
    var title: String
    var detail: String
    var receivedBytes: [UInt8]
    var decodedValue: String?
    var detailRows: [ECUDetailRow] = []
}

struct ECUDetailRow: Identifiable, Sendable {
    var id: String { label }
    var label: String
    var value: String
}

enum ECULinkProbe {
    enum Operation: Sendable {
        case linkCheck
        case readIdentity
        case readDetails
        case readFaultMemory
        case readSettingsSnapshot
    }

    static func run(path: String, operation: Operation) -> ECULinkProbeReport {
        var errorNumber: Int32 = 0
        let descriptor = path.withCString {
            rck_serial_open($0, HPRCKWPProfile.baudRate, &errorNumber)
        }
        guard descriptor >= 0 else {
            return failure("Could not open the serial port", errorNumber: errorNumber)
        }
        defer {
            var closeError: Int32 = 0
            _ = rck_serial_close(descriptor, &closeError)
        }

        guard setBaud(descriptor, HPRCKWPProfile.wakeBaudRate, errorNumber: &errorNumber) else {
            return failure("Could not set the wake-up speed", errorNumber: errorNumber)
        }

        let wakeStarted = ContinuousClock.now
        guard write([HPRCKWPProfile.wakeByte], to: descriptor, errorNumber: &errorNumber) else {
            return failure("Could not send the KWP2000 wake-up pulse", errorNumber: errorNumber)
        }
        guard rck_serial_flush(descriptor, &errorNumber) == 0 else {
            return failure("The wake-up pulse did not finish", errorNumber: errorNumber)
        }

        let wakeWindow = Duration.milliseconds(HPRCKWPProfile.wakeWindowMilliseconds)
        let elapsed = wakeStarted.duration(to: .now)
        if elapsed < wakeWindow {
            Thread.sleep(forTimeInterval: Double((wakeWindow - elapsed).components.attoseconds) / 1e18)
        }

        guard setBaud(descriptor, HPRCKWPProfile.baudRate, errorNumber: &errorNumber) else {
            return failure("Could not restore the KWP2000 speed", errorNumber: errorNumber)
        }
        Thread.sleep(forTimeInterval: 0.005)

        let request = HPRCKWPProfile.startCommunication.encoded
        guard write(request, to: descriptor, errorNumber: &errorNumber) else {
            return failure("Could not send Start Communication", errorNumber: errorNumber)
        }
        guard rck_serial_flush(descriptor, &errorNumber) == 0 else {
            return failure("Start Communication did not finish", errorNumber: errorNumber)
        }

        let received = readResponse(from: descriptor, errorNumber: &errorNumber)
        if errorNumber != 0 {
            return failure("Could not read the ECU response", errorNumber: errorNumber)
        }

        guard let response = KWP2000Frame.positiveStartResponse(in: received) else {
            let raw = received.isEmpty ? "No bytes received." : "Received: \(received.hexadecimalBytes)"
            return ECULinkProbeReport(
                succeeded: false,
                title: "No verified ECU response",
                detail: "The cable opened, but the app did not receive a valid KWP2000 Start Communication reply. \(raw)",
                receivedBytes: received,
                decodedValue: nil
            )
        }

        defer {
            var stopError: Int32 = 0
            let stop = HPRCKWPProfile.stopCommunication.encoded
            _ = write(stop, to: descriptor, errorNumber: &stopError)
            _ = rck_serial_flush(descriptor, &stopError)
        }

        if operation == .linkCheck {
            return ECULinkProbeReport(
                succeeded: true,
                title: "ECU link verified",
                detail: "The motorcycle answered KWP2000 Start Communication from address 12 to tester F1. No identification, calibration, security, or write service was requested.",
                receivedBytes: response.encoded,
                decodedValue: nil
            )
        }

        if operation == .readDetails {
            return readUniversalInformation(from: descriptor, errorNumber: &errorNumber)
        }

        if operation == .readFaultMemory {
            return readEngineFaultMemory(from: descriptor, errorNumber: &errorNumber)
        }

        if operation == .readSettingsSnapshot {
            return readSettingsSnapshot(from: descriptor, errorNumber: &errorNumber)
        }

        let identityRequest = HPRCKWPProfile.readRCT1Identity
        guard write(identityRequest.encoded, to: descriptor, errorNumber: &errorNumber) else {
            return failure("Could not send the ECU identity request", errorNumber: errorNumber)
        }
        guard rck_serial_flush(descriptor, &errorNumber) == 0 else {
            return failure("The ECU identity request did not finish", errorNumber: errorNumber)
        }

        let identityBytes = readResponse(
            from: descriptor,
            serviceIdentifier: identityRequest.serviceIdentifier ?? 0x21,
            errorNumber: &errorNumber
        )
        if errorNumber != 0 {
            return failure("Could not read the ECU identity response", errorNumber: errorNumber)
        }

        if let negative = KWP2000Frame.negativeResponse(to: 0x21, in: identityBytes) {
            let responseCode = negative.payload[2]
            return ECULinkProbeReport(
                succeeded: false,
                title: "ECU declined the identity read",
                detail: "The ECU returned KWP2000 negative-response code \(String(format: "%02X", responseCode)). Nothing was written and the session was closed.",
                receivedBytes: negative.encoded,
                decodedValue: nil
            )
        }

        guard let identityResponse = KWP2000Frame.positiveResponse(to: 0x21, in: identityBytes),
              identityResponse.payload.count >= 2,
              identityResponse.payload[1] == 0x30 else {
            let raw = identityBytes.isEmpty ? "No bytes received." : "Received: \(identityBytes.hexadecimalBytes)"
            return ECULinkProbeReport(
                succeeded: false,
                title: "No verified identity response",
                detail: "The ECU link opened, but no checksum-valid response to service 21, identifier 30 was found. \(raw)",
                receivedBytes: identityBytes,
                decodedValue: nil
            )
        }

        let identityData = Array(identityResponse.payload.dropFirst(2))
        let decoded = printableIdentityText(in: identityData)

        return ECULinkProbeReport(
            succeeded: true,
            title: "ECU identity read successfully",
            detail: "The ECU returned a checksum-valid reply to the original program's read-only RCT1 VIN/identity request (service 21, identifier 30). No security access, calibration read, or write service was used.",
            receivedBytes: identityResponse.encoded,
            decodedValue: decoded
        )
    }

    private static func readUniversalInformation(
        from descriptor: Int32,
        errorNumber: inout Int32
    ) -> ECULinkProbeReport {
        let request = HPRCKWPProfile.readRCT2UniversalInformation
        guard write(request.encoded, to: descriptor, errorNumber: &errorNumber) else {
            return failure("Could not send the ECU details request", errorNumber: errorNumber)
        }
        guard rck_serial_flush(descriptor, &errorNumber) == 0 else {
            return failure("The ECU details request did not finish", errorNumber: errorNumber)
        }

        let received = readResponse(
            from: descriptor,
            serviceIdentifier: request.serviceIdentifier ?? 0x22,
            errorNumber: &errorNumber
        )
        if errorNumber != 0 {
            return failure("Could not read the ECU details response", errorNumber: errorNumber)
        }

        if let negative = KWP2000Frame.negativeResponse(to: 0x22, in: received) {
            let responseCode = negative.payload[2]
            return ECULinkProbeReport(
                succeeded: false,
                title: "ECU declined the details read",
                detail: "The ECU returned KWP2000 negative-response code \(String(format: "%02X", responseCode)). The app did not retry, unlock, or write anything.",
                receivedBytes: negative.encoded,
                decodedValue: nil
            )
        }

        guard let response = KWP2000Frame.positiveResponse(to: 0x22, in: received),
              let information = RCT2UniversalInformation(response: response) else {
            let raw = received.isEmpty ? "No bytes received." : "Received: \(received.hexadecimalBytes)"
            return ECULinkProbeReport(
                succeeded: false,
                title: "No verified ECU details record",
                detail: "The ECU link opened, but the app did not find the original program's exact 32-byte RCT2 universal-information response for identifier 62 90. \(raw)",
                receivedBytes: received,
                decodedValue: nil
            )
        }

        var rows = [
            ECUDetailRow(label: "Record format", value: String(format: "0x%02X", information.recordFormat)),
            ECUDetailRow(label: "Data version", value: String(format: "0x%04X", information.dataVersion)),
            ECUDetailRow(label: "Identification bytes", value: information.identificationBytes.hexadecimalBytes),
        ]
        if !information.recordHeader.isEmpty {
            rows.insert(
                ECUDetailRow(label: "Record header", value: information.recordHeader.hexadecimalBytes),
                at: 0
            )
        }
        if let vin = information.vin {
            rows.insert(ECUDetailRow(label: "VIN", value: vin), at: 0)
        }

        return ECULinkProbeReport(
            succeeded: true,
            title: "ECU details read successfully",
            detail: "The ECU returned the checksum-valid RCT2 universal-information record requested by the original BMW program. Binary fields are shown without speculative names; the complete verified reply is retained below.",
            receivedBytes: response.encoded,
            decodedValue: nil,
            detailRows: rows
        )
    }

    private static func readEngineFaultMemory(
        from descriptor: Int32,
        errorNumber: inout Int32
    ) -> ECULinkProbeReport {
        let request = HPRCKWPProfile.readEngineFaultMemory
        guard write(request.encoded, to: descriptor, errorNumber: &errorNumber) else {
            return failure("Could not send the engine fault-memory request", errorNumber: errorNumber)
        }
        guard rck_serial_flush(descriptor, &errorNumber) == 0 else {
            return failure("The engine fault-memory request did not finish", errorNumber: errorNumber)
        }

        let received = readResponse(
            from: descriptor,
            serviceIdentifier: request.serviceIdentifier ?? 0x18,
            errorNumber: &errorNumber
        )
        if errorNumber != 0 {
            return failure("Could not read the engine fault-memory response", errorNumber: errorNumber)
        }

        if let negative = KWP2000Frame.negativeResponse(to: 0x18, in: received) {
            return ECULinkProbeReport(
                succeeded: false,
                title: "ECU declined the fault-memory read",
                detail: "The ECU returned KWP2000 negative-response code \(String(format: "%02X", negative.payload[2])). Nothing was cleared or written.",
                receivedBytes: negative.encoded,
                decodedValue: nil
            )
        }

        guard let response = KWP2000Frame.positiveResponse(to: 0x18, in: received),
              let memory = BMWEngineFaultMemory(response: response) else {
            let raw = received.isEmpty ? "No bytes received." : "Received: \(received.hexadecimalBytes)"
            return ECULinkProbeReport(
                succeeded: false,
                title: "No verified engine fault-memory response",
                detail: "The link opened, but no checksum-valid BMW BMS-KP fault record was found. \(raw)",
                receivedBytes: received,
                decodedValue: nil
            )
        }

        var rows = memory.records.enumerated().map { index, record in
            ECUDetailRow(
                label: "Fault \(index + 1)",
                value: String(format: "0x%04X · status 0x%02X", record.code, record.status)
            )
        }
        rows.insert(ECUDetailRow(label: "Fault count", value: "\(memory.records.count)"), at: 0)
        if !memory.trailingBytes.isEmpty {
            rows.append(
                ECUDetailRow(label: "Additional bytes", value: memory.trailingBytes.hexadecimalBytes)
            )
        }

        return ECULinkProbeReport(
            succeeded: true,
            title: memory.records.isEmpty ? "No engine faults reported" : "Engine fault memory read successfully",
            detail: "The ECU returned a checksum-valid reply to the original program's BMS-KP fault-memory request. Codes and status bytes are shown exactly as returned; the app did not clear the memory or translate unverified BMW-specific meanings.",
            receivedBytes: response.encoded,
            decodedValue: nil,
            detailRows: rows
        )
    }

    private static func readSettingsSnapshot(
        from descriptor: Int32,
        errorNumber: inout Int32
    ) -> ECULinkProbeReport {
        let request = HPRCKWPProfile.readMiscellaneousSettings
        guard write(request.encoded, to: descriptor, errorNumber: &errorNumber) else {
            return failure("Could not send the current-settings request", errorNumber: errorNumber)
        }
        guard rck_serial_flush(descriptor, &errorNumber) == 0 else {
            return failure("The current-settings request did not finish", errorNumber: errorNumber)
        }

        let received = readResponse(
            from: descriptor,
            serviceIdentifier: request.serviceIdentifier ?? 0x21,
            errorNumber: &errorNumber
        )
        if errorNumber != 0 {
            return failure("Could not read the current-settings response", errorNumber: errorNumber)
        }

        if let negative = KWP2000Frame.negativeResponse(to: 0x21, in: received) {
            return ECULinkProbeReport(
                succeeded: false,
                title: "ECU declined the settings read",
                detail: "The ECU returned KWP2000 negative-response code \(String(format: "%02X", negative.payload[2])). No unlock or write was attempted.",
                receivedBytes: negative.encoded,
                decodedValue: nil
            )
        }

        guard let response = KWP2000Frame.positiveResponse(to: 0x21, in: received),
              let settings = RCT2MiscellaneousSettings(response: response) else {
            let raw = received.isEmpty ? "No bytes received." : "Received: \(received.hexadecimalBytes)"
            return ECULinkProbeReport(
                succeeded: false,
                title: "No verified current-settings record",
                detail: "The ECU did not return one of the original program's known miscellaneous settings record sizes for identifier 6E. \(raw)",
                receivedBytes: received,
                decodedValue: nil
            )
        }

        var rows = [
            ECUDetailRow(label: "Settings page", value: "0x6E"),
            ECUDetailRow(label: "Record length", value: "\(settings.recordBytes.count) bytes"),
            ECUDetailRow(label: "Feature mask", value: String(format: "0x%04X", settings.featureMask)),
        ]

        if let rpm = settings.pitLimiterEngineSpeedRPM,
           let raw = settings.pitLimiterEngineSpeedRaw {
            rows.insert(
                ECUDetailRow(
                    label: "Pit limiter engine-speed limit",
                    value: "\(rpm.formatted()) RPM (raw \(String(format: "0x%04X", raw)))"
                ),
                at: 0
            )
        }

        if let rawSpeed = settings.pitLimiterSpeedRaw {
            rows.insert(
                ECUDetailRow(
                    label: "Pit limiter speed field",
                    value: "Raw \(String(format: "0x%04X", rawSpeed)); conversion not verified"
                ),
                at: min(1, rows.count)
            )
        }
        return ECULinkProbeReport(
            succeeded: true,
            title: "Current settings record read successfully",
            detail: "The ECU returned the original program's checksum-valid read-only miscellaneous settings page. The pit-limiter engine-speed word is decoded with the original program's verified 0.25 RPM/count conversion. The adjacent speed word remains raw because this ECU's returned word does not reconcile with the original descriptor, so no unverified km/h value is shown.",
            receivedBytes: response.encoded,
            decodedValue: nil,
            detailRows: rows
        )
    }

    private static func setBaud(
        _ descriptor: Int32,
        _ baud: UInt32,
        errorNumber: inout Int32
    ) -> Bool {
        rck_serial_set_baud(descriptor, baud, &errorNumber) == 0
    }

    private static func write(
        _ bytes: [UInt8],
        to descriptor: Int32,
        errorNumber: inout Int32
    ) -> Bool {
        bytes.withUnsafeBufferPointer {
            rck_serial_write_all(descriptor, $0.baseAddress, $0.count, &errorNumber)
        } == bytes.count
    }

    private static func readResponse(
        from descriptor: Int32,
        serviceIdentifier: UInt8 = 0x81,
        errorNumber: inout Int32
    ) -> [UInt8] {
        var received: [UInt8] = []
        let deadline = ContinuousClock.now.advanced(by: .milliseconds(1_000))
        var buffer = [UInt8](repeating: 0, count: 256)

        while ContinuousClock.now < deadline {
            let count = buffer.withUnsafeMutableBufferPointer {
                rck_serial_read(descriptor, $0.baseAddress, $0.count, 100, &errorNumber)
            }
            if count < 0 { return received }
            if count > 0 {
                received.append(contentsOf: buffer.prefix(Int(count)))
                if KWP2000Frame.positiveResponse(to: serviceIdentifier, in: received) != nil
                    || KWP2000Frame.negativeResponse(to: serviceIdentifier, in: received) != nil {
                    return received
                }
            }
        }
        return received
    }

    private static func failure(_ title: String, errorNumber: Int32) -> ECULinkProbeReport {
        let detail = errorNumber == 0
            ? title
            : String(cString: strerror(errorNumber))
        return ECULinkProbeReport(
            succeeded: false,
            title: title,
            detail: detail,
            receivedBytes: [],
            decodedValue: nil
        )
    }

    private static func printableIdentityText(in bytes: [UInt8]) -> String? {
        let runs = bytes.split { $0 < 0x20 || $0 > 0x7E }
        guard let longest = runs.max(by: { $0.count < $1.count }), longest.count >= 4 else {
            return nil
        }
        return String(bytes: longest, encoding: .ascii)
    }
}

@MainActor
final class ECULinkProbeController: ObservableObject {
    @Published private(set) var isRunning = false
    @Published private(set) var report: ECULinkProbeReport?

    func start(device: VehicleSerialDevice, operation: ECULinkProbe.Operation) {
        guard !isRunning else { return }
        isRunning = true
        report = nil

        Task {
            let result = await Task.detached(priority: .userInitiated) {
                ECULinkProbe.run(path: device.path, operation: operation)
            }.value
            report = result
            isRunning = false
        }
    }
}
