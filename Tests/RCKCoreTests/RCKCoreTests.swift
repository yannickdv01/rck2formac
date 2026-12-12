import Foundation
import XCTest
@testable import RCKCore

final class RCKCoreTests: XCTestCase {
    func testMapIndexingUsesRowsThenColumns() {
        var map = CalibrationMap(
            name: "Test",
            xAxisName: "X",
            xAxisUnit: "",
            xAxis: [1, 2],
            yAxisName: "Y",
            yAxisUnit: "",
            yAxis: [10, 20],
            values: [1, 2, 3, 4],
            limits: .init(minimum: 0, maximum: 10, step: 1, unit: "")
        )
        XCTAssertEqual(map[0, 0], 1)
        XCTAssertEqual(map[1, 1], 4)
        map[1, 0] = 9
        XCTAssertEqual(map.values, [1, 9, 3, 4])
    }

    func testInvalidAndSharpValuesAreReported() {
        let map = CalibrationMap(
            name: "Test",
            xAxisName: "X",
            xAxisUnit: "",
            xAxis: [1, 2],
            yAxisName: "Y",
            yAxisUnit: "",
            yAxis: [1],
            values: [0, 11],
            limits: .init(minimum: 0, maximum: 10, step: 1, unit: "%")
        )
        let issues = map.validationIssues()
        XCTAssertTrue(issues.contains { $0.severity == .error })
        XCTAssertTrue(issues.contains { $0.severity == .warning })
    }

    func testProjectRoundTripsThroughReadableJSON() throws {
        let project = CalibrationProject.demo()
        let data = try ProjectCodec.encode(project)
        let text = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertTrue(text.contains("Demo race setup"))
        let decoded = try ProjectCodec.decode(data)
        XCTAssertEqual(
            decoded.metadata.createdAt.timeIntervalSince1970,
            project.metadata.createdAt.timeIntervalSince1970,
            accuracy: 0.000_001
        )
        XCTAssertEqual(
            decoded.metadata.updatedAt.timeIntervalSince1970,
            project.metadata.updatedAt.timeIntervalSince1970,
            accuracy: 0.000_001
        )
        var expected = project
        expected.metadata.createdAt = decoded.metadata.createdAt
        expected.metadata.updatedAt = decoded.metadata.updatedAt
        XCTAssertEqual(decoded, expected)
    }

    func testDemoProjectStartsWithoutErrors() {
        let errors = CalibrationProject.demo().validationIssues.filter { $0.severity == .error }
        XCTAssertTrue(errors.isEmpty)
    }

    func testBMWDriverUSBIdentitiesAreRecognized() {
        for productID: UInt16 in [0x6001, 0x6010, 0x6011] {
            let identity = USBDeviceIdentity(vendorID: 0x0403, productID: productID)
            guard case .supported = HPRCCableClassifier.classify(identity) else {
                return XCTFail("Expected \(identity.displayValue) to be supported")
            }
        }
    }

    func testUnknownFTDIAndNonFTDIDevicesStayLocked() {
        XCTAssertEqual(
            HPRCCableClassifier.classify(.init(vendorID: 0x0403, productID: 0x9999)),
            .otherFTDI
        )
        XCTAssertEqual(
            HPRCCableClassifier.classify(.init(vendorID: 0x1234, productID: 0x6001)),
            .unsupported
        )
    }

    func testOriginalKWPStartAndStopFrames() {
        XCTAssertEqual(
            HPRCKWPProfile.startCommunication.encoded,
            [0x81, 0x12, 0xF1, 0x81, 0x05]
        )
        XCTAssertEqual(
            HPRCKWPProfile.stopCommunication.encoded,
            [0x81, 0x12, 0xF1, 0x82, 0x06]
        )
        XCTAssertEqual(
            HPRCKWPProfile.readRCT1Identity.encoded,
            [0x82, 0x12, 0xF1, 0x21, 0x30, 0xD6]
        )
        XCTAssertEqual(
            HPRCKWPProfile.readRCT2UniversalInformation.encoded,
            [0x83, 0x12, 0xF1, 0x22, 0x62, 0x90, 0x9A]
        )
    }

    func testKWPParserFindsResponseAfterCableEcho() {
        let response: [UInt8] = [0x83, 0xF1, 0x12, 0xC1, 0xEA, 0x8F, 0xC0]
        let stream = HPRCKWPProfile.startCommunication.encoded + response
        let decoded = KWP2000Frame.positiveStartResponse(in: stream)

        XCTAssertEqual(decoded?.target, 0xF1)
        XCTAssertEqual(decoded?.source, 0x12)
        XCTAssertEqual(decoded?.payload, [0xC1, 0xEA, 0x8F])
    }

    func testKWPParserRejectsBadChecksum() {
        let response: [UInt8] = [0x83, 0xF1, 0x12, 0xC1, 0xEA, 0x8F, 0x00]
        XCTAssertNil(KWP2000Frame.positiveStartResponse(in: response))
    }

