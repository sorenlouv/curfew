import Foundation

public struct Session: Identifiable, Codable, Equatable {
    public let id: UUID
    public let scheduleID: UUID?
    public let name: String
    /// Only ever grows while the block runs.
    public internal(set) var sites: [String]
    public let start: Date
    /// Only ever moves later while the block runs.
    public internal(set) var expiry: Date
}

public enum Command: Codable {
    case status
    case start(id: UUID, name: String? = nil, sites: [String], minutes: Int)
    /// Adds websites to a running block and moves its end to `until`. A block never loses a website
    /// and never ends earlier, so the request is the same when it is repeated.
    case extend(id: UUID, sites: [String], until: Date)
    case save(Schedule)
    case pause(UUID, Bool)
    case delete(UUID)
}

public struct BlockState: Codable, Equatable {
    public private(set) var schedules: [Schedule]
    public private(set) var sessions: [Session] = []
    public init(schedules: [Schedule] = []) { self.schedules = schedules }

    public var blockedSites: Set<String> { Set(sessions.flatMap(\.sites)) }

    /// Reads each schedule and session on its own, so one unreadable entry does not discard the rest.
    static func salvaged(from data: Data) -> BlockState {
        var state = BlockState()
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return state }
        func entries<T: Decodable>(_ key: String) -> [T]? {
            (object[key] as? [Any])?.compactMap { entry in
                guard JSONSerialization.isValidJSONObject(entry),
                      let json = try? JSONSerialization.data(withJSONObject: entry) else { return nil }
                return try? JSONDecoder().decode(T.self, from: json)
            }
        }
        if let schedules: [Schedule] = entries("schedules") { state.schedules = schedules }
        state.sessions = entries("sessions") ?? []
        return state
    }

    mutating func reconcile(at now: Date, calendar: Calendar) {
        sessions.removeAll { $0.expiry <= now }
        for schedule in schedules where !schedule.paused {
            for window in schedule.currentWindows(at: now, calendar: calendar) {
                guard !sessions.contains(where: { $0.scheduleID == schedule.id && $0.start == window.start }) else { continue }
                sessions.append(Session(id: UUID(), scheduleID: schedule.id, name: schedule.name,
                                        sites: Sites.expanded(schedule.sites), start: window.start, expiry: window.end))
            }
        }
    }

    mutating func apply(_ command: Command, at now: Date) throws {
        switch command {
        case .status: break
        case let .start(id, name, sites, minutes):
            try validateDuration(minutes)
            let sites = Sites.expanded(try Sites.normalize(sites))
            guard !sessions.contains(where: { $0.id == id }) else { return }
            let name = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            sessions.append(Session(id: id, scheduleID: nil, name: (1...80).contains(name.count) ? name : "Block Now", sites: sites,
                                    start: now, expiry: now.addingTimeInterval(Double(minutes) * 60)))
        case let .extend(id, sites, until):
            guard let index = sessions.firstIndex(where: { $0.id == id }) else { throw InputError("This block has ended.") }
            guard until <= now.addingTimeInterval(Double(maxDuration) * 60) else {
                throw InputError("A block can end at most 7 days from now.")
            }
            let added = sites.isEmpty ? [] : Sites.expanded(try Sites.normalize(sites))
            sessions[index].sites = Set(sessions[index].sites).union(added).sorted()
            sessions[index].expiry = max(sessions[index].expiry, until)
        case .save(let input):
            var schedule = try input.validated()
            schedule.effectiveFrom = now
            if let index = schedules.firstIndex(where: { $0.id == schedule.id }) {
                schedule.paused = schedules[index].paused
                schedules[index] = schedule
            } else {
                schedules.append(schedule)
            }
        case let .pause(id, paused):
            guard let index = schedules.firstIndex(where: { $0.id == id }) else { throw InputError("Schedule was deleted.") }
            if schedules[index].paused != paused {
                schedules[index].paused = paused
                schedules[index].effectiveFrom = now
            }
        case .delete(let id):
            schedules.removeAll { $0.id == id }
        }
    }
}
