import SwiftUI
import Charts
import FuelLogCore

struct VehicleDetailView: View {
    @Environment(LogStore.self) private var store
    let vehicle: Vehicle
    @State private var editingEntry: FuelEntry?
    @State private var editingVehicle: Vehicle?
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var isWide: Bool { sizeClass == .regular }
    #else
    private let isWide = true
    #endif

    var body: some View {
        let entries = store.fuelEntries(for: vehicle.id)
        let tanks = Economy.tanks(entries)
        let summary = Economy.summary(entries, tanks: tanks)
        let services = store.services(for: vehicle.id)
        let tint = Theme.color(for: vehicle)

        ScrollView {
            LazyVStack(spacing: 16) {
                HeroCard(vehicle: vehicle, summary: summary, tint: tint)

                if isWide {
                    HStack(alignment: .top, spacing: 16) {
                        DashboardCard(summary: summary).frame(maxHeight: .infinity, alignment: .top)
                        RangeCard(summary: summary, entries: entries).frame(maxHeight: .infinity, alignment: .top)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                } else {
                    DashboardCard(summary: summary)
                    RangeCard(summary: summary, entries: entries)
                }

                if tanks.count >= 2 {
                    TrendCard(entries: entries, tanks: tanks, average: summary.averageMPG, tint: tint)
                }

                FillUpList(entries: entries, tanks: tanks, average: summary.averageMPG, tint: tint) {
                    editingEntry = $0
                }

                if !services.isEmpty {
                    ServiceList(records: services)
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
        .navigationTitle(vehicle.displayName)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            if !isWide {
                Button { addFillUp(after: entries.first) } label: {
                    Label("Log Fill-up", systemImage: "fuelpump.fill")
                        .font(.headline)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .tint(tint)
                .shadow(color: tint.opacity(0.35), radius: 12, y: 6)
                .padding(.bottom, 8)
            }
        }
        #endif
        .toolbar {
            if isWide {
                ToolbarItem(placement: .primaryAction) {
                    Button { addFillUp(after: entries.first) } label: {
                        Label("Log Fill-up", systemImage: "fuelpump.fill").labelStyle(.titleAndIcon)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(tint)
                }
            }
            ToolbarItem {
                Button("Edit Vehicle", systemImage: "slider.horizontal.3") { editingVehicle = vehicle }
            }
        }
        .sheet(item: $editingEntry) { entry in
            FillUpForm(entry: entry, isNew: !entries.contains { $0.id == entry.id })
        }
        .sheet(item: $editingVehicle) { VehicleForm(vehicle: $0, isNew: false) }
    }

    private func addFillUp(after last: FuelEntry?) {
        editingEntry = FuelEntry(vehicleID: vehicle.id, odometer: last?.odometer ?? 0,
                                 pricePerGallon: last?.pricePerGallon, octane: last?.octane,
                                 paymentType: last?.paymentType ?? "")
    }
}

// MARK: - Hero

struct HeroCard: View {
    let vehicle: Vehicle
    let summary: EconomySummary
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Label(statusText, systemImage: Theme.symbol(for: vehicle))
                    .font(.caption.weight(.bold))
                    .textCase(.uppercase)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.white.opacity(0.2), in: .capsule)
                Spacer()
                if let best = summary.bestMPG {
                    Label("Best \(Fmt.mpg(best))", systemImage: "trophy.fill")
                        .font(.caption.weight(.semibold))
                        .opacity(0.9)
                }
            }

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Fmt.mpg(summary.averageMPG))
                        .font(Theme.number(64))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text("MPG").font(Theme.number(20, .semibold)).opacity(0.85)
                }
                Text(summary.tanks == 0
                     ? "Log two full tanks to see real MPG"
                     : "Real average over \(summary.tanks) \(summary.tanks == 1 ? "tank" : "tanks")")
                    .font(.subheadline)
                    .opacity(0.85)
            }

