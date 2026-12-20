import SwiftUI
import FuelLogCore

enum EventStyle {
    static func symbol(_ kind: VehicleEvent.Kind) -> String {
        switch kind {
        case .purchased: "key.fill"
        case .sold: "dollarsign.circle.fill"
        case .accident: "car.side.rear.and.collision.and.car.side.front"
        case .insuranceClaim: "shield.lefthalf.filled"
        case .recall: "exclamationmark.triangle.fill"
        case .inspection: "checkmark.seal.fill"
        case .registration: "doc.text.fill"
        case .modification: "wrench.and.screwdriver.fill"
        case .roadTrip: "map.fill"
        case .warranty: "checkmark.shield.fill"
        case .other: "star.fill"
        }
    }

    static func color(_ kind: VehicleEvent.Kind) -> Color {
        switch kind {
        case .purchased: .green
        case .sold: .teal
        case .accident: .red
        case .insuranceClaim: .indigo
        case .recall: .orange
        case .inspection: .mint
        case .registration: .blue
        case .modification: .purple
        case .roadTrip: .cyan
        case .warranty: .brown
        case .other: .gray
        }
    }
}

/// The car's story: bought, trips, accidents, sold. Newest first.
struct TimelineCard: View {
    @Environment(LogStore.self) private var store
    let vehicle: Vehicle
    let tint: Color
    let onAdd: () -> Void
    let onSelect: (VehicleEvent) -> Void
    @State private var showingAll = false

    var body: some View {
        let events = store.events(for: vehicle.id)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Timeline").font(.title3.weight(.bold))
                if !events.isEmpty {
                    Text("\(events.count)").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                }
                Spacer()
                Button(action: onAdd) {
                    Label("Add Event", systemImage: "plus.circle.fill").font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .tint(tint)
            }
            .padding(.top, 8)

            if events.isEmpty {
                Card {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "calendar.day.timeline.leading")
                            .font(.title2)
                            .foregroundStyle(tint.gradient)
                        Text("Keep this car's story: when you bought it, road trips, accidents, recalls, and when you sold it.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            } else {
                let shown = showingAll ? events : Array(events.prefix(5))
                Card(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(shown.enumerated()), id: \.element.id) { index, event in
                            Button { onSelect(event) } label: {
                                EventRow(event: event, isFirst: index == 0, isLast: index == shown.count - 1)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Edit", systemImage: "pencil") { onSelect(event) }
                                Button("Delete", systemImage: "trash", role: .destructive) { store.delete(event) }
                            }
                        }
                        if events.count > 5 {
                            Divider()
                            Button(showingAll ? "Show Fewer" : "Show All \(events.count)") {
                                withAnimation { showingAll.toggle() }
                            }
                            .font(.subheadline.weight(.semibold))
                            .padding(12)
                            .frame(maxWidth: .infinity)
                            .buttonStyle(.borderless)
                        }
                    }
                }
            }
        }
    }
}

/// One stop on the timeline: a coloured dot on a line, what happened, when, and the amount.
struct EventRow: View {
    let event: VehicleEvent
    var isFirst = false
    var isLast = false

    var body: some View {
        let color = EventStyle.color(event.kind)
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                VStack(spacing: 0) {
                    Rectangle().fill(isFirst ? .clear : Color.secondary.opacity(0.25)).frame(width: 2)
                    Rectangle().fill(isLast ? .clear : Color.secondary.opacity(0.25)).frame(width: 2)
                }
                Image(systemName: EventStyle.symbol(event.kind))
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(color.gradient, in: .circle)
            }
            .frame(width: 30)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(event.displayTitle).font(.subheadline.weight(.semibold))
                    if let n = event.photoIDs?.count, n > 0 {
                        Label("\(n)", systemImage: "photo").labelStyle(.titleAndIcon)
                            .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    }
                }
                Text(details).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                if !event.notes.isEmpty {
                    Text(event.notes).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            .padding(.vertical, 12)
            Spacer(minLength: 4)
            if let amount = event.amount {
                Text(amount == 0 ? "Free" : amount.formatted(Fmt.currencyStyle.precision(.fractionLength(amount >= 1000 ? 0 : 2))))
                    .font(Theme.number(15, .semibold))
                    .monospacedDigit()
                    .foregroundStyle(amount == 0 || event.kind == .sold || event.kind == .insuranceClaim ? .green : .primary)
                    .padding(.vertical, 12)
            }
        }
        .padding(.horizontal, 14)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var details: String {
        var parts = [event.date.formatted(.dateTime.month(.abbreviated).day().year())]
        if !event.title.trimmingCharacters(in: .whitespaces).isEmpty, event.kind != .other { parts.append(event.kind.title) }
        if let odo = event.odometer { parts.append("\(Fmt.distance(odo)) \(Fmt.distanceUnit)") }
        return parts.joined(separator: " · ")
    }
}

