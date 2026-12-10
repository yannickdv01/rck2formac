import RCKCore
import SwiftUI

struct StudioHero: View {
    let title: String
    let subtitle: String
    let context: String
    let symbol: String

    private let accent = Color(red: 0.49, green: 0.91, blue: 0.80)

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 28) {
                copy.frame(minWidth: 280, maxWidth: .infinity, alignment: .leading)
                Image(systemName: symbol)
                    .font(.system(size: 33, weight: .light))
                    .foregroundStyle(accent)
                    .frame(width: 76, height: 76)
                    .background(accent.opacity(0.08), in: .circle)
                    .overlay { Circle().strokeBorder(accent.opacity(0.25)) }
                    .accessibilityHidden(true)
            }
            copy
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack(alignment: .trailing) {
                LinearGradient(
                    colors: [Color(red: 0.06, green: 0.09, blue: 0.14), Color(red: 0.07, green: 0.20, blue: 0.22)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                ForEach([116.0, 170.0, 224.0], id: \.self) { diameter in
                    Circle()
                        .strokeBorder(accent.opacity(0.11))
                        .frame(width: diameter, height: diameter)
                        .offset(x: (diameter - 132) / 2)
                }
                .accessibilityHidden(true)
            }
        }
        .clipShape(.rect(cornerRadius: 18))
    }

    private var copy: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(context)
                .font(.caption.weight(.semibold))
                .foregroundStyle(accent)
            Text(title)
                .font(.system(size: 32, weight: .semibold))
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .font(.callout)
                .foregroundStyle(.white.opacity(0.78))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct PageHeader: View {
    var eyebrow: String
    var title: String
    var subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(eyebrow)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .tracking(1.2)
            Text(title)
                .font(.largeTitle.bold())
            Text(subtitle)
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 780, alignment: .leading)
        }
    }
}

struct SafetyNotice: View {
    var text: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(text)
                .font(.callout)
        }
        .padding(12)
        .background(.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
    }
}

struct NumberRow: View {
    var title: String
    var unit: String
    @Binding var value: Double
    var range: ClosedRange<Double>
    var step: Double

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text("\(range.lowerBound.formatted())–\(range.upperBound.formatted()) \(unit)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            TextField(title, value: $value, format: .number.precision(.fractionLength(0...2)))
                .multilineTextAlignment(.trailing)
                .frame(width: 90)
            Text(unit).foregroundStyle(.secondary).frame(width: 44, alignment: .leading)
            Stepper("", value: $value, in: range, step: step).labelsHidden()
        }
    }
}
