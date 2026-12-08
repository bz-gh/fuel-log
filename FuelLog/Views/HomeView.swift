import SwiftUI
import Charts
import FuelLogCore

/// The start screen: this year across every car, what needs attention, the garage, spending
/// by month and the latest activity.
struct HomeView: View {
    @Environment(LogStore.self) private var store
    @Environment(AppCommands.self) private var commands
    let open: (UUID) -> Void
    var openDrivers: () -> Void = {}
    @State private var logging: FuelEntry?
    @State private var loggingService: ServiceRecord?
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var isWide: Bool { sizeClass == .regular }
    #else
    private let isWide = true
    #endif

    /// The cars you own now. Rentals are short-lived, so they stay out of the garage and reminders.
    private var current: [Vehicle] { store.vehicles.filter { $0.status == .active } }
    private var rentals: [Vehicle] { store.vehicles.filter { $0.status == .rental } }
    /// Anything you might fill up: owned cars, plus rentals in case you're driving one.
    private var loggable: [Vehicle] { current + rentals }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                YearCard()

                let due = attention
                let renewals = renewalsDue
                if !due.isEmpty || !renewals.isEmpty {
                    AttentionCard(items: due, renewals: renewals, open: open, openDrivers: openDrivers)
                }

                if !current.isEmpty {
                    sectionTitle("Your Vehicles")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 12)], spacing: 12) {
                        ForEach(current) { vehicle in
                            Button { open(vehicle.id) } label: { GarageCard(vehicle: vehicle) }
                                .buttonStyle(.plain)
                        }
                    }
                }

                SpendCard()

                StationsCard()

                let recent = recentActivity
                if !recent.isEmpty {
                    sectionTitle("Recent Activity")
                    Card(padding: 0) {
                        VStack(spacing: 0) {
                            ForEach(Array(recent.enumerated()), id: \.element.id) { index, item in
                                if index > 0 { Divider().padding(.leading, 64) }
                                Button { open(item.vehicle.id) } label: { ActivityRow(item: item) }
                                    .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding()
            .frame(maxWidth: 860)
            .frame(maxWidth: .infinity)
            #if os(iOS)
            .padding(.bottom, isWide ? 0 : 72)
            #endif
        }
        .background(Theme.background)
        .navigationTitle("Home")
        #if os(iOS)
        .safeAreaInset(edge: .bottom) {
            if !isWide && !loggable.isEmpty {
                logMenu {
                    Label("Log Fill-up", systemImage: "fuelpump.fill")
                        .font(.headline)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .shadow(color: Theme.accent.opacity(0.35), radius: 12, y: 6)
                .padding(.bottom, 8)
            }
        }
        #endif
        .toolbar {
            if isWide && !loggable.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    logMenu { Label("Log Fill-up", systemImage: "fuelpump.fill").labelStyle(.titleAndIcon) }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .sheet(item: $logging) { entry in
            let vehicle = store.vehicle(entry.vehicleID)
            FillUpForm(entry: entry, isNew: true)
                .tint(vehicle.map(Theme.color(for:)) ?? Theme.accent)
        }
        .sheet(item: $loggingService) { record in
            ServiceForm(record: record, isNew: true)
                .tint(store.vehicle(record.vehicleID).map(Theme.color(for:)) ?? Theme.accent)
        }
        .onChange(of: commands.request) { _, request in
            // ⌘L / ⇧⌘L from Home: straight in when there's only one car to pick.
            guard loggable.count == 1, let only = loggable.first else { return }
            switch request?.kind {
            case .logFillUp: startFillUp(for: only)
            case .logService: loggingService = ServiceRecord(vehicleID: only.id)
            default: break
            }
        }
    }

    /// One car: a plain button. Several: a menu to pick which one.
    @ViewBuilder
    private func logMenu<L: View>(@ViewBuilder label: () -> L) -> some View {
        if loggable.count == 1, let only = loggable.first {
            Button { startFillUp(for: only) } label: { label() }
        } else {
            Menu {
                ForEach(current) { v in
                    Button(v.displayName, systemImage: Theme.symbol(for: v)) { startFillUp(for: v) }
                }
                if !rentals.isEmpty {
                    Section("Rentals") {
                        ForEach(rentals) { v in
                            Button(v.displayName, systemImage: Theme.symbol(for: v)) { startFillUp(for: v) }
                        }
                    }
                }
            } label: { label() }
            // iOS flips menus opened near the bottom of the screen; keep owned cars on top.
            .menuOrder(.fixed)
        }
    }

    private func startFillUp(for vehicle: Vehicle) {
        let last = store.fuelEntries(for: vehicle.id).first
        logging = FuelEntry(vehicleID: vehicle.id, odometer: last?.odometer ?? 0,
                            pricePerGallon: last?.pricePerGallon, octane: last?.octane,
                            paymentType: last?.paymentType ?? "")
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text).font(.title3.weight(.bold)).padding(.top, 8)
    }

    private var attention: [AttentionItem] {
        current.flatMap { v in
            store.reminderStatuses(for: v.id)
                .filter { $0.status.needsAttention }
                .map { AttentionItem(vehicle: v, reminder: $0.reminder, status: $0.status) }
        }
        .sorted { $0.status.level > $1.status.level }
    }

    /// Registration, insurance or a driver's license that has lapsed or is due within a month.
    private var renewalsDue: [RenewalItem] {
        let cars = current.flatMap { v in
            (v.info?.renewals ?? []).filter { $0.needsAttention() }
                .map { RenewalItem(id: "\(v.id)-\($0.kind.rawValue)", name: v.name, vehicleID: v.id, renewal: $0) }
        }
        let licenses = store.drivers.compactMap { d in
            d.licenseRenewal.flatMap { $0.needsAttention() ? RenewalItem(id: "\(d.id)-license", name: String(d.displayName.split(separator: " ").first ?? ""), vehicleID: nil, renewal: $0) : nil }
        }
        return (cars + licenses).sorted { $0.renewal.date < $1.renewal.date }
    }

    private var recentActivity: [ActivityItem] {
        let byID = Dictionary(uniqueKeysWithValues: store.vehicles.map { ($0.id, $0) })
        let nameCounts = Dictionary(grouping: store.vehicles, by: \.name).mapValues(\.count)
        func label(_ v: Vehicle) -> String { (nameCounts[v.name] ?? 0) > 1 ? v.displayName : v.name }
        let fuel = store.fuelEntries.prefix(8).compactMap { e in
            byID[e.vehicleID].map { ActivityItem(id: e.id, vehicle: $0, date: e.date, kind: .fuel(e), label: label($0)) }
        }
        let service = store.services.prefix(8).compactMap { r in
            byID[r.vehicleID].map { ActivityItem(id: r.id, vehicle: $0, date: r.date, kind: .service(r), label: label($0)) }
        }
        let events = store.events.prefix(8).compactMap { e in
            byID[e.vehicleID].map { ActivityItem(id: e.id, vehicle: $0, date: e.date, kind: .event(e), label: label($0)) }
        }
        return Array((fuel + service + events).sorted { $0.date > $1.date }.prefix(6))
    }
}

// MARK: - This year

/// Fuel spend, miles, gallons and average price so far this year, with spend compared to the
/// same point last year.
struct YearCard: View {
    @Environment(LogStore.self) private var store
    /// The card's own width, so the four figures share one row only when they have room
    /// (a narrow detail column, like the iPhone Duo's beside the sidebar, keeps two rows).
    @State private var width: CGFloat?
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// Before the first measurement, guess from the size class so the card doesn't jump.
    private var guessedWidth: CGFloat { sizeClass == .regular ? 1000 : 0 }
    #else
    private let guessedWidth: CGFloat = 1000
    #endif
    private var columns: Int { (width ?? guessedWidth) >= 560 ? 4 : 2 }

    var body: some View {
        let cal = Calendar.current
        let now = Date.now
        let year = cal.component(.year, from: now)
        let thisYear = store.fuelEntries.filter { cal.component(.year, from: $0.date) == year }
        let spend = thisYear.compactMap(\.cost).reduce(0, +)
        let gallons = thisYear.map(\.gallons).reduce(0, +)
        let lastYearSpend = spendLastYearToDate(now: now)

        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: "\(year) so far")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .textCase(.uppercase)
                Spacer()
                if let lastYearSpend, lastYearSpend > 0, spend > 0 {
                    let change = (spend - lastYearSpend) / lastYearSpend * 100
                    Label("\(Fmt.percent(change)) vs. last year", systemImage: change >= 0 ? "arrow.up.right" : "arrow.down.right")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.white.opacity(0.18), in: .capsule)
                }
            }
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 14) {
                let metrics = [
                    (Fmt.money(spend).replacingOccurrences(of: ".00", with: ""), "on fuel"),
                    (Fmt.miles(milesThisYear(year: year)), "miles"),
                    (Fmt.gallons(gallons.rounded()), "gallons"),
                    (gallons > 0 ? Fmt.price(spend / gallons) : "—", "avg per gallon"),
                ]
                ForEach(0..<(metrics.count / columns), id: \.self) { row in
                    GridRow {
                        ForEach(0..<columns, id: \.self) { col in
                            let m = metrics[row * columns + col]
                            metric(m.0, m.1).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
        }
        .padding(18)
        .foregroundStyle(.white)
        .background(Theme.panel(Theme.accent), in: .rect(cornerRadius: 22, style: .continuous))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .accessibilityElement(children: .combine)
    }

    private func metric(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(Theme.number(26)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption).foregroundStyle(.white.opacity(0.8))
        }
    }

    /// Miles driven this year across all cars: for each car, from the last reading before
    /// January 1 (or the first this year) to the latest.
    private func milesThisYear(year: Int) -> Double {
        let cal = Calendar.current
        var total = 0.0
        for v in store.vehicles {
            let entries = store.fuelEntries(for: v.id)
            let inYear = entries.filter { cal.component(.year, from: $0.date) == year }.map(\.odometer)
            guard let hi = inYear.max() else { continue }
            let before = entries.filter { cal.component(.year, from: $0.date) < year }.map(\.odometer).max()
            let lo = before ?? inYear.min() ?? hi
            total += max(hi - lo, 0)
        }
        return total
    }

    /// Fuel spend from January 1 last year up to today's date last year. Nil without last-year data.
    private func spendLastYearToDate(now: Date) -> Double? {
        let cal = Calendar.current
        guard let sameDayLastYear = cal.date(byAdding: .year, value: -1, to: now) else { return nil }
        let lastYear = cal.component(.year, from: sameDayLastYear)
        let entries = store.fuelEntries.filter { cal.component(.year, from: $0.date) == lastYear }
        guard !entries.isEmpty else { return nil }
        return entries.filter { $0.date <= sameDayLastYear }.compactMap(\.cost).reduce(0, +)
    }
}

