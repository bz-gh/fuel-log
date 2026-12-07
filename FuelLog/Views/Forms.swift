import SwiftUI
import FuelLogCore

struct FillUpForm: View {
    @Environment(LogStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var entry: FuelEntry
    @State private var odometer: Double?
    @State private var gallons: Double?
    let isNew: Bool

    init(entry: FuelEntry, isNew: Bool) {
        _entry = State(initialValue: entry)
        _odometer = State(initialValue: isNew ? nil : entry.odometer)
        _gallons = State(initialValue: isNew ? nil : entry.gallons)
        self.isNew = isNew
    }

    private var lastOdometer: Double? {
        store.fuelEntries(for: entry.vehicleID).filter { $0.id != entry.id && $0.date < entry.date }.first?.odometer
    }

    private var draft: FuelEntry {
        var e = entry
        e.odometer = odometer ?? 0
        e.gallons = gallons ?? 0
        if e.totalCost == nil, let p = e.pricePerGallon { e.totalCost = (p * e.gallons * 100).rounded() / 100 }
        return e
    }

    /// MPG this fill-up would get, computed against the rest of the log.
    private var preview: TankResult? {
        guard (odometer ?? 0) > 0, (gallons ?? 0) > 0 else { return nil }
        let others = store.fuelEntries(for: entry.vehicleID).filter { $0.id != entry.id }
        return Economy.tanks(others + [draft])[entry.id]
    }

    private var isValid: Bool { (odometer ?? 0) > 0 && (gallons ?? 0) > 0 }

    private var tint: Color { store.vehicle(entry.vehicleID).map(Theme.color(for:)) ?? Theme.accent }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LiveMPGHeader(preview: preview, isPartial: entry.fill == .partial, tint: tint)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Rectangle().fill(tint.gradient))
                }

                Section("Fill-up") {
                    DatePicker(selection: $entry.date) { Label("Date", systemImage: "calendar") }
                    NumberField("Odometer", symbol: "road.lanes", value: $odometer, format: .number,
                                prompt: Text(lastOdometer.map { "Last \(Fmt.miles($0))" } ?? "Miles"))
                        .decimalKeyboard()
                    NumberField("Gallons", symbol: "drop.fill", value: $gallons, format: .number, prompt: Text("0.000"))
                        .decimalKeyboard()
                    NumberField("Price / gal", symbol: "dollarsign.circle", value: $entry.pricePerGallon, format: .number, prompt: Text("0.000"))
                        .decimalKeyboard()
                    NumberField("Total", symbol: "creditcard", value: $entry.totalCost, format: .number,
                                prompt: Text(draft.cost.map { Fmt.money($0) } ?? "$0.00"))
                        .decimalKeyboard()
                }

                Section {
                    Picker("Fill", selection: $entry.fill) {
                        Text("Full tank").tag(FuelEntry.Fill.full)
                        Text("Partial").tag(FuelEntry.Fill.partial)
                    }
                    .pickerStyle(.segmented)
                    .listRowSeparator(.hidden)
                    Toggle(isOn: $entry.missedPrevious) {
                        Label("Missed logging the last fill-up", systemImage: "exclamationmark.arrow.circlepath")
                    }
                }

                Section {
                    NumberField("Dashboard MPG", symbol: "gauge.with.needle", value: $entry.dashboardMPG,
                                format: .number, prompt: Text("Trip computer"))
                        .decimalKeyboard()
                } header: {
                    Text("Trip Computer")
                } footer: {
                    Text("Reset the trip computer at every full fill-up, then enter what it read for this tank before resetting it again.")
                }

                Section("Details") {
                    Picker(selection: $entry.octane) {
                        Text("—").tag(Int?.none)
                        ForEach([87, 89, 91, 93], id: \.self) { Text("\($0)").tag(Int?.some($0)) }
                    } label: { Label("Octane", systemImage: "flame") }
                    LabeledContent { TextField("Station", text: $entry.station, prompt: Text("Shell, Costco…")).multilineTextAlignment(.trailing).labelsHidden() } label: { Label("Station", systemImage: "mappin.and.ellipse") }
                    LabeledContent { TextField("Payment", text: $entry.paymentType, prompt: Text("Visa")).multilineTextAlignment(.trailing).labelsHidden() } label: { Label("Payment", systemImage: "wallet.bifold") }
                    TextField("Notes", text: $entry.notes, axis: .vertical)
                }

                if !isNew {
                    Section {
                        Button("Delete Fill-up", role: .destructive) {
                            store.delete(entry)
                            dismiss()
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .keyboardDoneButton()
            .navigationTitle(isNew ? "New Fill-up" : "Edit Fill-up")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        store.save(draft)
                        dismiss()
                    }
                    .disabled(!isValid)
                }
            }
        }
        .sheetFrame()
    }
}

