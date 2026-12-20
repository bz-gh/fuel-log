import SwiftUI
import MapKit
import CoreLocation
import FuelLogCore

/// A station's badge: its initials on a color picked from its name, so the same station always
/// looks the same. (Brand logos are trademarks, so these deliberately aren't.)
enum StationStyle {
    private static let palette: [Color] = [
        Color(red: 0.86, green: 0.20, blue: 0.27), Color(red: 0.95, green: 0.55, blue: 0.10),
        Color(red: 0.13, green: 0.60, blue: 0.40), Color(red: 0.10, green: 0.45, blue: 0.85),
        Color(red: 0.45, green: 0.32, blue: 0.85), Color(red: 0.80, green: 0.25, blue: 0.62),
        Color(red: 0.05, green: 0.58, blue: 0.62), Color(red: 0.55, green: 0.40, blue: 0.25),
        Color(red: 0.30, green: 0.36, blue: 0.45), Color(red: 0.70, green: 0.55, blue: 0.05),
    ]

    /// Colors handed out by `assignColors`, so your stations don't share one while the palette lasts.
    nonisolated(unsafe) private static var assigned: [String: Int] = [:]

    static func color(_ name: String) -> Color {
        palette[assigned[StationStat.key(name)] ?? preferredIndex(StationStat.key(name))]
    }

    /// Stations you used first choose first, so a new station never recolors an old one.
    static func assignColors(_ entries: [FuelEntry]) {
        var firstUsed: [String: Date] = [:]
        for e in entries {
            let k = StationStat.key(e.station)
            if !k.isEmpty, e.date < (firstUsed[k] ?? .distantFuture) { firstUsed[k] = e.date }
        }
        var used = Set<Int>()
        var map: [String: Int] = [:]
        for k in firstUsed.keys.sorted(by: { (firstUsed[$0]!, $0) < (firstUsed[$1]!, $1) }) {
            var i = preferredIndex(k)
            if used.count < palette.count { while used.contains(i) { i = (i + 1) % palette.count } }
            used.insert(i)
            map[k] = i
        }
        assigned = map
    }

    /// A stable hash (Swift's own changes every launch).
    private static func preferredIndex(_ key: String) -> Int {
        key.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFFFF } % palette.count
    }
}

struct StationBadge: View {
    let name: String
    var size: CGFloat = 36
    /// Rounded square (to sit with other icon tiles) instead of a circle.
    var square = false