// MARK: - Needs attention

struct AttentionItem: Identifiable {
    let vehicle: Vehicle
    let reminder: ServiceReminder
    let status: ReminderStatus
    var id: UUID { reminder.id }
}

struct RenewalItem: Identifiable {
    let id: String
    /// The car or driver.
    let name: String
    /// Nil for a driver's license.
    let vehicleID: UUID?
    let renewal: VehicleInfo.Renewal
}

struct AttentionCard: View {
    let items: [AttentionItem]
    var renewals: [RenewalItem] = []
    let open: (UUID) -> Void
    var openDrivers: () -> Void = {}

    private var urgent: Bool {
        items.contains { $0.status.level == .overdue } || renewals.contains { $0.renewal.daysLeft() <= 0 }
    }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                CardHeader(title: "Needs Attention", symbol: "bell.badge.fill", tint: urgent ? .red : .orange)
                ForEach(renewals) { item in
                    let days = item.renewal.daysLeft()
                    let color: Color = days <= 0 ? .red : .orange
                    Button { if let id = item.vehicleID { open(id) } else { openDrivers() } } label: {
                        HStack(spacing: 12) {
                            Image(systemName: item.renewal.symbol)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 32, height: 32)
                                .background(color.gradient, in: .rect(cornerRadius: 9, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(item.renewal.kind == .license ? "License" : item.renewal.title) · \(item.name)")
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                Text(item.renewal.verb.capitalized + " "
                                     + item.renewal.date.formatted(.dateTime.month(.abbreviated).day().year()))
                                    .font(.caption)
                                    .foregroundStyle(days <= 0 ? color : .secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            RenewalPill(renewal: item.renewal)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
                ForEach(items) { item in
                    let color = ReminderStyle.color(item.status.level, tint: Theme.color(for: item.vehicle))
                    Button { open(item.vehicle.id) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: ServiceRow.symbol(for: [item.reminder.item]))
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 32, height: 32)
                                .background(color.gradient, in: .rect(cornerRadius: 9, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(item.reminder.item.isEmpty ? "Service" : item.reminder.item) · \(item.vehicle.name)")
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                Text(ReminderStyle.summary(item.status, reminder: item.reminder))
                                    .font(.caption)
                                    .foregroundStyle(item.status.level == .overdue ? color : .secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            Pill(item.status.level == .overdue ? "Overdue" : "Due soon", tint: color)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

// MARK: - Garage

/// A car at a glance: photo or colour, real MPG, how far off the dashboard is, last fill-up.
struct GarageCard: View {
    @Environment(LogStore.self) private var store
    let vehicle: Vehicle

    var body: some View {
        let entries = store.fuelEntries(for: vehicle.id)
        let summary = Economy.summary(entries)
        let color = Theme.color(for: vehicle)
        let due = store.reminderStatuses(for: vehicle.id).first { $0.status.needsAttention }

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                VehicleBadge(vehicle: vehicle, size: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text(vehicle.displayName)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(lastFillUp(entries))
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.8))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if due != nil {
                    Image(systemName: "bell.badge.fill")
                        .font(.caption.weight(.bold))
                        .padding(6)
                        .background(.white.opacity(0.2), in: .circle)
                        .accessibilityLabel("Service due")
                }
            }
            Spacer(minLength: 18)
            HStack(alignment: .lastTextBaseline) {
                HStack(alignment: .lastTextBaseline, spacing: 4) {
                    Text(Fmt.mpg(summary.averageMPG)).font(Theme.number(34)).monospacedDigit()
                    Text("MPG").font(.caption.weight(.bold)).foregroundStyle(.white.opacity(0.8))
                }
                Spacer()
                if let err = summary.dashboardErrorPercent {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(Fmt.percent(err)).font(Theme.number(15, .semibold)).monospacedDigit()
                        Text("dashboard").font(.caption2).foregroundStyle(.white.opacity(0.8))
                    }
                }
            }
        }
        .padding(14)
        .frame(height: 128)
        .foregroundStyle(.white)
        .background {
            ZStack {
                Theme.panel(color)
                if let photo = vehicle.photoID {
                    VehiclePhoto(photoID: photo, maxPixel: 900)
                    LinearGradient(colors: [.black.opacity(0.55), .black.opacity(0.15), .black.opacity(0.65)],
                                   startPoint: .top, endPoint: .bottom)
                }
            }
        }
        .clipShape(.rect(cornerRadius: 20, style: .continuous))
        .contentShape(.rect(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private func lastFillUp(_ entries: [FuelEntry]) -> String {
        guard let last = entries.first else { return "No fill-ups yet" }
        if Calendar.current.isDateInToday(last.date) { return "Filled up today" }
        return "Filled up " + last.date.formatted(.relative(presentation: .named))
    }
}

// MARK: - Spending

/// Fuel spend per month for the last 12 months, stacked by car.
struct SpendCard: View {
    @Environment(LogStore.self) private var store

    private struct Bar: Identifiable {
        let month: Date
        let vehicle: String
        let cost: Double
        var id: String { "\(month.timeIntervalSince1970)-\(vehicle)" }
    }

    var body: some View {
        let cal = Calendar.current
        let thisMonth = cal.dateInterval(of: .month, for: .now)!.start
        let start = cal.date(byAdding: .month, value: -11, to: thisMonth)!
        let byID = Dictionary(uniqueKeysWithValues: store.vehicles.map { ($0.id, $0) })
        let recent = store.fuelEntries.filter { $0.date >= start && ($0.cost ?? 0) > 0 }

        let grouped = Dictionary(grouping: recent) { e in
            "\(cal.dateInterval(of: .month, for: e.date)!.start.timeIntervalSince1970)|\(e.vehicleID)"
        }
        let bars: [Bar] = grouped.compactMap { _, entries in
            guard let first = entries.first, let v = byID[first.vehicleID] else { return nil }
            return Bar(month: cal.dateInterval(of: .month, for: first.date)!.start, vehicle: v.displayName,
                       cost: entries.compactMap(\.cost).reduce(0, +))
        }
        let cars = store.vehicles.filter { v in bars.contains { $0.vehicle == v.displayName } }
        let total = bars.map(\.cost).reduce(0, +)

        if !bars.isEmpty {
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    CardHeader(title: "Fuel Spend", symbol: "chart.bar.fill", tint: .secondary) {
                        Text("\(Fmt.money(total).replacingOccurrences(of: ".00", with: "")) · 12 months")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    Chart(bars) { bar in
                        BarMark(x: .value("Month", bar.month, unit: .month),
                                y: .value("Spend", bar.cost))
                            .foregroundStyle(by: .value("Vehicle", bar.vehicle))
                            .cornerRadius(3)
                    }
                    .chartForegroundStyleScale(domain: cars.map(\.displayName),
                                               range: cars.map { Theme.color(for: $0) })
                    .chartXScale(domain: start...cal.date(byAdding: .month, value: 1, to: thisMonth)!)
                    .chartXAxis {
                        AxisMarks(values: .stride(by: .month, count: 2)) {
                            AxisValueLabel(format: .dateTime.month(.abbreviated), centered: true)
                        }
                    }
                    .chartYAxis {
                        AxisMarks { value in
                            AxisGridLine()
                            AxisValueLabel { Text(Fmt.money(value.as(Double.self)).replacingOccurrences(of: ".00", with: "")) }
                        }
                    }
                    .chartLegend(.hidden)
                    .frame(height: 180)
                    if cars.count > 1 {
                        // Wraps onto more lines instead of running off the card.
                        FlowLayout(spacing: 10) {
                            ForEach(cars) { v in
                                HStack(spacing: 5) {
                                    Circle().fill(Theme.color(for: v)).frame(width: 8, height: 8)
                                    Text(v.displayName).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Recent activity

struct ActivityItem: Identifiable {
    enum Kind { case fuel(FuelEntry), service(ServiceRecord), event(VehicleEvent) }
    let id: UUID
    let vehicle: Vehicle
    let date: Date
    let kind: Kind
    /// The car's name, with its year only when another car has the same name.
    var label: String
}

struct ActivityRow: View {
    let item: ActivityItem

    var body: some View {
        let color = Theme.color(for: item.vehicle)
        HStack(spacing: 12) {
            if case .fuel(let e) = item.kind, !e.station.isEmpty {
                StationBadge(name: e.station, size: 36, square: true)
            } else {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(Theme.panel(item.vehicle.status == .sold ? .gray : color),
                                in: .rect(cornerRadius: 10, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.medium)).lineLimit(1)
                Text("\(item.label) · \(when)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(amount)
                .font(Theme.number(15, .semibold))
                .monospacedDigit()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    /// "Dec 6", or "Dec 28, 2025" outside the current year.
    private var when: String {
        let sameYear = Calendar.current.isDate(item.date, equalTo: .now, toGranularity: .year)
        return sameYear ? item.date.formatted(.dateTime.month(.abbreviated).day())
                        : item.date.formatted(.dateTime.month(.abbreviated).day().year())
    }

    private var symbol: String {
        switch item.kind {
        case .fuel: "fuelpump.fill"
        case .service(let r): ServiceRow.symbol(for: r.items)
        case .event(let e): EventStyle.symbol(e.kind)
        }
    }

    private var title: String {
        switch item.kind {
        case .fuel(let e):
            let place = e.station.isEmpty ? "Fill-up" : e.station
            return "\(place) · \(Fmt.gallons(e.gallons)) gal"
        case .service(let r):
            return r.items.isEmpty ? (r.notes.isEmpty ? "Service" : r.notes) : r.items.joined(separator: ", ")
        case .event(let e):
            return e.displayTitle
        }
    }

    private var amount: String {
        switch item.kind {
        case .fuel(let e): Fmt.money(e.cost)
        case .service(let r): r.cost.map { $0 > 0 ? Fmt.money($0) : "Free" } ?? "—"
        case .event(let e): e.amount.map { $0.formatted(.currency(code: "USD").precision(.fractionLength($0 >= 1000 ? 0 : 2))) } ?? ""
        }
    }
}
