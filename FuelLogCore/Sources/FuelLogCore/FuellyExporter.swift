import Foundation

/// Writes the log as a Fuelly-style CSV, so it can be opened in a spreadsheet, kept as a backup,
/// or imported back into Fuel Log (or Fuelly).
///
/// Three extra columns make a round trip lossless and safe to repeat: "Dashboard MPG",
/// "Vehicle ID" and "Fuel Log ID". Re-importing the same file never creates duplicates.
public enum FuellyExporter {
    static let columns = [
        "Type", "MPG", "Date", "Time", "Vehicle", "Odometer", "Filled Up", "Cost/Gallon", "Gallons",
        "Total Cost", "Octane", "Gas Brand", "Location", "Tags", "Payment Type", "Tire Pressure", "Notes",
        "Services", "Dashboard MPG", "Vehicle ID", "Fuel Log ID",
    ]

    public static func csv(vehicles: [Vehicle], fuel: [FuelEntry], services: [ServiceRecord]) -> String {
        let date = formatter("yyyy-MM-dd")
        let time = formatter("h:mm a")
        let names = Dictionary(uniqueKeysWithValues: vehicles.map { ($0.id, exportName($0)) })
        var tanks: [UUID: TankResult] = [:]
        for v in vehicles {
            tanks.merge(Economy.tanks(fuel.filter { $0.vehicleID == v.id })) { a, _ in a }
        }

        var lines = [columns.map(escape).joined(separator: ",")]
        var rows: [(Date, [String])] = []

        for e in fuel {
            guard let name = names[e.vehicleID] else { continue }
            let fill = e.missedPrevious ? "Reset" : (e.fill == .partial ? "Partial" : "Full")
            rows.append((e.date, [
                "Gas", tanks[e.id].map { num($0.mpg, 2) } ?? "", date.string(from: e.date), time.string(from: e.date),
                name, num(e.odometer, 1), fill, e.pricePerGallon.map { num($0, 3) } ?? "", num(e.gallons, 3),
                e.cost.map { num($0, 2) } ?? "", e.octane.map(String.init) ?? "", e.station, "", "",
                e.paymentType, "", e.notes, "", e.dashboardMPG.map { num($0, 1) } ?? "",
                e.vehicleID.uuidString, e.id.uuidString,
            ]))
        }
        for r in services {
            guard let name = names[r.vehicleID] else { continue }
            rows.append((r.date, [
                "Service", "", date.string(from: r.date), time.string(from: r.date), name,
                r.odometer.map { num($0, 1) } ?? "", "", "", "", r.cost.map { num($0, 2) } ?? "", "", "",
                r.location, "", "", "", r.notes, r.items.joined(separator: ", "), "",
                r.vehicleID.uuidString, r.id.uuidString,
            ]))
        }
        // Newest first, like Fuelly.
        for (_, row) in rows.sorted(by: { $0.0 > $1.0 }) {
            lines.append(row.map(escape).joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// "SOLD 2022 Toyota Tacoma", the naming the importer reads back.
    static func exportName(_ v: Vehicle) -> String {
        let prefix = switch v.status {
        case .active: ""
        case .rental: "RENTAL "
        case .sold: "SOLD "
        }
        return prefix + v.displayName
    }

    static func num(_ v: Double, _ maxDigits: Int) -> String {
        v.formatted(.number.precision(.fractionLength(0...maxDigits)).grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
    }

    static func escape(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = format
        return f
    }
}
