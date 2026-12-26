import SwiftUI

/// Einstellungen (⌘,): Höhe des Standorts über dem Meeresspiegel, von Hand oder über eine Stadt
struct SettingsView: View {
    let location: LocationModel
    @State private var choosingCity = false

    private var altitude: Binding<Double> {
        Binding { location.altitudeM } set: { new in
            // Das Feld meldet seinen Wert auch ohne Änderung, z. B. beim Verlassen
            if new != location.altitudeM { location.setAltitude(new) }
        }
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("Altitude above sea level") {
                    HStack(spacing: 6) {
                        TextField("Altitude above sea level", value: altitude, format: .number.precision(.fractionLength(0)))
                            .labelsHidden()
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                            .frame(width: 80)
                        Text(verbatim: "m")
                        Stepper("Altitude above sea level", value: altitude, in: LocationModel.altitudeRange, step: 10)
                            .labelsHidden()
                    }
                }
                LabeledContent("City") {
                    HStack(spacing: 8) {
                        if let city = location.city {
                            Text(city.localizedName)
                        }
                        Button("Choose…") { choosingCity = true }
                    }
                }
                if location.manualAltitudeM != nil {
                    HStack {
                        Spacer()
                        Button("Restore Default") { location.setAltitude(nil) }
                    }
                }
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if location.manualAltitudeM == nil {
                        Text(location.systemAltitudeM == nil ? "Default: 0 m (sea level)" : "Altitude reported by macOS")
                    }
                    Text("Your altitude changes the distance from your location. The higher the Moon is in the sky, the greater the effect, up to the altitude itself. A city only sets the altitude; your location still comes from Location Services.")
                    if location.observer == nil {
                        Text("The altitude is used as soon as MoonToolX can access your location.")
                    }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        .sheet(isPresented: $choosingCity) {
            CityPicker(selected: location.city?.id) { location.setCity($0) }
        }
    }
}

/// Durchsuchbare Städteliste, das eigene Land zuerst
private struct CityPicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var selection: City.ID?
    @FocusState private var searchFocused: Bool
    let onChoose: (City) -> Void

    init(selected: City.ID?, onChoose: @escaping (City) -> Void) {
        _selection = State(initialValue: selected)
        self.onChoose = onChoose
    }

    var body: some View {
        let text = query.trimmingCharacters(in: .whitespaces)
        let found = text.isEmpty ? City.all : City.all.filter { $0.matches(text) }
        let region = Locale.current.region?.identifier
        let home = found.filter { $0.country == region }
        let others = found.filter { $0.country != region }
        let chosen = found.first { $0.id == selection }

        VStack(spacing: 12) {
            TextField("Search for a city", text: $query)
                .textFieldStyle(.roundedBorder)
                .focused($searchFocused)
            List(selection: $selection) {
                if let first = home.first {
                    Section(first.localizedCountry) { ForEach(home) { row($0, showCountry: false) } }
                }
                if !others.isEmpty {
                    Section(home.isEmpty ? "Cities" : "Other countries") { ForEach(others) { row($0, showCountry: true) } }
                }
            }
            .overlay {
                if found.isEmpty { ContentUnavailableView.search(text: text) }
            }
            .contextMenu(forSelectionType: City.ID.self) { _ in } primaryAction: { ids in
                choose(found.first { ids.contains($0.id) })      // Doppelklick
            }
            HStack {
                Text("Cities: Wikidata · Elevation: Open-Meteo, Copernicus DEM")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Choose") { choose(chosen) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(chosen == nil)
            }
        }
        .padding(20)
        .frame(width: 480, height: 460)
        .onAppear { searchFocused = true }
    }

    private func choose(_ city: City?) {
        guard let city else { return }
        onChoose(city)
        dismiss()
    }

    private func row(_ city: City, showCountry: Bool) -> some View {
        HStack {
            Text(city.localizedName)
            if showCountry {
                Text(city.localizedCountry).foregroundStyle(.secondary)
            }
            Spacer()
            Text(verbatim: "\(Fmt.km(city.altitude)) m")
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}
