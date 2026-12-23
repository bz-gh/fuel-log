import SwiftUI
import FuelLogCore

extension FuelEntry {
    /// A new fill-up for this car, with the price, octane and payment from its last one.
    @MainActor static func next(for vehicle: Vehicle, in store: LogStore) -> FuelEntry {
        let last = store.fuelEntries(for: vehicle.id).first
        return FuelEntry(vehicleID: vehicle.id, odometer: last?.odometer ?? 0,
                         pricePerGallon: last?.pricePerGallon, octane: last?.octane,
                         paymentType: last?.paymentType ?? "")
    }
}

struct FillUpForm: View {
    @Environment(LogStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var entry: FuelEntry
    // Odometer, fuel and price as shown and typed, in the Region setting's units; converted
    // to miles, gallons and price per gallon on saving.
    @State private var odometer: Double?
    @State private var volume: Double?
    @State private var price: Double?
    /// What the last scan filled in, shown under the scan buttons.
    @State private var scanned: PumpReading?
    @State private var choosingStation = false
    /// Gallons, price and total the user typed, oldest first; the third is worked out from the
    /// latest two. A price carried over from the last fill-up doesn't count as typed.
    @State private var typed: [PumpMath.Field]
    /// Set once a new fill-up is saved: the form turns into its summary.
    @State private var saved: FillUpSummary?
    let isNew: Bool
    private let units: UnitPreferences

    init(entry: FuelEntry, isNew: Bool) {
        let units = Fmt.units
        self.units = units
        _entry = State(initialValue: entry)
        _odometer = State(initialValue: isNew ? nil : units.distance(fromMiles: entry.odometer).roundedForInput)
        _volume = State(initialValue: isNew ? nil : units.volume(fromGallons: entry.gallons).roundedForInput)
        _price = State(initialValue: entry.pricePerGallon.map { (units.price(fromPerGallon: $0) * 1000).rounded() / 1000 })
        // Editing: changing gallons or the total works out the price again.
        _typed = State(initialValue: isNew ? [] : [.price, .gallons, .total])
        self.isNew = isNew
    }

    private var lastOdometer: Double? {
        store.fuelEntries(for: entry.vehicleID).filter { $0.id != entry.id && $0.date < entry.date }.first?.odometer
    }

    private var draft: FuelEntry {
        var e = entry
        e.odometer = units.miles(fromDistance: odometer ?? 0)
        e.gallons = units.gallons(fromVolume: volume ?? 0)
        e.pricePerGallon = price.map(units.perGallon(fromPrice:))
        if e.totalCost == nil, let p = price, let v = volume { e.totalCost = (p * v * 100).rounded() / 100 }
        return e
    }

    /// MPG this fill-up would get, computed against the rest of the log.
    private var preview: TankResult? {
        guard (odometer ?? 0) > 0, (volume ?? 0) > 0 else { return nil }
        let others = store.fuelEntries(for: entry.vehicleID).filter { $0.id != entry.id }
        return Economy.tanks(others + [draft])[entry.id]
    }

    private func pumpValue(_ field: PumpMath.Field) -> Double? {
        switch field {
        case .gallons: volume
        case .price: price
        case .total: entry.totalCost
        }
    }

    private func setPumpValue(_ field: PumpMath.Field, _ value: Double?) {
        switch field {
        case .gallons: volume = value
        case .price: price = value
        case .total: entry.totalCost = value
        }
    }

    /// A typed gallons, price or total; once two are typed, fills in the third.
    private func pumpBinding(_ field: PumpMath.Field) -> Binding<Double?> {
        Binding {
            pumpValue(field)
        } set: { new in
            // The field echoing back a value we set isn't typing.
            guard new != pumpValue(field) else { return }
            setPumpValue(field, new)
            typed.removeAll { $0 == field }
            if new != nil { typed.append(field) }
            if let solved = PumpMath.solve(gallons: volume, price: price,
                                           total: entry.totalCost, typed: typed) {
                typed.removeAll { $0 == solved.field }
                setPumpValue(solved.field, solved.value)
            }
        }
    }

    private var isValid: Bool { (odometer ?? 0) > 0 && (volume ?? 0) > 0 }

    private var tint: Color { store.vehicle(entry.vehicleID).map(Theme.color(for:)) ?? Theme.accent }

    var body: some View {
        NavigationStack {
            if let saved {
                FillUpSummaryView(summary: saved, tint: tint) { dismiss() }
                    .transition(.opacity)
            } else {
            Form {
                Section {
                    LiveMPGHeader(preview: preview, isPartial: entry.fill == .partial, tint: tint)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Rectangle().fill(Theme.panel(tint)))
                }

                Section {
                    ScanButtons(tint: tint) { reading in
                        withAnimation {
                            volume = reading.gallons
                            price = reading.pricePerGallon
                            entry.totalCost = reading.total
                            typed = [.price, .gallons, .total]
                            scanned = reading
                        }
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                } footer: {
                    if let scanned {
                        ScanResultNote(reading: scanned)
                    } else {
                        #if os(iOS)
                        Text("Scan or pick a photo of your receipt to fill in \(units.volumeName), price and total. It all happens on this device.")
                        #else
                        Text("Pick a photo of your receipt to fill in \(units.volumeName), price and total. It all happens on this device.")
                        #endif
                    }
                }

                Section("Fill-up") {
                    DatePicker(selection: $entry.date) { Label("Date", systemImage: "calendar") }
                    NumberField("Odometer", symbol: "road.lanes", value: $odometer, format: .number,
                                prompt: Text(lastOdometer.map { "Last \(Fmt.distance($0))" } ?? units.distanceName.capitalized))
                        .decimalKeyboard()
                    FixedDecimalField(units.volumeName.capitalized, symbol: "drop.fill", value: pumpBinding(.gallons),
                                      decimals: units.volumeDecimals)
                    NumberField("Price / \(units.volumeSymbol)", symbol: Fmt.currencySymbolImage, value: pumpBinding(.price), format: .number, prompt: Text("0.000"), prefix: Fmt.currencySign)
                        .decimalKeyboard()
                    NumberField("Total", symbol: "creditcard", value: pumpBinding(.total), format: .number,
                                prompt: Text((draft.cost ?? 0).formatted(.number.precision(.fractionLength(2)))),
                                prefix: Fmt.currencySign)
                        .decimalKeyboard()
                    if !store.drivers.isEmpty {
                        DriverPicker(driverID: $entry.driverID)
                    }
                }

                Section {
                    Picker("Fill", selection: $entry.fill) {
                        Text("Full tank").tag(FuelEntry.Fill.full)
                        Text("Partial").tag(FuelEntry.Fill.partial)
                    }
                    .pickerStyle(.segmented)
                    .listRowSeparator(.hidden)
                    Toggle(isOn: $entry.missedPrevious) {
                        Label("Missed the last fill-up", systemImage: "exclamationmark.arrow.circlepath")
                    }
                }

                Section {
                    NumberField("Dashboard \(units.economySymbol)", symbol: "gauge.with.needle",
                                value: $entry.dashboardMPG.shown(units.economy(fromMPG:), units.mpg(fromEconomy:)),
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
                    Button { choosingStation = true } label: {
                        LabeledContent {
                            HStack(spacing: 8) {
                                if entry.station.isEmpty {
                                    Text("Choose").foregroundStyle(.tint)
                                } else {
                                    StationBadge(name: entry.station, size: 24)
                                    Text(entry.station).foregroundStyle(.primary)
                                }
                                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                            }
                        } label: {
                            Label("Station", systemImage: "mappin.and.ellipse").foregroundStyle(.primary)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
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
                        let saving = draft
                        store.save(saving)
                        let entries = store.fuelEntries(for: saving.vehicleID).filter { $0.id != saving.id } + [saving]
                        if isNew, let summary = FillUpSummary(entryID: saving.id, in: entries) {
                            withAnimation { saved = summary }
                        } else {
                            dismiss()
                        }
                    }
                    .disabled(!isValid)
                }
            }
            }
        }
        .tint(tint)
        .sheetFrame()
        .sheet(isPresented: $choosingStation) { StationPicker(station: $entry.station).tint(tint) }
        .onAppear {
            // Whoever filled up this car last is probably filling it up again.
            if isNew, entry.driverID == nil {
                entry.driverID = store.fuelEntries(for: entry.vehicleID).first { store.driver($0.driverID) != nil }?.driverID
            }
        }
    }
}

struct VehicleForm: View {
    @Environment(LogStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var vehicle: Vehicle
    @State private var vin: String
    @State private var info: VehicleInfo
    @State private var confirmingDelete = false
    /// A newly picked photo (JPEG), saved along with the vehicle.
    @State private var newPhoto: Data?
    @State private var removePhoto = false
    @State private var lookingUp = false
    @State private var lookup: Result<NHTSA.Decoded, Error>?
    let isNew: Bool
    var onSave: (Vehicle) -> Void = { _ in }

    init(vehicle: Vehicle, isNew: Bool, onSave: @escaping (Vehicle) -> Void = { _ in }) {
        _vehicle = State(initialValue: vehicle)
        _vin = State(initialValue: vehicle.vin ?? "")
        _info = State(initialValue: vehicle.info ?? VehicleInfo())
        self.isNew = isNew
        self.onSave = onSave
    }

    private var cleanVIN: String {
        vin.uppercased().filter { !$0.isWhitespace }
    }

    private var hasPhoto: Bool { newPhoto != nil || (vehicle.photoID != nil && !removePhoto) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    photoHeader
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }

                Section("Vehicle") {
                    LabeledContent {
                        TextField("Make and model", text: $vehicle.name, prompt: Text("e.g. BMW X5"))
                            .multilineTextAlignment(.trailing)
                            .labelsHidden()
                    } label: {
                        Label("Make & model", systemImage: "car")
                    }
                    NumberField("Year", symbol: "calendar", value: $vehicle.year,
                                format: .number.grouping(.never), prompt: Text("2026"))
                        .decimalKeyboard()
                    Picker("Status", selection: $vehicle.status) {
                        Text("Mine").tag(Vehicle.Status.active)
                        Text("Rental").tag(Vehicle.Status.rental)
                        Text("Sold").tag(Vehicle.Status.sold)
                    }
                    .pickerStyle(.segmented)
                }

                Section {
                    LabeledContent {
                        TextField("VIN", text: $vin, prompt: Text("17 characters"))
                            .multilineTextAlignment(.trailing)
                            .labelsHidden()
                            .font(.body.monospaced())
                            .autocorrectionDisabled()
                            .onChange(of: vin) { _, new in
                                let upper = new.uppercased()
                                if upper != new { vin = upper }
                            }
                            #if os(iOS)
                            .textInputAutocapitalization(.characters)
                            #endif
                    } label: {
                        Label("VIN", systemImage: "barcode")
                    }
                    if NHTSA.isPlausibleVIN(cleanVIN) {
                        Button {
                            Task { await lookUpVIN() }
                        } label: {
                            Label(lookingUp ? "Looking Up…" : "Look Up This VIN", systemImage: "magnifyingglass")
                        }
                        .disabled(lookingUp)
                    }
                    switch lookup {
                    case .success(let d):
                        VStack(alignment: .leading, spacing: 8) {
                            Text(d.summary).font(.subheadline.weight(.semibold))
                            Button("Use These Details") { use(d) }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                        }
                        .padding(.vertical, 4)
                    case .failure(let e):
                        Text(e.localizedDescription).font(.footnote).foregroundStyle(.orange)
                    case nil:
                        EmptyView()
                    }
                } header: {
                    Text("Identification")
                } footer: {
                    if NHTSA.isPlausibleVIN(cleanVIN), lookup == nil {
                        Text("Look Up fills in the year, make, model, trim and engine from NHTSA's free vehicle database. Only the VIN is sent.")
                    } else if !cleanVIN.isEmpty && cleanVIN.count != 17 {
                        Text("VINs are 17 characters. This one has \(cleanVIN.count).")
                            .foregroundStyle(.orange)
                    } else {
                        Text("The VIN is on the driver's side of the dashboard, the door jamb, and your registration.")
                    }
                }

                Section("Registration") {
                    TextRow("License plate", symbol: "rectangle.and.text.magnifyingglass", text: $info.licensePlate,
                            prompt: "ABC 1234", allCaps: true)
                    TextRow("State", symbol: "map", text: $info.plateRegion, prompt: "e.g. MA")
                    OptionalDateRow("Expires", symbol: "calendar.badge.exclamationmark", date: $info.registrationExpires)
                }

                Section {
                    TextRow("Company", symbol: "building.2", text: $info.insuranceCompany, prompt: "e.g. Geico")
                    TextRow("Policy number", symbol: "number", text: $info.policyNumber, prompt: "Policy #", allCaps: true)
                    TextRow("Claims phone", symbol: "phone", text: $info.insurancePhone, prompt: "1-800-…", phone: true)
                    OptionalDateRow("Renews", symbol: "calendar.badge.clock", date: $info.insuranceRenews)
                } header: {
                    Text("Insurance")
                } footer: {
                    Text("Tankful reminds you 2 weeks before your registration or insurance is due.")
                }

                Section {
                    TextRow("Tire size", symbol: "tire", text: $info.tireSize, prompt: "e.g. 285/40R22", allCaps: true)
                    NumberField("Front tire PSI", symbol: "gauge.with.dots.needle.33percent",
                                value: $info.tirePressureFront, format: .number, prompt: Text("35"))
                        .decimalKeyboard()
                    NumberField("Rear tire PSI", symbol: "gauge.with.dots.needle.33percent",
                                value: $info.tirePressureRear, format: .number, prompt: Text("38"))
                        .decimalKeyboard()
                    TextRow("Oil", symbol: "drop.fill", text: $info.oilType, prompt: "e.g. 0W-20 synthetic")
                    TextRow("Oil capacity", symbol: "drop.halffull", text: $info.oilCapacity, prompt: "e.g. 4.8 qt")
                    TextRow("Fuel", symbol: "fuelpump", text: $info.fuelGrade, prompt: "e.g. Premium 91+")
                    TextRow("Wiper blades", symbol: "windshield.front.and.wiper", text: $info.wiperSizes, prompt: "e.g. 26\" / 18\"")
                    TextRow("Paint color", symbol: "paintpalette", text: $info.paintColor, prompt: "e.g. Daytona Gray")
                    TextRow("Trim", symbol: "tag", text: $info.trim, prompt: "e.g. XLT")
                    TextRow("Engine", symbol: "engine.combustion", text: $info.engine, prompt: "e.g. 3.5L V6")
                    TextRow("Drivetrain", symbol: "car.rear.road.lane", text: $info.drivetrain, prompt: "e.g. 4WD")
                } header: {
                    Text("Specs")
                } footer: {
                    Text("Tire sizes and pressures are on the sticker inside the driver's door.")
                }

                Section("Notes") {
                    TextField("Notes", text: $vehicle.notes, prompt: Text("Anything else worth remembering"), axis: .vertical)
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
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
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
        .tint(Theme.color(for: vehicle))
        .sheetFrame()
    }

    private func lookUpVIN() async {
        lookingUp = true
        defer { lookingUp = false }
        do { lookup = .success(try await NHTSA.decodeVIN(cleanVIN)) } catch { lookup = .failure(error) }
    }

    private func use(_ d: NHTSA.Decoded) {
        withAnimation {
            vehicle.name = d.name
            if let y = d.year { vehicle.year = y }
            info.make = d.make
            info.model = d.model
            info.trim = d.trim ?? info.trim
            info.engine = d.engine ?? info.engine
            info.drivetrain = d.drivetrain ?? info.drivetrain
            lookup = nil
        }
    }

    private func save() {
        vehicle.name = vehicle.name.trimmingCharacters(in: .whitespaces)
        vehicle.vin = cleanVIN.isEmpty ? nil : cleanVIN
        var cleanInfo = info.cleaned()
        // Card pictures are changed on the vehicle's page, not here, so keep whatever is saved.
        let saved = store.vehicle(vehicle.id)?.info
        cleanInfo.insuranceCard = saved?.insuranceCard
        cleanInfo.registrationCard = saved?.registrationCard
        vehicle.info = cleanInfo.isEmpty ? nil : cleanInfo
        store.save(vehicle)
        if let newPhoto {
            store.setPhoto(newPhoto, for: vehicle.id)
        } else if removePhoto {
            store.setPhoto(nil, for: vehicle.id)
        }
        onSave(vehicle)
        dismiss()
    }

    /// A large preview of the car's photo (or its coloured badge), with buttons to change it.
    private var photoHeader: some View {
        let tint = Theme.color(for: vehicle)
        return ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Theme.panel(tint))
                .overlay {
                    if let newPhoto, let image = PhotoProcessing.thumbnail(newPhoto, maxPixel: 1200) {
                        Image(decorative: image, scale: 1).resizable().scaledToFill()
                    } else if let id = vehicle.photoID, !removePhoto {
                        VehiclePhoto(photoID: id)
                    } else {
                        VStack(spacing: 8) {
                            Image(systemName: Theme.symbol(for: vehicle))
                                .font(.system(size: 44, weight: .semibold))
                            Text(vehicle.name.isEmpty ? "New Vehicle" : vehicle.displayName)
                                .font(.headline)
                        }
                        .foregroundStyle(.white)
                    }
                }
                .clipShape(.rect(cornerRadius: 22, style: .continuous))
                .frame(height: 190)

            HStack(spacing: 8) {
                if hasPhoto {
                    Button {
                        newPhoto = nil
                        removePhoto = true
                    } label: {
                        Image(systemName: "trash")
                            .padding(8)
                    }
                    .accessibilityLabel("Remove Photo")
                }
                PhotoPickerMenu { jpeg in
                    newPhoto = jpeg
                    removePhoto = false
                } label: {
                    Label(hasPhoto ? "Change Photo" : "Add Photo", systemImage: "camera.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .background(.black.opacity(0.35), in: .capsule)
            .padding(12)
        }
    }
}

/// A labelled, right-aligned text field for an optional value: clearing it stores nil.
struct TextRow: View {
    let label: String
    let symbol: String
    @Binding var text: String?
    var prompt = ""
    var allCaps = false
    var phone = false

    init(_ label: String, symbol: String, text: Binding<String?>, prompt: String = "",
         allCaps: Bool = false, phone: Bool = false) {
        self.label = label
        self.symbol = symbol
        self._text = text
        self.prompt = prompt
        self.allCaps = allCaps
        self.phone = phone
    }

    var body: some View {
        LabeledContent {
            TextField(label, text: Binding(get: { text ?? "" }, set: { text = $0 }), prompt: Text(prompt))
                .multilineTextAlignment(.trailing)
                .labelsHidden()
                .autocorrectionDisabled(allCaps || phone)
                #if os(iOS)
                .textInputAutocapitalization(allCaps ? .characters : .sentences)
                .keyboardType(phone ? .phonePad : .default)
                #endif
        } label: {
            Label(label, systemImage: symbol)
        }
    }
}

/// An optional date: an Add button until it's set, then a date picker with a clear button.
struct OptionalDateRow: View {
    let label: String
    let symbol: String
    @Binding var date: Date?

    init(_ label: String, symbol: String, date: Binding<Date?>) {
        self.label = label
        self.symbol = symbol
        self._date = date
    }

    var body: some View {
        LabeledContent {
            if let current = date {
                HStack(spacing: 6) {
                    DatePicker(label, selection: Binding(get: { current }, set: { date = $0 }), displayedComponents: .date)
                        .labelsHidden()
                    Button {
                        date = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Clear \(label)")
                }
            } else {
                Button("Add") { date = Calendar.current.startOfDay(for: .now) }
                    .buttonStyle(.borderless)
            }
        } label: {
            Label(label, systemImage: symbol)
        }
    }
}

/// A labelled, right-aligned number field. Updates its value on every keystroke, so tapping
/// Save straight after typing never loses the last field.
struct NumberField<F: ParseableFormatStyle>: View where F.FormatOutput == String, F.FormatInput: Equatable {
    let label: String
    let symbol: String?
    @Binding var value: F.FormatInput?
    let format: F
    let prompt: Text
    /// Shown just before the number, like a currency sign.
    let prefix: String?
    @State private var text: String
    @FocusState private var focused: Bool

    init(_ label: String, symbol: String? = nil, value: Binding<F.FormatInput?>, format: F, prompt: Text, prefix: String? = nil) {
        self.label = label
        self.symbol = symbol
        self._value = value
        self.format = format
        self.prompt = prompt
        self.prefix = prefix
        self._text = State(initialValue: value.wrappedValue.map { format.format($0) } ?? "")
    }

    var body: some View {
        LabeledContent {
            HStack(spacing: 0) {
                if let prefix {
                    Spacer(minLength: 0)
                    Text(prefix).foregroundStyle(text.isEmpty ? .tertiary : .primary)
                }
                // With a prefix the field hugs its text, so drop the (wider) placeholder once typed.
                TextField(label, text: $text, prompt: prefix != nil && !text.isEmpty ? Text("") : prompt)
                    .multilineTextAlignment(.trailing)
                    .labelsHidden()
                    .monospacedDigit()
                    .focused($focused)
                    .fixedSize(horizontal: prefix != nil, vertical: false)
            }
            .contentShape(.rect)
            .onTapGesture { focused = true }
                .onChange(of: text) { _, new in
                    let trimmed = new.trimmingCharacters(in: .whitespaces)
                    value = trimmed.isEmpty ? nil : try? format.parseStrategy.parse(trimmed)
                }
                // Set from elsewhere (e.g. a scan): show the new value.
                .onChange(of: value) { _, new in
                    let trimmed = text.trimmingCharacters(in: .whitespaces)
                    let shown = trimmed.isEmpty ? nil : try? format.parseStrategy.parse(trimmed)
                    if shown != new { text = new.map { format.format($0) } ?? "" }
                }
        } label: {
            if let symbol { Label(label, systemImage: symbol) } else { Text(label) }
        }
    }
}

/// A number typed the way a pump shows it, with the decimal point placed for you: typing
/// 1 2 5 0 0 gives 12.500 (gallons, three places) or 1 2 5 0 gives 12.50 (litres, two places).
/// Empty, it shows a dimmed 00.000.
struct FixedDecimalField: View {
    let label: String
    let symbol: String?
    @Binding var value: Double?
    let decimals: Int
    /// Exactly what was typed. The field itself is invisible and never rewritten while typing
    /// (rewriting it loses fast keystrokes); the number shown on top places the decimal point.
    @State private var digits = ""
    @FocusState private var focused: Bool

    init(_ label: String, symbol: String? = nil, value: Binding<Double?>, decimals: Int) {
        self.label = label
        self.symbol = symbol
        self._value = value
        self.decimals = decimals
    }

    private var scale: Double { pow(10, Double(decimals)) }

    private func digits(for value: Double?) -> String {
        guard let value, value > 0 else { return "" }
        return String(Int((value * scale).rounded()))
    }

    private var shown: String {
        (value ?? 0).formatted(.number.precision(.fractionLength(decimals)).grouping(.never))
    }

    var body: some View {
        LabeledContent {
            ZStack(alignment: .trailing) {
                TextField(text: $digits, prompt: Text("")) { Text(label) }
                    .labelsHidden()
                    .foregroundStyle(.clear)
                    .tint(.clear)
                    .focused($focused)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                HStack(spacing: 1) {
                    Text(value == nil ? "00." + String(repeating: "0", count: decimals) : shown)
                        .monospacedDigit()
                        .foregroundStyle(value == nil ? AnyShapeStyle(.tertiary) : focused ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                    // The real field is invisible, so draw its cursor: digits go in at the end.
                    if focused {
                        Capsule()
                            .fill(.tint)
                            .frame(width: 2, height: 22)
                            .phaseAnimator([1.0, 0.0]) { caret, opacity in
                                caret.opacity(opacity)
                            } animation: { _ in .easeInOut(duration: 0.5) }
                    }
                }
                .allowsHitTesting(false)
            }
        } label: {
            if let symbol { Label(label, systemImage: symbol) } else { Text(label) }
        }
        .onAppear { digits = digits(for: value) }
        .onChange(of: digits) { _, new in
            var clean = String(new.filter(\.isWholeNumber).drop { $0 == "0" }.prefix(9))
            if clean != new { digits = clean; return }
            if clean.isEmpty { clean = "0" }
            let typed = Double(clean).map { $0 / scale }
            if digits(for: value) != digits { value = (typed ?? 0) > 0 ? typed : nil }
        }
        // Filled in from elsewhere (the other two numbers, or a receipt).
        .onChange(of: value) { _, new in
            let wanted = digits(for: new)
            if wanted != digits { digits = wanted }
        }
    }
}

extension Binding where Value == Double? {
    /// The same number in another unit: `toShown` converts what's stored into what's shown and
    /// typed, `toStored` the other way. Shown values are rounded so a typed 6.5 reads back as 6.5.
    func shown(_ toShown: @escaping (Double) -> Double, _ toStored: @escaping (Double) -> Double) -> Binding<Double?> {
        Binding {
            wrappedValue.map { toShown($0).roundedForInput }
        } set: {
            wrappedValue = $0.map(toStored)
        }
    }
}

extension Double {
    /// Enough places for anything typed, without conversion noise (6.4999999 → 6.5).
    var roundedForInput: Double { (self * 1_000).rounded() / 1_000 }
}

extension View {
    /// Adds a Done button above the iPhone/iPad number pad, which has no return key.
    func keyboardDoneButton() -> some View {
        #if os(iOS)
        modifier(KeyboardDoneButton())
        #else
        self
        #endif
    }
}

#if os(iOS)
/// The Done button floats just above the keyboard, but the form only scrolls the field being
/// typed in clear of the keyboard itself, so the button sat on top of the number. While the
/// keyboard is up, an inset as tall as the button makes the form keep the field above it.
private struct KeyboardDoneButton: ViewModifier {
    @State private var keyboardUp = false

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Color.clear.frame(height: keyboardUp ? 64 : 0)
            }
            .scrollDismissesKeyboard(.interactively)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboardUp = true }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboardUp = false }
    }
}
#endif

/// The coloured banner at the top of the fill-up form that shows this tank's MPG as you type.
struct LiveMPGHeader: View {
    let preview: TankResult?
    let isPartial: Bool
    let tint: Color

    var body: some View {
        VStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Fmt.economy(preview?.mpg))
                    .font(Theme.number(54))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text(Fmt.economyUnit).font(Theme.number(18, .semibold)).opacity(0.85)
            }
            .animation(.snappy, value: preview?.mpg)

            if let pct = preview?.dashboardErrorPercent, let dash = preview?.dashboardMPG {
                Label("Dashboard says \(Fmt.economy(dash)) · \(Fmt.dashboardPercent(pct))", systemImage: "gauge.with.needle")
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
        #if os(macOS)
        // Mac forms ignore row backgrounds, so the banner draws its own.
        .background(Theme.panel(tint), in: .rect(cornerRadius: 10, style: .continuous))
        #endif
        .accessibilityElement(children: .combine)
    }

    private var message: String {
        if isPartial { return "Partial fills count toward the next full tank" }
        return preview == nil ? "Real \(Fmt.economyUnit) appears as you type" : "Real \(Fmt.economyUnit) for this tank"
    }
}

struct ServiceForm: View {
    @Environment(LogStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var record: ServiceRecord
    @State private var otherItem = ""
    @State private var confirmingDelete = false
    @State private var photos: AttachmentDraft
    let isNew: Bool

    init(record: ServiceRecord, isNew: Bool) {
        _record = State(initialValue: record)
        _photos = State(initialValue: AttachmentDraft(record.photoIDs))
        self.isNew = isNew
    }

    private var tint: Color { store.vehicle(record.vehicleID).map(Theme.color(for:)) ?? Theme.accent }

    /// The highest odometer reading logged for this car, as a hint.
    private var lastOdometer: Double? {
        let fuel = store.fuelEntries(for: record.vehicleID).map(\.odometer)
        let service = store.services(for: record.vehicleID).filter { $0.id != record.id }.compactMap(\.odometer)
        return (fuel + service).max()
    }

    /// The common list plus anything else this record (or this car's history) already uses.
    private var choices: [String] {
        let used = store.services(for: record.vehicleID).flatMap(\.items) + record.items
        var seen = Set<String>()
        return (ServiceRecord.commonItems + used).filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    private var canSave: Bool {
        !record.items.isEmpty || !record.notes.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker(selection: $record.date, displayedComponents: .date) { Label("Date", systemImage: "calendar") }
                    NumberField("Odometer", symbol: "road.lanes",
                                value: $record.odometer.shown(Fmt.units.distance(fromMiles:), Fmt.units.miles(fromDistance:)),
                                format: .number,
                                prompt: Text(lastOdometer.map { "Last \(Fmt.distance($0))" } ?? Fmt.units.distanceName.capitalized))
                        .decimalKeyboard()
                    NumberField("Cost", symbol: "creditcard", value: $record.cost, format: .number, prompt: Text("0.00"), prefix: Fmt.currencySign)
                        .decimalKeyboard()
                    LabeledContent {
                        TextField("Shop", text: $record.location, prompt: Text("Dealer, shop, DIY"))
                            .multilineTextAlignment(.trailing)
                            .labelsHidden()
                    } label: {
                        Label("Shop", systemImage: "mappin.and.ellipse")
                    }
                }

                Section {
                    FlowLayout(spacing: 8) {
                        ForEach(choices, id: \.self) { item in
                            let on = record.items.contains(item)
                            Button { toggle(item) } label: {
                                HStack(spacing: 4) {
                                    if on { Image(systemName: "checkmark") }
                                    Text(item)
                                }
                                .font(.subheadline.weight(on ? .semibold : .regular))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .foregroundStyle(on ? .white : .primary)
                                .background(on ? AnyShapeStyle(tint.gradient) : AnyShapeStyle(.quaternary), in: .capsule)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 6)
                    HStack {
                        TextField("Something else", text: $otherItem, prompt: Text("Add something else…"))
                            .onSubmit(addOther)
                        Button("Add", action: addOther)
                            .disabled(otherItem.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } header: {
                    Text("What was done")
                }

                Section("Notes") {
                    TextField("Notes", text: $record.notes, prompt: Text("Parts, warranty, next due…"), axis: .vertical)
                        .lineLimit(3...)
                }

                Section {
                    AttachmentEditor(draft: $photos, addTitle: "Add Receipt or Photo")
                } header: {
                    Text("Receipts & Photos")
                }

                if !isNew {
                    Section {
                        Button("Delete Service Record", role: .destructive) { confirmingDelete = true }
                    }
                }
            }
            .formStyle(.grouped)
            .keyboardDoneButton()
            .navigationTitle(isNew ? "New Service" : "Edit Service")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        addOther()
                        record.location = record.location.trimmingCharacters(in: .whitespaces)
                        record.photoIDs = photos.commit(to: store)
                        store.save(record)
                        dismiss()
                    }
                    .disabled(!canSave)
                }
            }
            .confirmationDialog("Delete this service record?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    store.delete(record)
                    dismiss()
                }
            }
        }
        .tint(tint)
        .sheetFrame()
    }

    private func toggle(_ item: String) {
        if let i = record.items.firstIndex(of: item) {
            record.items.remove(at: i)
        } else {
            record.items.append(item)
        }
    }

    private func addOther() {
        let item = otherItem.trimmingCharacters(in: .whitespaces)
        guard !item.isEmpty else { return }
        if !record.items.contains(item) { record.items.append(item) }
        otherItem = ""
    }
}

/// Lays children out left to right, wrapping onto new lines like text.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map { $0.width }.max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let extra = rows[rows.count - 1].indices.isEmpty ? size.width : size.width + spacing
            if rows[rows.count - 1].width + extra > width, !rows[rows.count - 1].indices.isEmpty {
                rows.append(Row())
            }
            let added = rows[rows.count - 1].indices.isEmpty ? size.width : size.width + spacing
            rows[rows.count - 1].indices.append(index)
            rows[rows.count - 1].width += added
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
        }
        return rows.filter { !$0.indices.isEmpty }
    }
}