    func testKWPParserFindsIdentityResponseAfterRequestEcho() {
        let response = KWP2000Frame(
            target: 0xF1,
            source: 0x12,
            payload: [0x61, 0x30] + Array("WB10TEST123456789".utf8)
        )
        let stream = HPRCKWPProfile.readRCT1Identity.encoded + response.encoded

        XCTAssertEqual(
            KWP2000Frame.positiveResponse(to: 0x21, in: stream),
            response
        )
    }

    func testKWPParserRecognizesIdentityNegativeResponse() {
        let response = KWP2000Frame(
            target: 0xF1,
            source: 0x12,
            payload: [0x7F, 0x21, 0x12]
        )

        XCTAssertEqual(
            KWP2000Frame.negativeResponse(to: 0x21, in: response.encoded),
            response
        )
    }

    func testRCT2UniversalInformationParser() throws {
        let vin = "TEST2011ABC000123"
        let data: [UInt8] = [0x01, 0x01, 0x23] + Array(vin.utf8)
            + [0x10, 0x20, 0x30, 0x40, 0x50, 0x60, 0x70, 0x80, 0x90, 0xA0, 0xB0, 0xC0]
        XCTAssertEqual(data.count, 32)
        let response = KWP2000Frame(
            target: 0xF1,
            source: 0x12,
            payload: [0x62, 0x62, 0x90] + data
        )

        let information = try XCTUnwrap(RCT2UniversalInformation(response: response))
        XCTAssertEqual(information.recordHeader, [])
        XCTAssertEqual(information.recordFormat, 0x01)
        XCTAssertEqual(information.dataVersion, 0x0123)
        XCTAssertEqual(information.vin, vin)
        XCTAssertEqual(
            information.identificationBytes,
            [0x10, 0x20, 0x30, 0x40, 0x50, 0x60, 0x70, 0x80, 0x90, 0xA0, 0xB0, 0xC0]
        )
    }

    func testRCT2UniversalInformationParserAcceptsAnonymized2011S1000RRReply() throws {
        let vin = "TEST2011ABC000123"
        // The reply uses a placeholder VIN and a recomputed checksum (0x6B).
        let stream: [UInt8] = [
            0x83, 0x12, 0xF1, 0x22, 0x62, 0x90, 0x9A,
            0xA7, 0xF1, 0x12, 0x62, 0x62, 0x90, 0x65, 0x46, 0x01, 0x00,
            0x02, 0x02, 0x00,
        ] + Array(vin.utf8) + [
            0x2F, 0x00, 0x01, 0x04, 0x00, 0xE3, 0x00, 0x00, 0x17, 0xFF, 0xA1, 0xFF, 0x6B,
        ]

        let response = try XCTUnwrap(KWP2000Frame.positiveResponse(to: 0x22, in: stream))
        let information = try XCTUnwrap(RCT2UniversalInformation(response: response))

        XCTAssertEqual(information.recordHeader, [0x65, 0x46, 0x01, 0x00])
        XCTAssertEqual(information.recordFormat, 0x02)
        XCTAssertEqual(information.dataVersion, 0x0200)
        XCTAssertEqual(information.vin, vin)
        XCTAssertEqual(
            information.identificationBytes,
            [0x2F, 0x00, 0x01, 0x04, 0x00, 0xE3, 0x00, 0x00, 0x17, 0xFF, 0xA1, 0xFF]
        )
    }

    func testRCT2UniversalInformationRejectsWrongIdentifierOrLength() {
        let data = [UInt8](repeating: 0, count: 32)
        XCTAssertNil(
            RCT2UniversalInformation(
                response: .init(target: 0xF1, source: 0x12, payload: [0x62, 0x62, 0x91] + data)
            )
        )
        XCTAssertNil(
            RCT2UniversalInformation(
                response: .init(target: 0xF1, source: 0x12, payload: [0x62, 0x62, 0x90] + data.dropLast())
            )
        )
    }

    func testEngineFaultMemoryRequestAndParser() throws {
        XCTAssertEqual(
            HPRCKWPProfile.readEngineFaultMemory.encoded,
            [0x84, 0x12, 0xF1, 0x18, 0x02, 0xFF, 0xFF, 0x9F]
        )
        let response = KWP2000Frame(
            target: 0xF1,
            source: 0x12,
            payload: [0x58, 0x02, 0x12, 0x34, 0x09, 0xAB, 0xCD, 0x01]
        )
        let memory = try XCTUnwrap(BMWEngineFaultMemory(response: response))
        XCTAssertEqual(
            memory.records,
            [
                BMWEngineFaultRecord(code: 0x1234, status: 0x09),
                BMWEngineFaultRecord(code: 0xABCD, status: 0x01),
            ]
        )
        XCTAssertEqual(memory.trailingBytes, [])
    }

    func testEngineFaultMemoryRejectsTruncatedRecord() {
        XCTAssertNil(
            BMWEngineFaultMemory(
                response: .init(target: 0xF1, source: 0x12, payload: [0x58, 0x01, 0x12, 0x34])
            )
        )
    }

