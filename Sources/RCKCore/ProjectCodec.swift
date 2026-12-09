import Foundation

public enum ProjectCodec {
    public static func encode(_ project: CalibrationProject) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .secondsSince1970
        return try encoder.encode(project)
    }

    public static func decode(_ data: Data) throws -> CalibrationProject {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let project = try decoder.decode(CalibrationProject.self, from: data)
        guard project.schemaVersion == 1 else {
            throw ProjectCodecError.unsupportedSchema(project.schemaVersion)
        }
        return project
    }
}

public enum ProjectCodecError: LocalizedError, Equatable {
    case unsupportedSchema(Int)

    public var errorDescription: String? {
        switch self {
        case let .unsupportedSchema(version):
            "This project uses unsupported schema version \(version)."
        }
    }
}
