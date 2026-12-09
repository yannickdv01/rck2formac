import RCKCore
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: ProjectStore

    var body: some View {
        NavigationSplitView {
            List(Workspace.allCases, selection: $store.workspace) { workspace in
                Label(workspace.rawValue, systemImage: workspace.symbol)
                    .tag(workspace)
            }
            .navigationTitle("Race Studio")
            .safeAreaInset(edge: .bottom) {
                OfflineBadge()
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } detail: {
            Group {
                switch store.workspace ?? .overview {
                case .overview:
                    ProjectOverview()
                case .calibration:
                    CalibrationWorkspace()
                case .transfer:
                    TransferSimulator()
                case .validation:
                    ValidationView()
                }
            }
            .toolbar {
                ToolbarItemGroup {
                    Button("Import", systemImage: "square.and.arrow.down") { store.isImporting = true }
                    Button("Export", systemImage: "square.and.arrow.up") { store.isExporting = true }
                }
            }
        }
        .fileImporter(
            isPresented: $store.isImporting,
            allowedContentTypes: [.raceCalibrationProject, .json],
            allowsMultipleSelection: false,
            onCompletion: store.importProject
        )
        .fileExporter(
            isPresented: $store.isExporting,
            document: CalibrationFileDocument(project: store.project),
            contentType: .raceCalibrationProject,
            defaultFilename: safeFilename(store.project.metadata.name) + ".rck2project"
        ) { result in
            if case let .failure(error) = result { store.errorMessage = error.localizedDescription }
        }
        .alert("Could not complete the operation", isPresented: Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { store.errorMessage = nil }
        } message: {
            Text(store.errorMessage ?? "Unknown error")
        }
    }

    private func safeFilename(_ name: String) -> String {
        name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
    }
}

private struct OfflineBadge: View {
    var body: some View {
        HStack(spacing: 7) {
            Circle().fill(.green).frame(width: 8, height: 8)
            Text("ECU writes locked")
                .font(.caption.weight(.medium))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.green.opacity(0.12), in: Capsule())
        .help("The app supports a minimal KWP2000 link check; identification, security access, and calibration writes remain locked")
    }
}