            HStack(spacing: 0) {
                metric(Fmt.miles(summary.distanceLogged), "miles")
                divider
                metric(Fmt.money(summary.totalCost), "fuel spend")
                divider
                metric(summary.costPerMile.map { "\(($0 * 100).formatted(.number.precision(.fractionLength(1))))¢" } ?? "—",
                       "per mile")
            }
            .padding(.vertical, 12)
            .background(.white.opacity(0.14), in: .rect(cornerRadius: 14, style: .continuous))
        }
        .foregroundStyle(.white)
        .padding(20)
        .background {
            ZStack(alignment: .topTrailing) {
                Rectangle().fill(tint.gradient)
                Image(systemName: "fuelpump.fill")
                    .font(.system(size: 150))
                    .foregroundStyle(.white.opacity(0.08))
                    .rotationEffect(.degrees(-12))
                    .offset(x: 30, y: 10)
            }
        }
        .clipShape(.rect(cornerRadius: 26, style: .continuous))
    }

    private var statusText: String {
        switch vehicle.status {
        case .active: "My vehicle"
        case .rental: "Rental"
        case .sold: "Sold"
        }
    }

    private var divider: some View {
        Rectangle().fill(.white.opacity(0.25)).frame(width: 1, height: 28)
    }

    private func metric(_ value: String, _ label: String) -> some View {
        VStack(spacing: 1) {
            Text(value).font(Theme.number(17, .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption2).opacity(0.8)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Dashboard vs real

struct DashboardCard: View {
    let summary: EconomySummary

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                CardHeader(title: "Dashboard vs Real", symbol: "gauge.open.with.lines.needle.33percent") {
                    if let pct = summary.dashboardErrorPercent {
                        Pill(Fmt.percent(pct), tint: Fmt.errorColor(pct))
                    }
                }
                if let dash = summary.dashboardAverageMPG, let real = summary.realMPGForDashboardTanks,
                   let pct = summary.dashboardErrorPercent {
                    let top = max(dash, real) * 1.08
                    bar("Trip computer", dash, top, Theme.dashboard)
                    bar("Actual", real, top, Theme.accent)
                    Text(verdict(pct) + " Based on \(summary.dashboardTanks) \(summary.dashboardTanks == 1 ? "tank" : "tanks").")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "gauge.with.needle")
                            .font(.title)
                            .foregroundStyle(Theme.dashboard.gradient)
                        Text("Enter what the trip computer says when you fill up, and you'll see how far off it is.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private func verdict(_ pct: Double) -> String {
        if abs(pct) < 2 { return "Your trip computer is spot on." }
        return pct > 0
            ? "Your trip computer reads \(Fmt.mpg(abs(pct)))% high."
            : "Your trip computer reads \(Fmt.mpg(abs(pct)))% low."
    }

    private func bar(_ label: String, _ value: Double, _ top: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text(Fmt.mpg(value)).font(Theme.number(15, .semibold)).monospacedDigit()
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(color.opacity(0.15))
                    Capsule().fill(color.gradient).frame(width: geo.size.width * value / top)
                }
            }
            .frame(height: 8)
        }
    }
}

// MARK: - Best / worst / recent

