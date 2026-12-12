import Foundation
import RCKCore

enum OBDLiveRequest: Sendable {
    case startCommunication
    case supportedPIDs00
    case supportedPIDs20
    case supportedPIDs40
    case coolantTemperature
    case controlModuleVoltage
    case stopCommunication

    static let testerAddress: UInt8 = 0xF1

    var bytes: [UInt8] {
        let payload = pid.map { [service, $0] } ?? [service]
        return KWP2000Frame(target: 0x33, source: Self.testerAddress, payload: payload)
            .encoded(addressing: .functional)
    }

    private var service: UInt8 {
        switch self {
        case .startCommunication: 0x81
        case .stopCommunication: 0x82
        default: 0x01
        }
    }

    var pid: UInt8? {
        switch self {
        case .supportedPIDs00: 0x00
        case .supportedPIDs20: 0x20
        case .supportedPIDs40: 0x40
        case .coolantTemperature: 0x05
        case .controlModuleVoltage: 0x42
        case .startCommunication, .stopCommunication: nil
        }
    }

    var label: String {
        switch self {
        case .startCommunication: "Start communication"
        case .supportedPIDs00: "Supported PIDs 01–20"
        case .supportedPIDs20: "Supported PIDs 21–40"
        case .supportedPIDs40: "Supported PIDs 41–60"
        case .coolantTemperature: "Coolant temperature (01 05)"
        case .controlModuleVoltage: "ECU supply voltage (01 42)"
        case .stopCommunication: "Stop communication"
        }
    }

    private var dataLength: Int {
        switch self {
        case .supportedPIDs00, .supportedPIDs20, .supportedPIDs40: 4
        case .startCommunication, .controlModuleVoltage: 2
        case .coolantTemperature: 1
        case .stopCommunication: 0
        }
    }

    private var positivePrefix: [UInt8] {
        let positiveService = service + 0x40
        return pid.map { [positiveService, $0] } ?? [positiveService]
    }

    func matchingReplies(in bytes: [UInt8]) -> [KWP2000Frame] {
        let prefix = positivePrefix
        return KWP2000Frame.shortPhysicalFrames(in: bytes).filter { frame in
            guard frame.target == Self.testerAddress else { return false }
            return (frame.payload.count == prefix.count + dataLength && frame.payload.starts(with: prefix))
                || (frame.payload.count == 3 && frame.payload.starts(with: [0x7F, service]))
        }
    }

    func data(in reply: KWP2000Frame) -> [UInt8]? {
        let prefix = positivePrefix
        guard reply.payload.starts(with: prefix),
              reply.payload.count == prefix.count + dataLength else { return nil }
        return Array(reply.payload.dropFirst(prefix.count))
    }

    func positiveReplySources(in bytes: [UInt8]) -> Set<UInt8> {
        Set(matchingReplies(in: bytes).compactMap { data(in: $0) == nil ? nil : $0.source })
    }
}

struct OBDLiveExchange: Sendable {
    struct SendProgress: Sendable {
        let acceptedBytes: Int
        let drainedBytes: Int
    }

    let request: OBDLiveRequest
    let receivedBytes: [UInt8]
    var transportError: String? = nil
    var beforeStopBytes: [UInt8] = []
    var incompleteSend: SendProgress? = nil

    private var replies: [KWP2000Frame] { request.matchingReplies(in: receivedBytes) }

    var hasReply: Bool { !replies.isEmpty }
    var respondingSources: Set<UInt8> { request.positiveReplySources(in: receivedBytes) }

    var preventsNextRequest: Bool {
        if transportError != nil { return true }
        let repliesBySource = Dictionary(grouping: replies, by: \.source)
        return repliesBySource.values.contains { $0.last?.payload.first == 0x7F && $0.last?.payload.last == 0x78 }
    }

    func data(from source: UInt8) -> [UInt8]? {
        guard transportError == nil, let reply = replies.last(where: { $0.source == source }) else { return nil }
        return request.data(in: reply)
    }

    func advertises(_ next: OBDLiveRequest, from source: UInt8) -> Bool? {
        guard let data = data(from: source), data.count == 4,
              let base = request.pid, let pid = next.pid else { return nil }
        let bit = Int(pid) - Int(base) - 1
        guard (0..<32).contains(bit) else { return nil }
        return data[bit / 8] & (0x80 >> (bit % 8)) != 0
    }

    func problem(from source: UInt8) -> String {
        if let transportError { return transportError }
        if let reply = replies.last(where: { $0.source == source }), reply.payload.first == 0x7F {
            return String(format: "ECU response 0x%02X", reply.payload[2])
        }
        return "No verified reply"
    }

    var trace: String {
        let received = receivedBytes.isEmpty ? "(none)" : receivedBytes.hexadecimalBytes
        let bytes = request.bytes
        let accepted = incompleteSend?.acceptedBytes ?? bytes.count
        let drained = incompleteSend?.drainedBytes ?? bytes.count
        var lines = [request.label]
        if !beforeStopBytes.isEmpty {
            lines.append("RX before stop: \(beforeStopBytes.hexadecimalBytes)")
        }
        lines += [
            "Planned request: \(bytes.hexadecimalBytes)",
            "Host serial progress: \(accepted)/\(bytes.count) bytes accepted, \(drained)/\(bytes.count) bytes drained",
            "RX: \(received)",
        ]
        if let transportError { lines.append(transportError) }
        return lines.joined(separator: "\n")
    }
}

enum OBDLiveSessionStatus: Equatable, Sendable {
    case noVerifiedStart
    case stopped
    case stopUnconfirmed([UInt8])