    var body: some View {
        let initials = StationStat.initials(name)
        let shape = square ? AnyShape(.rect(cornerRadius: size * 0.28, style: .continuous)) : AnyShape(.circle)
        shape
            .fill(StationStyle.color(name).gradient)
            .frame(width: size, height: size)
            .overlay {
                Text(initials)
                    .font(.system(size: size * (initials.count > 2 ? 0.34 : initials.count == 2 ? 0.4 : 0.48),
                                  weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .padding(.horizontal, size * 0.08)
            }
            .accessibilityHidden(true)
    }
}

/// "Costco · 12 fill-ups · $3.21 avg"
struct StationRow: View {
    let name: String
    var detail: String?
    var selected = false

    var body: some View {
        HStack(spacing: 12) {
            StationBadge(name: name, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.body.weight(.medium)).lineLimit(1)
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 4)
            if selected { Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(.tint) }
        }
        .contentShape(.rect)
    }
}

/// Pick where you filled up: your stations (most used first), or gas stations near you from
/// Apple Maps, or type a new one.
struct StationPicker: View {
    @Environment(LogStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Binding var station: String
    @State private var query = ""
    @State private var finder = NearbyStations()

    private var mine: [StationStat] { StationStat.from(store.fuelEntries) }

    private func matches(_ name: String) -> Bool {
        query.trimmingCharacters(in: .whitespaces).isEmpty || name.localizedCaseInsensitiveContains(query.trimmingCharacters(in: .whitespaces))
    }

    var body: some View {
        NavigationStack {
            List {
                let typed = query.trimmingCharacters(in: .whitespacesAndNewlines)
                if !typed.isEmpty, !mine.contains(where: { StationStat.key($0.name) == StationStat.key(typed) }) {
                    Section {
                        Button { choose(typed) } label: { StationRow(name: typed, detail: "New station") }
                            .buttonStyle(.plain)
                    }
                }

                let yours = mine.filter { matches($0.name) }
                if !yours.isEmpty {
                    Section("Your stations") {
                        ForEach(yours) { s in
                            Button { choose(s.name) } label: {
                                StationRow(name: s.name, detail: detail(s), selected: StationStat.key(s.name) == StationStat.key(station))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Section {
                    switch finder.state {
                    case .idle:
                        Button { Task { await finder.search() } } label: {
                            Label("Find Stations Near Me", systemImage: "location.fill")
                        }
                    case .searching:
                        HStack { ProgressView(); Text("Looking nearby…").foregroundStyle(.secondary) }
                    case .failed(let message):
                        Text(message).font(.callout).foregroundStyle(.secondary)
                        Button("Try Again") { Task { await finder.search() } }
                    case .found(let places):
                        let shown = places.filter { matches($0.name) }  // the full map name, so "gulf" finds "Fowler's Gulf"
                        if shown.isEmpty {
                            Text(places.isEmpty ? "No gas stations found nearby." : "No nearby stations match “\(query.trimmingCharacters(in: .whitespaces))”.")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(shown) { place in
                            let name = StationStat.shortName(forPlace: place.name, yours: mine.map(\.name))
                            // When the logged name is shorter, show the full map name so it's clear which one.
                            let detail = (name == place.name ? [place.street, place.away] : [place.away, place.name])
                                .compactMap { $0 }.joined(separator: " · ")
                            Button { choose(name) } label: {
                                StationRow(name: name, detail: detail.isEmpty ? nil : detail,
                                           selected: StationStat.key(name) == StationStat.key(station))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } header: {
                    Text("Nearby")
                } footer: {
                    Text("Uses your location once, through Apple Maps, only when you tap.")
                }
            }
            .searchable(text: $query, prompt: "Station name")
            .navigationTitle("Station")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                if !station.isEmpty {
                    ToolbarItem(placement: .destructiveAction) { Button("Clear") { choose("") } }
                }
            }
        }
        .sheetFrame()
    }

    private func detail(_ s: StationStat) -> String {
        var parts = ["\(s.fillUps) fill-up\(s.fillUps == 1 ? "" : "s")"]
        if let p = s.averagePrice { parts.append("\(Fmt.price(p)) avg") }
        return parts.joined(separator: " · ")
    }

    private func choose(_ name: String) {
        station = name
        dismiss()
    }
}

/// Gas stations around the user, from Apple Maps. Asks for location only when used.
@MainActor @Observable
final class NearbyStations: NSObject, CLLocationManagerDelegate {
    struct Place: Identifiable, Hashable {
        let id = UUID()
        let name: String
        let street: String?
        let away: String?
    }

    enum State { case idle, searching, failed(String), found([Place]) }

    var state: State = .idle
    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var waiting: CheckedContinuation<CLLocation?, Never>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func search() async {
        state = .searching
        guard let here = await currentLocation() else {
            state = .failed("Tankful couldn't get your location. Allow it in Settings › Privacy & Security › Location Services, or type the station's name above.")
            return
        }
        let request = MKLocalPointsOfInterestRequest(center: here.coordinate, radius: 8_000)
        request.pointOfInterestFilter = MKPointOfInterestFilter(including: [.gasStation])
        do {
            let response = try await MKLocalSearch(request: request).start()
            let places = response.mapItems
                .map { item -> (MKMapItem, CLLocationDistance) in (item, Self.location(of: item)?.distance(from: here) ?? .greatestFiniteMagnitude) }
                .sorted { $0.1 < $1.1 }
                .prefix(15)
                .compactMap { item, distance -> Place? in
                    guard let name = item.name, !name.isEmpty else { return nil }
                    let miles = distance / 1609.344
                    let shown = Fmt.units.distance(fromMiles: miles)
                    let away = distance == .greatestFiniteMagnitude ? nil
                        : miles < 0.1 ? "here" : "\(shown.formatted(.number.precision(.fractionLength(1)))) '+D+'"
                    return Place(name: name, street: Self.street(of: item), away: away)
                }
            state = .found(Array(places))
        } catch {
            state = .failed("Apple Maps didn't answer. Check your connection, or type the station's name above.")
        }
    }

    private static func location(of item: MKMapItem) -> CLLocation? {
        if #available(iOS 26, macOS 26, *) { return item.location }
        return item.placemark.location
    }

    private static func street(of item: MKMapItem) -> String? {
        if #available(iOS 26, macOS 26, *) { return item.address?.shortAddress }
        return item.placemark.thoroughfare
    }

    private func currentLocation() async -> CLLocation? {
        switch manager.authorizationStatus {
        case .denied, .restricted: return nil
        default: break
        }
        return await withCheckedContinuation { c in
            waiting = c
            if manager.authorizationStatus == .notDetermined {
                manager.requestWhenInUseAuthorization()   // the delegate asks for a fix once answered
            } else {
                manager.requestLocation()
            }
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            guard waiting != nil else { return }
            switch manager.authorizationStatus {
            case .notDetermined: break
            case .denied, .restricted: finish(nil)
            default: manager.requestLocation()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let last = locations.last
        Task { @MainActor in finish(last) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in finish(nil) }
    }

    private func finish(_ location: CLLocation?) {
        waiting?.resume(returning: location)
        waiting = nil
    }
}

/// Home: where you fill up most, and whether it's cheaper than your average.
struct StationsCard: View {
    @Environment(LogStore.self) private var store

    var body: some View {
        let since = Calendar.current.date(byAdding: .year, value: -1, to: .now) ?? .distantPast
        let recent = store.fuelEntries.filter { $0.date >= since }
        let stats = Array(StationStat.from(recent).prefix(5))
        let overall = StationStat.overallAveragePrice(recent)
        if stats.count >= 2 {
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    CardHeader(title: "Where You Fill Up", symbol: "mappin.and.ellipse") {
                        Text("Last 12 months").font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(stats) { s in
                        HStack(spacing: 12) {
                            StationBadge(name: s.name, size: 34)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                                Text("\(s.fillUps) fill-up\(s.fillUps == 1 ? "" : "s")")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 4)
                            if let p = s.averagePrice {
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(Fmt.price(p)).font(Theme.number(15, .semibold)).monospacedDigit()
                                    if let overall { comparison(p - overall) }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    /// "4¢ cheaper" in green, "3¢ more" in orange, within half a cent: "average".
    @ViewBuilder
    private func comparison(_ delta: Double) -> some View {
        let cents = Int((abs(delta) * 100).rounded())
        if cents == 0 {
            Text("average").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
        } else {
            Text(delta < 0 ? "\(cents)¢ cheaper" : "\(cents)¢ more")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(delta < 0 ? .green : .orange)
        }
    }
}
