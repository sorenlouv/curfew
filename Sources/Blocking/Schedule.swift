import Foundation

public struct InputError: LocalizedError {
    public let errorDescription: String?
    public init(_ message: String) { errorDescription = message }
}

public enum Sites {
    public static let news = ["politiken.dk", "berlingske.dk", "dr.dk", "ekstrabladet.dk", "bt.dk"]
    public static let social = ["reddit.com", "old.reddit.com", "x.com", "twitter.com"]
    private static let aliases = [
        "reddit.com": ["old", "new", "www", "np", "m", "sh", "i", "api", "oauth", "mobile"],
        "x.com": ["www", "mobile", "m", "api", "pro"],
        "twitter.com": ["www", "mobile", "m", "api", "tweetdeck"]
    ]

    public static func parse(_ text: String) throws -> [String] {
        try normalize(text.components(separatedBy: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",")))
            .filter { !$0.isEmpty }.map(host))
    }

    /// Reduces a pasted address such as https://x.com/home to its hostname. Only typed input
    /// passes through here. Requests to the helper are validated strictly by `normalize`.
    private static func host(_ item: String) -> String {
        var name = Substring(item)
        if let scheme = name.range(of: "://") { name = name[scheme.upperBound...] }
        name = name.prefix { !"/?#".contains($0) }
        if let user = name.lastIndex(of: "@") { name = name[name.index(after: user)...] }
        if let port = name.lastIndex(of: ":"), name[name.index(after: port)...].allSatisfy(\.isNumber) { name = name[..<port] }
        return String(name)
    }

    public static func normalize(_ input: [String]) throws -> [String] {
        guard (1...256).contains(input.count) else { throw InputError("Enter between 1 and 256 website names.") }
        var names = Set<String>()
        for item in input {
            var name = item.lowercased()
            if name.hasSuffix(".") { name.removeLast() }
            let labels = name.split(separator: ".", omittingEmptySubsequences: false)
            let valid = labels.count >= 2 && name.utf8.count <= 253 && labels.allSatisfy { label in
                (1...63).contains(label.utf8.count) && label.first != "-" && label.last != "-" &&
                label.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
            }
            guard valid, labels.last!.utf8.contains(where: { (97...122).contains($0) }) else {
                throw InputError("Enter a domain such as reddit.com. Check “\(item.prefix(80))”.")
            }
            names.insert(name)
        }
        return names.sorted()
    }

    public static func expanded(_ names: [String]) -> [String] {
        var result = Set(names)
        for name in names {
            if name.hasPrefix("www.") { result.insert(String(name.dropFirst(4))) }
            let base = name.hasPrefix("www.") ? String(name.dropFirst(4)) : name
            for prefix in aliases[base] ?? ["www"] where "\(prefix).\(base)".utf8.count <= 253 {
                result.insert("\(prefix).\(base)")
            }
        }
        return result.sorted()
    }
}

public enum EndRule: Codable, Equatable {
    case duration(Int)
    case localTime(Int)
}

/// The groups and websites a list of websites was made from, as the app keeps it: groups by
/// reference, the websites left out of each group, and the websites typed besides them.
public struct BlockPlan: Codable, Equatable {
    /// The chosen groups.
    public var groupIDs: [UUID]
    /// Websites of a chosen group that are left out. The group itself keeps them.
    public var leftOut: [UUID: [String]]
    /// Websites typed besides the groups, in the order they were added, each once.
    public var websites: [String]

    public init(groupIDs: [UUID] = [], leftOut: [UUID: [String]] = [:], websites: [String] = []) {
        self.groupIDs = groupIDs
        self.leftOut = leftOut
        self.websites = websites
    }
}

