import RCKCore
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: ProjectStore
    @StateObject private var scanner = FTDIDeviceScanner()
    @StateObject private var probe = ECULinkProbeController()
    @State private var selectedDiagnostic: ECULinkProbe.Operation = .linkCheck

    var body: some View {
        NavigationSplitView {
            List(selection: $store.workspace) {
                Section("Workspace") {
                    sidebarItem(.overview)
                    sidebarItem(.calibration)
                    sidebarItem(.validation)
                }
                Section("Motorcycle") {
                    sidebarItem(.transfer)
                }
            }
            .navigationSplitViewColumnWidth(min: 168, ideal: 190, max: 240)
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
                    VehicleConnectionView(scanner: scanner, probe: probe, selectedDiagnostic: $selectedDiagnostic)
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
        .onChange(of: scanner.selectedDevice) { _, device in
            probe.selectDevice(device)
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

    private func sidebarItem(_ workspace: Workspace) -> some View {
        Label(workspace.rawValue, systemImage: workspace.symbol)
            .tag(workspace)
    }

    private func safeFilename(_ name: String) -> String {
        name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
    }
}

private struct OfflineBadge: View {
    var body: some View {
        Label("Read-only ECU access", systemImage: "lock.shield")
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.secondary.opacity(0.10), in: Capsule())
            .help("Vehicle connection offers the link check and verified ECU reads.")
    }
}
