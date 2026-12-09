import Foundation

public struct USBDeviceIdentity: Equatable, Sendable {
    public var vendorID: UInt16
    public var productID: UInt16

    public init(vendorID: UInt16, productID: UInt16) {
        self.vendorID = vendorID
        self.productID = productID
    }

    public var displayValue: String {
        String(format: "%04X:%04X", vendorID, productID)
    }
}

public enum HPRCCableSupport: Equatable, Sendable {
    case supported(model: String)
    case otherFTDI
    case unsupported
}

public enum HPRCCableClassifier {
    public static let ftdiVendorID: UInt16 = 0x0403
    public static let supportedProductIDs: Set<UInt16> = [0x6001, 0x6010, 0x6011]

    public static func classify(_ identity: USBDeviceIdentity) -> HPRCCableSupport {
        guard identity.vendorID == ftdiVendorID else { return .unsupported }

        switch identity.productID {
        case 0x6001:
            return .supported(model: "FTDI single-port adapter")
        case 0x6010:
            return .supported(model: "FTDI dual-port adapter")
        case 0x6011:
            return .supported(model: "FTDI quad-port adapter")
        default:
            return .otherFTDI
        }
    }
}

public struct VehicleSerialDevice: Identifiable, Equatable, Sendable {
    public var path: String
    public var dialInPath: String?
    public var productName: String
    public var serialNumber: String?
    public var identity: USBDeviceIdentity?

    public init(
        path: String,
        dialInPath: String? = nil,
        productName: String,
        serialNumber: String? = nil,
        identity: USBDeviceIdentity? = nil
    ) {
        self.path = path
        self.dialInPath = dialInPath
        self.productName = productName
        self.serialNumber = serialNumber
        self.identity = identity
    }

    public var id: String { path }

    public var support: HPRCCableSupport {
        guard let identity else { return .unsupported }
        return HPRCCableClassifier.classify(identity)
    }
}