struct VehicleForm: View {
    @Environment(LogStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var vehicle: Vehicle
    @State private var confirmingDelete = false
    let isNew: Bool
    var onSave: (Vehicle) -> Void = { _ in }

    init(vehicle: Vehicle, isNew: Bool, onSave: @escaping (Vehicle) -> Void = { _ in }) {
        _vehicle = State(initialValue: vehicle)
        self.isNew = isNew
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        VStack(spacing: 8) {
                            VehicleBadge(vehicle: vehicle, size: 72)
                            Text(vehicle.name.isEmpty ? "New Vehicle" : vehicle.displayName)
                                .font(.headline)
                        }
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                }
                Section {
                    TextField("Make and model", text: $vehicle.name, prompt: Text("e.g. BMW X5"))
                    NumberField("Year", value: $vehicle.year, format: .number.grouping(.never), prompt: Text("2026"))
                        .decimalKeyboard()
                    Picker("Status", selection: $vehicle.status) {
                        Text("Mine").tag(Vehicle.Status.active)
                        Text("Rental").tag(Vehicle.Status.rental)
                        Text("Sold").tag(Vehicle.Status.sold)
                    }
                    .pickerStyle(.segmented)
                    TextField("Notes", text: $vehicle.notes, axis: .vertical)
                }
                if !isNew {
                    Section {
                        Button("Delete Vehicle", role: .destructive) { confirmingDelete = true }
                    }
                }
            }
            .formStyle(.grouped)
            .keyboardDoneButton()
            .navigationTitle(isNew ? "New Vehicle" : "Edit Vehicle")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        vehicle.name = vehicle.name.trimmingCharacters(in: .whitespaces)
                        store.save(vehicle)
                        onSave(vehicle)
                        dismiss()
                    }
                    .disabled(vehicle.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .confirmationDialog("Delete \(vehicle.displayName) and all of its fill-ups?",
                                isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    store.delete(vehicle)
                    dismiss()
                }
            }
        }
        .sheetFrame()
    }
}

/// A labelled, right-aligned number field. Updates its value on every keystroke, so tapping
/// Save straight after typing never loses the last field.
struct NumberField<F: ParseableFormatStyle>: View where F.FormatOutput == String {
    let label: String
    let symbol: String?
    @Binding var value: F.FormatInput?
    let format: F
    let prompt: Text
    @State private var text: String

    init(_ label: String, symbol: String? = nil, value: Binding<F.FormatInput?>, format: F, prompt: Text) {
        self.label = label
        self.symbol = symbol
        self._value = value
        self.format = format
        self.prompt = prompt
        self._text = State(initialValue: value.wrappedValue.map { format.format($0) } ?? "")
    }

    var body: some View {
        LabeledContent {
            TextField(label, text: $text, prompt: prompt)
                .multilineTextAlignment(.trailing)
                .labelsHidden()
                .monospacedDigit()
                .onChange(of: text) { _, new in
                    let trimmed = new.trimmingCharacters(in: .whitespaces)
                    value = trimmed.isEmpty ? nil : try? format.parseStrategy.parse(trimmed)
                }
        } label: {
            if let symbol { Label(label, systemImage: symbol) } else { Text(label) }
        }
    }
}

extension View {
    /// Adds a Done button above the iPhone/iPad number pad, which has no return key.
    func keyboardDoneButton() -> some View {
        #if os(iOS)
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        #else
        self
        #endif
    }
}

/// The coloured banner at the top of the fill-up form that shows this tank's MPG as you type.
struct LiveMPGHeader: View {
    let preview: TankResult?
    let isPartial: Bool
    let tint: Color

    var body: some View {
        VStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(preview.map { Fmt.mpg($0.mpg) } ?? "—")
                    .font(Theme.number(54))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text("MPG").font(Theme.number(18, .semibold)).opacity(0.85)
            }
            .animation(.snappy, value: preview?.mpg)

            if let pct = preview?.dashboardErrorPercent, let dash = preview?.dashboardMPG {
                Label("Dashboard says \(Fmt.mpg(dash)) · \(Fmt.percent(pct))", systemImage: "gauge.with.needle")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.white.opacity(0.2), in: .capsule)
            } else {
                Text(message).font(.subheadline).opacity(0.85)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
    }

    private var message: String {
        if isPartial { return "Partial fills count toward the next full tank" }
        return preview == nil ? "Real MPG appears as you type" : "Real MPG for this tank"
    }
}
