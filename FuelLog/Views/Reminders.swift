import SwiftUI
import UserNotifications
import FuelLogCore

// MARK: - Card on the vehicle page

struct RemindersCard: View {
    @Environment(LogStore.self) private var store
    let vehicle: Vehicle
    let tint: Color
    let onEdit: (ServiceReminder) -> Void
    let onLog: (String) -> Void

    var body: some View {
        let items = store.reminderStatuses(for: vehicle.id)
        Card {
            VStack(alignment: .leading, spacing: 14) {
                CardHeader(title: "Reminders", symbol: "bell.badge.fill") {
                    if !items.isEmpty {
                        Button { onEdit(newReminder(existing: items.map(\.reminder))) } label: {
                            Label("Add Reminder", systemImage: "plus")
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.circle)
                        .controlSize(.small)
                        .tint(tint)
                    }
                }

                if items.isEmpty {
                    Text("Get a heads-up before the next oil change: every \(Fmt.distance(ServiceReminder.defaultMiles)) \(Fmt.units.distanceName) or \(ServiceReminder.defaultMonths) months, whichever comes first.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button {
                            store.save(ServiceReminder(vehicleID: vehicle.id))
                            ReminderNotifier.requestPermission()
                        } label: {
                            Label("Oil Change Reminder", systemImage: "bell.fill")
                                .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(tint)
                        Button("Custom…") { onEdit(ServiceReminder(vehicleID: vehicle.id, item: "")) }
                            .buttonStyle(.bordered)
                            .tint(tint)
                    }
                    .buttonBorderShape(.capsule)
                } else {
                    VStack(spacing: 12) {
                        ForEach(Array(items.enumerated()), id: \.element.reminder.id) { index, item in
                            if index > 0 { Divider() }
                            ReminderRow(reminder: item.reminder, status: item.status, tint: tint,
                                        onLog: { onLog(item.reminder.item) })
                                .contentShape(.rect)
                                .onTapGesture { onEdit(item.reminder) }
                                .contextMenu {
                                    Button("Edit", systemImage: "pencil") { onEdit(item.reminder) }
                                    Button("Log \(item.reminder.item)", systemImage: "wrench.and.screwdriver") { onLog(item.reminder.item) }
                                    Button("Delete", systemImage: "trash", role: .destructive) { store.delete(item.reminder) }
                                }
                        }
                    }
                }
            }
        }
    }

    /// A new reminder for the first common job that doesn't have one yet.
    private func newReminder(existing: [ServiceReminder]) -> ServiceReminder {
        let taken = Set(existing.map { $0.item.lowercased() })
        let item = ServiceRecord.commonItems.first { !taken.contains($0.lowercased()) } ?? ""
        return ServiceReminder(vehicleID: vehicle.id, item: item)
    }
}

struct ReminderRow: View {
    let reminder: ServiceReminder
    let status: ReminderStatus
    let tint: Color
    let onLog: () -> Void

    var body: some View {
        let color = ReminderStyle.color(status.level, tint: tint)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: ServiceRow.symbol(for: [reminder.item]))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(status.needsAttention ? .white : color)
                    .frame(width: 32, height: 32)
                    .background(status.needsAttention ? AnyShapeStyle(color.gradient) : AnyShapeStyle(color.opacity(0.14)),
                                in: .rect(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(reminder.item.isEmpty ? "Service" : reminder.item)
                            .font(.subheadline.weight(.semibold))
                        if status.needsAttention {
                            Pill(status.level == .overdue ? "Overdue" : "Due soon", tint: color)
                        }
                    }
                    Text(ReminderStyle.summary(status, reminder: reminder))
                        .font(.caption)
                        .foregroundStyle(status.level == .overdue ? color : .secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 4)
                if status.needsAttention || status.level == .notLogged {
                    Button("Log", action: onLog)
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)
                        .tint(color)
                }
            }
            if let progress = status.progress {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(color.opacity(0.14))
                        Capsule().fill(color.gradient).frame(width: geo.size.width * min(max(progress, 0.02), 1))
                    }
                }
                .frame(height: 6)
                .padding(.leading, 44)
            }
        }
    }
}

enum ReminderStyle {
    static func color(_ level: ReminderStatus.Level, tint: Color) -> Color {
        switch level {
        case .ok: tint
        case .notLogged: .gray
        case .soon: .orange
        case .overdue: .red
        }
    }

