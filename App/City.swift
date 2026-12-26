import Foundation

/// Größere Stadt mit Geländehöhe für die Höheneinstellung (`cities.json`, erzeugt mit Tools/make_cities.py).
struct City: Identifiable, Decodable, Sendable {
    let id: String              // Wikidata-Kennung
    let country: String         // ISO 3166-1, z. B. „DE“
    let altitude: Double        // Meter über dem Meeresspiegel
    let name: String            // englischer Name
    let names: [String: String]?    // Namen in den App-Sprachen, soweit abweichend

    /// Name in der Sprache der App, z. B. „Nürnberg“, „Nuremberg“ oder „Norimberga“
    var localizedName: String { names?[Self.language] ?? name }

    var localizedCountry: String { Locale.current.localizedString(forRegionCode: country) ?? country }

    private static let language = Bundle.main.preferredLocalizations.first ?? "en"

    /// Alle Städte, sortiert nach dem Namen in der Sprache der App
    static let all: [City] = {
        guard let url = Bundle.main.url(forResource: "cities", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let cities = try? JSONDecoder().decode([City].self, from: data) else { return [] }
        return cities.map { (city: $0, name: $0.localizedName) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .map(\.city)
    }()

    /// Findet die Stadt unter jedem ihrer Namen („Köln“, „Koln“, „Cologne“) und über das Land.
    func matches(_ query: String) -> Bool {
        let names = [name, localizedCountry] + (names.map { Array($0.values) } ?? [])
        return names.contains { $0.localizedStandardContains(query) }
    }
}
