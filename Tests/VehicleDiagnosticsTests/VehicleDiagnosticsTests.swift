@testable import RaceCalibrationStudio
import RCKCore
import XCTest

@MainActor
final class VehicleDiagnosticsTests: XCTestCase {
    func testCableScanSelectsASingleSupportedPortAndPreservesAnExplicitSelection() {
        let first = cable(path: "/dev/cu.first")
        let second = cable(path: "/dev/cu.second")
        let unsupported = VehicleSerialDevice(path: "/dev/cu.other", productName: "Other port")
        let inventory = PortInventory(devices: [first, second, unsupported])
        let scanner = FTDIDeviceScanner { inventory.devices }

        scanner.scan()
        XCTAssertEqual(scanner.supportedDevices, [first, second])
        XCTAssertNil(scanner.selectedDevice)

        scanner.selectedPort = second.id
        scanner.scan()
        XCTAssertEqual(scanner.selectedDevice, second)

        inventory.devices = [first, unsupported]
        scanner.scan()
        XCTAssertEqual(scanner.selectedDevice, first)

        inventory.devices = [unsupported]
        scanner.scan()
        XCTAssertNil(scanner.selectedDevice)
    }

    func testNewDiagnosticClearsPreviousResultsEvenWithTheSameCable() async throws {
        let first = cable(path: "/dev/cu.first")
        let second = cable(path: "/dev/cu.second")
        let controller = testController()

        let settings = try XCTUnwrap(controller.start(device: first, operation: .readSettingsSnapshot))
        await settings.value
        XCTAssertNotNil(controller.result(for: .readSettingsSnapshot, on: first))

        // The same adapter may have been moved to a different motorcycle.
        let link = try XCTUnwrap(controller.start(device: first, operation: .linkCheck))
        XCTAssertEqual(controller.runningOperation, .linkCheck)
        XCTAssertNil(controller.result(for: .readSettingsSnapshot, on: first))
        XCTAssertNil(controller.start(device: first, operation: .readDetails))
        await link.value
        XCTAssertNil(controller.runningOperation)
        XCTAssertEqual(controller.result(for: .linkCheck, on: first)?.report.title, first.path)
        XCTAssertNil(controller.result(for: .readSettingsSnapshot, on: first))
        XCTAssertNil(controller.result(for: .linkCheck, on: second))

        controller.selectDevice(second)
        controller.selectDevice(first)
        XCTAssertNil(controller.result(for: .linkCheck, on: first))
    }

    func testInvalidatingResultClearsItForAnUnchangedCable() async throws {
        let device = cable(path: "/dev/cu.first")
        let controller = testController()
        let run = try XCTUnwrap(controller.start(device: device, operation: .readFaultMemory))
        await run.value
        XCTAssertNotNil(controller.result(for: .readFaultMemory, on: device))

        controller.invalidateResult()

        XCTAssertNil(controller.result(for: .readFaultMemory, on: device))
    }

    func testCompletedLiveCaptureSurvivesRescanAndAnotherDiagnostic() async throws {
        let first = cable(path: "/dev/cu.first")
        let second = cable(path: "/dev/cu.second")
        let inventory = PortInventory(devices: [first])
        let scanner = FTDIDeviceScanner { inventory.devices }
        let controller = testController()
        scanner.scan()

        let liveRun = try XCTUnwrap(controller.start(device: first, operation: .readLiveValues))
        await liveRun.value
        let original = try XCTUnwrap(controller.lastLiveCapture)
        XCTAssertEqual(original.text, "Captured on /dev/cu.first")

        // Returning to Vehicle connection invalidates the displayed result and scans the same cable.
        controller.invalidateResult()
        scanner.scan()
        XCTAssertEqual(scanner.selectedDevice, first)
        XCTAssertNil(controller.result(for: .readLiveValues, on: first))
        XCTAssertEqual(controller.lastLiveCapture?.text, original.text)
        XCTAssertEqual(controller.lastLiveCapture?.completedAt, original.completedAt)

        inventory.devices = [second]
        scanner.scan()
        controller.selectDevice(scanner.selectedDevice)
        let linkRun = try XCTUnwrap(controller.start(device: second, operation: .linkCheck))
        await linkRun.value
        XCTAssertNil(controller.result(for: .readLiveValues, on: second))
        XCTAssertEqual(controller.lastLiveCapture?.text, original.text)

        let newLiveRun = try XCTUnwrap(controller.start(device: second, operation: .readLiveValues))
        await newLiveRun.value
        XCTAssertEqual(controller.lastLiveCapture?.text, "Captured on /dev/cu.second")
    }

    func testUnconfirmedLiveStopPreventsAnotherDiagnosticUntilRecovery() async throws {
        let device = cable(path: "/dev/cu.first")
        let controller = testController(liveSessionStatus: .stopUnconfirmed([0x12]))
        let liveRun = try XCTUnwrap(controller.start(device: device, operation: .readLiveValues))
        await liveRun.value

        XCTAssertTrue(controller.result(for: .readLiveValues, on: device)?.report.succeeded == true)
        XCTAssertTrue(controller.requiresIgnitionCycle)
        XCTAssertFalse(controller.canStartDiagnostic)
        XCTAssertNil(controller.start(device: device, operation: .linkCheck))
        controller.invalidateResult()
        XCTAssertNil(controller.start(device: device, operation: .readLiveValues))

        controller.confirmIgnitionCycled()
        XCTAssertTrue(controller.canStartDiagnostic)
        XCTAssertEqual(controller.lastLiveCapture?.text, "Captured on /dev/cu.first")
        let retry = try XCTUnwrap(controller.start(device: device, operation: .linkCheck))
        await retry.value
        XCTAssertFalse(controller.requiresIgnitionCycle)
    }

    private func testController(liveSessionStatus: OBDLiveSessionStatus = .stopped) -> ECULinkProbeController {
        ECULinkProbeController { path, operation in
            ECULinkProbeReport(
                succeeded: true,
                title: path,
                detail: String(describing: operation),
                receivedBytes: [0x01],
                decodedValue: nil,
                liveCapture: operation == .readLiveValues ? "Captured on \(path)" : nil,
                liveSessionStatus: operation == .readLiveValues ? liveSessionStatus : nil
            )
        }
    }

    private func cable(path: String) -> VehicleSerialDevice {
        VehicleSerialDevice(
            path: path,
            productName: "Test cable",
            identity: USBDeviceIdentity(vendorID: 0x0403, productID: 0x6001)
        )
    }

    @MainActor
    private final class PortInventory {
        var devices: [VehicleSerialDevice]

        init(devices: [VehicleSerialDevice]) {
            self.devices = devices
        }
    }
}
