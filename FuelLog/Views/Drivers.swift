import SwiftUI
import FuelLogCore

/// Everyone who drives your cars, with their license details and pictures of it.
struct DriversView: View {
    @Environment(LogStore.self) private var store
    @State private var editing: Driver?
    @State private var lock = PrivacyLock.shared

    var body: some View {
        if lock.isOpen {
            list
        } else {
            LockedView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.background)
                .navigationTitle("Drivers")
                .task { await lock.authenticate() }
        }
    }

    private var list: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 16, alignment: .top)], spacing: 16) {
                ForEach(store.drivers) { driver in
                    DriverCard(driver: driver) { editing = driver }
                }
            }
            .padding()
        }
        .overlay {
            if store.drivers.isEmpty {
                ContentUnavailableView {
                    Label("No Drivers Yet", systemImage: "person.text.rectangle")
                } description: {
                    Text("Keep each driver's license number, expiry and a picture of their license, ready when you need them.")
                } actions: {
                    Button("Add Driver") { editing = Driver() }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .background(Theme.background)
        .navigationTitle("Drivers")
        .toolbar {
            ToolbarItem {
                Button("Add Driver", systemImage: "plus") { editing = Driver() }
            }
        }
        .sheet(item: $editing) { driver in
            DriverForm(driver: driver, isNew: store.driver(driver.id) == nil)
        }
    }
}

/// Choose who was driving.
struct DriverPicker: View {
    @Environment(LogStore.self) private var store
    @Binding var driverID: UUID?
    var title = "Driver"

    var body: some View {
        // A driver who has since been deleted reads as nobody, so the picker never holds a missing choice.
        let selection = Binding<UUID?>(get: { store.driver(driverID) == nil ? nil : driverID }, set: { driverID = $0 })
        Picker(selection: selection) {
            Text("—").tag(UUID?.none)
            ForEach(store.drivers) { Text($0.displayName).tag(UUID?.some($0.id)) }
        } label: {
            Label(title, systemImage: "person.fill")
        }
    }
}

/// A round badge with a driver's initials.
struct DriverAvatar: View {
    let driver: Driver
    var size: CGFloat = 48

    var body: some View {
        Circle()
            .fill(Theme.color(for: driver).gradient)
            .frame(width: size, height: size)
            .overlay {
                Text(driver.initials)
                    .font(.system(size: size * 0.38, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            }
            .accessibilityHidden(true)
    }
}

struct DriverCard: View {
    @Environment(LogStore.self) private var store
    let driver: Driver
    let onEdit: () -> Void
    @State private var revealed = false

    var body: some View {
        let tint = Theme.color(for: driver)
        Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    DriverAvatar(driver: driver)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(driver.displayName).font(.title3.weight(.bold)).lineLimit(1)
                        if let subtitle {
                            Text(subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                    Button("Edit", action: onEdit)
                        .font(.subheadline.weight(.semibold))
                        .buttonStyle(.borderless)
                }

                if hasLicense {
                    DetailGroup(title: "License", symbol: "person.text.rectangle.fill") {
                        if let number = driver.licenseNumber {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("Number").font(.subheadline).foregroundStyle(.secondary)
                                    .frame(minWidth: 64, alignment: .leading)
                                Text(revealed ? number : masked(number))
                                    .font(.body.monospaced().weight(.medium))
                                    .textSelection(.enabled)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                    .contentTransition(.numericText())
                                Spacer(minLength: 0)
                                Button {
                                    withAnimation { revealed.toggle() }
                                } label: {
                                    Image(systemName: revealed ? "eye.slash" : "eye")
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel(revealed ? "Hide number" : "Show number")
                                CopyButton(text: number)
                            }
                        }
                        if let renewal = driver.licenseRenewal {
                            RenewalRow(label: "Expires", renewal: renewal)
                        }
                        if let issued = driver.licenseIssued {
                            DetailRow(label: "Issued", value: issued.formatted(.dateTime.month(.abbreviated).day().year()))
                        }
                        if let born = driver.dateOfBirth {
                            DetailRow(label: "Born", value: born.formatted(.dateTime.month(.abbreviated).day().year())
                                      + " · age \(age(born))")
                        }
                        if let restrictions = driver.restrictions {
                            DetailRow(label: "Restrictions", value: restrictions)
                        }
                    }
                }

                if let stats = stats {
                    DetailGroup(title: "Last 12 Months", symbol: "fuelpump.fill") {
                        DetailRow(label: "Fill-ups", value: "\(stats.count) · \(Fmt.money(stats.spent))")
                        if stats.miles > 0 { DetailRow(label: "Driven", value: "\(Fmt.distance(stats.miles)) \(Fmt.distanceUnit)") }
                        if let car = stats.lastCar { DetailRow(label: "Last", value: car) }
                    }
                }

                CardPhotoPair(title: "License pictures", photos: driver.licensePhotos, tint: tint,
                              viewerTitle: "\(driver.displayName)'s License") { jpeg, side in
                    store.setLicensePhoto(jpeg, driverID: driver.id, side: side)
                }

                if let phone = driver.phone {
                    HStack {
                        DetailRow(label: "Phone", value: phone)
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

                if !driver.notes.isEmpty {
                    Text(driver.notes)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .tint(tint)
        .contextMenu {
            Button("Edit", systemImage: "pencil", action: onEdit)
        }
    }

    private struct Stats {
        var count = 0
        var spent = 0.0
        var miles = 0.0
        var lastCar: String?
    }

    /// Fill-ups this driver logged in the last year, the miles those tanks covered, and the car they last filled.
    private var stats: Stats? {
        let since = Calendar.current.date(byAdding: .year, value: -1, to: .now) ?? .distantPast
        let mine = store.fuelEntries.filter { $0.driverID == driver.id && $0.date >= since }
        guard !mine.isEmpty else { return nil }
        var s = Stats()
        s.count = mine.count
        s.spent = mine.compactMap(\.cost).reduce(0, +)
        for vehicleID in Set(mine.map(\.vehicleID)) {
            let tanks = Economy.tanks(store.fuelEntries(for: vehicleID))
            s.miles += mine.filter { $0.vehicleID == vehicleID }.compactMap { tanks[$0.id]?.distance }.reduce(0, +)
        }
        if let last = mine.first, let v = store.vehicle(last.vehicleID) {
            s.lastCar = "\(v.name) · \(last.date.formatted(.dateTime.month(.abbreviated).day()))"
        }
        return s
    }

    private var hasLicense: Bool {
        driver.licenseNumber != nil || driver.licenseExpires != nil || driver.licenseIssued != nil
            || driver.dateOfBirth != nil || driver.restrictions != nil
    }

    /// "NJ · Class D"
    private var subtitle: String? {
        [driver.licenseRegion, driver.licenseClass.map { "Class \($0)" }].compactMap { $0 }.joined(separator: " · ").nilIfEmpty
    }

    /// Shows only the last four characters until you ask to see it.
    private func masked(_ number: String) -> String {
        number.count <= 4 ? number : "•••• " + number.suffix(4)
    }

    private func age(_ born: Date) -> Int {
        Calendar.current.dateComponents([.year], from: born, to: .now).year ?? 0
    }
}

struct DriverForm: View {
    @Environment(LogStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var driver: Driver
    @State private var confirmingDelete = false
    let isNew: Bool

    init(driver: Driver, isNew: Bool) {
        _driver = State(initialValue: driver)
        self.isNew = isNew
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Driver") {
                    LabeledContent {
                        TextField("Name", text: $driver.name, prompt: Text("Full name"))
                            .multilineTextAlignment(.trailing)
                            .labelsHidden()
                            .textContentType(.name)
                    } label: {
                        Label("Name", systemImage: "person.fill")
                    }
                    OptionalDateRow("Date of birth", symbol: "gift", date: $driver.dateOfBirth)
                    TextRow("Phone", symbol: "phone", text: $driver.phone, prompt: "Optional", phone: true)
                }

                Section {
                    TextRow("License number", symbol: "number", text: $driver.licenseNumber, prompt: "As printed", allCaps: true)
                    TextRow("State", symbol: "map", text: $driver.licenseRegion, prompt: "e.g. NJ", allCaps: true)
                    TextRow("Class", symbol: "car.2", text: $driver.licenseClass, prompt: "e.g. D", allCaps: true)
                    OptionalDateRow("Issued", symbol: "calendar", date: $driver.licenseIssued)
                    OptionalDateRow("Expires", symbol: "calendar.badge.exclamationmark", date: $driver.licenseExpires)
                    TextRow("Restrictions", symbol: "eyeglasses", text: $driver.restrictions, prompt: "e.g. Corrective lenses")
                } header: {
                    Text("License")
                } footer: {
                    Text("After saving, add pictures of the license from the driver's card on the Drivers page. Tankful reminds you a month before it expires.")
                }

                Section("Notes") {
                    TextField("Notes", text: $driver.notes, prompt: Text("Anything else worth remembering"), axis: .vertical)
                }

                if !isNew {
                    Section {
                        Button("Delete Driver", role: .destructive) { confirmingDelete = true }
                    }
                }
            }
            .formStyle(.grouped)
            .keyboardDoneButton()
            .navigationTitle(isNew ? "New Driver" : "Edit Driver")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(driver.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .confirmationDialog("Delete \(driver.displayName)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    store.delete(driver)
                    dismiss()
                }
            } message: {
                Text("Their details and license pictures are deleted on all your devices.")
            }
        }
        .tint(Theme.color(for: driver))
        .sheetFrame()
    }

    private func save() {
        var d = driver.cleaned()
        // Pictures are changed on the driver's card, not here, so keep whatever is saved.
        d.licensePhotos = store.driver(d.id)?.licensePhotos
        store.save(d)
        dismiss()
    }
}
