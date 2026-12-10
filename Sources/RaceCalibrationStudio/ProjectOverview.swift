import RCKCore
import SwiftUI

struct ProjectOverview: View {
    @EnvironmentObject private var store: ProjectStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                StudioHero(
                    title: store.project.metadata.name,
                    subtitle: "Edit your offline calibration or connect to the motorcycle for diagnostics.",
                    context: store.project.motorcycle.displayName,
                    symbol: "slider.horizontal.3"
                )

                HStack {
                    Button("Vehicle connection", systemImage: "cable.connector") {
                        store.workspace = .transfer
                    }
                    .buttonStyle(.borderedProminent)
                    Button("Open calibration workspace") {
                        store.workspace = .calibration
                    }
                }

                HStack(alignment: .top, spacing: 18) {
                    GroupBox("Project details") {
                        Form {
                            TextField("Name", text: $store.project.metadata.name)
                            TextField("Author", text: $store.project.metadata.author)
                            TextField("Notes", text: $store.project.metadata.notes, axis: .vertical)
                                .lineLimit(3...7)
                        }
                        .formStyle(.grouped)
                    }
                    .frame(maxWidth: .infinity)

                    GroupBox("Motorcycle profile") {
                        Form {
                            TextField("Display name", text: $store.project.motorcycle.displayName)
                            TextField("Model", text: $store.project.motorcycle.model)
                            TextField("VIN suffix", text: $store.project.motorcycle.vinSuffix)
                            TextField("Notes", text: $store.project.motorcycle.notes, axis: .vertical)
                                .lineLimit(2...4)
                        }
                        .formStyle(.grouped)
                    }
                    .frame(maxWidth: .infinity)
                }

                GroupBox("Project capabilities") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 190))], spacing: 12) {
                        ForEach(Capability.allCases, id: \.self) { capability in
                            Toggle(capability.rawValue, isOn: capabilityBinding(capability))
                                .toggleStyle(.switch)
                        }
                    }
                    .padding(8)
                }

                Button("Restore factory sample", role: .destructive) {
                    store.restoreFactorySettings()
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(28)
        }
    }

    private func capabilityBinding(_ capability: Capability) -> Binding<Bool> {
        Binding {
            store.project.motorcycle.capabilities.contains(capability)
        } set: { enabled in
            if enabled {
                store.project.motorcycle.capabilities.insert(capability)
            } else {
                store.project.motorcycle.capabilities.remove(capability)
            }
        }
    }
}
