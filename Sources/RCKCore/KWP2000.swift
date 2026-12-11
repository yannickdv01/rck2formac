import Foundation

public enum HPRCKWPProfile {
    public static let baudRate: UInt32 = 10_400
    public static let wakeBaudRate: UInt32 = 240
    public static let wakeByte: UInt8 = 0xE0
    public static let wakeWindowMilliseconds = 58
    public static let targetAddress: UInt8 = 0x12
    public static let testerAddress: UInt8 = 0xF1

    public static let startCommunication = KWP2000Frame(
        target: targetAddress,
        source: testerAddress,
        payload: [0x81]
    )

    public static let stopCommunication = KWP2000Frame(
        target: targetAddress,
        source: testerAddress,
        payload: [0x82]
    )

    /// The original HP Race Calibration application's read-only RCT1 VIN/identity job.
    /// Static inspection shows service 0x21 with local identifier 0x30.
    public static let readRCT1Identity = KWP2000Frame(
        target: targetAddress,
        source: testerAddress,
        payload: [0x21, 0x30]
    )

    /// The original application's RCT2 universal-information request.
    /// The response contains a fixed 32-byte identification/version record.
    public static let readRCT2UniversalInformation = KWP2000Frame(
        target: targetAddress,
        source: testerAddress,
        payload: [0x22, 0x62, 0x90]
    )

    /// The original application's BMS-KP engine fault-memory read job.
    /// This is a read-only KWP2000 ReadDTCByStatus request for all groups/statuses.
    public static let readEngineFaultMemory = KWP2000Frame(
        target: targetAddress,
        source: testerAddress,
        payload: [0x18, 0x02, 0xFF, 0xFF]
    )

    /// The original application's read-only miscellaneous race-calibration page.
    /// The app keeps the full reply alongside any decoded settings.
    public static let readMiscellaneousSettings = KWP2000Frame(
        target: targetAddress,
        source: testerAddress,
        payload: [0x21, 0x6E]
    )
}

public struct KWP2000Frame: Equatable, Sendable {
    package enum Addressing: UInt8 {
        case physical = 0x80
        case functional = 0xC0
    }

    public var target: UInt8
    public var source: UInt8
    public var payload: [UInt8]

    public init(target: UInt8, source: UInt8, payload: [UInt8]) {
        self.target = target
        self.source = source
        self.payload = payload
    }

    public var encoded: [UInt8] {
        encoded(addressing: .physical)
    }

    package func encoded(addressing: Addressing) -> [UInt8] {
        precondition(!payload.isEmpty && payload.count <= 255)

        let format = addressing.rawValue
        var bytes: [UInt8]
        if payload.count <= 0x3F {
            bytes = [format | UInt8(payload.count), target, source]
        } else {
            bytes = [format, target, source, UInt8(payload.count)]
        }
        bytes.append(contentsOf: payload)
        bytes.append(UInt8(truncatingIfNeeded: bytes.reduce(0) { $0 + UInt16($1) }))
        return bytes
    }

    public var serviceIdentifier: UInt8? { payload.first }

    public static func decodeAll(from stream: [UInt8]) -> [KWP2000Frame] {
        decodeAll(from: stream, formats: 0x80...0xFF)
    }

    package static func shortPhysicalFrames(in stream: [UInt8]) -> [KWP2000Frame] {
        // ISO 14230-4 replies use physical addressing and one to seven payload bytes.
        decodeAll(from: stream, formats: 0x81...0x87)
    }

