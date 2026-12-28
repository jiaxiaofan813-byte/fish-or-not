import SwiftUI

struct PreferencesView: View {
    @Bindable var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var showLocation = false
    private var ice: Bool { store.preferences.season() == .ice }

    var body: some View {
        NavigationStack {
            Form {
                Section("Starting point") {
                    Button { showLocation = true } label: {
                        Label(store.startingPoint?.name ?? L10n.text("Choose starting point"), systemImage: "location")
                    }
                }.listRowBackground(Palette.card)
                Section {
                    Picker("Season", selection: Binding(get: { store.preferences.season() }, set: { store.preferences.choose($0) })) {
                        ForEach(Season.allCases) { Text($0.title).tag($0) }
                    }.accessibilityIdentifier("seasonPreference")
                    if ice { Toggle("I have a fishing shelter", isOn: $store.preferences.hasShelter).tint(Palette.ember) }
                } header: { Text("Season") }
                footer: { Text(ice ? "With a shelter, colder and windier days can be a yes." : "The app switches to ice in December and back in April.") }
                .listRowBackground(Palette.card)
                Section {
                    Stepper(L10n.text("Max drive: %d min", store.preferences.maxDriveMinutes), value: $store.preferences.maxDriveMinutes, in: 10...90, step: 5)
                        .accessibilityIdentifier("maxDrive")
                    Picker("Fishing time", selection: $store.preferences.durationHours) {
                        ForEach(1...4, id: \.self) { Text(L10n.text("%d hours", $0)).tag($0) }
                    }
                    .accessibilityIdentifier("Fishing time")
                    if !ice {
                        Picker("Access", selection: $store.preferences.access) {
                            ForEach(Access.allCases) { Text($0.displayName).tag($0) }
                        }
                    }
                    SpeciesChoiceRow(selection: $store.preferences.species)
                    if ice { IceSpeciesNote(species: store.preferences.species) }
                } header: { Text("Your kind of trip") }
                footer: { Text("Changes save on this device and apply to the next recommendation.") }
                .listRowBackground(Palette.card)
                Section("Launch coverage") {
                    Text(LaunchCoverage.displayName)
                    Text(LaunchCoverage.status).foregroundStyle(.secondary)
                    Text("Real Apple Maps drive times and NOAA/NWS forecasts. The app never estimates how thick the ice is.")
                    Text("The score describes weather comfort for a trip, not catch probability. Species come from DNR records; verify current regulations and access before travel.")
                        .foregroundStyle(.secondary)
                }.listRowBackground(Palette.card)
                Section {
                    Link(destination: URL(string: "https://github.com/jiaxiaofan813-byte/fish-or-not/blob/main/PRIVACY.md")!) {
                        Label("Privacy Policy", systemImage: "hand.raised")
                    }
                    .accessibilityIdentifier("privacyPolicyLink")
                }.listRowBackground(Palette.card)
            }
            .scrollContentBackground(.hidden)
            .frame(maxWidth: 720).frame(maxWidth: .infinity).background(Palette.ink)
            .navigationBarTitleDisplayMode(.inline)
            .navigationTitle("Preferences")
            .sheet(isPresented: $showLocation) { StartingPointView(store: store) }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
