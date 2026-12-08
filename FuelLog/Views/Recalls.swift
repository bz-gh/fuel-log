import SwiftUI
import FuelLogCore

/// Safety recalls NHTSA lists for this car's make, model and year.
struct RecallsView: View {
    @Environment(LogStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let vehicle: Vehicle
    @State private var state: LoadState = .loading
    @State private var expanded: Set<String> = []

    enum LoadState {
        case loading
        /// `guessed`: make and model came from the car's name, not its VIN, so a miss may just be a naming mismatch.
        case loaded(make: String, model: String, year: Int, guessed: Bool, [NHTSA.Recall])
        case failed(String)
    }

    var body: some View {
        NavigationStack {
            Group {
                switch state {
                case .loading:
                    ProgressView("Checking NHTSA…").frame(maxWidth: .infinity, maxHeight: .infinity)
                case .failed(let message):
                    ContentUnavailableView {
                        Label("Couldn't Check Recalls", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(message)
                    } actions: {
                        Button("Try Again") { Task { await load() } }
                    }
                case .loaded(let make, let model, let year, let guessed, let recalls):
                    if recalls.isEmpty && guessed {
                        ContentUnavailableView {
                            Label("No Match Found", systemImage: "magnifyingglass")
                        } description: {
                            Text("NHTSA has nothing under \"\(make) \(model)\" for \(String(year)). That can just mean the name differs from NHTSA's. "
                                 + "Add the VIN under Edit Vehicle for an exact match.")
                        }
                    } else if recalls.isEmpty {
                        ContentUnavailableView {
                            Label("No Recalls", systemImage: "checkmark.shield.fill")
                        } description: {
                            Text("NHTSA lists no safety recalls for the \(String(year)) \(make) \(model).")
                        }
                    } else {
                        list(recalls, title: "\(year) \(make) \(model)")
                    }
                }
            }
            .navigationTitle("Recalls")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .task { await load() }
        .tint(Theme.color(for: vehicle))
        .sheetFrame()
    }

    private func list(_ recalls: [NHTSA.Recall], title: String) -> some View {
        List {
            Section {
                ForEach(recalls) { recall in
                    VStack(alignment: .leading, spacing: 8) {
                        if recall.parkIt {
                            Label("Park it: don't drive until this is fixed", systemImage: "exclamationmark.octagon.fill")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.red)
                        }
                        Text(recall.componentTitle).font(.headline)
                        Text([recall.date?.formatted(date: .abbreviated, time: .omitted), "Campaign \(recall.campaign)"]
                                .compactMap { $0 }.joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(recall.summary)
                            .font(.callout)
                            .lineLimit(expanded.contains(recall.id) ? nil : 3)
                        if expanded.contains(recall.id) {
                            if !recall.consequence.isEmpty { labelled("Risk", recall.consequence) }
                            if !recall.remedy.isEmpty { labelled("Fix", recall.remedy) }
                        }
                        HStack {
                            Button(expanded.contains(recall.id) ? "Less" : "More") {
                                withAnimation { expanded.toggle(recall.id) }
                            }
                            Spacer()
                            if isOnTimeline(recall) {
                                Label("On Timeline", systemImage: "checkmark").foregroundStyle(.secondary)
                            } else {
                                Button("Add to Timeline") { addToTimeline(recall) }
                            }
                        }
                        .font(.subheadline.weight(.semibold))
                        .buttonStyle(.borderless)
                    }
                    .padding(.vertical, 4)
                }
            } header: {
                Text("\(recalls.count) recall\(recalls.count == 1 ? "" : "s") for the \(title)")
            } footer: {
                Text("These cover the model and year, not necessarily your car. A dealer can tell you if yours still needs the fix, for free. "
                     + "From NHTSA; only the make, model and year were sent.")
            }
        }
    }

    private func labelled(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
            Text(text).font(.callout)
        }
    }

    private func isOnTimeline(_ recall: NHTSA.Recall) -> Bool {
        store.events(for: vehicle.id).contains { $0.kind == .recall && $0.notes.contains(recall.campaign) }
    }

    private func addToTimeline(_ recall: NHTSA.Recall) {
        store.save(VehicleEvent(vehicleID: vehicle.id, date: .now, kind: .recall, title: recall.componentTitle,
                                notes: "NHTSA campaign \(recall.campaign). \(recall.remedy)"))
    }

    private func load() async {
        state = .loading
        var info = vehicle.info ?? VehicleInfo()
        var year = vehicle.year
        if info.make == nil || info.model == nil || year == nil, let vin = vehicle.vin, NHTSA.isPlausibleVIN(vin),
           let d = try? await NHTSA.decodeVIN(vin) {
            info.make = d.make
            info.model = d.model
            year = year ?? d.year
        }
        let guessed = info.make == nil || info.model == nil
        let words = vehicle.name.split(separator: " ", maxSplits: 1).map(String.init)
        guard let make = info.make ?? words.first, let model = info.model ?? words.dropFirst().first, let year else {
            state = .failed("Add the car's year and make & model (or its VIN) under Edit Vehicle, then check again.")
            return
        }
        do {
            var found = try await NHTSA.recalls(make: make, model: model, year: year)
            var usedModel = model
            // "RAV4 Hybrid" → "RAV4": names often carry extra words NHTSA doesn't use.
            if found.isEmpty, guessed, let first = model.split(separator: " ").first.map(String.init), first != model {
                found = try await NHTSA.recalls(make: make, model: first, year: year)
                if !found.isEmpty { usedModel = first }
            }
            state = .loaded(make: make, model: usedModel, year: year, guessed: guessed, found)
        } catch {
            state = .failed(error.localizedDescription)
        }
    }
}