struct EventForm: View {
    @Environment(LogStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var event: VehicleEvent
    @State private var confirmingDelete = false
    @State private var photos: AttachmentDraft
    let isNew: Bool

    init(event: VehicleEvent, isNew: Bool) {
        _event = State(initialValue: event)
        _photos = State(initialValue: AttachmentDraft(event.photoIDs))
        self.isNew = isNew
    }

    private var vehicle: Vehicle? { store.vehicle(event.vehicleID) }
    private var tint: Color { vehicle.map(Theme.color(for:)) ?? Theme.accent }

    var body: some View {
        NavigationStack {
            Form {
                Section("What happened") {
                    FlowLayout(spacing: 8) {
                        ForEach(VehicleEvent.Kind.allCases, id: \.self) { kind in
                            let on = event.kind == kind
                            Button { event.kind = kind } label: {
                                Label(kind.title, systemImage: EventStyle.symbol(kind))
                                    .font(.subheadline.weight(.medium))
                                    .labelStyle(.titleAndIcon)
                                    .lineLimit(1)
                                    .fixedSize()
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .foregroundStyle(on ? .white : .primary)
                                    .background(on ? AnyShapeStyle(EventStyle.color(kind).gradient)
                                                   : AnyShapeStyle(Color.secondary.opacity(0.12)), in: .capsule)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    LabeledContent {
                        TextField("Title", text: $event.title, prompt: Text(event.kind == .other ? "e.g. New plates" : event.kind.title))
                            .multilineTextAlignment(.trailing)
                            .labelsHidden()
                    } label: {
                        Label("Title", systemImage: "textformat")
                    }
                    DatePicker(selection: $event.date, displayedComponents: .date) { Label("Date", systemImage: "calendar") }
                    NumberField("Odometer", symbol: "road.lanes",
                                value: $event.odometer.shown(Fmt.units.distance(fromMiles:), Fmt.units.miles(fromDistance:)),
                                format: .number, prompt: Text(Fmt.units.distanceName.capitalized))
                        .decimalKeyboard()
                    NumberField(event.kind.amountLabel, symbol: Fmt.currencySymbolImage, value: $event.amount, format: .number,
                                prompt: Text("0.00"), prefix: Fmt.currencySign)
                        .decimalKeyboard()
                    if !store.drivers.isEmpty {
                        DriverPicker(driverID: $event.driverID, title: "Driver")
                    }
                    TextField("Notes", text: $event.notes, prompt: Text("Where, who, what was done…"), axis: .vertical)
                } footer: {
                    if event.kind == .sold, vehicle?.status != .sold {
                        Text("Saving this also marks \(vehicle?.displayName ?? "the vehicle") as Sold.")
                    }
                }

                Section {
                    AttachmentEditor(draft: $photos)
                } header: {
                    Text("Photos")
                } footer: {
                    if event.kind == .accident {
                        Text("Photograph the damage, the scene, and the other driver's license, insurance card and plate.")
                    }
                }

                if !isNew {
                    Section {
                        Button("Delete Event", role: .destructive) { confirmingDelete = true }
                    }
                }
            }
            .formStyle(.grouped)
            .keyboardDoneButton()
            .navigationTitle(isNew ? "New Event" : "Edit Event")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        event.photoIDs = photos.commit(to: store)
                        store.save(event)
                        dismiss()
                    }
                }
            }
            .confirmationDialog("Delete this event?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    store.delete(event)
                    dismiss()
                }
            }
        }
        .tint(tint)
        .sheetFrame()
    }
}