    /// "1,240 mi left · around Mar 3, 2027", "Overdue by 300 mi", "Not logged yet · every 5,000 mi or 12 months"
    static func summary(_ s: ReminderStatus, reminder: ServiceReminder) -> String {
        let interval = Fmt.interval(reminder)
        switch s.level {
        case .notLogged:
            return "Not logged yet. Tap Log to start the count."
        case .overdue:
            if let miles = s.milesLeft, miles <= 0 {
                // Right at the mark rounds to "-0 mi".
                return miles > -0.5 ? "Due now" : "Overdue by \(Fmt.distance(-miles)) \(Fmt.distanceUnit)"
            }
            if let due = s.dueDate {
                return "Was due \(due.formatted(.dateTime.month(.abbreviated).day().year()))"
            }
            return "Overdue"
        case .ok, .soon:
            var parts: [String] = []
            if let miles = s.milesLeft { parts.append("\(Fmt.distance(miles)) \(Fmt.distanceUnit) left") }
            if let next = s.nextDate {
                let estimated = s.estimatedMilesDate == next && s.dueDate != next
                parts.append((estimated ? "around " : "by ") + next.formatted(.dateTime.month(.abbreviated).day().year()))
            }
            return parts.isEmpty ? interval : parts.joined(separator: " · ")
        }
    }
}

// MARK: - Form

struct ReminderForm: View {
    @Environment(LogStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var reminder: ServiceReminder
    @State private var confirmingDelete = false
    let isNew: Bool

    init(reminder: ServiceReminder, isNew: Bool) {
        _reminder = State(initialValue: reminder)
        self.isNew = isNew
    }

    private var tint: Color { store.vehicle(reminder.vehicleID).map(Theme.color(for:)) ?? Theme.accent }

    private var choices: [String] {
        let used = store.services(for: reminder.vehicleID).flatMap(\.items)
        var seen = Set<String>()
        return (ServiceRecord.commonItems + used).filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    private var canSave: Bool {
        !reminder.item.trimmingCharacters(in: .whitespaces).isEmpty
            && ((reminder.intervalMiles ?? 0) > 0 || (reminder.intervalMonths ?? 0) > 0)
    }

    /// Where the reminder would stand with the current settings.
    private var preview: ReminderStatus {
        let fuel = store.fuelEntries(for: reminder.vehicleID)
        let records = store.services(for: reminder.vehicleID)
        let odometer = (fuel.map(\.odometer) + records.compactMap(\.odometer)).max()
        return reminder.status(services: records, currentOdometer: odometer, milesPerDay: Economy.milesPerDay(fuel))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent {
                        HStack {
                            TextField("Service", text: $reminder.item, prompt: Text("e.g. Engine Oil"))
                                .multilineTextAlignment(.trailing)
                                .labelsHidden()
                            Menu {
                                ForEach(choices, id: \.self) { item in
                                    Button(item) { reminder.item = item }
                                }
                            } label: {
                                Image(systemName: "chevron.up.chevron.down")
                            }
                            .menuStyle(.borderlessButton)
                            .fixedSize()
                        }
                    } label: {
                        Label("Service", systemImage: "wrench.and.screwdriver")
                    }
                }

                Section {
                    Toggle(isOn: Binding(
                        get: { reminder.intervalMiles != nil },
                        set: { reminder.intervalMiles = $0 ? ServiceReminder.defaultMiles : nil })) {
                        Label("By distance", systemImage: "road.lanes")
                    }
                    if reminder.intervalMiles != nil {
                        NumberField("Every (\(Fmt.units.distanceName))",
                                    value: $reminder.intervalMiles.shown(Fmt.units.distance(fromMiles:), Fmt.units.miles(fromDistance:)),
                                    format: .number,
                                    prompt: Text(Fmt.distance(ServiceReminder.defaultMiles)))
                            .decimalKeyboard()
                    }
                    Toggle(isOn: Binding(
                        get: { reminder.intervalMonths != nil },
                        set: { reminder.intervalMonths = $0 ? ServiceReminder.defaultMonths : nil })) {
                        Label("By time", systemImage: "calendar")
                    }
                    if let months = reminder.intervalMonths {
                        Stepper(value: Binding(get: { months }, set: { reminder.intervalMonths = $0 }), in: 1...60) {
                            Text(months == 1 ? "Every month" : "Every \(months) months")
                        }
                    }
                } header: {
                    Text("Repeat")
                } footer: {
                    Text("Whichever comes first. Logging a service that includes \(reminder.item.isEmpty ? "this job" : "“\(reminder.item)”") starts the count again.")
                }

                Section("Status") {
                    let s = preview
                    LabeledContent("Next due") {
                        Text(ReminderStyle.summary(s, reminder: reminder))
                            .foregroundStyle(ReminderStyle.color(s.level, tint: tint))
                            .multilineTextAlignment(.trailing)
                    }
                    if let last = s.lastDate {
                        LabeledContent("Last done", value: [last.formatted(.dateTime.month(.abbreviated).day().year()),
                                                          s.lastOdometer.map { Fmt.distance($0) + " " + Fmt.distanceUnit } ?? ""]
                            .filter { !$0.isEmpty }.joined(separator: " · "))
                    }
                }

                if !isNew {
                    Section {
                        Button("Delete Reminder", role: .destructive) { confirmingDelete = true }
                    }
                }
            }
            .formStyle(.grouped)
            .keyboardDoneButton()
            .navigationTitle(isNew ? "New Reminder" : "Edit Reminder")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        reminder.item = reminder.item.trimmingCharacters(in: .whitespaces)
                        store.save(reminder)
                        ReminderNotifier.requestPermission()
                        dismiss()
                    }
                    .disabled(!canSave)
                }
            }
            .confirmationDialog("Delete this reminder?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    store.delete(reminder)
                    dismiss()
                }
            }
        }
        .tint(tint)
        .sheetFrame()
    }
}

