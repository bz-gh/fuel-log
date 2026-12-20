import SwiftUI
import Charts
import FuelLogCore

struct VehicleDetailView: View {
    @Environment(LogStore.self) private var store
    let vehicle: Vehicle
    @State private var editingEntry: FuelEntry?
    @State private var editingVehicle: Vehicle?
    @State private var editingService: ServiceRecord?
    @State private var editingReminder: ServiceReminder?
    @State private var editingEvent: VehicleEvent?
    @State private var editingExpense: Expense?
    @State private var checkingRecalls = false
    /// Width of the page itself: on an open iPhone Duo or a narrow iPad window the detail column
    /// can be regular size class yet too narrow for two cards side by side.
    /// Nil until measured; until then assume a regular-width page has room, so iPad and Mac don't jump.
    @State private var pageWidth: CGFloat?
    @State private var selecting = false
    @State private var pickedFuel: Set<UUID> = []
    @State private var pickedService: Set<UUID> = []
    @State private var confirmingDelete = false
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var isWide: Bool { sizeClass == .regular }
    #else
    private let isWide = true
    #endif

    @Environment(AppCommands.self) private var commands

    var body: some View {
        let entries = store.fuelEntries(for: vehicle.id)
        let tanks = Economy.tanks(entries)
        let summary = Economy.summary(entries, tanks: tanks)
        let services = store.services(for: vehicle.id)
        let tint = Theme.color(for: vehicle)

        ScrollView {
            LazyVStack(spacing: 16) {
                if !selecting {
                HeroCard(vehicle: vehicle, summary: summary, tint: tint)

                if isWide && (pageWidth ?? 1000) >= 620 {
                    HStack(alignment: .top, spacing: 16) {
                        DashboardCard(summary: summary).frame(maxHeight: .infinity, alignment: .top)
                        RangeCard(summary: summary, entries: entries).frame(maxHeight: .infinity, alignment: .top)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                } else {
                    DashboardCard(summary: summary)
                    RangeCard(summary: summary, entries: entries)
                }

                DetailsCard(vehicle: vehicle, tint: tint) { editingVehicle = vehicle }

                if tanks.count >= 2 {
                    TrendCard(entries: entries, tanks: tanks, average: summary.averageMPG, tint: tint)
                }

                if vehicle.status != .sold || !store.reminders(for: vehicle.id).isEmpty {
                    RemindersCard(vehicle: vehicle, tint: tint,
                                  onEdit: { editingReminder = $0 },
                                  onLog: { editingService = ServiceRecord(vehicleID: vehicle.id, items: [$0]) })
                }

                }

                MaintenanceSection(records: services, currentOdometer: currentOdometer(entries, services), tint: tint,
                                   selection: selecting ? $pickedService : nil,
                                   onSelect: { editingService = $0 },
                                   onAdd: { editingService = ServiceRecord(vehicleID: vehicle.id) })


                if !selecting {
                    CostCard(vehicle: vehicle, tint: tint,
                             onAdd: { editingExpense = Expense(vehicleID: vehicle.id) },
                             onSelect: { editingExpense = $0 })

                    TimelineCard(vehicle: vehicle, tint: tint,
                                 onAdd: { editingEvent = VehicleEvent(vehicleID: vehicle.id, kind: .other) },
                                 onSelect: { editingEvent = $0 })
                }

                FillUpList(entries: entries, tanks: tanks, average: summary.averageMPG, tint: tint,
                           selection: selecting ? $pickedFuel : nil) {
                    editingEntry = $0
                }
            }
            .padding()
            .frame(maxWidth: 860)
            .frame(maxWidth: .infinity)
            #if os(iOS)
            .padding(.bottom, isWide ? 0 : 72)
            #endif
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { pageWidth = $0 }
        .background(Theme.background)
        .navigationTitle(selecting ? "Select Records" : vehicle.displayName)
        .safeAreaInset(edge: .bottom) {
            if selecting {
                let total = entries.count + services.count
                SelectionBar(count: pickedFuel.count + pickedService.count, total: total,
                             noun: ("record", "records"),
                             onSelectAll: {
                                 if pickedFuel.count + pickedService.count == total {
                                     pickedFuel = []; pickedService = []
                                 } else {
                                     pickedFuel = Set(entries.map(\.id)); pickedService = Set(services.map(\.id))
                                 }
                             },
                             onDelete: { confirmingDelete = true })
                .confirmationDialog(deleteTitle, isPresented: $confirmingDelete, titleVisibility: .visible) {
                    Button("Delete", role: .destructive) {
                        store.deleteRecords(fuel: pickedFuel, services: pickedService)
                        endSelecting()
                    }
                } message: {
                    Text("This deletes them on all your devices and can't be undone.")
                }
            }
        }
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            if !isWide && !selecting {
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
            if selecting {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { endSelecting() }
                }
            } else {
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
                Menu {
                    Button("Edit Vehicle…", systemImage: "slider.horizontal.3") { editingVehicle = vehicle }
                    Button("Add Event…", systemImage: "calendar.badge.plus") {
                        editingEvent = VehicleEvent(vehicleID: vehicle.id, kind: .other)
                    }
                    Button("Check for Recalls…", systemImage: "exclamationmark.triangle") { checkingRecalls = true }
                    Button("Add Expense…", systemImage: "dollarsign.circle") {
                        editingExpense = Expense(vehicleID: vehicle.id)
                    }
                    Button("Select Records…", systemImage: "checkmark.circle") { selecting = true }
                        .disabled(entries.isEmpty && services.isEmpty)
                } label: {
                    Label("Vehicle Options", systemImage: "ellipsis")
                }
            }
            }
        }
        .onChange(of: vehicle.id) { _, _ in endSelecting() }
        .sheet(item: $editingEntry) { entry in
            FillUpForm(entry: entry, isNew: !entries.contains { $0.id == entry.id })
        }
        .sheet(item: $editingVehicle) { VehicleForm(vehicle: $0, isNew: false) }
        .onChange(of: commands.request) { _, request in
            switch request?.kind {
            case .logFillUp: addFillUp(after: entries.first)
            case .logService: editingService = ServiceRecord(vehicleID: vehicle.id)
            default: break
            }
        }
        .tint(tint)
        .sheet(item: $editingReminder) { reminder in
            ReminderForm(reminder: reminder, isNew: !store.reminders.contains { $0.id == reminder.id })
        }
        .sheet(item: $editingEvent) { event in
            EventForm(event: event, isNew: !store.events.contains { $0.id == event.id })
        }
        .sheet(isPresented: $checkingRecalls) { RecallsView(vehicle: vehicle) }
        .sheet(item: $editingExpense) { expense in
            ExpenseForm(expense: expense, isNew: !store.expenses.contains { $0.id == expense.id })
        }
        .sheet(item: $editingService) { record in
            ServiceForm(record: record, isNew: !services.contains { $0.id == record.id })
        }
    }

