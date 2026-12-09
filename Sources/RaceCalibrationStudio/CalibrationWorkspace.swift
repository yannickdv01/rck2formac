import RCKCore
import SwiftUI

struct CalibrationWorkspace: View {
    @EnvironmentObject private var store: ProjectStore

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader(
                    eyebrow: "CALIBRATION WORKSPACE",
                    title: store.calibrationArea.rawValue,
                    subtitle: "Edit a complete offline record. Every hardware action remains disabled in this prototype."
                )
                Picker("Calibration area", selection: $store.calibrationArea) {
                    ForEach(CalibrationArea.allCases) { area in
                        Text(area.rawValue).tag(area)
                    }
                }
                .pickerStyle(.segmented)
            }
            .padding(28)
            .background(.bar)

            Divider()

            Group {
                switch store.calibrationArea {
                case .injection: InjectionView()
                case .ignition: IgnitionView()
                case .traction: TractionView()
                case .launchShift: LaunchShiftView()
                case .damping: DampingView()
                case .abs: ABSView()
                }
            }
        }
    }
}

private struct InjectionView: View {
    @EnvironmentObject private var store: ProjectStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SafetyNotice(text: "Disabling lambda control or overrun fuel cutoff can materially change engine behaviour. Values here are fictional and never sent to hardware.")
                GroupBox("Options") {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle("Lambda control disabled", isOn: $store.project.injection.lambdaControlDisabled)
                        Toggle("Overrun fuel cutoff disabled", isOn: $store.project.injection.overrunFuelCutoffDisabled)
                        HStack {
                            Text("Engine-brake level")
                            Spacer()
                            Picker("Engine-brake level", selection: $store.project.injection.engineBrakeLevel) {
                                Text("Minimum").tag(0)
                                Text("Low").tag(1)
                                Text("Medium").tag(2)
                                Text("High").tag(3)
                                Text("Maximum").tag(4)
                            }
                            .labelsHidden()
                            .frame(width: 180)
                        }
                    }
                    .padding(8)
                }
                CalibrationMapEditor(map: $store.project.injection.mixtureCorrection)
            }
            .padding(28)
        }
    }
}

private struct IgnitionView: View {
    @EnvironmentObject private var store: ProjectStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SafetyNotice(text: "Ignition changes can cause engine damage. Knock control stays enabled by default and this prototype cannot write to a control unit.")
                GroupBox("Protection") {
                    Toggle("Knock control disabled", isOn: $store.project.ignition.knockControlDisabled)
                        .padding(8)
                }
                CalibrationMapEditor(map: $store.project.ignition.timingOffset)
            }
            .padding(28)
        }
    }
}

private struct TractionView: View {
    @EnvironmentObject private var store: ProjectStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SafetyNotice(text: "Traction-control settings affect stability. The sample uses neutral illustrative values and is not suitable for a real vehicle.")
                HStack(alignment: .top, spacing: 18) {
                    GroupBox("Tyre geometry") {
                        VStack(spacing: 14) {
                            NumberRow(
                                title: "Front tyre radius",
                                unit: "mm",
                                value: $store.project.traction.frontTyreRadiusMM,
                                range: 250...380,
                                step: 1
                            )
                            NumberRow(
                                title: "Rear tyre radius",
                                unit: "mm",
                                value: $store.project.traction.rearTyreRadiusMM,
                                range: 250...380,
                                step: 1
                            )
                        }
                        .padding(8)
                    }
                    .frame(maxWidth: .infinity)

                    GroupBox("Grip limit by mode") {
                        VStack(spacing: 12) {
                            ForEach(RideMode.allCases) { mode in
                                NumberRow(
                                    title: mode.rawValue,
                                    unit: "×",
                                    value: gripBinding(mode),
                                    range: 0.5...1.95,
                                    step: 0.05
                                )
                            }
                        }
                        .padding(8)
                    }
                    .frame(maxWidth: .infinity)
                }
                CalibrationMapEditor(map: $store.project.traction.leanAngleCutoff)
                CalibrationMapEditor(map: $store.project.traction.slipCorrection)
            }
            .padding(28)
        }
    }

    private func gripBinding(_ mode: RideMode) -> Binding<Double> {
        Binding {
            store.project.traction.gripByMode[mode] ?? 1
        } set: { store.project.traction.gripByMode[mode] = $0 }
    }
}

