import RCKCore
import SwiftUI

struct TransferSimulator: View {
    @EnvironmentObject private var store: ProjectStore
    @StateObject private var scanner = FTDIDeviceScanner()
    @StateObject private var probe = ECULinkProbeController()
    @State private var showingProbeConfirmation = false
    @State private var showingReadConfirmation = false
    @State private var showingDetailsConfirmation = false
    @State private var showingFaultMemoryConfirmation = false
    @State private var showingSettingsConfirmation = false

    private var hasErrors: Bool {
        store.project.validationIssues.contains { $0.severity == .error }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                PageHeader(
                    eyebrow: "CONNECTION SETUP",
                    title: "Vehicle connection",
                    subtitle: "Detect the BMW HPRC USB cable, verify the link, and read the ECU's VIN/identity response on a 2011 BMW S 1000 RR."
                )

                SafetyNotice(text: "ECU access is limited to verified read-only requests from the original program. Security access, fault clearing, service reset, and every write operation remain disabled. Use it with the engine off.")

                HStack(alignment: .top, spacing: 18) {
                    cablePanel
                    projectPanel
                }

                protocolPanel
            }
            .padding(28)
        }
        .onAppear { scanner.scan() }
    }

    private var cablePanel: some View {
        GroupBox("BMW HPRC cable") {
            VStack(alignment: .leading, spacing: 14) {
                if let errorMessage = scanner.errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                } else if scanner.supportedDevices.isEmpty {
                    CheckRow(
                        title: "Supported FTDI cable not detected",
                        detail: "Connect the BMW cable, then scan again.",
                        state: false
                    )
                } else {
                    ForEach(scanner.supportedDevices) { device in
                        DeviceRow(device: device)
                    }
                }

                if !scanner.devices.isEmpty, scanner.supportedDevices.isEmpty {
                    Text("Other serial ports were found, but none matched the USB identities declared by the BMW Windows driver.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Button("Scan USB ports", systemImage: "arrow.clockwise") {
                    scanner.scan()
                }

                if let lastScan = scanner.lastScan {
                    Text("Last checked \(lastScan.formatted(date: .omitted, time: .standard))")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(10)
        }
        .frame(maxWidth: .infinity)
    }

    private var projectPanel: some View {
        GroupBox("Readiness") {
            VStack(alignment: .leading, spacing: 12) {
                SummaryRow(label: "Project", value: store.project.metadata.name)
                SummaryRow(label: "Motorcycle", value: store.project.motorcycle.displayName)
                SummaryRow(label: "Cable", value: scanner.supportedDevices.isEmpty ? "Not detected" : "Detected")
                SummaryRow(label: "Protocol", value: "KWP2000 · 10400 8-N-1")
                SummaryRow(label: "ECU profile", value: "Target 12 · Tester F1")
                SummaryRow(label: "Calibration writes", value: "Locked")
                SummaryRow(label: "Validation", value: hasErrors ? "Blocking errors" : "Ready")
            }
            .padding(10)
        }
        .frame(maxWidth: .infinity)
    }

    private var protocolPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Read-only ECU connection")
                .font(.headline)
            Text("Static inspection of the original BMW application shows a virtual serial port at 10,400 baud, 8-N-1, tester address F1, and a fast wake-up generated at 240 baud. The identity read reproduces its service 21, identifier 30 request for ECU address 12.")
                .foregroundStyle(.secondary)

            Label("Before testing: engine off, ignition on, kill switch in RUN, and battery adequately charged.", systemImage: "info.circle")
                .font(.callout)

            if probe.isRunning {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Checking the ECU link…")
                }
            } else if let report = probe.report {
                VStack(alignment: .leading, spacing: 5) {
                    Label(
                        report.title,
                        systemImage: report.succeeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                    )
                    .foregroundStyle(report.succeeded ? .green : .orange)
                    Text(report.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let decodedValue = report.decodedValue {
                        Text("Reported text: \(decodedValue)")
                            .font(.system(.callout, design: .monospaced))
                            .textSelection(.enabled)
                    }
                    ForEach(report.detailRows) { row in
                        HStack(alignment: .firstTextBaseline) {
                            Text(row.label)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(row.value)
                                .font(.system(.callout, design: .monospaced))
                                .multilineTextAlignment(.trailing)
                                .textSelection(.enabled)
                        }
                    }
                    if !report.receivedBytes.isEmpty {
                        Text("Verified reply bytes")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(report.receivedBytes.hexadecimalBytes)
                            .font(.system(.caption2, design: .monospaced))
                            .textSelection(.enabled)
                    }
                }
            }

            HStack {
                Button("Test ECU link", systemImage: "cable.connector") {
                    showingProbeConfirmation = true
                }
                .buttonStyle(.borderedProminent)
                .disabled(scanner.supportedDevices.isEmpty || probe.isRunning)
                Button("Read ECU identification", systemImage: "arrow.down.to.line") {
                    showingReadConfirmation = true
                }
                .disabled(scanner.supportedDevices.isEmpty || probe.isRunning)
                Button("Read ECU details", systemImage: "doc.text.magnifyingglass") {
                    showingDetailsConfirmation = true
                }
                .disabled(scanner.supportedDevices.isEmpty || probe.isRunning)
                Button("Write calibration", systemImage: "arrow.up.to.line") {}
                    .disabled(true)
            }
            HStack {
                Button("Read engine faults", systemImage: "exclamationmark.triangle") {
                    showingFaultMemoryConfirmation = true
                }
                .disabled(scanner.supportedDevices.isEmpty || probe.isRunning)
                Button("Read current settings", systemImage: "gauge.with.dots.needle.50percent") {
                    showingSettingsConfirmation = true
                }
                .disabled(scanner.supportedDevices.isEmpty || probe.isRunning)
                Button("Reset service interval", systemImage: "wrench.and.screwdriver") {}
                    .disabled(true)
                    .help("Not enabled: this changes stored service data and no verified service-reset job exists in the supplied BMW calibration program.")
            }
        }
        .padding(18)
        .background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
        .confirmationDialog(
            "Run the ECU link check?",
            isPresented: $showingProbeConfirmation,
            titleVisibility: .visible
        ) {
            Button("Run read-only link check") {
                guard let device = scanner.supportedDevices.first else { return }
                probe.start(device: device, operation: .linkCheck)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Confirm the engine is off and ignition is on. The app will send KWP2000 Start Communication, verify the reply, then send Stop Communication. It will not request security access or write data.")
        }
        .confirmationDialog(
            "Read the ECU identity?",
            isPresented: $showingReadConfirmation,
            titleVisibility: .visible
        ) {
            Button("Read VIN/identity") {
                guard let device = scanner.supportedDevices.first else { return }
                probe.start(device: device, operation: .readIdentity)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Confirm the engine is off, ignition is on, kill switch is in RUN, and the battery is adequately charged. The app will start communication, send the original read-only service 21 / identifier 30 request, show the verified reply, then stop communication. It will not unlock or write the ECU.")
        }
        .confirmationDialog(
            "Read additional ECU details?",
            isPresented: $showingDetailsConfirmation,
            titleVisibility: .visible
        ) {
            Button("Read RCT2 details") {
                guard let device = scanner.supportedDevices.first else { return }
                probe.start(device: device, operation: .readDetails)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Confirm the engine is off, ignition is on, kill switch is in RUN, and the battery is adequately charged. The app will send the original read-only service 22 / identifier 62 90 request, validate its fixed 32-byte reply, then stop communication. It will not request security access, calibration memory, or any write service.")
        }
        .confirmationDialog(
            "Read engine fault memory?",
            isPresented: $showingFaultMemoryConfirmation,
            titleVisibility: .visible
        ) {
            Button("Read engine faults") {
                guard let device = scanner.supportedDevices.first else { return }
                probe.start(device: device, operation: .readFaultMemory)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The app will send the original BMW BMS-KP read-only fault-memory request (service 18, data 02 FF FF), display the returned codes and status bytes, then stop communication. It will not erase faults.")
        }
        .confirmationDialog(
            "Read the current settings record?",
            isPresented: $showingSettingsConfirmation,
            titleVisibility: .visible
        ) {
            Button("Read settings snapshot") {
                guard let device = scanner.supportedDevices.first else { return }
                probe.start(device: device, operation: .readSettingsSnapshot)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The app will request the original program's read-only miscellaneous settings page (service 21, identifier 6E) and show the checksum-valid raw record. It will not unlock or write the ECU.")
        }
    }
}

private struct DeviceRow: View {
    var device: VehicleSerialDevice

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
            VStack(alignment: .leading, spacing: 3) {
                Text(device.productName).fontWeight(.medium)
                Text(device.path)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                if let identity = device.identity {
                    Text("USB \(identity.displayValue)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let serial = device.serialNumber, !serial.isEmpty {
                    Text("Serial \(serial)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
    }
}

private struct CheckRow: View {
    var title: String
    var detail: String
    var state: Bool

    var body: some View {
        HStack(alignment: .top) {
            Image(systemName: state ? "checkmark.circle.fill" : "minus.circle.fill")
                .foregroundStyle(state ? .green : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.medium)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }
}

private struct SummaryRow: View {
    var label: String
    var value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).fontWeight(.medium).multilineTextAlignment(.trailing)
        }
    }
}
