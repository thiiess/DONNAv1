import MapKit
import SwiftUI

/// Opens a place in a map app. Only the stored text is passed on, when the user taps.
enum MapLink {
    static func apple(_ place: String) -> URL? { url("https://maps.apple.com/", [("q", place)]) }
    /// The universal link: opens the Google Maps app if it is installed, otherwise the browser.
    static func google(_ place: String) -> URL? { url("https://www.google.com/maps/search/", [("api", "1"), ("query", place)]) }
    /// „Ort" of an online meeting.
    static func web(_ place: String) -> URL? {
        guard place.hasPrefix("https://") || place.hasPrefix("http://"), !place.contains(" ") else { return nil }
        return URL(string: place)
    }

    private static func url(_ base: String, _ items: [(String, String)]) -> URL? {
        let text = items.last?.1.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !text.isEmpty, var parts = URLComponents(string: base) else { return nil }
        parts.queryItems = items.map { URLQueryItem(name: $0.0, value: $0.1) }
        // „+" would be read as a space.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return parts.url
    }
}

/// „Apple Karten" and „Google Maps".
struct MapButtons: View {
    let place: String
    @Environment(\.openURL) private var openURL

    var body: some View {
        FlowLayout(spacing: 8) {
            if let link = MapLink.web(place) {
                Button { openURL(link) } label: { Label("Link öffnen", systemImage: "link") }.buttonStyle(.donna(.secondary))
            } else {
                if let url = MapLink.apple(place) {
                    Button { openURL(url) } label: { Label("Apple Karten", systemImage: "map") }.buttonStyle(.donna(.secondary))
                }
                if let url = MapLink.google(place) {
                    Button { openURL(url) } label: { Label("Google Maps", systemImage: "mappin.and.ellipse") }.buttonStyle(.donna(.secondary))
                }
            }
        }
    }
}

/// Address or place, with suggestions from Apple's maps while typing.
struct PlaceField: View {
    @Binding var place: String
    var showsMaps = true

    @State private var search = PlaceSearch()
    @FocusState private var isFocused: Bool

    private var trimmed: String { place.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        EditorSection("Ort") {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "mappin.and.ellipse").foregroundStyle(DS.Colors.textTertiary).accessibilityHidden(true)
                    TextField("Adresse oder Ort", text: $place, axis: .vertical)
                        .textFieldStyle(.plain)
                        .lineLimit(1...3)
                        .focused($isFocused)
                        .foregroundStyle(DS.Colors.textPrimary)
                    if !place.isEmpty {
                        Button { place = ""; search.clear() } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(DS.Colors.textTertiary).frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Ort löschen")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(minHeight: 44)
                if isFocused {
                    ForEach(search.results, id: \.self) { result in
                        Divider()
                        Button {
                            place = search.pick(result)
                            isFocused = false
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(result.title).font(.callout).foregroundStyle(DS.Colors.textPrimary)
                                if !result.subtitle.isEmpty { Text(result.subtitle).font(.caption).foregroundStyle(DS.Colors.textSecondary) }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .background(DS.Colors.backgroundSecondary, in: RoundedRectangle(cornerRadius: DS.Radius.card))
            .onChange(of: place) { _, text in if isFocused { search.update(text) } }
            if showsMaps, !trimmed.isEmpty, !isFocused { MapButtons(place: trimmed) }
        }
    }
}

@MainActor
@Observable
final class PlaceSearch: NSObject, MKLocalSearchCompleterDelegate {
    struct Result: Hashable { let title: String; let subtitle: String }

    private(set) var results: [Result] = []
    @ObservationIgnored private var completer: MKLocalSearchCompleter?
    @ObservationIgnored private var picked: String?

    func update(_ text: String) {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 3, query != picked, MapLink.web(query) == nil, !TestEnvironment.isRunningTests else { return clear() }
        if completer == nil {
            let new = MKLocalSearchCompleter()
            new.resultTypes = [.address, .pointOfInterest]
            new.delegate = self
            completer = new
        }
        completer?.queryFragment = query
    }

    func clear() {
        completer?.cancel()
        results = []
    }

    func pick(_ result: Result) -> String {
        let text = result.subtitle.isEmpty ? result.title : "\(result.title), \(result.subtitle)"
        picked = text
        clear()
        return text
    }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        let found = completer.results.prefix(4).map { Result(title: $0.title, subtitle: $0.subtitle) }
        Swift.Task { @MainActor in self.results = Array(found) }
    }

    /// Offline the field simply stays a text field.
    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        Swift.Task { @MainActor in self.results = [] }
    }
}