    func testMiscellaneousSettingsRequestAndParser() throws {
        XCTAssertEqual(
            HPRCKWPProfile.readMiscellaneousSettings.encoded,
            [0x82, 0x12, 0xF1, 0x21, 0x6E, 0x14]
        )
        let record: [UInt8] = [0x6E, 0x00, 0x0F, 0x00, 0x5A, 0x46, 0x50]
        let response = KWP2000Frame(
            target: 0xF1,
            source: 0x12,
            payload: [0x61] + record
        )
        let settings = try XCTUnwrap(RCT2MiscellaneousSettings(response: response))
        XCTAssertEqual(settings.featureMask, 0x000F)
        XCTAssertEqual(settings.recordBytes, record)
        XCTAssertEqual(settings.shiftTorqueBuildFactor, 0.90)
        XCTAssertEqual(settings.pitLimiterEngineSpeedRaw, 0x4650)
        XCTAssertEqual(settings.pitLimiterEngineSpeedRPM, 4_500)
        XCTAssertNil(settings.launchEngineSpeedRPM)
        XCTAssertNil(settings.launchSpeedThresholdKPH)
    }

    func testObservedRCT2SettingsDecodesPitLimiterLaunchControlAndShiftAssistant() throws {
        let record: [UInt8] = [
            0x6E, 0x00, 0x3F, 0x00, 0x5A, 0x46, 0x50, 0x7D, 0x00, 0x23, 0x00,
            0x00, 0x0A, 0x5D, 0xC0, 0x6D, 0x60, 0x7D, 0x00, 0x8C, 0xA0, 0x9C,
            0x40, 0xAB, 0xE0, 0xBB, 0x80, 0xCB, 0x20, 0xDA, 0xC0, 0xE7, 0x40,
            0xFF, 0xFF, 0xE6, 0x24, 0xD9, 0x9A, 0xCD, 0xD2, 0xCD, 0xD2, 0xCF,
            0x9E, 0xD3, 0x74, 0xD9, 0x9A, 0xE6, 0x66, 0xF0, 0xA4, 0x08, 0x04,
            0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x01, 0x02, 0x03,
            0x04, 0x02, 0x01, 0x03, 0x04, 0x02, 0x01, 0x03, 0x04, 0x02, 0x01,
            0x03, 0x04, 0x02, 0x01, 0x03, 0x04, 0x02, 0x01, 0x03, 0x04, 0x02,
            0x01, 0x03, 0x04, 0x01, 0x01, 0x01, 0x01, 0x01,
            0x01, 0x01, 0x01, 0x01, 0x03, 0x03, 0x03, 0x03, 0x03, 0x03, 0x03,
            0x03, 0x01, 0x02, 0x03, 0x04, 0x03, 0x03, 0x03,
        ]
        XCTAssertEqual(record.count, 115)

        let response = KWP2000Frame(
            target: 0xF1,
            source: 0x12,
            payload: [0x61] + record
        )
        let settings = try XCTUnwrap(RCT2MiscellaneousSettings(response: response))

        XCTAssertEqual(settings.featureMask, 0x003F)
        XCTAssertTrue(settings.pitLimiterEngineSpeedIsAvailable)
        XCTAssertEqual(settings.pitLimiterEngineSpeedRaw, 0x4650)
        XCTAssertEqual(settings.pitLimiterEngineSpeedRPM, 4_500)
        XCTAssertEqual(settings.launchEngineSpeedRPM, 8_000)
        XCTAssertEqual(RCT2MiscellaneousSettings.launchSpeedThresholdRange, 9...10)
        XCTAssertTrue(settings.launchSpeedThresholdIsAvailable)
        XCTAssertEqual(settings.launchSpeedThresholdRaw, 0x2300)
        XCTAssertEqual(settings.launchSpeedThresholdKPH, 70)
        XCTAssertEqual(settings.shiftTorqueBuildFactor, 0.90)
    }

    func testRCT2SettingsUsesTheFeatureBitForEachValue() throws {
        for bit in 0..<4 {
            var record: [UInt8] = [0x6E, 0x00, 1 << bit, 0x00, 0x5A, 0x46, 0x50, 0x7D, 0x01, 0x23, 0x10]
            record += Array(repeating: 0, count: 115 - record.count)
            let response = KWP2000Frame(target: 0xF1, source: 0x12, payload: [0x61] + record)
            let settings = try XCTUnwrap(RCT2MiscellaneousSettings(response: response))

            XCTAssertEqual(settings.shiftTorqueBuildFactor, bit == 0 ? 0.90 : nil)
            XCTAssertEqual(settings.pitLimiterEngineSpeedRPM, bit == 1 ? 4_500 : nil)
            XCTAssertEqual(settings.launchEngineSpeedRPM, bit == 2 ? 8_000.25 : nil)
            XCTAssertEqual(settings.launchSpeedThresholdIsAvailable, bit == 3)
            XCTAssertEqual(settings.launchSpeedThresholdRaw, bit == 3 ? 0x2310 : nil)
            XCTAssertEqual(settings.launchSpeedThresholdKPH, bit == 3 ? 70.125 : nil)
        }
    }
}
