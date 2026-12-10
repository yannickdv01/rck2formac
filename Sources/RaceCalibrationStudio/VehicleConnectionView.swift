import AppKit
import RCKCore
import SwiftUI

private typealias Diagnostic = ECULinkProbe.Operation

struct VehicleConnectionView: View {
    @ObservedObject var scanner: FTDIDeviceScanner
    @ObservedObject var probe: ECULinkProbeController
    @Binding var selectedDiagnostic: ECULinkProbe.Operation
    @State private var pendingRequest: PendingRequest?

    private var selectedDevice: VehicleSerialDevice? { scanner.selectedDevice }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                StudioHero(
                    title: "Vehicle connection",
                    subtitle: "Check the ECU link, read engine faults, and review the bike’s current settings.",
                    context: "2011 BMW S 1000 RR",
                    symbol: "cable.connector"
                )

                cableCard

                Label("Keep the engine off, turn the ignition on, set the kill switch to RUN, and make sure the battery is charged.", systemImage: "info.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                    .fixedSize(horizontal: false, vertical: true)

                diagnosticsCard
                connectionDetails
            }
            .padding(24)
            .frame(maxWidth: 1_160)
            .frame(maxWidth: .infinity)
        }
        .onAppear(perform: scanPorts)
        .alert(
            "Run read-only diagnostic?",
            isPresented: Binding(
                get: { pendingRequest != nil },
                set: { if !$0 { pendingRequest = nil } }
            ),
            presenting: pendingRequest
        ) { request in
            Button(request.operation.actionTitle) {
                guard selectedDevice == request.device else { return }
                probe.start(device: request.device, operation: request.operation)
            }
            Button("Cancel", role: .cancel) {}
        } message: { request in
            let port = URL(fileURLWithPath: request.device.path).lastPathComponent
            Text("Confirm the engine is off, ignition is on, the kill switch is in RUN, and the battery is charged. The app will use port \(port).")
        }
    }

    private func scanPorts() {
        guard !probe.isRunning else { return }
        probe.invalidateResult()
        scanner.scan()
    }

    private var cableCard: some View {
        DiagnosticCard {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: selectedDevice == nil ? "cable.connector" : "checkmark.circle.fill")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(selectedDevice == nil ? Color.secondary : Color.green)
                    .frame(width: 26, height: 24)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 5) {
                    Text("USB cable")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)

                    if let message = scanner.errorMessage {
                        Text(message)
                            .foregroundStyle(.orange)
                    } else if scanner.supportedDevices.isEmpty {
                        Text("Connect a supported BMW FTDI cable and scan again.")
                            .foregroundStyle(.secondary)
                        if !scanner.devices.isEmpty {
                            Text("Other serial ports are available.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else if scanner.supportedDevices.count == 1, let selectedDevice {
                        Text(selectedDevice.productName)
                            .foregroundStyle(.secondary)
                    } else {
                        Picker("Cable port", selection: $scanner.selectedPort) {
                            Text("Choose a port…").tag(nil as String?)
                            ForEach(scanner.supportedDevices) { device in
                                Text("\(device.productName) (\(URL(fileURLWithPath: device.path).lastPathComponent))")
                                    .tag(Optional(device.id))
                            }
                        }
                        .pickerStyle(.menu)
                        .disabled(probe.isRunning)
                    }

                    if let selectedDevice {
                        Text(selectedDevice.path)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
                .font(.callout)
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .trailing, spacing: 5) {
                    Button("Scan USB ports", systemImage: "arrow.clockwise") {
                        scanPorts()
                    }
                    .disabled(probe.isRunning)
                    if let lastScan = scanner.lastScan {
                        Text("Scanned \(lastScan.formatted(date: .omitted, time: .shortened))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var diagnosticsCard: some View {
        DiagnosticCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("ECU diagnostics")
                        .font(.title3.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Label("Read-only", systemImage: "lock")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }

                Picker("Diagnostic", selection: $selectedDiagnostic) {
                    ForEach(Diagnostic.allCases, id: \.self) { operation in
                        Text(operation.title).tag(operation)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                diagnosticContent
            }
        }
    }

    private var diagnosticContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Label(selectedDiagnostic.title, systemImage: selectedDiagnostic.symbol)
                        .font(.headline)
                    Text(selectedDiagnostic.summary)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button(selectedDiagnostic.actionTitle, systemImage: selectedDiagnostic.actionSymbol) {
                    guard let selectedDevice else { return }
                    pendingRequest = PendingRequest(operation: selectedDiagnostic, device: selectedDevice)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .fixedSize()
                .disabled(selectedDevice == nil || probe.isRunning)
            }

            if let running = probe.runningOperation {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(running.progressTitle)
                        .font(.callout)
                }
                .foregroundStyle(.secondary)
            }

            Divider()

            if let result = probe.result(for: selectedDiagnostic, on: selectedDevice) {
                DiagnosticResultView(result: result)
                    .id(selectedDiagnostic)
            } else if selectedDevice == nil {
                Label(
                    scanner.supportedDevices.isEmpty ? "Scan for a supported cable to begin." : "Choose a cable port to begin.",
                    systemImage: "cable.connector"
                )
                .font(.callout)
                .foregroundStyle(.secondary)
            } else if probe.runningOperation != selectedDiagnostic {
                Label("No result yet", systemImage: "clock")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var connectionDetails: some View {
        DisclosureGroup("Connection details") {
            VStack(alignment: .leading, spacing: 7) {
                Text("KWP2000 · 10,400 baud · 8-N-1")
                Text("Engine ECU address 0x12 · Tester address 0xF1")
                    Text("Available diagnostics cover the engine ECU.")
                if let identity = selectedDevice?.identity {
                    Text("USB device ID \(identity.displayValue)")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.top, 8)
        }
        .font(.callout)
        .padding(.horizontal, 4)
    }

    private struct PendingRequest {
        let operation: Diagnostic
        let device: VehicleSerialDevice
    }
}

private struct DiagnosticCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.secondary.opacity(0.055), in: .rect(cornerRadius: 13))
            .overlay {
                RoundedRectangle(cornerRadius: 13)
                    .strokeBorder(.secondary.opacity(0.15))
                    .allowsHitTesting(false)
            }
    }
}

private struct DiagnosticResultView: View {
    let result: ECUDiagnosticResult
    @State private var copied = false

    private var report: ECULinkProbeReport { result.report }

    private var statusSymbol: String {
        if report.hasStoredFaults { return "exclamationmark.triangle.fill" }
        return report.succeeded ? "checkmark.circle.fill" : "exclamationmark.circle.fill"
    }

    private var statusColor: Color {
        report.succeeded && !report.hasStoredFaults ? .green : .orange
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    status
                    Spacer()
                    timestamp
                }
                VStack(alignment: .leading, spacing: 4) {
                    status
                    timestamp
                }
            }

            Text(report.detail)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if let decodedValue = report.decodedValue {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Reported identity")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(decodedValue)
                        .font(.system(.body, design: .monospaced).weight(.medium))
                        .textSelection(.enabled)
                }
            }

            if !report.detailRows.isEmpty {
                ViewThatFits(in: .horizontal) {
                    Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 9) {
                        ForEach(report.detailRows) { row in
                            GridRow {
                                rowLabel(row)
                                rowValue(row)
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(report.detailRows) { row in
                            VStack(alignment: .leading, spacing: 3) {
                                rowLabel(row)
                                rowValue(row)
                            }
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.primary.opacity(0.035), in: .rect(cornerRadius: 8))
            }

            if !report.receivedBytes.isEmpty {
                DisclosureGroup("Raw reply · \(report.receivedBytes.count) bytes") {
                    VStack(alignment: .leading, spacing: 8) {
                        Button(copied ? "Copied" : "Copy raw reply", systemImage: copied ? "checkmark" : "doc.on.doc") {
                            let pasteboard = NSPasteboard.general
                            pasteboard.clearContents()
                            copied = pasteboard.setString(report.receivedBytes.hexadecimalBytes, forType: .string)
                        }
                        .controlSize(.small)
                        Text(report.receivedBytes.hexadecimalBytes)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, 8)
                }
                .font(.callout)
            }
        }
        .onChange(of: result.completedAt) { _, _ in copied = false }
    }

    private var status: some View {
        Label {
            Text(report.title).font(.headline)
        } icon: {
            Image(systemName: statusSymbol).foregroundStyle(statusColor)
        }
    }

    private var timestamp: some View {
        Text("Last result \(result.completedAt.formatted(date: .omitted, time: .standard))")
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    private func rowLabel(_ row: ECUDetailRow) -> some View {
        Text(row.label)
            .font(.callout)
            .foregroundStyle(.secondary)
    }

    private func rowValue(_ row: ECUDetailRow) -> some View {
        Text(row.value)
            .font(.system(.callout, design: .monospaced).weight(.medium))
            .textSelection(.enabled)
    }
}

private extension Diagnostic {
    var title: String {
        switch self {
        case .linkCheck: "ECU link"
        case .readIdentity: "Identity"
        case .readDetails: "ECU details"
        case .readFaultMemory: "Engine faults"
        case .readSettingsSnapshot: "Current settings"
        }
    }

    var summary: String {
        switch self {
        case .linkCheck: "Check that the engine ECU responds through the selected cable."
        case .readIdentity: "Read the VIN or identity text supplied by the ECU."
        case .readDetails: "Read the VIN, record format, and ECU data version."
        case .readFaultMemory: "Check for stored engine fault codes."
        case .readSettingsSnapshot: "Read the settings snapshot, including pit-limiter values when available."
        }
    }

    var symbol: String {
        switch self {
        case .linkCheck: "cable.connector"
        case .readIdentity: "person.text.rectangle"
        case .readDetails: "doc.text.magnifyingglass"
        case .readFaultMemory: "exclamationmark.triangle"
        case .readSettingsSnapshot: "gauge.with.dots.needle.50percent"
        }
    }

    var actionTitle: String {
        switch self {
        case .linkCheck: "Test ECU link"
        case .readIdentity: "Read identity"
        case .readDetails: "Read ECU details"
        case .readFaultMemory: "Read engine faults"
        case .readSettingsSnapshot: "Read current settings"
        }
    }

    var actionSymbol: String {
        self == .linkCheck ? "bolt.horizontal" : "arrow.down.to.line"
    }

    var progressTitle: String {
        switch self {
        case .linkCheck: "Checking ECU link…"
        case .readIdentity: "Reading ECU identity…"
        case .readDetails: "Reading ECU details…"
        case .readFaultMemory: "Reading engine faults…"
        case .readSettingsSnapshot: "Reading current settings…"
        }
    }
}
