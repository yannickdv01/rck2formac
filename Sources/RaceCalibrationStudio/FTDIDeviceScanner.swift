import Foundation
import IOKit
import IOKit.serial
import RCKCore

@MainActor
final class FTDIDeviceScanner: ObservableObject {
    @Published private(set) var devices: [VehicleSerialDevice] = []
    @Published private(set) var lastScan: Date?
    @Published private(set) var errorMessage: String?
    @Published var selectedPort: String?
    private let discoverDevices: @MainActor () throws -> [VehicleSerialDevice]

    init(discoverDevices: (@MainActor () throws -> [VehicleSerialDevice])? = nil) {
        self.discoverDevices = discoverDevices ?? Self.discoverSerialDevices
    }

    var supportedDevices: [VehicleSerialDevice] {
        devices.filter {
            if case .supported = $0.support { return true }
            return false
        }
    }

    var selectedDevice: VehicleSerialDevice? {
        supportedDevices.first { $0.id == selectedPort }
    }

    func scan() {
        let previousSelection = selectedDevice
        do {
            devices = try discoverDevices()
            errorMessage = nil
        } catch {
            devices = []
            errorMessage = error.localizedDescription
        }
        lastScan = .now

        let supported = supportedDevices
        if let previousSelection, supported.contains(previousSelection) {
            selectedPort = previousSelection.id
        } else {
            selectedPort = supported.count == 1 ? supported.first?.id : nil
        }
    }

    private static func discoverSerialDevices() throws -> [VehicleSerialDevice] {
        guard let matching = IOServiceMatching(kIOSerialBSDServiceValue) else {
            throw ScannerError.couldNotCreateQuery
        }

        var iterator: io_iterator_t = 0
        let result = IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator)
        guard result == KERN_SUCCESS else {
            throw ScannerError.queryFailed(result)
        }
        defer { IOObjectRelease(iterator) }

        var devices: [VehicleSerialDevice] = []
        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }

            guard let calloutPath = stringProperty(kIOCalloutDeviceKey, on: service) else {
                continue
            }

            let usb = usbProperties(startingAt: service)
            let productName = usb.productName
                ?? stringProperty(kIOTTYDeviceKey, on: service)
                ?? URL(fileURLWithPath: calloutPath).lastPathComponent

            devices.append(
                VehicleSerialDevice(
                    path: calloutPath,
                    dialInPath: stringProperty(kIODialinDeviceKey, on: service),
                    productName: productName,
                    serialNumber: usb.serialNumber,
                    identity: usb.identity
                )
            )
        }

        return devices.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    private static func usbProperties(startingAt service: io_registry_entry_t) -> USBProperties {
        var current = service
        var ownsCurrent = false
        defer { if ownsCurrent { IOObjectRelease(current) } }

        var vendorID: UInt16?
        var productID: UInt16?
        var productName: String?
        var serialNumber: String?

        for _ in 0..<12 {
            vendorID = vendorID ?? uint16Property("idVendor", on: current)
            productID = productID ?? uint16Property("idProduct", on: current)
            productName = productName
                ?? stringProperty("USB Product Name", on: current)
                ?? stringProperty("Product Name", on: current)
            serialNumber = serialNumber
                ?? stringProperty("USB Serial Number", on: current)
                ?? stringProperty("Serial Number", on: current)

            if vendorID != nil, productID != nil { break }

            var parent: io_registry_entry_t = 0
            guard IORegistryEntryGetParentEntry(current, kIOServicePlane, &parent) == KERN_SUCCESS else {
                break
            }
            if ownsCurrent { IOObjectRelease(current) }
            current = parent
            ownsCurrent = true
        }

        let identity = vendorID.flatMap { vendor in
            productID.map { USBDeviceIdentity(vendorID: vendor, productID: $0) }
        }
        return USBProperties(
            identity: identity,
            productName: productName,
            serialNumber: serialNumber
        )
    }

    private static func stringProperty(_ key: String, on service: io_registry_entry_t) -> String? {
        guard let value = IORegistryEntryCreateCFProperty(
            service,
            key as CFString,
            kCFAllocatorDefault,
            0
        )?.takeRetainedValue() else { return nil }
        return value as? String
    }

    private static func uint16Property(_ key: String, on service: io_registry_entry_t) -> UInt16? {
        guard let value = IORegistryEntryCreateCFProperty(
            service,
            key as CFString,
            kCFAllocatorDefault,
            0
        )?.takeRetainedValue() as? NSNumber else { return nil }
        return UInt16(truncating: value)
    }

    private struct USBProperties {
        var identity: USBDeviceIdentity?
        var productName: String?
        var serialNumber: String?
    }

    private enum ScannerError: LocalizedError {
        case couldNotCreateQuery
        case queryFailed(kern_return_t)

        var errorDescription: String? {
            switch self {
            case .couldNotCreateQuery:
                "macOS could not create a serial-device query."
            case let .queryFailed(code):
                "macOS serial-device discovery failed (code \(code))."
            }
        }
    }
}