    private static func decodeAll(from stream: [UInt8], formats: ClosedRange<UInt8>) -> [KWP2000Frame] {
        guard stream.count >= 5 else { return [] }
        var frames: [KWP2000Frame] = []

        for start in 0...(stream.count - 5) {
            let format = stream[start]
            guard formats.contains(format) else { continue }

            let shortLength = Int(format & 0x3F)
            let headerLength: Int
            let payloadLength: Int
            if shortLength == 0 {
                guard start + 3 < stream.count else { continue }
                headerLength = 4
                payloadLength = Int(stream[start + 3])
            } else {
                headerLength = 3
                payloadLength = shortLength
            }

            guard payloadLength > 0 else { continue }
            let frameLength = headerLength + payloadLength + 1
            guard start + frameLength <= stream.count else { continue }

            let candidate = Array(stream[start..<(start + frameLength)])
            let expectedChecksum = UInt8(
                truncatingIfNeeded: candidate.dropLast().reduce(0) { $0 + UInt16($1) }
            )
            guard candidate.last == expectedChecksum else { continue }

            let payloadStart = start + headerLength
            frames.append(
                KWP2000Frame(
                    target: stream[start + 1],
                    source: stream[start + 2],
                    payload: Array(stream[payloadStart..<(payloadStart + payloadLength)])
                )
            )
        }

        return frames
    }

    public static func positiveStartResponse(in stream: [UInt8]) -> KWP2000Frame? {
        positiveResponse(to: 0x81, in: stream)
    }

    public static func positiveResponse(
        to requestServiceIdentifier: UInt8,
        in stream: [UInt8]
    ) -> KWP2000Frame? {
        let positiveServiceIdentifier = requestServiceIdentifier &+ 0x40
        return decodeAll(from: stream).first {
            $0.target == HPRCKWPProfile.testerAddress
                && $0.source == HPRCKWPProfile.targetAddress
                && $0.serviceIdentifier == positiveServiceIdentifier
        }
    }

    public static func negativeResponse(
        to requestServiceIdentifier: UInt8,
        in stream: [UInt8]
    ) -> KWP2000Frame? {
        decodeAll(from: stream).first {
            $0.target == HPRCKWPProfile.testerAddress
                && $0.source == HPRCKWPProfile.targetAddress
                && $0.payload.count >= 3
                && $0.payload[0] == 0x7F
                && $0.payload[1] == requestServiceIdentifier
        }
    }
}

public struct RCT2UniversalInformation: Equatable, Sendable {
    public static let dataLength = 32

    /// Some RCT2 ECUs prefix the fixed record with a four-byte transport record header.
    /// The header is retained verbatim because its individual fields are not yet verified.
    public var recordHeader: [UInt8]
    public var recordFormat: UInt8
    public var dataVersion: UInt16
    public var vin: String?
    public var identificationBytes: [UInt8]

    public init?(response: KWP2000Frame) {
        guard response.target == HPRCKWPProfile.testerAddress,
              response.source == HPRCKWPProfile.targetAddress,
              response.payload.count == 3 + Self.dataLength
                || response.payload.count == 3 + 4 + Self.dataLength,
              response.payload[0] == 0x62,
              response.payload[1] == 0x62,
              response.payload[2] == 0x90 else {
            return nil
        }

        let returnedData = Array(response.payload.dropFirst(3))
        if returnedData.count == Self.dataLength {
            recordHeader = []
        } else {
            recordHeader = Array(returnedData.prefix(4))
        }
        let data = Array(returnedData.suffix(Self.dataLength))
        recordFormat = data[0]
        dataVersion = UInt16(data[1]) << 8 | UInt16(data[2])

        let vinBytes = Array(data[3..<20])
        if vinBytes.allSatisfy({ $0 >= 0x20 && $0 <= 0x7E }) {
            vin = String(bytes: vinBytes, encoding: .ascii)
        } else {
            vin = nil
        }
        identificationBytes = Array(data[20..<32])
    }
}

public struct BMWEngineFaultRecord: Equatable, Sendable {
    public var code: UInt16
    public var status: UInt8
}

public struct BMWEngineFaultMemory: Equatable, Sendable {
    public var records: [BMWEngineFaultRecord]
    public var trailingBytes: [UInt8]

