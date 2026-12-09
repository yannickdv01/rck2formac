import RCKCore
import SwiftUI

struct CalibrationMapEditor: View {
    @Binding var map: CalibrationMap

    private var issues: [ValidationIssue] { map.validationIssues() }

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(map.name).font(.title3.bold())
                        Text("\(map.xAxisName) × \(map.yAxisName) • \(map.limits.minimum.formatted())…\(map.limits.maximum.formatted()) \(map.limits.unit)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("Enabled", isOn: $map.isEnabled)
                        .toggleStyle(.switch)
                }

                ScrollView(.horizontal) {
                    Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                        GridRow {
                            Text(map.yAxisName)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 82, alignment: .leading)
                            ForEach(map.xAxis.indices, id: \.self) { x in
                                Text(axisLabel(map.xAxis[x], unit: map.xAxisUnit))
                                    .font(.caption.monospacedDigit())
                                    .frame(width: 76)
                            }
                        }
                        ForEach(map.yAxis.indices, id: \.self) { y in
                            GridRow {
                                Text(axisLabel(map.yAxis[y], unit: map.yAxisUnit))
                                    .font(.caption.monospacedDigit())
                                    .frame(width: 82, alignment: .leading)
                                ForEach(map.xAxis.indices, id: \.self) { x in
                                    TextField("Value", value: valueBinding(x: x, y: y), format: .number.precision(.fractionLength(0...2)))
                                        .textFieldStyle(.plain)
                                        .multilineTextAlignment(.center)
                                        .font(.body.monospacedDigit())
                                        .padding(.vertical, 8)
                                        .frame(width: 76)
                                        .background(cellColor(map[x, y]), in: RoundedRectangle(cornerRadius: 7))
                                        .overlay {
                                            RoundedRectangle(cornerRadius: 7).stroke(.quaternary)
                                        }
                                }
                            }
                        }
                    }
                    .padding(4)
                }

                HStack {
                    Label("Lower", systemImage: "circle.fill").foregroundStyle(.blue)
                    LinearGradient(colors: [.blue.opacity(0.25), .cyan.opacity(0.45), .orange.opacity(0.55)], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 140, height: 8)
                        .clipShape(Capsule())
                    Label("Higher", systemImage: "circle.fill").foregroundStyle(.orange)
                    Spacer()
                    Button("Reset map") { resetMap() }
                }
                .font(.caption)

                if !issues.isEmpty {
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(issues) { issue in
                            Label(issue.message, systemImage: issue.severity == .error ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(issue.severity == .error ? .red : .orange)
                                .font(.caption)
                        }
                    }
                    .padding(10)
                    .background(.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
                }
            }
            .padding(8)
        }
        .disabled(!map.isEnabled)
        .opacity(map.isEnabled ? 1 : 0.62)
    }

    private func valueBinding(x: Int, y: Int) -> Binding<Double> {
        Binding {
            map[x, y]
        } set: { newValue in
            map[x, y] = newValue
        }
    }

    private func cellColor(_ value: Double) -> Color {
        let span = max(0.000_1, map.limits.maximum - map.limits.minimum)
        let fraction = min(1, max(0, (value - map.limits.minimum) / span))
        return Color(hue: 0.58 - 0.50 * fraction, saturation: 0.38, brightness: 0.97)
    }

    private func axisLabel(_ value: Double, unit: String) -> String {
        let number = value.formatted(.number.precision(.fractionLength(0...1)))
        return unit.isEmpty ? number : "\(number) \(unit)"
    }

    private func resetMap() {
        let neutral: Double
        if map.limits.minimum <= 1, map.limits.maximum >= 1, map.name.localizedCaseInsensitiveContains("factor") {
            neutral = 1
        } else if map.limits.minimum <= 100, map.limits.maximum >= 100, map.limits.unit == "%" {
            neutral = 100
        } else if map.limits.minimum <= 0, map.limits.maximum >= 0 {
            neutral = 0
        } else {
            neutral = map.limits.minimum
        }
        map.values = Array(repeating: neutral, count: map.values.count)
    }
}
