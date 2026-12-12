@testable import RaceCalibrationStudio
import RCKCore
import XCTest

final class LiveValuesTests: XCTestCase {
    func testReadOnlyRequestsUseFunctionalAddressAndCorrectChecksums() {
        XCTAssertEqual(OBDLiveRequest.startCommunication.bytes, [0xC1, 0x33, 0xF1, 0x81, 0x66])
        XCTAssertEqual(OBDLiveRequest.supportedPIDs00.bytes, [0xC2, 0x33, 0xF1, 0x01, 0x00, 0xE7])
        XCTAssertEqual(OBDLiveRequest.supportedPIDs20.bytes, [0xC2, 0x33, 0xF1, 0x01, 0x20, 0x07])
        XCTAssertEqual(OBDLiveRequest.supportedPIDs40.bytes, [0xC2, 0x33, 0xF1, 0x01, 0x40, 0x27])
        XCTAssertEqual(OBDLiveRequest.coolantTemperature.bytes, [0xC2, 0x33, 0xF1, 0x01, 0x05, 0xEC])
        XCTAssertEqual(OBDLiveRequest.controlModuleVoltage.bytes, [0xC2, 0x33, 0xF1, 0x01, 0x42, 0x29])
        XCTAssertEqual(OBDLiveRequest.stopCommunication.bytes, [0xC1, 0x33, 0xF1, 0x82, 0x67])
    }

    func testSnapshotReadsBothAdvertisedValuesAndKeepsTheExchange() {
        var requests: [OBDLiveRequest] = []
        var probe = LiveValuesProbe { request in
            requests.append(request)
            let response: [UInt8]
            switch request {
            case .startCommunication: response = [0xC1, 0xE9, 0x8F]
            case .supportedPIDs00: response = [0x41, 0x00, 0x08, 0x00, 0x00, 0x01]
            case .coolantTemperature: response = [0x41, 0x05, 0x3C]
            case .supportedPIDs20: response = [0x41, 0x20, 0x00, 0x00, 0x00, 0x01]
            case .supportedPIDs40: response = [0x41, 0x40, 0x40, 0x00, 0x00, 0x00]
            case .controlModuleVoltage: response = [0x41, 0x42, 0x30, 0xD4]
            case .stopCommunication: response = [0xC2]
            }
            return self.reply(to: request, payload: response)
        }

        let report = probe.run()

        XCTAssertEqual(requests, [
            .startCommunication, .supportedPIDs00, .coolantTemperature, .supportedPIDs20,
            .supportedPIDs40, .controlModuleVoltage, .stopCommunication,
        ])
        XCTAssertTrue(report.succeeded)
        XCTAssertEqual(report.liveSessionStatus, .stopped)
        XCTAssertEqual(report.detailRows.map(\.value), [
            "\(20.formatted()) °C",
            "\(12.5.formatted(.number.precision(.fractionLength(3)))) V",
        ])
        XCTAssertTrue(report.liveCapture?.contains(
            "Planned request: C2 33 F1 01 05 EC\nHost serial progress: 6/6 bytes accepted, 6/6 bytes drained"
        ) == true)
        XCTAssertTrue(report.liveCapture?.contains("83 F1 12 41 05 3C 08") == true)
        XCTAssertTrue(report.liveCapture?.contains("84 F1 12 41 42 30 D4 0E") == true)
        XCTAssertTrue(report.liveCapture?.contains("Stop communication") == true)
    }

    func testDidNotAdvertiseVoltageKeepsCoolantReading() {
        var requests: [OBDLiveRequest] = []
        var probe = LiveValuesProbe { request in
            requests.append(request)
            let response: [UInt8]
            switch request {
            case .startCommunication: response = [0xC1, 0xE9, 0x8F]
            case .supportedPIDs00: response = [0x41, 0x00, 0x08, 0, 0, 0]
            case .coolantTemperature: response = [0x41, 0x05, 0x00]
            case .stopCommunication: response = [0xC2]
            default:
                XCTFail("Unadvertised request \(request)")
                return OBDLiveExchange(request: request, receivedBytes: [])
            }
            return self.reply(to: request, payload: response, source: 0x10)
        }

        let report = probe.run()

        XCTAssertEqual(requests, [.startCommunication, .supportedPIDs00, .coolantTemperature, .stopCommunication])
        XCTAssertTrue(report.succeeded)
        XCTAssertEqual(report.detailRows.map(\.value), ["\((-40).formatted()) °C", "Not advertised"])
    }