    private var deleteTitle: String {
        var parts: [String] = []
        if !pickedFuel.isEmpty { parts.append("\(pickedFuel.count) fill-up\(pickedFuel.count == 1 ? "" : "s")") }
        if !pickedService.isEmpty { parts.append("\(pickedService.count) service record\(pickedService.count == 1 ? "" : "s")") }
        return "Delete \(parts.joined(separator: " and "))?"
    }

    private func endSelecting() {
        selecting = false
        pickedFuel = []
        pickedService = []
    }

    private func currentOdometer(_ entries: [FuelEntry], _ services: [ServiceRecord]) -> Double? {
        (entries.map(\.odometer) + services.compactMap(\.odometer)).max()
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
                    Label("Best \(Fmt.economy(best))", systemImage: "trophy.fill")
                        .font(.caption.weight(.semibold))
                        .opacity(0.9)
                }
            }

            if vehicle.photoID != nil { Spacer(minLength: 120) }

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Fmt.economy(summary.averageMPG))
                        .font(Theme.number(64))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text(Fmt.economyUnit).font(Theme.number(20, .semibold)).opacity(0.85)
                }
                Text(summary.tanks == 0
                     ? "Log two full tanks to see real \(Fmt.economyUnit)"
                     : "Real average over \(summary.tanks) \(summary.tanks == 1 ? "tank" : "tanks")")
                    .font(.subheadline)
                    .opacity(0.85)
            }

            HStack(spacing: 0) {
                metric(Fmt.distance(summary.distanceLogged), Fmt.units.distanceName)
                divider
                metric(Fmt.money(summary.totalCost), "fuel spend")
                divider
                metric(costPerDistance, "per \(Fmt.units.distance == .kilometers ? "km" : "mile")")
            }
            .padding(.vertical, 12)
            .background(.white.opacity(vehicle.photoID == nil ? 0.14 : 0.18), in: .rect(cornerRadius: 14, style: .continuous))
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(minHeight: vehicle.photoID == nil ? nil : 360, alignment: .bottom)
        .background {
            ZStack(alignment: .topTrailing) {
                Rectangle().fill(Theme.panel(tint))
                if let photo = vehicle.photoID {
                    VehiclePhoto(photoID: photo, maxPixel: 1800)
                    // Darken the bottom so the numbers stay readable over any photo.
                    LinearGradient(stops: [.init(color: .black.opacity(0.25), location: 0),
                                           .init(color: .clear, location: 0.25),
                                           .init(color: .black.opacity(0.35), location: 0.5),
                                           .init(color: .black.opacity(0.75), location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                } else {
                    Image(systemName: "fuelpump.fill")
                        .font(.system(size: 150))
                        .foregroundStyle(.white.opacity(0.08))
                        .rotationEffect(.degrees(-12))
                        .offset(x: 30, y: 10)
                }
            }
        }
        .clipShape(.rect(cornerRadius: 26, style: .continuous))
        .accessibilityElement(children: .combine)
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

    private var costPerDistance: String {
        guard let perMile = summary.costPerMile else { return "—" }
        let shown = Fmt.units.cost(fromPerMile: perMile)
        if Fmt.units.currency == "USD" { return (shown * 100).formatted(.number.precision(.fractionLength(1))) + "¢" }
        return shown.formatted(Fmt.currencyStyle.precision(.fractionLength(2...3)))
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
                        Pill(Fmt.dashboardPercent(pct), tint: Fmt.errorColor(pct))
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
        let amount = abs(pct).formatted(.number.precision(.fractionLength(1)))
        return pct > 0
            ? "Your trip computer is \(amount)% optimistic."
            : "Your trip computer is \(amount)% pessimistic."
    }

    private func bar(_ label: String, _ value: Double, _ top: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text(Fmt.economy(value)).font(Theme.number(15, .semibold)).monospacedDigit()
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
                        stat("Best tank", Fmt.economy(summary.bestMPG), "arrow.up.circle.fill", .green)
                        stat("Worst tank", Fmt.economy(summary.worstMPG), "arrow.down.circle.fill", .orange)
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
        let pad = max(((values.max() ?? 40) - (values.min() ?? 0)) * 0.15, 0.5)
        let lo = max(0, ((values.min() ?? 0) - pad).rounded(.down))
        let hi = ((values.max() ?? 40) + pad).rounded(.up)
        let picked = selected.flatMap { date in points.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) } }

        Card {
            VStack(alignment: .leading, spacing: 14) {
                CardHeader(title: "\(Fmt.economyUnit) per Tank", symbol: "chart.xyaxis.line") {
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
                        RuleMark(y: .value("Average", Fmt.units.economy(fromMPG: average)))
                            .foregroundStyle(.secondary.opacity(0.6))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                            .annotation(position: .top, alignment: .leading) {
                                Text("avg \(Fmt.economy(average))").font(.caption2).foregroundStyle(.secondary)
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
        // Plotted in the chosen unit.
        let units = Fmt.units
        let all = entries.compactMap { e in
            tanks[e.id].map { Point(date: e.date, mpg: units.economy(fromMPG: $0.mpg),
                                    dashboard: $0.dashboardMPG.map(units.economy(fromMPG:))) }
        }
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
            Text("\(shown(p.mpg)) \(Fmt.economyUnit)").font(Theme.number(15, .semibold))
            if let d = p.dashboard {
                Text("Dash \(shown(d))").font(.caption2).foregroundStyle(Theme.dashboard)
            }
        }
        .padding(8)
        .background(.regularMaterial, in: .rect(cornerRadius: 10))
    }

    /// Chart points are already in the chosen unit.
    private func shown(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(1))) }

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
    /// Set in select mode: rows toggle membership instead of opening.
    var selection: Binding<Set<UUID>>?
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
                    if let selection {
                        let ids = Set(group.entries.map(\.id))
                        let all = ids.isSubset(of: selection.wrappedValue)
                        Button(all ? "Deselect \(String(group.year))" : "Select \(String(group.year))") {
                            if all { selection.wrappedValue.subtract(ids) } else { selection.wrappedValue.formUnion(ids) }
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(tint)
                    } else {
                        Text("\(group.entries.count) · \(Fmt.money(group.entries.compactMap(\.cost).reduce(0, +)))")
                    }
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
                .padding(.top, 6)

                Card(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(group.entries.enumerated()), id: \.element.id) { index, entry in
                            if index > 0 { Divider().padding(.leading, selection == nil ? 68 : 100) }
                            Button {
                                if let selection { selection.wrappedValue.toggle(entry.id) } else { onSelect(entry) }
                            } label: {
                                HStack(spacing: 0) {
                                    if let selection {
                                        SelectionMark(isOn: selection.wrappedValue.contains(entry.id)).padding(.leading, 14)
                                    }
                                    FillUpRow(entry: entry, tank: tanks[entry.id], average: average, tint: tint)
                                }
                                .contentShape(.rect)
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
    @Environment(LogStore.self) private var store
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
                    Text(entry.station.isEmpty ? "\(Fmt.distance(entry.odometer)) \(Fmt.distanceUnit)" : entry.station)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                    if !entry.station.isEmpty { StationBadge(name: entry.station, size: 20) }
                    if let driver = store.driver(entry.driverID) { DriverAvatar(driver: driver, size: 18) }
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
                    Text(Fmt.economy(tank.mpg)).font(Theme.number(18, .semibold)).monospacedDigit()
                    if let dash = entry.dashboardMPG {
                        Text("Dash \(Fmt.economy(dash))")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Theme.dashboard)
                    } else if let average {
                        trend(tank.mpg, average)
                    }
                } else {
                    Text("—").font(Theme.number(18, .semibold)).foregroundStyle(.tertiary)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var details: String {
        var parts = ["\(Fmt.volume(entry.gallons)) \(Fmt.volumeUnit)"]
        if let p = entry.pricePerGallon, p > 0 { parts.append(Fmt.price(p)) }
        if let c = entry.cost, c > 0 { parts.append(Fmt.money(c)) }
        return parts.joined(separator: " · ")
    }

    /// How this tank compares with the average: green when better. The arrow follows the shown
    /// number, so in L/100 km a better tank points down.
    private func trend(_ mpg: Double, _ average: Double) -> some View {
        let better = mpg >= average
        let shown = Fmt.units.economy(fromMPG: mpg) - Fmt.units.economy(fromMPG: average)
        return Label(abs(shown).formatted(.number.precision(.fractionLength(1))), systemImage: shown >= 0 ? "arrow.up" : "arrow.down")
            .labelStyle(.titleAndIcon)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(better ? .green : .orange)
    }
}

// MARK: - Maintenance

struct MaintenanceSection: View {
    @Environment(LogStore.self) private var store
    let records: [ServiceRecord]
    let currentOdometer: Double?
    let tint: Color
    /// Set in select mode: rows toggle membership instead of opening.
    var selection: Binding<Set<UUID>>?
    let onSelect: (ServiceRecord) -> Void
    let onAdd: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Maintenance").font(.title3.weight(.bold))
                if !records.isEmpty {
                    Text("\(records.count) · \(Fmt.money(records.compactMap(\.cost).reduce(0, +)))")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let selection {
                    let ids = Set(records.map(\.id))
                    let all = !ids.isEmpty && ids.isSubset(of: selection.wrappedValue)
                    Button(all ? "Deselect All" : "Select All") {
                        if all { selection.wrappedValue.subtract(ids) } else { selection.wrappedValue.formUnion(ids) }
                    }
                    .buttonStyle(.borderless)
                    .font(.footnote.weight(.semibold))
                    .disabled(ids.isEmpty)
                } else {
                    Button(action: onAdd) {
                        Label("Log Service", systemImage: "wrench.and.screwdriver.fill")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .tint(tint)
                }
            }
            .padding(.top, 8)

            if records.isEmpty && selection != nil {
                Card {
                    Text("No service records.").foregroundStyle(.secondary)
                }
            } else if records.isEmpty {
                Card {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "wrench.and.screwdriver.fill")
                            .font(.title2)
                            .foregroundStyle(tint.gradient)
                        Text("Log oil changes, tire rotations and repairs to keep this car's full history in one place.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            } else {
                if selection == nil {
                    let last = Array(LastService.latest(in: records).prefix(4))
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 10)], spacing: 10) {
                        ForEach(last, id: \.item) { LastDoneTile(last: $0, currentOdometer: currentOdometer, tint: tint) }
                    }
                }

                Card(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(records.enumerated()), id: \.element.id) { index, record in
                            if index > 0 { Divider().padding(.leading, selection == nil ? 62 : 94) }
                            Button {
                                if let selection { selection.wrappedValue.toggle(record.id) } else { onSelect(record) }
                            } label: {
                                HStack(spacing: 0) {
                                    if let selection {
                                        SelectionMark(isOn: selection.wrappedValue.contains(record.id)).padding(.leading, 14)
                                    }
                                    ServiceRow(record: record)
                                }
                                .contentShape(.rect)
                            }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button("Edit", systemImage: "pencil") { onSelect(record) }
                                    Button("Delete", systemImage: "trash", role: .destructive) { store.delete(record) }
                                }
                        }
                    }
                }
            }
        }
    }
}

