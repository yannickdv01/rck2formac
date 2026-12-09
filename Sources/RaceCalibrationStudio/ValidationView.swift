import RCKCore
import SwiftUI

struct ValidationView: View {
    @EnvironmentObject private var store: ProjectStore

    private var issues: [ValidationIssue] { store.project.validationIssues }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                PageHeader(
                    eyebrow: "PROJECT CHECKS",
                    title: issues.isEmpty ? "Ready for offline review" : "\(issues.count) item\(issues.count == 1 ? "" : "s") to review",
                    subtitle: "Checks cover map dimensions, ranges, step sizes, and abrupt neighbouring values. They do not establish vehicle safety."
                )

                if issues.isEmpty {
                    ContentUnavailableView(
                        "No validation issues",
                        systemImage: "checkmark.shield.fill",
                        description: Text("All sample values satisfy this prototype's local rules.")
                    )
                    .frame(maxWidth: .infinity, minHeight: 320)
                } else {
                    VStack(spacing: 10) {
                        ForEach(issues) { issue in
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: issue.severity == .error ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                                    .foregroundStyle(issue.severity == .error ? .red : .orange)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(issue.severity == .error ? "Error" : "Warning")
                                        .font(.headline)
                                    Text(issue.message).foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .padding(14)
                            .background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }

                SafetyNotice(text: "Passing these checks is not evidence that a calibration is suitable for a real motorcycle. Hardware support is intentionally absent.")
            }
            .padding(28)
        }
    }
}
