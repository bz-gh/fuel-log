import SwiftUI
import FuelLogCore

/// Colours, shapes and small building blocks shared by every screen.
enum Theme {
    static let accent = Color(red: 0.04, green: 0.60, blue: 0.55)
    static let dashboard = Color.orange

    private static let palette: [Color] = [
        .blue, .teal, .orange, .pink, .indigo, .green, .purple, .red, .brown,
    ]

    /// Colours handed out by `assignColors`, so no two cars share one while the palette lasts.
    nonisolated(unsafe) private static var assigned: [UUID: Color] = [:]

    /// A vehicle's colour: its own preferred colour (from its ID, so every device agrees), or the
    /// next free one if an older car already has that colour.
    static func color(for vehicle: Vehicle) -> Color {
        assigned[vehicle.id] ?? palette[preferredIndex(vehicle)]
    }

    /// Hands out colours across the whole garage. Cars logged longest ago choose first, so adding a
    /// car never changes the colour of one you already have.
    static func assignColors(_ vehicles: [Vehicle], firstLogged: [UUID: Date]) {
        let order = vehicles.sorted {
            (firstLogged[$0.id] ?? .distantFuture, $0.id.uuidString) < (firstLogged[$1.id] ?? .distantFuture, $1.id.uuidString)
        }
        var used = Set<Int>()
        var map: [UUID: Color] = [:]
        for v in order {
            var i = preferredIndex(v)
            if used.count < palette.count {
                while used.contains(i) { i = (i + 1) % palette.count }
            }
            used.insert(i)
            map[v.id] = palette[i]
        }
        assigned = map
    }

    /// A driver's colour, from their ID so every device agrees.
    static func color(for driver: Driver) -> Color {
        let sum = withUnsafeBytes(of: driver.id.uuid) { $0.reduce(0) { $0 &+ Int($1) } }
        return palette[(sum + 3) % palette.count]
    }

    private static func preferredIndex(_ vehicle: Vehicle) -> Int {
        let sum = withUnsafeBytes(of: vehicle.id.uuid) { $0.reduce(0) { $0 &+ Int($1) } }
        return sum % palette.count
    }

    static func symbol(for vehicle: Vehicle) -> String {
        switch vehicle.status {
        case .active: "car.fill"
        case .rental: "key.fill"
        case .sold: "car.side"
        }
    }

    static var background: Color {
        #if os(iOS)
        Color(uiColor: .systemGroupedBackground)
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }

    static var card: Color {
        #if os(iOS)
        Color(uiColor: .secondarySystemGroupedBackground)
        #else
        // The Mac's control colour matches the window in dark mode, so lift cards slightly instead.
        Color.primary.opacity(0.06)
        #endif
    }

    /// A deep diagonal gradient for big coloured panels. System colours get lighter in dark mode,
    /// so mixing in black keeps white text on them readable in both appearances.
    static func panel(_ color: Color) -> LinearGradient {
        LinearGradient(colors: [color.mix(with: .black, by: 0.08), color.mix(with: .black, by: 0.38)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static func number(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

/// A rounded panel on the grouped background.
struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Theme.card, in: .rect(cornerRadius: 22, style: .continuous))
    }
}

/// A card title with an icon, and optional trailing content.
struct CardHeader<Trailing: View>: View {
    let title: String
    let symbol: String
    var tint: Color = .secondary
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tint)
            Spacer()
            trailing
        }
    }
}

extension CardHeader where Trailing == EmptyView {
    init(title: String, symbol: String, tint: Color = .secondary) {
        self.init(title: title, symbol: symbol, tint: tint) { EmptyView() }
    }
}

/// The coloured app-icon-style square that stands for a vehicle.
struct VehicleBadge: View {
    let vehicle: Vehicle
    var size: CGFloat = 38

    var body: some View {
        let color = Theme.color(for: vehicle)
        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            .fill(Theme.panel(vehicle.status == .sold ? .gray : color))
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: Theme.symbol(for: vehicle))
                    .font(.system(size: size * 0.44, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .accessibilityHidden(true)
            .overlay {
                if let photo = vehicle.photoID {
                    VehiclePhoto(photoID: photo, maxPixel: Int(size * 3))
                        .saturation(vehicle.status == .sold ? 0 : 1)
                        .clipShape(.rect(cornerRadius: size * 0.28, style: .continuous))
                }
            }
    }
}

/// A small capsule label.
struct Pill: View {
    let text: String
    var symbol: String?
    var tint: Color = .secondary

    init(_ text: String, symbol: String? = nil, tint: Color = .secondary) {
        self.text = text
        self.symbol = symbol
        self.tint = tint
    }

    var body: some View {
        HStack(spacing: 3) {
            if let symbol { Image(systemName: symbol) }
            Text(text)
        }
        .font(.caption2.weight(.semibold))
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .foregroundStyle(tint)
        .background(tint.opacity(0.14), in: .capsule)
    }
}