// MARK: - Notifications

/// Schedules a local notification for each reminder's next due date on this device.
/// Each device schedules its own from the synced log, so there's nothing to sync.
@MainActor
enum ReminderNotifier {
    private static let prefix = "reminder-"

    static func requestPermission() {
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        }
    }

    static func reschedule(_ store: LogStore) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }

        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: old)

        var attention = 0
        for vehicle in store.vehicles where vehicle.status != .sold {
            for (reminder, status) in store.reminderStatuses(for: vehicle.id) {
                if status.needsAttention { attention += 1 }
                guard let next = status.nextDate, next > .now else { continue }
                var when = Calendar.current.dateComponents([.year, .month, .day], from: next)
                when.hour = 9
                let content = UNMutableNotificationContent()
                content.title = "\(reminder.item) due"
                content.body = "\(vehicle.displayName) is due for \(reminder.item.lowercased()). \(Fmt.interval(reminder)), whichever comes first."
                content.sound = .default
                let request = UNNotificationRequest(identifier: prefix + reminder.id.uuidString, content: content,
                                                    trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false))
                try? await center.add(request)
            }
        }
        // Registration and insurance: a heads-up two weeks ahead (or on the day, if that's sooner).
        let cal = Calendar.current
        for vehicle in store.vehicles where vehicle.status == .active {
            for renewal in vehicle.info?.renewals ?? [] {
                if renewal.needsAttention() { attention += 1 }
                let due = cal.startOfDay(for: renewal.date)
                guard due > .now else { continue }
                let early = cal.date(byAdding: .day, value: -14, to: due) ?? due
                var when = cal.dateComponents([.year, .month, .day], from: early > .now ? early : due)
                when.hour = 9
                let content = UNMutableNotificationContent()
                let verb = renewal.kind == .registration ? "expires" : "renews"
                content.title = "\(renewal.title) \(verb) soon"
                content.body = "\(vehicle.displayName): \(renewal.title.lowercased()) \(verb) "
                    + renewal.date.formatted(.dateTime.month(.wide).day().year()) + "."
                content.sound = .default
                let request = UNNotificationRequest(identifier: prefix + "\(renewal.kind.rawValue)-\(vehicle.id.uuidString)",
                                                    content: content,
                                                    trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false))
                try? await center.add(request)
            }
        }
        // Driver's licenses: a month ahead, since renewing can take a while.
        for driver in store.drivers {
            guard let renewal = driver.licenseRenewal else { continue }
            if renewal.needsAttention() { attention += 1 }
            let due = cal.startOfDay(for: renewal.date)
            guard due > .now else { continue }
            let early = cal.date(byAdding: .day, value: -30, to: due) ?? due
            var when = cal.dateComponents([.year, .month, .day], from: early > .now ? early : due)
            when.hour = 9
            let content = UNMutableNotificationContent()
            content.title = "Driver's license expires soon"
            content.body = "\(driver.displayName)'s license expires " + renewal.date.formatted(.dateTime.month(.wide).day().year()) + "."
            content.sound = .default
            let request = UNNotificationRequest(identifier: prefix + "license-\(driver.id.uuidString)", content: content,
                                                trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false))
            try? await center.add(request)
        }
        try? await center.setBadgeCount(attention)
    }
}
