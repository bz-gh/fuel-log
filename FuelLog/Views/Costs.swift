import SwiftUI
import FuelLogCore

enum ExpenseStyle {
    static func symbol(_ c: Expense.Category) -> String {
        switch c {
        case .insurance: "shield.lefthalf.filled"
        case .registration: "doc.text.fill"
        case .payment: "building.columns.fill"
        case .parking: "parkingsign"
        case .tolls: "road.lanes"
        case .carWash: "sparkles"
        case .tickets: "exclamationmark.octagon.fill"
        case .accessories: "bag.fill"
        case .other: "dollarsign"
        }
    }

    static func color(_ c: Expense.Category) -> Color {
        switch c {
        case .insurance: .indigo
        case .registration: .blue
        case .payment: .purple
        case .parking: .cyan
        case .tolls: .mint
        case .carWash: .teal
        case .tickets: .red
        case .accessories: .pink
        case .other: .gray
        }
    }

    /// Colours for the cost breakdown, by slice title.
    static func color(slice title: String) -> Color {
        switch title {
        case "Fuel": .orange
        case "Maintenance": .brown
        default: Expense.Category.allCases.first { $0.title == title }.map(color) ?? .gray
        }
    }
}

/// What this car really costs: fuel, maintenance and everything else, per month and per mile.
struct CostCard: View {
    @Environment(LogStore.self) private var store
    let vehicle: Vehicle
    let tint: Color
    let onAdd: () -> Void
    let onSelect: (Expense) -> Void
    @State private var showingAll = false

