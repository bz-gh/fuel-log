import SwiftUI
import FuelLogCore

/// Shown right after a new fill-up is saved: this tank's real MPG, how it compares with the last
/// tank and the car's average, what it cost, and anything the car needs soon.
struct FillUpSummaryView: View {
    @Environment(LogStore.self) private var store
    let summary: FillUpSummary
    let tint: Color
    let done: () -> Void

    private var entry: FuelEntry { summary.entry }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                hero
                if summary.kind == .tank { comparison }
                fillUpCard
                attention
            }
            .padding()
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.background)
        .navigationTitle(store.vehicle(entry.vehicleID)?.displayName ?? "Fill-up Saved")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done", action: done) }
        }
    }

    // MARK: Hero

    private var hero: some View {
        VStack(spacing: 8) {
            switch summary.kind {
            case .tank:
                if let tank = summary.tank {
                    Text(summary.isBestTank ? "BEST TANK YET" : "THIS TANK")
                        .font(.caption.weight(.bold))
                        .tracking(1)
                        .opacity(0.85)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(Fmt.economy(tank.mpg)).font(Theme.number(60)).monospacedDigit()
                        Text(Fmt.economyUnit).font(Theme.number(20, .semibold)).opacity(0.85)
                    }
                    Text("\(Fmt.distance(tank.distance)) \(Fmt.distanceUnit) on \(Fmt.volume(tank.gallons)) \(Fmt.volumeUnit)")
                        .font(.subheadline)
                        .opacity(0.9)
                    if let change = summary.mpgChange, let pct = summary.mpgChangePercent {
                        badge(changeText(change, pct), symbol: change >= 0 ? "arrow.up.right" : "arrow.down.right")
                    } else if summary.previousTank == nil {
                        badge("Your first measured tank", symbol: "flag.checkered")
                    }
                }
            case .partial:
                heroMessage(symbol: "fuelpump.fill", title: "Partial Fill-up Saved",
                            text: summary.openTankMiles == nil
                                ? "Real \(Fmt.economyUnit) starts after your next full fill-up."
                                : "This fuel counts toward your next full fill-up, which shows the \(Fmt.economyUnit) for the whole tank.")
            case .restarted:
                heroMessage(symbol: "arrow.counterclockwise", title: "Starting a Fresh Count",
                            text: "A fill-up wasn't logged, so the distance since the last one can't be measured. "
                                + (entry.fill == .full ? "\(Fmt.economyUnit) picks up again at your next full fill-up."
                                                       : "\(Fmt.economyUnit) picks up again after your next two full fill-ups."))
            case .starting:
                heroMessage(symbol: "flag.fill", title: summary.tankCount == 0 ? "First Fill-up Logged" : "Starting Point Set",
                            text: "Fill up to full next time and log it. Tankful works out real \(Fmt.economyUnit) from the distance between full fill-ups.")
            }
        }
        .foregroundStyle(.white)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .padding(.horizontal)
        .background(Theme.panel(tint), in: .rect(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func heroMessage(symbol: String, title: String, text: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 34, weight: .semibold))
            Text(title).font(.title3.weight(.bold))
            Text(text).font(.subheadline).opacity(0.9)
        }
    }

    private func badge(_ text: String, symbol: String) -> some View {
        Label(text, systemImage: symbol)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(.white.opacity(0.2), in: .capsule)
    }

    /// "3.4 MPG worse than last tank (−8.1%)", in the chosen economy unit. `change` is in MPG,
    /// so it says which way is better whatever the unit.
    private func changeText(_ change: Double, _ pct: Double) -> String {
        guard let tank = summary.tank, let previous = summary.previousTank else { return "" }
        let units = Fmt.units
        let now = units.economy(fromMPG: tank.mpg), before = units.economy(fromMPG: previous.mpg)
        let shown = now - before
        if abs(shown) < 0.05 { return "Same as your last tank" }
        let amount = abs(shown).formatted(.number.precision(.fractionLength(1)))
        let percent = before > 0 ? shown / before * 100 : pct
        return "\(amount) \(Fmt.economyUnit) \(change > 0 ? "better" : "worse") than last tank (\(Fmt.percent(percent)))"
    }

    // MARK: Comparison

    private var comparison: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                CardHeader(title: "How It Compares", symbol: "chart.bar.xaxis", tint: tint) { EmptyView() }
                let bars = comparisonBars
                let top = bars.map(\.mpg).max() ?? 1
                ForEach(bars, id: \.label) { bar in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(bar.label).font(.subheadline)
                            if let note = bar.note {
                                Text(note).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(Fmt.economy(bar.mpg)) \(Fmt.economyUnit)").font(.subheadline.weight(.semibold)).monospacedDigit()
                        }
                        GeometryReader { geo in
                            Capsule().fill(bar.color.gradient)
                                .frame(width: max(8, geo.size.width * bar.mpg / top))
                        }
                        .frame(height: 8)
                    }
                }
                if let tank = summary.tank, let dash = tank.dashboardMPG, let pct = tank.dashboardErrorPercent {
                    Divider()
                    HStack {
                        Label("Dashboard said \(Fmt.economy(dash))", systemImage: "gauge.with.needle")
                            .font(.subheadline)
                        Spacer()
                        Text(Fmt.dashboardPercent(pct))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Fmt.errorColor(pct))
                    }
                }
                if summary.partialsInTank > 0 {
                    Text("This tank includes \(summary.partialsInTank) partial fill-up\(summary.partialsInTank == 1 ? "" : "s").")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var comparisonBars: [(label: String, note: String?, mpg: Double, color: Color)] {
        var bars: [(String, String?, Double, Color)] = []
        if let tank = summary.tank { bars.append(("This tank", nil, tank.mpg, tint)) }
        if let previous = summary.previousTank {
            bars.append(("Last tank", summary.previousTankDate.map { $0.formatted(.dateTime.month(.abbreviated).day()) },
                         previous.mpg, .secondary))
        }
        if let average = summary.averageMPG, summary.tankCount > 1 {
            bars.append(("Average", "\(summary.tankCount) tanks", average, .secondary.opacity(0.6)))
        }
        return bars
    }

    // MARK: This fill-up

    private var fillUpCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                CardHeader(title: "This Fill-up", symbol: "fuelpump.fill", tint: tint) { EmptyView() }
                if let cost = entry.cost {
                    row("Total", Fmt.money(cost))
                }
                if let price = entry.pricePerGallon {
                    row("Price / \(Fmt.volumeUnit)", Fmt.price(price), detail: priceDetail)
                }
                row(Fmt.units.volumeName.capitalized, Fmt.volume(entry.gallons) + (entry.fill == .partial ? " (partial)" : ""))
                if let perMile = summary.costPerMile {
                    row("Fuel cost per \(Fmt.units.distance == .kilometers ? "km" : "mile")", Fmt.perDistance(perMile))
                }
                if let miles = summary.milesSinceLast, let days = summary.daysSinceLast {
                    row("Since last fill-up", "\(Fmt.distance(miles)) \(Fmt.distanceUnit) · \(days == 0 ? "same day" : "\(days) day\(days == 1 ? "" : "s")")")
                }
                if summary.kind == .partial, let miles = summary.openTankMiles {
                    row("Tank so far", "\(Fmt.distance(miles)) \(Fmt.distanceUnit) · \(Fmt.volume(summary.openTankGallons)) \(Fmt.volumeUnit)")
                }
                if !entry.station.isEmpty {
                    LabeledContent("Station") {
                        HStack(spacing: 6) {
                            StationBadge(name: entry.station, size: 20)
                            Text(entry.station)
                        }
                    }
                    .font(.subheadline)
                }
            }
        }
    }

    private var priceDetail: (String, Color)? {
        guard let change = summary.priceChange else { return nil }
        if abs(change) < 0.0005 { return ("same as last time", .secondary) }
        let shown = abs(Fmt.units.price(fromPerGallon: change))
        let amount = Fmt.units.currency == "USD"
            ? (shown * 100).formatted(.number.precision(.fractionLength(0...1))) + "¢"
            : shown.formatted(Fmt.currencyStyle.precision(.fractionLength(2...3)))
        return change < 0 ? ("\(amount) cheaper", .green) : ("\(amount) more", .orange)
    }

    private func row(_ label: String, _ value: String, detail: (String, Color)? = nil) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            if let detail {
                Text(detail.0).font(.caption.weight(.semibold)).foregroundStyle(detail.1)
            }
            Text(value).monospacedDigit()
        }
        .font(.subheadline)
    }

    // MARK: Needs attention

    @ViewBuilder
    private var attention: some View {
        let due = store.reminderStatuses(for: entry.vehicleID).filter { $0.status.needsAttention }
        if !due.isEmpty {
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    CardHeader(title: "Coming Up", symbol: "bell.badge.fill",
                               tint: due.contains { $0.status.level == .overdue } ? .red : .orange) { EmptyView() }
                    ForEach(due, id: \.reminder.id) { item in
                        let color = ReminderStyle.color(item.status.level, tint: tint)
                        HStack(spacing: 12) {
                            Image(systemName: ServiceRow.symbol(for: [item.reminder.item]))
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 32, height: 32)
                                .background(color.gradient, in: .rect(cornerRadius: 9, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.reminder.item.isEmpty ? "Service" : item.reminder.item)
                                    .font(.subheadline.weight(.semibold))
                                Text(ReminderStyle.summary(item.status, reminder: item.reminder))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 4)
                            Pill(item.status.level == .overdue ? "Overdue" : "Due soon", tint: color)
                        }
                    }
                }
            }
        }
    }
}