struct RangeCard: View {
    let summary: EconomySummary
    let entries: [FuelEntry]

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                CardHeader(title: "At a Glance", symbol: "chart.bar.fill")
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
                    GridRow {
                        stat("Best tank", Fmt.mpg(summary.bestMPG), "arrow.up.circle.fill", .green)
                        stat("Worst tank", Fmt.mpg(summary.worstMPG), "arrow.down.circle.fill", .orange)
                    }
                    GridRow {
                        stat("Avg price", averagePrice, "dollarsign.circle.fill", .blue)
                        stat("Fill-ups", "\(entries.count)", "fuelpump.circle.fill", .purple)
                    }
                }
            }
        }
    }

    private var averagePrice: String {
        let priced = entries.filter { $0.pricePerGallon != nil }
        guard !priced.isEmpty else { return "—" }
        let gallons = priced.map(\.gallons).reduce(0, +)
        let cost = priced.compactMap(\.cost).reduce(0, +)
        return gallons > 0 ? Fmt.price(cost / gallons) : "—"
    }

    private func stat(_ label: String, _ value: String, _ symbol: String, _ color: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.title2).foregroundStyle(color.gradient)
            VStack(alignment: .leading, spacing: 0) {
                Text(value).font(Theme.number(18, .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                Text(label).font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Trend chart

struct TrendCard: View {
    let entries: [FuelEntry]
    let tanks: [UUID: TankResult]
    let average: Double?
    let tint: Color

    enum Span: String, CaseIterable, Identifiable {
        case sixMonths = "6M", year = "1Y", all = "All"
        var id: Self { self }
    }

    @State private var span: Span = .all
    @State private var selected: Date?

    private struct Point: Identifiable {
        var id: Date { date }
        let date: Date
        let mpg: Double
        let dashboard: Double?
    }

    var body: some View {
        let points = visiblePoints
        let values = points.flatMap { [$0.mpg] + ($0.dashboard.map { [$0] } ?? []) }
        let lo = ((values.min() ?? 0) - 2).rounded(.down)
        let hi = ((values.max() ?? 40) + 2).rounded(.up)
        let picked = selected.flatMap { date in points.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) } }

        Card {
            VStack(alignment: .leading, spacing: 14) {
                CardHeader(title: "MPG per Tank", symbol: "chart.xyaxis.line") {
                    Picker("Range", selection: $span) {
                        ForEach(Span.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 150)
                }

                Chart {
                    ForEach(points) { p in
                        AreaMark(x: .value("Date", p.date), yStart: .value("Low", lo), yEnd: .value("MPG", p.mpg))
                            .foregroundStyle(LinearGradient(colors: [tint.opacity(0.32), tint.opacity(0.02)],
                                                            startPoint: .top, endPoint: .bottom))
                            .interpolationMethod(.monotone)
                        LineMark(x: .value("Date", p.date), y: .value("MPG", p.mpg))
                            .foregroundStyle(tint)
                            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .interpolationMethod(.monotone)
                        if let d = p.dashboard {
                            PointMark(x: .value("Date", p.date), y: .value("Dashboard", d))
                                .foregroundStyle(Theme.dashboard)
                                .symbol(.diamond)
                                .symbolSize(60)
                        }
                    }
                    if let average {
                        RuleMark(y: .value("Average", average))
                            .foregroundStyle(.secondary.opacity(0.6))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                            .annotation(position: .top, alignment: .leading) {
                                Text("avg \(Fmt.mpg(average))").font(.caption2).foregroundStyle(.secondary)
                            }
                    }
                    if let picked {
                        RuleMark(x: .value("Selected", picked.date))
                            .foregroundStyle(tint.opacity(0.4))
                        PointMark(x: .value("Date", picked.date), y: .value("MPG", picked.mpg))
                            .foregroundStyle(tint)
                            .symbolSize(90)
                            .annotation(position: .top, overflowResolution: .init(x: .fit, y: .disabled)) {
                                callout(picked)
                            }
                    }
                }
                .chartYScale(domain: lo...hi)
                .chartXSelection(value: $selected)
                .chartYAxis {
                    AxisMarks(position: .leading) { _ in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
                        AxisValueLabel()
                    }
                }
                .frame(height: 220)
                .animation(.smooth, value: span)

                HStack(spacing: 14) {
                    legend("Real", tint, "circle.fill")
                    if points.contains(where: { $0.dashboard != nil }) {
                        legend("Dashboard", Theme.dashboard, "diamond.fill")
                    }
                    Spacer()
                    Text("Drag to inspect").font(.caption2).foregroundStyle(.tertiary)
                }
            }
        }
    }

    private var visiblePoints: [Point] {
        let all = entries.compactMap { e in tanks[e.id].map { Point(date: e.date, mpg: $0.mpg, dashboard: $0.dashboardMPG) } }
            .sorted { $0.date < $1.date }
        guard let latest = all.last?.date, span != .all else { return all }
        let months = span == .sixMonths ? -6 : -12
        let start = Calendar.current.date(byAdding: .month, value: months, to: latest) ?? latest
        let recent = all.filter { $0.date >= start }
        return recent.count >= 2 ? recent : all
    }

    private func callout(_ p: Point) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(p.date, format: .dateTime.month(.abbreviated).day().year()).font(.caption2).foregroundStyle(.secondary)
            Text("\(Fmt.mpg(p.mpg)) MPG").font(Theme.number(15, .semibold))
            if let d = p.dashboard {
                Text("Dash \(Fmt.mpg(d))").font(.caption2).foregroundStyle(Theme.dashboard)
            }
        }
        .padding(8)
        .background(.regularMaterial, in: .rect(cornerRadius: 10))
    }

    private func legend(_ label: String, _ color: Color, _ symbol: String) -> some View {
        Label {
            Text(label)
        } icon: {
            Image(systemName: symbol).foregroundStyle(color)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

// MARK: - Fill-ups

struct FillUpList: View {
    @Environment(LogStore.self) private var store
    let entries: [FuelEntry]
    let tanks: [UUID: TankResult]
    let average: Double?
    let tint: Color
    let onSelect: (FuelEntry) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Fill-ups")
                .font(.title3.weight(.bold))
                .padding(.top, 8)

            if entries.isEmpty {
                Card {
                    Label("No fill-ups yet. Tap Log Fill-up after your next stop.", systemImage: "fuelpump")
                        .foregroundStyle(.secondary)
                }
            }

            ForEach(byYear, id: \.year) { group in
                HStack {
                    Text(verbatim: "\(group.year)")
                    Spacer()
                    Text("\(group.entries.count) · \(Fmt.money(group.entries.compactMap(\.cost).reduce(0, +)))")
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
                .padding(.top, 6)

                Card(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(group.entries.enumerated()), id: \.element.id) { index, entry in
                            if index > 0 { Divider().padding(.leading, 68) }
                            Button { onSelect(entry) } label: {
                                FillUpRow(entry: entry, tank: tanks[entry.id], average: average, tint: tint)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Edit", systemImage: "pencil") { onSelect(entry) }
                                Button("Delete", systemImage: "trash", role: .destructive) { store.delete(entry) }
                            }
                        }
                    }
                }
            }
        }
    }

    private var byYear: [(year: Int, entries: [FuelEntry])] {
        let grouped = Dictionary(grouping: entries) { Calendar.current.component(.year, from: $0.date) }
        return grouped.keys.sorted(by: >).map { ($0, grouped[$0]!) }
    }
}