    func testInvalidOrUnrelatedFramesCannotBecomeSensorData() {
        let request = OBDLiveRequest.coolantTemperature
        let correct = KWP2000Frame(target: 0xF1, source: 0x12, payload: [0x41, 0x05, 0x3C]).encoded
        var badChecksum = correct
        badChecksum[badChecksum.count - 1] ^= 0x01
        let otherTester = KWP2000Frame(target: 0xF0, source: 0x12, payload: [0x41, 0x05, 0x3C]).encoded
        let wrongPID = KWP2000Frame(target: 0xF1, source: 0x12, payload: [0x41, 0x06, 0x3C]).encoded
        let short = KWP2000Frame(target: 0xF1, source: 0x12, payload: [0x41, 0x05]).encoded
        let wrongFraming = KWP2000Frame(target: 0xF1, source: 0x12, payload: [0x41, 0x05, 0x3C])
            .encoded(addressing: .functional)
        let wrongSource = KWP2000Frame(target: 0xF1, source: 0x18, payload: [0x41, 0x05, 0x3C]).encoded

        for invalid in [request.bytes, badChecksum, otherTester, wrongPID, short, wrongFraming, wrongSource] {
            XCTAssertNil(OBDLiveExchange(request: request, receivedBytes: invalid).data(from: 0x12))
        }
        let pending = reply(to: request, payload: [0x7F, 0x01, 0x78])
        XCTAssertTrue(pending.preventsNextRequest)
        let finished = OBDLiveExchange(request: request, receivedBytes: pending.receivedBytes + correct)
        XCTAssertFalse(finished.preventsNextRequest)
        XCTAssertEqual(finished.data(from: 0x12), [0x3C])
    }

    func testCapturesMissingStartReplyWithoutSendingSensorRequests() {
        var requests: [OBDLiveRequest] = []
        var probe = LiveValuesProbe { request in
            requests.append(request)
            return OBDLiveExchange(request: request, receivedBytes: request.bytes)
        }

        let report = probe.run()

        XCTAssertEqual(requests, [.startCommunication])
        XCTAssertFalse(report.succeeded)
        XCTAssertEqual(report.liveSessionStatus, .noVerifiedStart)
        XCTAssertTrue(report.liveCapture?.contains("RX: C1 33 F1 81 66") == true)
    }

    func testUsesTheSameECUForDiscoveryAndSensorReads() {
        var probe = LiveValuesProbe { request in
            switch request {
            case .startCommunication:
                let first = self.reply(to: request, payload: [0xC1, 0xE9, 0x8F], source: 0x18)
                let second = self.reply(to: request, payload: [0xC1, 0xE9, 0x8F], source: 0x11)
                return OBDLiveExchange(request: request, receivedBytes: first.receivedBytes + second.receivedBytes)
            case .supportedPIDs00:
                return self.reply(to: request, payload: [0x41, 0x00, 0x08, 0, 0, 0], source: 0x11)
            case .coolantTemperature:
                return self.reply(to: request, payload: [0x41, 0x05, 0x30], source: 0x18)
            case .stopCommunication:
                return self.reply(to: request, payload: [0xC2], source: 0x11)
            default:
                XCTFail("Unadvertised request \(request)")
                return OBDLiveExchange(request: request, receivedBytes: [])
            }
        }

        let report = probe.run()

        XCTAssertFalse(report.succeeded)
        XCTAssertEqual(report.detailRows.map(\.value), ["No verified reply", "Not advertised"])
        XCTAssertTrue(report.detail.contains("0x11"))
        XCTAssertEqual(report.liveSessionStatus, .stopUnconfirmed([0x18]))
    }