    public init?(response: KWP2000Frame) {
        guard response.target == HPRCKWPProfile.testerAddress,
              response.source == HPRCKWPProfile.targetAddress,
              response.payload.count >= 2,
              response.payload[0] == 0x58 else {
            return nil
        }

        let count = Int(response.payload[1])
        let requiredLength = 2 + count * 3
        guard response.payload.count >= requiredLength else { return nil }

        records = (0..<count).map { index in
            let start = 2 + index * 3
            return BMWEngineFaultRecord(
                code: UInt16(response.payload[start]) << 8 | UInt16(response.payload[start + 1]),
                status: response.payload[start + 2]
            )
        }
        trailingBytes = Array(response.payload.dropFirst(requiredLength))
    }
}

public struct RCT2MiscellaneousSettings: Equatable, Sendable {
    public static let identifier: UInt8 = 0x6E
    public static let knownRecordLengths: Set<Int> = [7, 115]
    public static let pitLimiterEngineSpeedRange = 5...6
    public static let launchSpeedThresholdRange = 9...10

    @available(*, deprecated, renamed: "launchSpeedThresholdRange")
    public static var pitLimiterSpeedRange: ClosedRange<Int> { launchSpeedThresholdRange }

    public var featureMask: UInt16
    public var recordBytes: [UInt8]

    public var shiftTorqueBuildFactor: Double? {
        enabledWord(at: 3, featureBit: 0).map { Double($0) / 100 }
    }

    public var pitLimiterEngineSpeedIsAvailable: Bool {
        featureMask & (1 << 1) != 0
    }

    public var pitLimiterEngineSpeedRaw: UInt16? {
        bigEndianWord(at: Self.pitLimiterEngineSpeedRange.lowerBound)
    }

    public var pitLimiterEngineSpeedRPM: Int? {
        guard pitLimiterEngineSpeedIsAvailable,
              let raw = pitLimiterEngineSpeedRaw else { return nil }
        return Int(raw) / 4
    }

    public var launchEngineSpeedRPM: Double? {
        enabledWord(at: 7, featureBit: 2).map { Double($0) / 4 }
    }

    public var launchSpeedThresholdIsAvailable: Bool {
        featureMask & (1 << 3) != 0
    }

    public var launchSpeedThresholdRaw: UInt16? {
        guard launchSpeedThresholdIsAvailable else { return nil }
        return bigEndianWord(at: Self.launchSpeedThresholdRange.lowerBound)
    }

    public var launchSpeedThresholdKPH: Double? {
        launchSpeedThresholdRaw.map { Double($0) / 128 }
    }

    @available(*, deprecated, renamed: "launchSpeedThresholdIsAvailable")
    public var pitLimiterSpeedIsAvailable: Bool { launchSpeedThresholdIsAvailable }

    @available(*, deprecated, renamed: "launchSpeedThresholdRaw")
    public var pitLimiterSpeedRaw: UInt16? { launchSpeedThresholdRaw }

    public init?(response: KWP2000Frame) {
        guard response.target == HPRCKWPProfile.testerAddress,
              response.source == HPRCKWPProfile.targetAddress,
              response.payload.count >= 4,
              response.payload[0] == 0x61 else {
            return nil
        }

        let record = Array(response.payload.dropFirst())
        guard Self.knownRecordLengths.contains(record.count),
              record[0] == Self.identifier else {
            return nil
        }

        recordBytes = record
        featureMask = UInt16(record[1]) << 8 | UInt16(record[2])
    }

    private func enabledWord(at index: Int, featureBit: Int) -> UInt16? {
        guard featureMask & (1 << featureBit) != 0 else { return nil }
        return bigEndianWord(at: index)
    }

    private func bigEndianWord(at index: Int) -> UInt16? {
        guard recordBytes.indices.contains(index),
              recordBytes.indices.contains(index + 1) else { return nil }
        return UInt16(recordBytes[index]) << 8 | UInt16(recordBytes[index + 1])
    }
}

public extension Collection where Element == UInt8 {
    var hexadecimalBytes: String {
        map { String(format: "%02X", $0) }.joined(separator: " ")
    }
}