public struct Schedule: Codable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    /// What the schedule blocks.
    public var sites: [String]
    /// The groups and websites `sites` was made from. Only the app reads it, to show the schedule as it
    /// was made and to follow changes to its groups. Nil for a schedule saved before groups were kept.
    public var plan: BlockPlan?
    public var weekdays: Set<Int>       // Calendar's Sunday = 1 ... Saturday = 7.
    public var start: Int               // Minute of the local day.
    public var end: EndRule
    public var paused: Bool
    public internal(set) var effectiveFrom: Date

    public init(id: UUID = UUID(), name: String = "", sites: [String] = [],
                weekdays: Set<Int> = Set(1...7), start: Int = 23 * 60, end: EndRule = .localTime(7 * 60),
                paused: Bool = false, effectiveFrom: Date = .distantPast, plan: BlockPlan? = nil) {
        self.id = id
        self.name = name
        self.sites = sites
        self.plan = plan
        self.weekdays = weekdays
        self.start = start
        self.end = end
        self.paused = paused
        self.effectiveFrom = effectiveFrom
    }

    public static var social: Schedule { Schedule(name: "Social", sites: Sites.social) }

    func validated() throws -> Schedule {
        var copy = self
        copy.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...80).contains(copy.name.count) else { throw InputError("Give the schedule a name of up to 80 characters.") }
        guard !weekdays.isEmpty, weekdays.isSubset(of: Set(1...7)) else { throw InputError("Select at least one weekday.") }
        guard (0..<1440).contains(start) else { throw InputError("Choose a valid start time.") }
        switch end {
        case .duration(let minutes): try validateDuration(minutes)
        case .localTime(let minute):
            guard (0..<1440).contains(minute) else { throw InputError("Choose a valid end time.") }
        }
        copy.sites = try Sites.normalize(sites)
        if let plan, plan.groupIDs.count > 256 || plan.websites.count > 256 || plan.leftOut.values.joined().count > 4096 {
            throw InputError("The schedule has too many groups or websites.")
        }
        return copy
    }

    private func wallTime(_ minute: Int, on day: Date, calendar: Calendar) -> Date? {
        // The first valid time after a spring gap; the first occurrence in an autumn fold.
        guard let result = calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0,
                                         of: day, matchingPolicy: .nextTime, repeatedTimePolicy: .first),
              calendar.isDate(day, inSameDayAs: result) else { return nil }
        return result
    }

    private func window(on day: Date, calendar: Calendar) -> DateInterval? {
        guard !paused, weekdays.contains(calendar.component(.weekday, from: day)),
              let from = wallTime(start, on: day, calendar: calendar), from >= effectiveFrom else { return nil }
        let until: Date
        switch end {
        case .duration(let minutes): until = from.addingTimeInterval(Double(minutes) * 60)
        case .localTime(let minute):
            guard let endDay = calendar.date(byAdding: .day, value: minute <= start ? 1 : 0, to: day),
                  let time = wallTime(minute, on: endDay, calendar: calendar) else { return nil }
            until = time
        }
        guard until > from else { return nil }
        return DateInterval(start: from, end: until)
    }

    func currentWindows(at now: Date, calendar: Calendar) -> [DateInterval] {
        let daysBack: Int
        switch end {
        case .duration(let minutes): daysBack = minutes / 1440 + 2
        case .localTime: daysBack = 1
        }
        let today = calendar.startOfDay(for: now)
        return (0...daysBack).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today),
                  let window = window(on: day, calendar: calendar),
                  window.start <= now, now < window.end else { return nil }
            return window
        }
    }

    public func nextStart(after now: Date, calendar: Calendar) -> Date? {
        let today = calendar.startOfDay(for: now)
        for offset in 0...8 {
            if let day = calendar.date(byAdding: .day, value: offset, to: today),
               let window = window(on: day, calendar: calendar), window.start > now { return window.start }
        }
        return nil
    }
}

/// The longest block, in minutes: 7 days.
public let maxDuration = 10080

public func validateDuration(_ minutes: Int) throws {
    guard (1...maxDuration).contains(minutes) else { throw InputError("Choose a duration between 1 minute and 7 days.") }
}

public func localCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .current
    return calendar
}