    var requiresRecovery: Bool {
        if case .stopUnconfirmed = self { return true }
        return false
    }

    var message: String {
        switch self {
        case .noVerifiedStart: "No confirmed ECU session"
        case .stopped: "Session end confirmed"
        case .stopUnconfirmed(let sources): "Session end unconfirmed (ECU addresses \(sources.hexadecimalBytes))"
        }
    }
}

struct LiveValuesProbe {
    static let captureHeading = "Live values · ISO 14230-4 fast init"

    private enum Reading {
        case value(String)
        case unavailable(String)

        var text: String {
            switch self {
            case .value(let text), .unavailable(let text): text
            }
        }

        var isAvailable: Bool {
            if case .value = self { return true }
            return false
        }
    }

    private let exchange: (OBDLiveRequest) -> OBDLiveExchange
    private var exchanges: [OBDLiveExchange] = []

    init(exchange: @escaping (OBDLiveRequest) -> OBDLiveExchange) {
        self.exchange = exchange
    }

    mutating func run() -> ECULinkProbeReport {
        let start = send(.startCommunication)
        let startedSources = start?.respondingSources ?? []
        var coolant = Reading.unavailable("Unavailable")
        var voltage = Reading.unavailable("Unavailable")
        let detail: String

        if !startedSources.isEmpty, let support = send(.supportedPIDs00) {
            let sources = support.respondingSources.intersection(startedSources)
            // Prefer a known engine address when more than one OBD module replies.
            let preferred = [UInt8(0x12), 0x10].first(where: sources.contains)
            if let source = preferred ?? (sources.count == 1 ? sources.first : nil) {
                coolant = read(.coolantTemperature, advertisedBy: support, from: source)
                voltage = readVoltage(advertisedBy: support, from: source)
                detail = String(format: "OBD reply from ECU address 0x%02X.", source)
            } else {
                detail = support.transportError ?? (sources.isEmpty
                    ? "The ECU did not return a usable list of supported readings."
                    : "Multiple OBD modules replied. Copy the capture to identify the engine ECU.")
            }
        } else {
            detail = start?.transportError ?? "No usable OBD-II engine session. Copy the capture to check compatibility."
        }

        let sessionStatus = stopSession(startedSources)

        let title: String
        switch (coolant.isAvailable, voltage.isAvailable) {
        case (true, true): title = "Live readings received"
        case (false, false): title = "No live readings available"
        default: title = "One live reading received"
        }

        return ECULinkProbeReport(
            succeeded: coolant.isAvailable || voltage.isAvailable,
            title: title,
            detail: detail,
            receivedBytes: [],
            decodedValue: nil,
            detailRows: [
                ECUDetailRow(label: "Coolant temperature", value: coolant.text),
                ECUDetailRow(label: "Battery voltage at ECU", value: voltage.text),
            ],
            liveCapture: ([Self.captureHeading, title, detail, "Coolant temperature: \(coolant.text)",
                           "Battery voltage at ECU: \(voltage.text)", sessionStatus.message] + exchanges.map(\.trace))
                .joined(separator: "\n\n"),
            liveSessionStatus: sessionStatus
        )
    }

    private mutating func stopSession(_ startedSources: Set<UInt8>) -> OBDLiveSessionStatus {
        guard !startedSources.isEmpty else { return .noVerifiedStart }
        // A failed measurement can still leave ECUs in a diagnostic session.
        let lastReply = exchanges.last?.receivedBytes ?? []
        let stop = exchange(.stopCommunication)
        exchanges.append(stop)
        let lateStarts = OBDLiveRequest.startCommunication.positiveReplySources(in: lastReply + stop.beforeStopBytes)
        let unconfirmed = startedSources.union(lateStarts).subtracting(stop.respondingSources).sorted()
        return unconfirmed.isEmpty ? .stopped : .stopUnconfirmed(unconfirmed)
    }

    private mutating func send(_ request: OBDLiveRequest) -> OBDLiveExchange? {
        guard exchanges.last?.preventsNextRequest != true else { return nil }
        let result = exchange(request)
        exchanges.append(result)
        return result
    }

    private mutating func readVoltage(advertisedBy firstPage: OBDLiveExchange, from source: UInt8) -> Reading {
        var page = firstPage
        for request in [OBDLiveRequest.supportedPIDs20, .supportedPIDs40] {
            guard let advertised = page.advertises(request, from: source) else {
                return .unavailable(page.problem(from: source))
            }
            guard advertised else { return .unavailable("Not advertised") }
            guard let nextPage = send(request) else { return .unavailable("Read interrupted") }
            page = nextPage
        }
        return read(.controlModuleVoltage, advertisedBy: page, from: source)
    }

    private mutating func read(
        _ sensor: OBDLiveRequest,
        advertisedBy support: OBDLiveExchange,
        from source: UInt8
    ) -> Reading {
        guard let advertised = support.advertises(sensor, from: source) else {
            return .unavailable(support.problem(from: source))
        }
        guard advertised else { return .unavailable("Not advertised") }
        guard let result = send(sensor) else { return .unavailable("Read interrupted") }
        guard let data = result.data(from: source) else {
            return .unavailable(result.problem(from: source))
        }

        switch sensor {
        case .coolantTemperature:
            return .value("\((Int(data[0]) - 40).formatted()) °C")
        case .controlModuleVoltage:
            let millivolts = UInt16(data[0]) << 8 | UInt16(data[1])
            let volts = (Double(millivolts) / 1_000).formatted(.number.precision(.fractionLength(3)))
            return .value("\(volts) V")
        default:
            return .unavailable("Unavailable")
        }
    }
}
