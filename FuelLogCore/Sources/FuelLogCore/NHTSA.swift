import Foundation

/// The US government's free vehicle data (NHTSA): what a VIN is, and recalls for a model.
/// Only called when the user taps Look Up or Check for Recalls; only the VIN or make/model/year is sent.
public enum NHTSA {
    public enum LookupError: Error, LocalizedError {
        case badVIN, notFound, offline
        public var errorDescription: String? {
            switch self {
            case .badVIN: "A VIN is 17 letters and numbers (no I, O or Q)."
            case .notFound: "No match for that VIN. Check it against your registration or the driver's door sticker."
            case .offline: "Couldn't reach the NHTSA vehicle database. Check your connection and try again."
            }
        }
    }

    public struct Decoded: Equatable, Sendable {
        public var year: Int?
        public var make: String
        public var model: String
        public var trim: String?
        public var engine: String?
        public var drivetrain: String?
        public var body: String?

        /// "Ford F-150", for the vehicle's name.
        public var name: String { [make, model].filter { !$0.isEmpty }.joined(separator: " ") }
        /// "2023 Ford F-150 XLT · 3.5L V6 · 4WD"
        public var summary: String {
            let title = [year.map(String.init), name, trim].compactMap { $0 }.joined(separator: " ")
            return ([title] + [engine, drivetrain].compactMap { $0 }).joined(separator: " · ")
        }
    }

    public struct Recall: Identifiable, Hashable, Sendable {
        public let campaign: String
        public let date: Date?
        public let component: String
        public let summary: String
        public let consequence: String
        public let remedy: String
        /// Don't drive it until it's fixed.
        public let parkIt: Bool
        public var id: String { campaign }

        /// "Power Train: Automatic Transmission"
        public var componentTitle: String {
            component.split(separator: ":").map { $0.trimmingCharacters(in: .whitespaces).lowercased().capitalized }.joined(separator: ": ")
        }
    }

    public static func isPlausibleVIN(_ vin: String) -> Bool {
        vin.count == 17 && vin.allSatisfy { ($0.isASCII && ($0.isLetter || $0.isNumber)) && !"IOQ".contains($0) }
    }

    public static func decodeVIN(_ vin: String, session: URLSession = .shared) async throws -> Decoded {
        let v = vin.uppercased().filter { !$0.isWhitespace }
        guard isPlausibleVIN(v) else { throw LookupError.badVIN }
        let url = URL(string: "https://vpic.nhtsa.dot.gov/api/vehicles/DecodeVinValues/\(v)?format=json")!
        return try parseDecode(try await fetch(url, session))
    }

    public static func recalls(make: String, model: String, year: Int, session: URLSession = .shared) async throws -> [Recall] {
        var c = URLComponents(string: "https://api.nhtsa.gov/recalls/recallsByVehicle")!
        c.queryItems = [URLQueryItem(name: "make", value: make), URLQueryItem(name: "model", value: model),
                        URLQueryItem(name: "modelYear", value: String(year))]
        return try parseRecalls(try await fetch(c.url!, session))
    }

    private static func fetch(_ url: URL, _ session: URLSession) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode == 400 || http.statusCode == 404 { throw LookupError.notFound }
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw LookupError.offline }
            return data
        } catch let e as LookupError {
            throw e
        } catch {
            throw LookupError.offline
        }
    }

    // MARK: Parsing

    public static func parseDecode(_ data: Data) throws -> Decoded {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let r = (json["Results"] as? [[String: Any]])?.first else { throw LookupError.notFound }
        func s(_ key: String) -> String? {
            let v = (r[key] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
            return v.isEmpty || v == "Not Applicable" ? nil : v
        }
        guard let rawMake = s("Make"), let model = s("Model") else { throw LookupError.notFound }
        return Decoded(year: s("ModelYear").flatMap(Int.init), make: niceMake(rawMake), model: model,
                       trim: s("Trim") ?? s("Series"), engine: engine(r: s), drivetrain: s("DriveType").map(drivetrain),
                       body: s("BodyClass"))
    }

    public static func parseRecalls(_ data: Data) throws -> [Recall] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw LookupError.notFound }
        let results = (json["results"] as? [[String: Any]]) ?? []
        let dateFormat = Date.FormatStyle().day(.twoDigits).month(.twoDigits).year()
        func s(_ r: [String: Any], _ k: String) -> String { (r[k] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
        func b(_ r: [String: Any], _ k: String) -> Bool { (r[k] as? Bool) ?? ((r[k] as? String)?.lowercased() == "true") }
        var seen = Set<String>()
        return results.compactMap { r -> Recall? in
            let campaign = s(r, "NHTSACampaignNumber")
            guard !campaign.isEmpty, seen.insert(campaign).inserted else { return nil }
            return Recall(campaign: campaign, date: parseDate(s(r, "ReportReceivedDate"), dateFormat),
                          component: s(r, "Component"), summary: s(r, "Summary"), consequence: s(r, "Consequence"),
                          remedy: s(r, "Remedy"), parkIt: b(r, "parkIt"))
        }
        .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }

    /// NHTSA dates are day/month/year.
    private static func parseDate(_ text: String, _ style: Date.FormatStyle) -> Date? {
        let parts = text.split(separator: "/").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar(identifier: .gregorian).date(from: DateComponents(year: parts[2], month: parts[1], day: parts[0], hour: 12))
    }

    /// "FORD" → "Ford"; short ones like "BMW" or "GMC" stay as they are.
    static func niceMake(_ make: String) -> String {
        make.count <= 3 ? make.uppercased() : make.split(separator: " ").map { $0.lowercased().capitalized }.joined(separator: " ")
    }

    /// "4WD/4-Wheel Drive/4x4" → "4WD"
    static func drivetrain(_ raw: String) -> String {
        String(raw.split(separator: "/").first ?? Substring(raw)).trimmingCharacters(in: .whitespaces)
    }

    /// "3.5L V6", "2.0L 4-cyl Hybrid", "Electric"
    static func engine(r s: (String) -> String?) -> String? {
        let fuel = s("FuelTypePrimary") ?? ""
        let hybrid = (s("ElectrificationLevel") ?? "").contains("HEV")
        if fuel == "Electric" && !hybrid { return "Electric" }
        var parts: [String] = []
        if let l = s("DisplacementL").flatMap(Double.init) {
            parts.append(l.formatted(.number.precision(.fractionLength(1))) + "L")
        }
        if let cyl = s("EngineCylinders") {
            switch s("EngineConfiguration") ?? "" {
            case "V-Shaped": parts.append("V\(cyl)")
            case "In-Line": parts.append("I\(cyl)")
            case let c where c.contains("Horizontal") || c.contains("Flat"): parts.append("H\(cyl)")
            default: parts.append("\(cyl)-cyl")
            }
        }
        if hybrid { parts.append(fuel.isEmpty ? "Hybrid" : "\(fuel) Hybrid") } else if fuel == "Diesel" { parts.append("Diesel") }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }
}