    var body: some View {
        let cost = store.ownershipCost(for: vehicle.id)
        let expenses = store.expenses(for: vehicle.id)
        Card {
            VStack(alignment: .leading, spacing: 14) {
                CardHeader(title: "Cost of Ownership", symbol: "chart.pie.fill") {
                    Button(action: onAdd) {
                        Label("Add Expense", systemImage: "plus.circle.fill").font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                }

                if cost.total > 0 {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(money(cost.total)).font(Theme.number(34)).monospacedDigit()
                        if let since = cost.since {
                            Text("since \(since.formatted(.dateTime.month(.abbreviated).year()))")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    HStack(spacing: 10) {
                        if let m = cost.perMonth { tile(money(m), "a month") }
                        if let mile = cost.perMile { tile(Fmt.perDistance(mile), "a \(Fmt.units.distance == .kilometers ? "kilometer" : "mile")") }
                        if let d = cost.depreciation { tile(money(abs(d)), d >= 0 ? "value lost" : "value gained") }
                    }
                    breakdown(cost)
                }

                if expenses.isEmpty {
                    Text("Add insurance, registration, loan payments, parking and tolls to see what this car really costs, not just fuel.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    let shown = showingAll ? expenses : Array(expenses.prefix(4))
                    VStack(spacing: 0) {
                        ForEach(Array(shown.enumerated()), id: \.element.id) { index, expense in
                            if index > 0 { Divider().padding(.leading, 46) }
                            Button { onSelect(expense) } label: { ExpenseRow(expense: expense, until: cost.until) }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button("Edit", systemImage: "pencil") { onSelect(expense) }
                                    Button("Delete", systemImage: "trash", role: .destructive) { store.delete(expense) }
                                }
                        }
                        if expenses.count > 4 {
                            Button(showingAll ? "Show Fewer" : "Show All \(expenses.count)") { withAnimation { showingAll.toggle() } }
                                .font(.subheadline.weight(.semibold))
                                .buttonStyle(.borderless)
                                .padding(.top, 8)
                        }
                    }
                }
            }
        }
    }

    private func tile(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(Theme.number(17, .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.primary.opacity(0.04), in: .rect(cornerRadius: 12, style: .continuous))
    }

    /// One bar split by category, with a legend.
    private func breakdown(_ cost: OwnershipCost) -> some View {
        let slices = cost.slices + (cost.depreciation.map { $0 > 0 ? [OwnershipCost.Slice(title: "Value lost", amount: $0)] : [] } ?? [])
        let total = slices.reduce(0) { $0 + $1.amount }
        return VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                let usable = geo.size.width - CGFloat(slices.count - 1) * 2
                HStack(spacing: 2) {
                    ForEach(slices) { s in
                        let width: CGFloat = max(2, usable * CGFloat(s.amount / total))
                        Rectangle()
                            .fill(color(s.title).gradient)
                            .frame(width: width)
                    }
                }
            }
            .frame(height: 12)
            .clipShape(.capsule)
            FlowLayout(spacing: 10) {
                ForEach(slices) { s in
                    HStack(spacing: 5) {
                        Circle().fill(color(s.title)).frame(width: 8, height: 8)
                        Text(s.title).foregroundStyle(.secondary)
                        Text(money(s.amount)).monospacedDigit()
                    }
                    .font(.caption)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func color(_ title: String) -> Color { title == "Value lost" ? .gray : ExpenseStyle.color(slice: title) }

    private func money(_ v: Double) -> String { v.formatted(Fmt.currencyStyle.precision(.fractionLength(0))) }
}

struct ExpenseRow: View {
    let expense: Expense
    /// Stop counting here (the sale date for a sold car), matching the cost card.
    var until: Date = .now

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: ExpenseStyle.symbol(expense.category))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(ExpenseStyle.color(expense.category).gradient, in: .rect(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(expense.displayTitle).font(.subheadline.weight(.medium)).lineLimit(1)
                    if expense.repeats != .never { Pill(expense.repeats.title) }
                }
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(Fmt.money(expense.amount)).font(Theme.number(15, .semibold)).monospacedDigit()
        }
        .padding(.vertical, 8)
        .contentShape(.rect)
    }

    private var subtitle: String {
        let start = expense.date.formatted(.dateTime.month(.abbreviated).day().year())
        guard expense.repeats != .never else { return start }
        let so = Fmt.money(expense.total(until: until))
        if let end = expense.endDate { return "\(start) – \(end.formatted(.dateTime.month(.abbreviated).year())) · \(so) total" }
        return "Since \(start) · \(so) so far"
    }
}

struct ExpenseForm: View {
    @Environment(LogStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var expense: Expense
    @State private var amount: Double?
    @State private var confirmingDelete = false
    let isNew: Bool

    init(expense: Expense, isNew: Bool) {
        _expense = State(initialValue: expense)
        _amount = State(initialValue: isNew ? nil : expense.amount)
        self.isNew = isNew
    }

    private var tint: Color { store.vehicle(expense.vehicleID).map(Theme.color(for:)) ?? Theme.accent }

    var body: some View {
        NavigationStack {
            Form {
                Section("What for") {
                    FlowLayout(spacing: 8) {
                        ForEach(Expense.Category.allCases, id: \.self) { c in
                            let on = expense.category == c
                            Button {
                                expense.category = c
                                // Insurance and loans are usually monthly, registration yearly.
                                if isNew, expense.repeats == .never || on == false {
                                    switch c {
                                    case .insurance, .payment: expense.repeats = .monthly
                                    case .registration: expense.repeats = .yearly
                                    default: expense.repeats = .never
                                    }
                                }
                            } label: {
                                Label(c.title, systemImage: ExpenseStyle.symbol(c))
                                    .font(.subheadline.weight(.medium))
                                    .labelStyle(.titleAndIcon)
                                    .lineLimit(1)
                                    .fixedSize()
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .foregroundStyle(on ? .white : .primary)
                                    .background(on ? AnyShapeStyle(ExpenseStyle.color(c).gradient)
                                                   : AnyShapeStyle(Color.secondary.opacity(0.12)), in: .capsule)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    NumberField("Amount", symbol: Fmt.currencySymbolImage, value: $amount, format: .number, prompt: Text("0.00"), prefix: Fmt.currencySign)
                        .decimalKeyboard()
                    Picker(selection: $expense.repeats) {
                        ForEach(Expense.Repeat.allCases, id: \.self) { Text($0.title).tag($0) }
                    } label: {
                        Label("Repeats", systemImage: "repeat")
                    }
                    DatePicker(selection: $expense.date, displayedComponents: .date) {
                        Label(expense.repeats == .never ? "Date" : "First charge", systemImage: "calendar")
                    }
                    if expense.repeats != .never {
                        OptionalDateRow("Ended", symbol: "calendar.badge.minus", date: $expense.endDate)
                    }
                    TextField("Notes", text: $expense.notes, prompt: Text("e.g. Geico, E-ZPass, airport parking"), axis: .vertical)
                } footer: {
                    if expense.repeats != .never, let a = amount, a > 0 {
                        Text("Counted every \(expense.repeats == .monthly ? "month" : "year") from the first charge until today"
                             + (expense.endDate == nil ? ". Add an end date if it stops." : " or the end date."))
                    }
                }

                if !isNew {
                    Section {
                        Button("Delete Expense", role: .destructive) { confirmingDelete = true }
                    }
                }
            }
            .formStyle(.grouped)
            .keyboardDoneButton()
            .navigationTitle(isNew ? "New Expense" : "Edit Expense")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        expense.amount = amount ?? 0
                        if expense.repeats == .never { expense.endDate = nil }
                        expense.notes = expense.notes.trimmingCharacters(in: .whitespacesAndNewlines)
                        store.save(expense)
                        dismiss()
                    }
                    .disabled((amount ?? 0) <= 0)
                }
            }
            .confirmationDialog("Delete this expense?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    store.delete(expense)
                    dismiss()
                }
            }
        }
        .tint(tint)
        .sheetFrame()
    }
}
