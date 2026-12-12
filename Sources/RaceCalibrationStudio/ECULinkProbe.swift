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
    var hasStoredFaults = false
    var liveCapture: String?
    var liveSessionStatus: OBDLiveSessionStatus?
}

struct ECUDetailRow: Identifiable, Sendable {
    var id: String { label }
    var label: String
    var value: String
}

enum ECULinkProbe {
    enum Operation: CaseIterable, Hashable, Sendable {
        case linkCheck
        case readIdentity
        case readDetails
        case readFaultMemory
        case readSettingsSnapshot
        case readLiveValues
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

        let isOBD = operation == .readLiveValues
        if isOBD {
            // Idle line before a functional ISO 14230-4 fast initialization.
            Thread.sleep(forTimeInterval: 0.300)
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

        // A 240-baud wake byte takes about 42 ms. Allow time to switch back to 10,400
        // before the standard 50 ms OBD window ends. BMW diagnostics use their observed window.
        let restoreAfter = isOBD ? 44 : HPRCKWPProfile.wakeWindowMilliseconds
        waitUntil(wakeStarted.advanced(by: .milliseconds(restoreAfter)))

        guard setBaud(descriptor, HPRCKWPProfile.baudRate, errorNumber: &errorNumber) else {
            return failure("Could not restore the KWP2000 speed", errorNumber: errorNumber)
        }
        if isOBD {
            waitUntil(wakeStarted.advanced(by: .milliseconds(50)))
            var probe = LiveValuesProbe { exchangeLiveRequest($0, on: descriptor) }
            return probe.run()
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
            return ECULinkProbeReport(
                succeeded: false,
                title: "No verified ECU response",
                detail: "Check the connection to the motorcycle, the ignition, and the kill switch, then try the link check again.",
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
            return ECULinkProbeReport(
                succeeded: false,
                title: "No verified identity response",
                detail: "The ECU link opened. The identity request did not return the expected record.",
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
            return ECULinkProbeReport(
                succeeded: false,
                title: "No verified ECU details record",
                detail: "The ECU link opened. The reply did not match a supported ECU details format.",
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
            return ECULinkProbeReport(
                succeeded: false,
                title: "No verified engine fault-memory response",
                detail: "The ECU link opened. The fault-memory request did not return the expected record.",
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
            title: memory.records.isEmpty ? "No stored engine faults" : "Stored engine faults found",
            detail: "The engine ECU returned the fault codes and status bytes shown below.",
            receivedBytes: response.encoded,
            decodedValue: nil,
            detailRows: rows,
            hasStoredFaults: !memory.records.isEmpty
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
            return ECULinkProbeReport(
                succeeded: false,
                title: "No verified current-settings record",
                detail: "The reply did not match a supported current-settings format.",
                receivedBytes: received,
                decodedValue: nil
            )
        }

        var rows: [ECUDetailRow] = []
        if let rpm = settings.pitLimiterEngineSpeedRPM {
            rows.append(ECUDetailRow(label: "Pit-lane limiter", value: "\(rpm.formatted()) RPM"))
        }
        if let rpm = settings.launchEngineSpeedRPM {
            rows.append(
                ECUDetailRow(
                    label: "Launch control engine-speed limit",
                    value: "\(rpm.formatted(.number.precision(.fractionLength(0...2)))) RPM"
                )
            )
        }
        if let speed = settings.launchSpeedThresholdKPH {
            rows.append(
                ECUDetailRow(
                    label: "Launch control speed threshold",
                    value: "\(speed.formatted(.number.precision(.fractionLength(0...1)))) km/h"
                )
            )
        }
        if let factor = settings.shiftTorqueBuildFactor {
            rows.append(
                ECUDetailRow(
                    label: "Shift assistant torque build-up factor",
                    value: "\(factor.formatted(.number.precision(.fractionLength(2))))×"
                )
            )
        }
        rows += [
            ECUDetailRow(label: "Settings page", value: "0x6E"),
            ECUDetailRow(label: "Record length", value: "\(settings.recordBytes.count) bytes"),
            ECUDetailRow(label: "Feature mask", value: String(format: "0x%04X", settings.featureMask)),
        ]
        return ECULinkProbeReport(
            succeeded: true,
            title: "Current settings received",
            detail: "The ECU returned a checksum-valid settings record.",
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

    private static func waitUntil(_ deadline: ContinuousClock.Instant) {
        let remaining = ContinuousClock.now.duration(to: deadline)
        guard remaining > .zero else { return }
        let components = remaining.components
        let seconds = Double(components.seconds) + Double(components.attoseconds) / 1e18
        Thread.sleep(forTimeInterval: seconds)
    }

    private static func exchangeLiveRequest(_ request: OBDLiveRequest, on descriptor: Int32) -> OBDLiveExchange {
        var errorNumber: Int32 = 0
        var beforeStop: [UInt8] = []
        if request == .stopCommunication {
            guard waitForIdleBeforeStop(on: descriptor, received: &beforeStop) else {
                return OBDLiveExchange(
                    request: request,
                    receivedBytes: [],
                    transportError: "Stop was deferred while the ECU was still transmitting.",
                    beforeStopBytes: beforeStop,
                    incompleteSend: .init(acceptedBytes: 0, drainedBytes: 0)
                )
            }
        } else if request != .startCommunication {
            Thread.sleep(forTimeInterval: 0.055)
        }

        for (index, byte) in request.bytes.enumerated() {
            if index > 0 { Thread.sleep(forTimeInterval: 0.005) }
            let written = write([byte], to: descriptor, errorNumber: &errorNumber)
            guard written, rck_serial_flush(descriptor, &errorNumber) == 0 else {
                let failedStep = written ? "Serial drain" : "Serial write"
                let message = String(cString: strerror(errorNumber))
                return OBDLiveExchange(
                    request: request,
                    receivedBytes: [],
                    transportError: "\(failedStep) failed at byte \(index + 1): \(message)",
                    beforeStopBytes: beforeStop,
                    incompleteSend: .init(acceptedBytes: index + (written ? 1 : 0), drainedBytes: index)
                )
            }
        }

        var received: [UInt8] = []
        var buffer = [UInt8](repeating: 0, count: 256)
        let deadline = ContinuousClock.now.advanced(by: .milliseconds(1_000))

        while ContinuousClock.now < deadline {
            let count = buffer.withUnsafeMutableBufferPointer {
                rck_serial_read(descriptor, $0.baseAddress, $0.count, 55, &errorNumber)
            }
            if count < 0 {
                let message = String(cString: strerror(errorNumber))
                return OBDLiveExchange(
                    request: request, receivedBytes: received, transportError: "Read failed: \(message)", beforeStopBytes: beforeStop
                )
            }
            if count > 0 {
                received.append(contentsOf: buffer.prefix(Int(count)))
            } else {
                let exchange = OBDLiveExchange(request: request, receivedBytes: received, beforeStopBytes: beforeStop)
                // Allow other ECUs to finish answering a functional request.
                if exchange.hasReply && !exchange.preventsNextRequest { return exchange }
            }
        }
        return OBDLiveExchange(request: request, receivedBytes: received, beforeStopBytes: beforeStop)
    }

    private static func waitForIdleBeforeStop(on descriptor: Int32, received: inout [UInt8]) -> Bool {
        // Give a pending OBD reply a quiet response window before sending Stop.
        let deadline = ContinuousClock.now.advanced(by: .seconds(1))
        var buffer = [UInt8](repeating: 0, count: 256)
        var errorNumber: Int32 = 0
        while ContinuousClock.now < deadline {
            let idleDeadline = ContinuousClock.now.advanced(by: .milliseconds(55))
            let count = buffer.withUnsafeMutableBufferPointer {
                rck_serial_read(descriptor, $0.baseAddress, $0.count, 55, &errorNumber)
            }
            if count <= 0 {
                // A failed read does not rule out a best-effort write.
                waitUntil(idleDeadline)
                return true
            }
            received.append(contentsOf: buffer.prefix(Int(count)))
        }
        return false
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

struct ECUDiagnosticResult {
    let operation: ECULinkProbe.Operation
    let device: VehicleSerialDevice
    let report: ECULinkProbeReport
    let completedAt: Date

    var liveCapture: ECULiveCapture? {
        guard operation == .readLiveValues else { return nil }
        let text = report.liveCapture ?? [LiveValuesProbe.captureHeading, report.title, report.detail].joined(separator: "\n")
        return ECULiveCapture(text: text, completedAt: completedAt)
    }
}

struct ECULiveCapture {
    let text: String
    let completedAt: Date
}

@MainActor
final class ECULinkProbeController: ObservableObject {
    @Published private(set) var runningOperation: ECULinkProbe.Operation?
    @Published private(set) var lastLiveCapture: ECULiveCapture?
    @Published private(set) var requiresIgnitionCycle = false
    @Published private var lastResult: ECUDiagnosticResult?
    private let runDiagnostic: @Sendable (String, ECULinkProbe.Operation) -> ECULinkProbeReport

    init(runDiagnostic: @escaping @Sendable (String, ECULinkProbe.Operation) -> ECULinkProbeReport = ECULinkProbe.run) {
        self.runDiagnostic = runDiagnostic
    }

    var isRunning: Bool { runningOperation != nil }
    var canStartDiagnostic: Bool { !isRunning && !requiresIgnitionCycle }

    func result(for operation: ECULinkProbe.Operation, on device: VehicleSerialDevice?) -> ECUDiagnosticResult? {
        guard let lastResult, lastResult.operation == operation, lastResult.device == device else { return nil }
        return lastResult
    }

    func selectDevice(_ device: VehicleSerialDevice?) {
        guard let lastResult, lastResult.device != device else { return }
        invalidateResult()
    }

    func invalidateResult() {
        lastResult = nil
    }

    func confirmIgnitionCycled() {
        guard requiresIgnitionCycle else { return }
        invalidateResult()
        requiresIgnitionCycle = false
    }

    @discardableResult
    func start(device: VehicleSerialDevice, operation: ECULinkProbe.Operation) -> Task<Void, Never>? {
        guard canStartDiagnostic else { return nil }
        // Every run opens a new ECU session, and the same adapter can serve different motorcycles.
        invalidateResult()
        runningOperation = operation

        return Task { [runDiagnostic] in
            let report = await Task.detached(priority: .userInitiated) {
                runDiagnostic(device.path, operation)
            }.value
            let result = ECUDiagnosticResult(operation: operation, device: device, report: report, completedAt: .now)
            if let capture = result.liveCapture {
                lastLiveCapture = capture
            }
            requiresIgnitionCycle = report.liveSessionStatus?.requiresRecovery == true
            lastResult = result
            runningOperation = nil
        }
    }
}
