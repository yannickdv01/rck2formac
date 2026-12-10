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

    private func testController() -> ECULinkProbeController {
        ECULinkProbeController { path, operation in
            ECULinkProbeReport(
                succeeded: true,
                title: path,
                detail: String(describing: operation),
                receivedBytes: [0x01],
                decodedValue: nil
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