/// "Engine Oil — 4,812 mi ago", for one kind of service.
struct LastDoneTile: View {
    let last: LastService
    let currentOdometer: Double?
    let tint: Color

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: ServiceRow.symbol(for: [last.item]))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 30, height: 30)
                .background(tint.opacity(0.14), in: .rect(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(last.item).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(sinceText).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(Theme.card, in: .rect(cornerRadius: 14, style: .continuous))
    }

    private var sinceText: String {
        if Calendar.current.isDateInToday(last.date) { return "Today" }
        let when = last.date.formatted(.relative(presentation: .named, unitsStyle: .abbreviated))
        if let odo = last.odometer, let now = currentOdometer, now > odo {
            return "\(Fmt.distance(now - odo)) \(Fmt.distanceUnit) · \(when)"
        }
        return when
    }
}

struct ServiceRow: View {
    let record: ServiceRecord

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: Self.symbol(for: record.items))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(Color.gray.gradient, in: .rect(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(record.items.isEmpty ? (record.notes.isEmpty ? "Service" : record.notes) : record.items.joined(separator: ", "))
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)
                HStack(spacing: 4) {
                    Text([record.date.formatted(.dateTime.month(.abbreviated).day().year()),
                          record.odometer.map { Fmt.distance($0) + " " + Fmt.distanceUnit } ?? "",
                          record.location].filter { !$0.isEmpty }.joined(separator: " · "))
                        .lineLimit(1)
                    if let n = record.photoIDs?.count, n > 0 {
                        Label("\(n)", systemImage: "paperclip").labelStyle(.titleAndIcon)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Text(record.cost.map { $0 > 0 ? Fmt.money($0) : "Free" } ?? "—")
                .font(Theme.number(15, .semibold))
                .monospacedDigit()
                .foregroundStyle(record.cost == 0 ? .green : .primary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(.rect)
    }

    /// Picks an icon from the first recognisable job.
    static func symbol(for items: [String]) -> String {
        for item in items.map({ $0.lowercased() }) {
            if item.contains("oil") { return "drop.fill" }
            if item.contains("tire") || item.contains("wheel") { return "tire" }
            if item.contains("brake") { return "exclamationmark.brakesignal" }
            if item.contains("battery") { return "minus.plus.batteryblock.fill" }
            if item.contains("filter") { return "aqi.medium" }
            if item.contains("wiper") || item.contains("windshield") { return "windshield.front.and.wiper" }
            if item.contains("inspection") { return "checkmark.seal.fill" }
            if item.contains("recall") { return "exclamationmark.triangle.fill" }
            if item.contains("wash") || item.contains("interior") { return "sparkles" }
            if item.contains("coolant") || item.contains("fluid") { return "thermometer.medium" }
        }
        return "wrench.and.screwdriver.fill"
    }
}

// MARK: - Details

struct DetailsCard: View {
    @Environment(LogStore.self) private var store
    let vehicle: Vehicle
    let tint: Color
    let onEdit: () -> Void

    var body: some View {
        let info = vehicle.info ?? VehicleInfo()
        let bought = store.event(.purchased, for: vehicle.id)
        let sold = store.event(.sold, for: vehicle.id)
        let empty = info.isEmpty && vehicle.vin == nil && vehicle.notes.isEmpty && bought == nil && sold == nil
        Card {
            VStack(alignment: .leading, spacing: 14) {
                CardHeader(title: "Vehicle Details", symbol: "info.circle") {
                    if !empty {
                        Button("Edit", action: onEdit)
                            .font(.subheadline.weight(.semibold))
                            .buttonStyle(.borderless)
                    }
                }

                if empty {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "list.bullet.clipboard.fill")
                            .font(.title2)
                            .foregroundStyle(tint.gradient)
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Keep your plate, VIN, insurance, tire size and oil specs here, ready when you need them.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Button("Add Details", action: onEdit)
                                .buttonStyle(.bordered)
                                .buttonBorderShape(.capsule)
                                .controlSize(.small)
                        }
                    }
                    cards(info)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 14, alignment: .top)],
                              alignment: .leading, spacing: 14) {
                        if info.hasRegistration { registration(info) }
                        if info.hasInsurance { insurance(info) }
                        cards(info)
                        if let vin = vehicle.vin {
                            DetailGroup(title: "VIN", symbol: "barcode") {
                                DetailRow(value: vin, mono: true, copyable: true)
                            }
                        }
                        if info.hasSpecs { specs(info) }
                        if bought != nil || sold != nil { ownership(bought: bought, sold: sold) }
                    }
                    if !vehicle.notes.isEmpty {
                        DetailGroup(title: "Notes", symbol: "note.text") {
                            Text(vehicle.notes)
                                .font(.callout)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
    }

    private func registration(_ info: VehicleInfo) -> some View {
        DetailGroup(title: "Registration", symbol: "doc.text.fill") {
            if let plate = info.licensePlate {
                HStack(spacing: 10) {
                    PlateView(plate: plate, region: info.plateRegion)
                    Spacer(minLength: 0)
                    CopyButton(text: plate)
                }
            } else if let region = info.plateRegion {
                DetailRow(label: "State", value: region)
            }
            if let date = info.registrationExpires {
                RenewalRow(label: "Expires", renewal: .init(kind: .registration, date: date))
            }
        }
    }

    private func insurance(_ info: VehicleInfo) -> some View {
        DetailGroup(title: "Insurance", symbol: "shield.lefthalf.filled") {
            if let company = info.insuranceCompany {
                Text(company).font(.headline)
            }
            if let policy = info.policyNumber {
                DetailRow(label: "Policy", value: policy, mono: true, copyable: true)
            }
            if let phone = info.insurancePhone {
                HStack {
                    DetailRow(label: "Claims", value: phone)
                    if let url = URL(string: "tel:" + phone.filter { $0.isNumber || $0 == "+" }) {
                        Link(destination: url) {
                            Label("Call", systemImage: "phone.fill").labelStyle(.iconOnly)
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.circle)
                        .controlSize(.small)
                    }
                }
            }
            if let date = info.insuranceRenews {
                RenewalRow(label: "Renews", renewal: .init(kind: .insurance, date: date))
            }
        }
    }

    /// Pictures of the insurance card and registration, to show when asked.
    private func cards(_ info: VehicleInfo) -> some View {
        DetailGroup(title: "Cards", symbol: "wallet.pass.fill") {
            CardPhotoPair(title: "Insurance card", photos: info.insuranceCard, tint: tint,
                          viewerTitle: "\(vehicle.name) Insurance") { jpeg, side in
                store.setCardPhoto(jpeg, vehicleID: vehicle.id, card: .insurance, side: side)
            }
            CardPhotoPair(title: "Registration", photos: info.registrationCard, sides: [.front], tint: tint,
                          viewerTitle: "\(vehicle.name) Registration") { jpeg, side in
                store.setCardPhoto(jpeg, vehicleID: vehicle.id, card: .registration, side: side)
            }
        }
    }

    private func specs(_ info: VehicleInfo) -> some View {
        DetailGroup(title: "Specs", symbol: "wrench.adjustable.fill") {
            if let tires = info.tireSize { DetailRow(label: "Tires", value: tires, mono: true, copyable: true) }
            if let pressure = pressureText(info) { DetailRow(label: "Pressure", value: pressure) }
            if let oil = [info.oilType, info.oilCapacity].compactMap({ $0 }).joined(separator: " · ").nilIfEmpty {
                DetailRow(label: "Oil", value: oil)
            }
            if let trim = info.trim { DetailRow(label: "Trim", value: trim) }
            if let engine = info.engine { DetailRow(label: "Engine", value: engine) }
            if let drive = info.drivetrain { DetailRow(label: "Drive", value: drive) }
            if let fuel = info.fuelGrade { DetailRow(label: "Fuel", value: fuel) }
            if let wipers = info.wiperSizes { DetailRow(label: "Wipers", value: wipers) }
            if let paint = info.paintColor { DetailRow(label: "Paint", value: paint) }
        }
    }

    /// Bought and sold, from the timeline: how long you've had it and what it cost you in value.
    private func ownership(bought: VehicleEvent?, sold: VehicleEvent?) -> some View {
        DetailGroup(title: "Ownership", symbol: "key.fill") {
            if let bought {
                DetailRow(label: "Bought", value: [bought.date.formatted(.dateTime.month(.abbreviated).day().year()),
                                                   bought.amount.map(money)].compactMap { $0 }.joined(separator: " · "))
            }
            if let sold {
                DetailRow(label: "Sold", value: [sold.date.formatted(.dateTime.month(.abbreviated).day().year()),
                                                 sold.amount.map(money)].compactMap { $0 }.joined(separator: " · "))
            }
            if let bought {
                DetailRow(label: sold == nil ? "Owned" : "Kept", value: ownedFor(since: bought.date, until: sold?.date ?? .now))
            }
            if let paid = bought?.amount, let got = sold?.amount, paid > 0 {
                let lost = paid - got
                DetailRow(label: lost >= 0 ? "Value lost" : "Value gained",
                          value: "\(money(abs(lost))) (\(Int((abs(lost) / paid * 100).rounded()))%)")
            }
        }
    }

    private func money(_ v: Double) -> String { v.formatted(Fmt.currencyStyle.precision(.fractionLength(0))) }

    private func pressureText(_ info: VehicleInfo) -> String? {
        switch (info.tirePressureFront, info.tirePressureRear) {
        case let (f?, r?) where f == r: "\(f) PSI"
        case let (f?, r?): "\(f) front · \(r) rear PSI"
        case let (f?, nil): "\(f) PSI front"
        case let (nil, r?): "\(r) PSI rear"
        default: nil
        }
    }

    /// "2 yr 9 mo", "5 mo", "3 days"
    private func ownedFor(since date: Date, until end: Date = .now) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date, to: end)
        let y = parts.year ?? 0, m = parts.month ?? 0
        if y > 0 { return m > 0 ? "\(y) yr \(m) mo" : "\(y) yr" }
        if m > 0 { return "\(m) mo" }
        let d = max(parts.day ?? 0, 0)
        return "\(d) day\(d == 1 ? "" : "s")"
    }
}

