import Foundation
import RCKCore
import SwiftUI
import UniformTypeIdentifiers

enum Workspace: String, CaseIterable, Identifiable {
    case overview = "Project"
    case calibration = "Calibration"
    case transfer = "Vehicle connection"
    case validation = "Validation"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .calibration: "slider.horizontal.3"
        case .transfer: "cable.connector"
        case .validation: "checkmark.shield"
        }
    }
}

enum CalibrationArea: String, CaseIterable, Identifiable {
    case injection = "Injection"
    case ignition = "Ignition"
    case traction = "Traction"
    case launchShift = "Launch & shift"
    case damping = "Damping"
    case abs = "ABS"

    var id: String { rawValue }
}

@MainActor
final class ProjectStore: ObservableObject {
    @Published var project: CalibrationProject = .demo()
    @Published var workspace: Workspace? = .overview
    @Published var calibrationArea: CalibrationArea = .injection
    @Published var isImporting = false
    @Published var isExporting = false
    @Published var errorMessage: String?
    @Published var simulatedTransferProgress = 0.0
    @Published var simulationResultMessage: String?

    let factoryProject = CalibrationProject.demo()

    func changed() {
        project.metadata.updatedAt = .now
    }

    func resetToDemo() {
        project = .demo()
        workspace = .overview
    }

    func restoreFactorySettings() {
        let metadata = project.metadata
        let motorcycle = project.motorcycle
        project = factoryProject
        project.metadata = metadata
        project.metadata.updatedAt = .now
        project.motorcycle = motorcycle
    }

    func importProject(from result: Result<[URL], Error>) {
        do {
            let urls = try result.get()
            guard let url = urls.first else { return }
            let allowed = url.startAccessingSecurityScopedResource()
            defer { if allowed { url.stopAccessingSecurityScopedResource() } }
            project = try ProjectCodec.decode(Data(contentsOf: url))
            workspace = .overview
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

extension UTType {
    static let raceCalibrationProject = UTType(exportedAs: "com.example.race-calibration-project")
}

struct CalibrationFileDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.raceCalibrationProject, .json] }

    var project: CalibrationProject

    init(project: CalibrationProject) {
        self.project = project
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        project = try ProjectCodec.decode(data)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: try ProjectCodec.encode(project))
    }
}
