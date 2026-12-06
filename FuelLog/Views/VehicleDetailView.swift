import SwiftUI
import Charts
import FuelLogCore

struct VehicleDetailView: View {
    @Environment(LogStore.self) private var store
    let vehicle: Vehicle
    @State private var editingEntry: FuelEntry?
    @State private var editingVehicle: Vehicle?

    var body: some View {
        let entries = store.fuelEntries(for: vehicle.id)
        let tanks = Economy.tanks(entries)
        let summary = Economy.summary(entries, tanks: tanks)
        let services = store.services(for: vehicle.id)

        List {
            Section {
                SummaryGrid(summary: summary)
                    .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
            }

            if tanks.count >= 2 {
                Section("MPG per Tank") {
                    MPGChart(entries: entries, tanks: tanks)
                        .frame(height: 220)
                        .padding(.vertical, 8)
                }
            }

            Section("Fill-ups") {
                if entries.isEmpty {
                    Text("No fill-ups yet.").foregroundStyle(.secondary)
                }
                ForEach(entries) { entry in
                    Button { editingEntry = entry } label: {
                        FillUpRow(entry: entry, tank: tanks[entry.id])
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("Delete", systemImage: "trash", role: .destructive) { store.delete(entry) }
                    }
                }
                .onDelete { offsets in
                    for i in offsets { store.delete(entries[i]) }
                }
            }

            if !services.isEmpty {
                Section("Service") {
                    ForEach(services) { ServiceRow(record: $0) }
                        .onDelete { offsets in
                            for i in offsets { store.delete(services[i]) }
                        }
                }
            }
        }
        .navigationTitle(vehicle.displayName)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add Fill-up", systemImage: "fuelpump") {
                    let last = entries.first
                    editingEntry = FuelEntry(vehicleID: vehicle.id, odometer: last?.odometer ?? 0,
                                             pricePerGallon: last?.pricePerGallon, octane: last?.octane,
                                             paymentType: last?.paymentType ?? "")
                }
            }
            ToolbarItem {
                Button("Edit Vehicle", systemImage: "pencil") { editingVehicle = vehicle }
            }
        }
        .sheet(item: $editingEntry) { entry in
            FillUpForm(entry: entry, isNew: !entries.contains { $0.id == entry.id })
        }
        .sheet(item: $editingVehicle) { VehicleForm(vehicle: $0, isNew: false) }
    }
}

struct SummaryGrid: View {
    let summary: EconomySummary

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
            StatTile(title: "Real MPG", value: Fmt.mpg(summary.averageMPG),
                     detail: "\(summary.tanks) tanks measured")
            StatTile(title: "Dashboard MPG", value: Fmt.mpg(summary.dashboardAverageMPG),
                     detail: dashboardDetail, detailColor: Fmt.errorColor(summary.dashboardErrorPercent))
            StatTile(title: "Best / Worst", value: "\(Fmt.mpg(summary.bestMPG)) / \(Fmt.mpg(summary.worstMPG))",
                     detail: "mpg")
            StatTile(title: "Distance", value: Fmt.miles(summary.distanceLogged), detail: "miles logged")
            StatTile(title: "Fuel Spend", value: Fmt.money(summary.totalCost),
                     detail: "\(Fmt.gallons(summary.totalGallons.rounded())) gal")
            StatTile(title: "Cost per Mile", value: Fmt.money(summary.costPerMile), detail: "fuel only")
        }
    }

    private var dashboardDetail: String {
        guard summary.dashboardTanks > 0, let pct = summary.dashboardErrorPercent,
              let real = summary.realMPGForDashboardTanks else { return "No readings yet" }
        return "\(Fmt.percent(pct)) vs \(Fmt.mpg(real)) real · \(summary.dashboardTanks) \(summary.dashboardTanks == 1 ? "tank" : "tanks")"
    }
}

struct StatTile: View {
    let title: String
    let value: String
    let detail: String
    var detailColor: Color = .secondary

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title2.weight(.semibold)).monospacedDigit()
            Text(detail).font(.caption2).foregroundStyle(detailColor).lineLimit(2, reservesSpace: true)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(12)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
    }
}

struct MPGChart: View {
    let entries: [FuelEntry]
    let tanks: [UUID: TankResult]

    private struct Point: Identifiable {
        let id = UUID()
        let date: Date
        let mpg: Double
        let series: String
    }

    var body: some View {
        let points = entries.flatMap { e -> [Point] in
            guard let t = tanks[e.id] else { return [] }
            var p = [Point(date: e.date, mpg: t.mpg, series: "Real")]
            if let d = t.dashboardMPG { p.append(Point(date: e.date, mpg: d, series: "Dashboard")) }
            return p
        }
        Chart(points) { p in
            if p.series == "Real" {
                LineMark(x: .value("Date", p.date), y: .value("MPG", p.mpg))
                    .foregroundStyle(by: .value("Series", p.series))
                    .interpolationMethod(.monotone)
            }
            PointMark(x: .value("Date", p.date), y: .value("MPG", p.mpg))
                .foregroundStyle(by: .value("Series", p.series))
                .symbolSize(p.series == "Real" ? 20 : 40)
        }
        .chartForegroundStyleScale(["Real": Color.accentColor, "Dashboard": Color.orange])
        .chartYScale(domain: .automatic(includesZero: false))
    }
}

struct FillUpRow: View {
    let entry: FuelEntry
    let tank: TankResult?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(entry.date, format: .dateTime.month(.abbreviated).day().year())
                    if entry.fill == .partial { Tag("Partial") }
                    if entry.missedPrevious { Tag("Missed previous") }
                }
                Text("\(Fmt.gallons(entry.gallons)) gal · \(Fmt.price(entry.pricePerGallon))/gal · \(Fmt.money(entry.cost))")
                    .font(.caption).foregroundStyle(.secondary)
                Text([Fmt.miles(entry.odometer) + " mi", entry.station].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(tank.map { Fmt.mpg($0.mpg) } ?? "—")
                    .font(.title3.weight(.semibold)).monospacedDigit()
                if let dash = entry.dashboardMPG {
                    Text("Dash \(Fmt.mpg(dash)) \(tank?.dashboardErrorPercent.map { "(\(Fmt.percent($0)))" } ?? "")")
                        .font(.caption)
                        .foregroundStyle(Fmt.errorColor(tank?.dashboardErrorPercent))
                }
            }
        }
        .contentShape(.rect)
    }
}

struct Tag: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.caption2)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(.quaternary, in: .capsule)
    }
}

struct ServiceRow: View {
    let record: ServiceRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(record.date, format: .dateTime.month(.abbreviated).day().year())
                Spacer()
                Text(Fmt.money(record.cost)).monospacedDigit()
            }
            Text(record.items.isEmpty ? "Service" : record.items.joined(separator: ", "))
                .font(.caption).foregroundStyle(.secondary)
            if let odo = record.odometer {
                Text([Fmt.miles(odo) + " mi", record.location].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