/// A titled block inside the Details card.
struct DetailGroup<Content: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.primary.opacity(0.04), in: .rect(cornerRadius: 14, style: .continuous))
    }
}

/// "Tires    285/40R22  [copy]"
struct DetailRow: View {
    var label: String?
    let value: String
    var mono = false
    var copyable = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let label {
                Text(label).font(.subheadline).foregroundStyle(.secondary)
                    .frame(minWidth: 64, alignment: .leading)
            }
            Text(value)
                .font(mono ? .body.monospaced().weight(.medium) : .body.weight(.medium))
                .textSelection(.enabled)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            if copyable { CopyButton(text: value) }
        }
    }
}

/// "Expires  Mar 3, 2027   [Due in 12 days]"
struct RenewalRow: View {
    let label: String
    let renewal: VehicleInfo.Renewal

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label).font(.subheadline).foregroundStyle(.secondary)
                .frame(minWidth: 64, alignment: .leading)
            Text(renewal.date.formatted(.dateTime.month(.abbreviated).day().year()))
                .font(.body.weight(.medium))
            Spacer(minLength: 0)
            RenewalPill(renewal: renewal)
        }
    }
}

struct RenewalPill: View {
    let renewal: VehicleInfo.Renewal

    var body: some View {
        let days = renewal.daysLeft()
        if days < 0 {
            Pill("Expired", symbol: "exclamationmark.triangle.fill", tint: .red)
        } else if days == 0 {
            Pill("Due today", tint: .red)
        } else if days <= 30 {
            Pill("Due in \(days) day\(days == 1 ? "" : "s")", tint: .orange)
        }
    }
}

/// The plate, drawn like a small license plate.
struct PlateView: View {
    let plate: String
    let region: String?

    var body: some View {
        VStack(spacing: 0) {
            if let region {
                Text(region.uppercased())
                    .font(.system(size: 9, weight: .heavy))
                    .tracking(1.5)
                    .foregroundStyle(.blue)
            }
            Text(plate)
                .font(.system(size: 22, weight: .bold, design: .monospaced))
                .foregroundStyle(.black)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 5)
        .background(.white, in: .rect(cornerRadius: 6, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(.black.opacity(0.35), lineWidth: 1.5)
        }
        .textSelection(.enabled)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("License plate \(plate)\(region.map { ", \($0)" } ?? "")")
    }
}

struct CopyButton: View {
    let text: String
    @State private var copied = false

    var body: some View {
        Button {
            #if os(iOS)
            UIPasteboard.general.string = text
            #else
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            #endif
            withAnimation { copied = true }
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                withAnimation { copied = false }
            }
        } label: {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(copied ? "Copied" : "Copy")
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

extension Set {
    mutating func toggle(_ member: Element) {
        if contains(member) { remove(member) } else { insert(member) }
    }
}