struct FillUpRow: View {
    let entry: FuelEntry
    let tank: TankResult?
    var average: Double?
    var tint: Color = Theme.accent

    var body: some View {
        HStack(spacing: 14) {
            VStack(spacing: 0) {
                Text(entry.date, format: .dateTime.month(.abbreviated))
                    .font(.caption2.weight(.bold))
                    .textCase(.uppercase)
                    .foregroundStyle(tint)
                Text(entry.date, format: .dateTime.day())
                    .font(Theme.number(20))
            }
            .frame(width: 40, height: 44)
            .background(tint.opacity(0.1), in: .rect(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(entry.station.isEmpty ? "\(Fmt.miles(entry.odometer)) mi" : entry.station)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                    if entry.fill == .partial { Pill("Partial") }
                    if entry.missedPrevious { Pill("Missed prev", tint: .orange) }
                }
                Text(details)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            VStack(alignment: .trailing, spacing: 2) {
                if let tank {
                    Text(Fmt.mpg(tank.mpg)).font(Theme.number(18, .semibold)).monospacedDigit()
                    if let dash = entry.dashboardMPG {
                        Text("Dash \(Fmt.mpg(dash))")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Theme.dashboard)
                    } else if let average {
                        trend(tank.mpg - average)
                    }
                } else {
                    Text("—").font(Theme.number(18, .semibold)).foregroundStyle(.tertiary)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(.rect)
    }

    private var details: String {
        var parts = ["\(Fmt.gallons(entry.gallons)) gal"]
        if let p = entry.pricePerGallon, p > 0 { parts.append(Fmt.price(p)) }
        if let c = entry.cost, c > 0 { parts.append(Fmt.money(c)) }
        return parts.joined(separator: " · ")
    }

    private func trend(_ delta: Double) -> some View {
        let up = delta >= 0
        return Label(Fmt.mpg(abs(delta)), systemImage: up ? "arrow.up" : "arrow.down")
            .labelStyle(.titleAndIcon)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(up ? .green : .orange)
    }
}

// MARK: - Service

struct ServiceList: View {
    @Environment(LogStore.self) private var store
    let records: [ServiceRecord]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Service")
                .font(.title3.weight(.bold))
                .padding(.top, 8)
            Card(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(Array(records.enumerated()), id: \.element.id) { index, record in
                        if index > 0 { Divider().padding(.leading, 62) }
                        ServiceRow(record: record)
                            .contextMenu {
                                Button("Delete", systemImage: "trash", role: .destructive) { store.delete(record) }
                            }
                    }
                }
            }
        }
    }
}

struct ServiceRow: View {
    let record: ServiceRecord

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "wrench.and.screwdriver.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(Color.gray.gradient, in: .rect(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(record.items.isEmpty ? "Service" : record.items.joined(separator: ", "))
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)
                Text([record.date.formatted(.dateTime.month(.abbreviated).day().year()),
                      record.odometer.map { Fmt.miles($0) + " mi" } ?? "",
                      record.location].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(Fmt.money(record.cost)).font(Theme.number(15, .semibold)).monospacedDigit()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}