private struct LaunchShiftView: View {
    @EnvironmentObject private var store: ProjectStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SafetyNotice(text: "Launch, shift, and pit-lane parameters are presented as an offline design model only.")
                HStack(alignment: .top, spacing: 18) {
                    GroupBox("Launch control") {
                        VStack(spacing: 14) {
                            IntegerNumberRow(
                                title: "Launch engine speed",
                                unit: "rpm",
                                value: $store.project.launchShift.launchRPM,
                                range: 4_000...14_000,
                                step: 100
                            )
                            IntegerNumberRow(
                                title: "Speed threshold",
                                unit: "km/h",
                                value: $store.project.launchShift.launchSpeedThresholdKPH,
                                range: 20...160,
                                step: 5
                            )
                        }
                        .padding(8)
                    }
                    .frame(maxWidth: .infinity)

                    GroupBox("Shift and pit lane") {
                        VStack(spacing: 14) {
                            NumberRow(
                                title: "Torque build-up factor",
                                unit: "×",
                                value: $store.project.launchShift.shiftTorqueBuildFactor,
                                range: 0.5...1.5,
                                step: 0.05
                            )
                            IntegerNumberRow(
                                title: "Pit-lane limiter",
                                unit: "rpm",
                                value: $store.project.launchShift.pitLaneLimiterRPM,
                                range: 3_000...12_000,
                                step: 100
                            )
                        }
                        .padding(8)
                    }
                    .frame(maxWidth: .infinity)
                }
                InfoCard(
                    title: "Modelled behaviour",
                    text: "The inspected manual describes launch control as an engine-speed limit with a speed threshold, the shift assistant as a torque build-up factor, and the pit-lane limiter as a first-gear rpm limit activated by the starter button."
                )
            }
            .padding(28)
        }
    }
}

private struct DampingView: View {
    @EnvironmentObject private var store: ProjectStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SafetyNotice(text: "Damping values are relative to a factory baseline. No real DDC controller is detected or accessed.")
                HStack(alignment: .top, spacing: 18) {
                    GroupBox("Mode assignment") {
                        VStack(spacing: 12) {
                            ForEach(RideMode.allCases) { mode in
                                HStack {
                                    Text(mode.rawValue)
                                    Spacer()
                                    Picker(mode.rawValue, selection: dampingBaseBinding(mode)) {
                                        ForEach(DampingBase.allCases) { base in
                                            Text(base.rawValue).tag(base)
                                        }
                                    }
                                    .labelsHidden()
                                    .frame(width: 130)
                                }
                            }
                        }
                        .padding(8)
                    }
                    .frame(maxWidth: .infinity)

                    GroupBox("Relative factors") {
                        VStack(spacing: 14) {
                            NumberRow(title: "Front", unit: "%", value: $store.project.damping.frontFactorPercent, range: 0...200, step: 5)
                            NumberRow(title: "Rear compression", unit: "%", value: $store.project.damping.rearCompressionPercent, range: 0...200, step: 5)
                            NumberRow(title: "Rear rebound", unit: "%", value: $store.project.damping.rearReboundPercent, range: 0...200, step: 5)
                        }
                        .padding(8)
                    }
                    .frame(maxWidth: .infinity)
                }
                CalibrationMapEditor(map: $store.project.damping.sectionDamping)
            }
            .padding(28)
        }
    }

    private func dampingBaseBinding(_ mode: RideMode) -> Binding<DampingBase> {
        Binding {
            store.project.damping.baseByMode[mode] ?? .dynamic
        } set: { store.project.damping.baseByMode[mode] = $0 }
    }
}

private struct ABSView: View {
    @EnvironmentObject private var store: ProjectStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SafetyNotice(text: "ABS presets materially affect braking stability. This screen stores an offline assignment only.")
                GroupBox("ABS preset by riding mode") {
                    VStack(spacing: 14) {
                        ForEach(RideMode.allCases) { mode in
                            HStack {
                                Text(mode.rawValue).font(.headline)
                                Spacer()
                                Picker(mode.rawValue, selection: absBinding(mode)) {
                                    ForEach(ABSPreset.allCases) { preset in
                                        Text(preset.rawValue).tag(preset)
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 220)
                            }
                        }
                    }
                    .padding(12)
                }
                InfoCard(
                    title: "Preset intent",
                    text: "The original manual distinguishes Sport, Race, Slick, and Slick IDM presets by rear-wheel lift detection, deceleration limiting, and rear-wheel ABS behaviour. This counterpart deliberately does not model or transmit those control algorithms."
                )
            }
            .padding(28)
        }
    }

    private func absBinding(_ mode: RideMode) -> Binding<ABSPreset> {
        Binding {
            store.project.abs.presetByMode[mode] ?? .sport
        } set: { store.project.abs.presetByMode[mode] = $0 }
    }
}

private struct IntegerNumberRow: View {
    var title: String
    var unit: String
    @Binding var value: Int
    var range: ClosedRange<Int>
    var step: Int

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text("\(range.lowerBound)–\(range.upperBound) \(unit)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            TextField(title, value: $value, format: .number)
                .multilineTextAlignment(.trailing)
                .frame(width: 90)
            Text(unit).foregroundStyle(.secondary).frame(width: 44, alignment: .leading)
            Stepper("", value: $value, in: range, step: step).labelsHidden()
        }
    }
}

private struct InfoCard: View {
    var title: String
    var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: "info.circle.fill").font(.headline)
            Text(text).foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }
}
