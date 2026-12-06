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

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Date", selection: $entry.date)
                    NumberField("Odometer", value: $odometer, format: .number, prompt: Text(lastOdometer.map { "Last: \(Fmt.miles($0))" } ?? "Miles"))
                        .decimalKeyboard()
                    NumberField("Gallons", value: $gallons, format: .number, prompt: Text("0.000"))
                        .decimalKeyboard()
                    NumberField("Price per gallon", value: $entry.pricePerGallon, format: .number, prompt: Text("$0.000"))
                        .decimalKeyboard()
                    NumberField("Total cost", value: $entry.totalCost, format: .number,
                              prompt: Text(draft.cost.map { Fmt.money($0) } ?? "$0.00"))
                        .decimalKeyboard()
                }

                Section {
                    Picker("Fill", selection: $entry.fill) {
                        Text("Full tank").tag(FuelEntry.Fill.full)
                        Text("Partial").tag(FuelEntry.Fill.partial)
                    }
                    .pickerStyle(.segmented)
                    Toggle("Missed logging the previous fill-up", isOn: $entry.missedPrevious)
                }

                Section {
                    NumberField("Dashboard MPG", value: $entry.dashboardMPG, format: .number, prompt: Text("Trip computer reading"))
                        .decimalKeyboard()
                    LabeledContent("Real MPG", value: preview.map { Fmt.mpg($0.mpg) } ?? "—")
                    if let pct = preview?.dashboardErrorPercent {
                        LabeledContent("Dashboard is off by") {
                            Text(Fmt.percent(pct)).foregroundStyle(Fmt.errorColor(pct))
                        }
                    }
                } header: {
                    Text("Economy")
                } footer: {
                    Text("Reset the trip computer at every full fill-up, then enter what it read for this tank before resetting it again.")
                }

                Section("Details") {
                    Picker("Octane", selection: $entry.octane) {
                        Text("—").tag(Int?.none)
                        ForEach([87, 89, 91, 93], id: \.self) { Text("\($0)").tag(Int?.some($0)) }
                    }
                    LabeledContent("Station") { TextField("Station", text: $entry.station, prompt: Text("Shell, Costco…")).multilineTextAlignment(.trailing).labelsHidden() }
                    LabeledContent("Payment") { TextField("Payment", text: $entry.paymentType, prompt: Text("Visa")).multilineTextAlignment(.trailing).labelsHidden() }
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
                    TextField("Make and model", text: $vehicle.name, prompt: Text("e.g. BMW X5"))
                    NumberField("Year", value: $vehicle.year, format: .number.grouping(.never), prompt: Text("2026"))
                        .decimalKeyboard()
                    Picker("Status", selection: $vehicle.status) {
                        Text("Mine").tag(Vehicle.Status.active)
                        Text("Rental").tag(Vehicle.Status.rental)
                        Text("Sold").tag(Vehicle.Status.sold)
                    }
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
    @Binding var value: F.FormatInput?
    let format: F
    let prompt: Text
    @State private var text: String

    init(_ label: String, value: Binding<F.FormatInput?>, format: F, prompt: Text) {
        self.label = label
        self._value = value
        self.format = format
        self.prompt = prompt
        self._text = State(initialValue: value.wrappedValue.map { format.format($0) } ?? "")
    }

    var body: some View {
        LabeledContent(label) {
            TextField(label, text: $text, prompt: prompt)
                .multilineTextAlignment(.trailing)
                .labelsHidden()
                .onChange(of: text) { _, new in
                    let trimmed = new.trimmingCharacters(in: .whitespaces)
                    value = trimmed.isEmpty ? nil : try? format.parseStrategy.parse(trimmed)
                }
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
