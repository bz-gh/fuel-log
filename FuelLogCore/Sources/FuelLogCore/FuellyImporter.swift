import Foundation

public enum CSV {
    /// Parses RFC 4180 CSV: quoted fields, doubled quotes, commas and newlines inside quotes.
    public static func parse(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        let chars = Array(text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if inQuotes {
                if c == "\"" {
                    if i + 1 < chars.count, chars[i + 1] == "\"" {
                        field.append("\"")
                        i += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(c)
                }
            } else {
                switch c {
                case "\"": inQuotes = true
                case ",": row.append(field); field = ""
                case "\n", "\r\n", "\r": row.append(field); field = ""; rows.append(row); row = []
                default: field.append(c)
                }
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows.filter { !($0.count == 1 && $0[0].isEmpty) }
    }
}

public struct ImportResult: Sendable {
    public var vehicles: [Vehicle] = []
    public var fuel: [FuelEntry] = []
    public var services: [ServiceRecord] = []
    public var warnings: [String] = []
}

public enum ImportError: LocalizedError {
    case missingColumns([String])
    case empty

    public var errorDescription: String? {
        switch self {
        case .missingColumns(let cols): "This doesn't look like a Fuelly/GasBuddy export. Missing columns: \(cols.joined(separator: ", "))."
        case .empty: "The file has no rows."
        }
    }
}

/// Reads the CSV that Fuelly (GasBuddy's fuel log) exports.
public enum FuellyImporter {
    public static func parse(_ text: String, now: Date = .now) throws -> ImportResult {
        let rows = CSV.parse(text)
        guard let header = rows.first, rows.count > 1 else { throw ImportError.empty }
        let index = Dictionary(header.enumerated().map { ($1.trimmingCharacters(in: .whitespaces), $0) },
                               uniquingKeysWith: { a, _ in a })
        let required = ["Vehicle", "Date", "Odometer"]
        let missing = required.filter { index[$0] == nil }
        guard missing.isEmpty else { throw ImportError.missingColumns(missing) }

        var result = ImportResult()
        var vehicleIDs: [String: UUID] = [:]

        for (n, row) in rows.dropFirst().enumerated() {
            func col(_ name: String) -> String {
                guard let i = index[name], i < row.count else { return "" }
                return row[i].trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let line = n + 2
            let rawVehicle = col("Vehicle")
            guard !rawVehicle.isEmpty else { continue }
            guard let date = parseDate(col("Date"), time: col("Time")) else {
                result.warnings.append("Line \(line): couldn't read date \"\(col("Date"))\", skipped.")
                continue
            }

            let vehicleID: UUID
            if let id = vehicleIDs[rawVehicle] {
                vehicleID = id
            } else {
                let parsed = parseVehicleName(rawVehicle)
                // Files exported by Fuel Log carry the original IDs, so a restore lines up exactly.
                let v = Vehicle(id: UUID(uuidString: col("Vehicle ID")) ?? UUID(), name: parsed.name,
                                year: parsed.year, status: parsed.status, importKey: rawVehicle)
                vehicleIDs[rawVehicle] = v.id
                result.vehicles.append(v)
                vehicleID = v.id
            }

            let odometer = number(col("Odometer"))
            let ownID = UUID(uuidString: col("Fuel Log ID"))
            let key = ownID.map { "fuellog|\($0.uuidString)" }
                ?? "fuelly|\(rawVehicle)|\(col("Date")) \(col("Time"))|\(col("Odometer"))|\(col("Type"))"
            let place = col("Location").isEmpty ? col("Gas Brand") : col("Location")

            if col("Type").caseInsensitiveCompare("Service") == .orderedSame {
                let items = col("Services").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                result.services.append(ServiceRecord(
                    id: ownID ?? UUID(), vehicleID: vehicleID, date: date, odometer: odometer, cost: number(col("Total Cost")),
                    items: items, location: place, notes: col("Notes"), importKey: key))
                continue
            }

            guard let odometer, let gallons = number(col("Gallons")), gallons > 0 else {
                result.warnings.append("Line \(line): missing odometer or gallons, skipped.")
                continue
            }

            // Fuel Log's own column first; otherwise a note that is only a number is a trip-computer reading.
            var notes = col("Notes")
            var dashboard = number(col("Dashboard MPG"))
            if dashboard == nil, let value = Double(notes), (5...150).contains(value) {
                dashboard = value
                notes = ""
            }

            let fillCol = col("Filled Up").lowercased()
            if date > now {
                result.warnings.append("Line \(line): \(rawVehicle) fill-up is dated \(col("Date")), which is in the future.")
            }

            result.fuel.append(FuelEntry(
                id: ownID ?? UUID(), vehicleID: vehicleID, date: date, odometer: odometer, gallons: gallons,
                pricePerGallon: number(col("Cost/Gallon")), totalCost: number(col("Total Cost")),
                fill: fillCol == "partial" ? .partial : .full,
                missedPrevious: fillCol == "reset",
                dashboardMPG: dashboard, octane: parseOctane(col("Octane")),
                station: place, paymentType: col("Payment Type"), notes: notes, importKey: key))
        }
        return result
    }

    /// "SOLD ‘22 Toyota Tacoma" → ("Toyota Tacoma", 2022, .sold)
    public static func parseVehicleName(_ raw: String) -> (name: String, year: Int?, status: Vehicle.Status) {
        var s = raw.trimmingCharacters(in: .whitespaces)
        var status = Vehicle.Status.active
        for (prefix, st) in [("SOLD", Vehicle.Status.sold), ("RENTAL", .rental)] {
            if s.uppercased().hasPrefix(prefix + " ") {
                s = String(s.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                status = st
            }
        }
        var year: Int?
        let parts = s.split(separator: " ", maxSplits: 1).map(String.init)
        if var token = parts.first {
            if let c = token.first, "‘’'`".contains(c) { token.removeFirst() }
            if token.count == 2 || token.count == 4, let n = Int(token) {
                year = token.count == 2 ? 2000 + n : n
                s = parts.count > 1 ? parts[1] : s
            }
        }
        return (s, year, status)
    }

    static func number(_ s: String) -> Double? {
        let cleaned = s.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "$", with: "")
        return Double(cleaned.trimmingCharacters(in: .whitespaces))
    }

    static func parseOctane(_ s: String) -> Int? {
        guard let r = s.range(of: #"\d{2,3}"#, options: .regularExpression) else { return nil }
        return Int(s[r])
    }

    static func parseDate(_ date: String, time: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        if !time.isEmpty {
            f.dateFormat = "yyyy-MM-dd h:mm a"
            if let d = f.date(from: "\(date) \(time)") { return d }
        }
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: date)
    }
}