    func testPendingOrFailedReadStillAttemptsStopAndPreservesMeasurements() {
        let page = OBDLiveRequest.supportedPIDs20
        let failedExchanges = [
            reply(to: page, payload: [0x7F, 0x01, 0x78]),
            OBDLiveExchange(request: page, receivedBytes: [], transportError: "Read failed"),
        ]

        for failed in failedExchanges {
            var requests: [OBDLiveRequest] = []
            var probe = LiveValuesProbe { request in
                requests.append(request)
                switch request {
                case .startCommunication:
                    return self.reply(to: request, payload: [0xC1, 0xE9, 0x8F])
                case .supportedPIDs00:
                    return self.reply(to: request, payload: [0x41, 0x00, 0x08, 0, 0, 1])
                case .coolantTemperature:
                    return self.reply(to: request, payload: [0x41, 0x05, 0x3C])
                case .supportedPIDs20:
                    return failed
                case .stopCommunication:
                    return self.reply(to: request, payload: [0x7F, 0x82, 0x11])
                default:
                    XCTFail("Unexpected request \(request)")
                    return OBDLiveExchange(request: request, receivedBytes: [])
                }
            }

            let report = probe.run()

            XCTAssertEqual(requests, [
                .startCommunication, .supportedPIDs00, .coolantTemperature, .supportedPIDs20, .stopCommunication,
            ])
            XCTAssertTrue(report.succeeded)
            XCTAssertEqual(report.liveSessionStatus, .stopUnconfirmed([0x12]))
            XCTAssertTrue(report.liveCapture?.contains("Session end unconfirmed") == true)
            XCTAssertTrue(report.liveCapture?.contains("Planned request: C1 33 F1 82 67") == true)
        }
    }

    func testPositiveStartReplyReceivedBeforeTransportErrorIsStillClosed() {
        var requests: [OBDLiveRequest] = []
        var probe = LiveValuesProbe { request in
            requests.append(request)
            if request == .startCommunication {
                var start = self.reply(to: request, payload: [0xC1, 0xE9, 0x8F])
                start.transportError = "Read failed"
                return start
            }
            return self.reply(to: request, payload: [0xC2])
        }

        let report = probe.run()

        XCTAssertEqual(requests, [.startCommunication, .stopCommunication])
        XCTAssertFalse(report.succeeded)
        XCTAssertEqual(report.liveSessionStatus, .stopped)
    }

    func testStopTraceSeparatesThePlannedFrameFromAPartialWrite() {
        let stop = OBDLiveExchange(
            request: .stopCommunication,
            receivedBytes: [],
            transportError: "Serial write failed at byte 3: Input/output error",
            beforeStopBytes: [0x83, 0xF1],
            incompleteSend: .init(acceptedBytes: 2, drainedBytes: 2)
        )

        XCTAssertTrue(stop.trace.contains("RX before stop: 83 F1"))
        XCTAssertTrue(stop.trace.contains("Planned request: C1 33 F1 82 67"))
        XCTAssertTrue(stop.trace.contains("Host serial progress: 2/5 bytes accepted, 2/5 bytes drained"))
        XCTAssertTrue(stop.trace.contains("Serial write failed at byte 3"))
    }

    func testFinalByteDrainFailureRecordsTheFullHostWriteAndIncompleteDrain() {
        let stop = OBDLiveExchange(
            request: .stopCommunication,
            receivedBytes: [],
            transportError: "Serial drain failed at byte 5: Input/output error",
            incompleteSend: .init(acceptedBytes: 5, drainedBytes: 4)
        )

        XCTAssertTrue(stop.trace.contains("Host serial progress: 5/5 bytes accepted, 4/5 bytes drained"))
        XCTAssertTrue(stop.trace.contains("Serial drain failed at byte 5"))
        XCTAssertTrue(stop.trace.contains("RX: (none)"))
    }

    func testLateStartReplyAlsoRequiresStopConfirmation() {
        var probe = LiveValuesProbe { request in
            switch request {
            case .startCommunication:
                let start = self.reply(to: request, payload: [0xC1, 0xE9, 0x8F])
                let pending = self.reply(to: request, payload: [0x7F, 0x81, 0x78], source: 0x10)
                return OBDLiveExchange(request: request, receivedBytes: start.receivedBytes + pending.receivedBytes)
            case .stopCommunication:
                var stop = self.reply(to: request, payload: [0xC2])
                stop.beforeStopBytes = KWP2000Frame(target: 0xF1, source: 0x10, payload: [0xC1, 0xE9, 0x8F]).encoded
                return stop
            default:
                XCTFail("Unexpected request \(request)")
                return OBDLiveExchange(request: request, receivedBytes: [])
            }
        }

        XCTAssertEqual(probe.run().liveSessionStatus, .stopUnconfirmed([0x10]))
    }

    private func reply(to request: OBDLiveRequest, payload: [UInt8], source: UInt8 = 0x12) -> OBDLiveExchange {
        let frame = KWP2000Frame(target: 0xF1, source: source, payload: payload)
        return OBDLiveExchange(request: request, receivedBytes: request.bytes + frame.encoded)
    }
}
