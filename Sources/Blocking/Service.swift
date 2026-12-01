import Foundation

public let serviceName = "dk.sorenlouv.SiteHours.helper"

@objc public protocol BlockRPC {
    func perform(_ request: Data, withReply reply: @escaping (Data) -> Void)
}

public struct Reply: Codable {
    public let state: BlockState?
    public let error: String?
    /// A degraded layer or a recovery. The request itself succeeded.
    public let warning: String?
    public let evaluatedAt: Date?
    public init(state: BlockState?, error: String? = nil, warning: String? = nil, evaluatedAt: Date? = nil) {
        self.state = state
        self.error = error
        self.warning = warning
        self.evaluatedAt = evaluatedAt
    }
}

/// Single writer, always called on the daemon's serial queue.
public final class BlockService {
    private let file: URL
    private let hosts: HostsFile
    private let filter: PacketFilter?
    private var saved: BlockState?
    private var recovery: String?
    private let clock: () -> Date
    private let calendar: () -> Calendar

    public init(file: URL, hosts: HostsFile, filter: PacketFilter? = nil, clock: @escaping () -> Date = Date.init,
                calendar: @escaping () -> Calendar = localCalendar) {
        self.file = file
        self.hosts = hosts
        self.filter = filter
        self.clock = clock
        self.calendar = calendar
    }

    private func read() throws -> BlockState {
        if let saved { return saved }
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return BlockState()
        }
        if let state = try? JSONDecoder().decode(BlockState.self, from: data) {
            saved = state
            return state
        }
        // An unreadable file must not stop enforcement or strand entries in the hosts file.
        // Keep a copy and continue with every schedule and session that still decodes.
        let copy = file.appendingPathExtension("unreadable")
        try? FileManager.default.removeItem(at: copy)
        try FileManager.default.copyItem(at: file, to: copy)
        recovery = "The saved blocks could not be read in full. The previous file was kept at \(copy.path)."
        return BlockState.salvaged(from: data)
    }

    private func persist(_ state: BlockState) throws {
        if state != saved {
            try JSONEncoder().encode(state).write(to: file, options: .atomic)
            saved = state
        }
    }

    public func run(_ command: Command) -> Reply {
        do {
            let now = clock()
            let cal = calendar()
            var state = try read()
            state.reconcile(at: now, calendar: cal)
            // Commit due snapshots even if the arriving edit is invalid.
            try persist(state)
            var mutationError: String?
            do {
                try state.apply(command, at: now)
                state.reconcile(at: now, calendar: cal)
                try persist(state)
            } catch {
                mutationError = error.localizedDescription
                state = saved ?? state
            }
            // Persist first so an interrupted enforcement is replayed on startup.
            let sites = state.blockedSites
            var warning = recovery
            recovery = nil
            // The layers are independent: a firewall failure leaves the hosts entries in force.
            do { try filter?.enforce(sites) } catch { warning = warning ?? error.localizedDescription }
            try hosts.enforce(sites)
            return Reply(state: state, error: mutationError, warning: warning, evaluatedAt: now)
        } catch {
            return Reply(state: saved, error: error.localizedDescription)
        }
    }
}

public final class ServiceEndpoint: NSObject, BlockRPC {
    private let queue: DispatchQueue
    private let service: BlockService
    private let changed: (Reply) -> Void

    public init(service: BlockService, queue: DispatchQueue, changed: @escaping (Reply) -> Void = { _ in }) {
        self.service = service
        self.queue = queue
        self.changed = changed
    }

    public func perform(_ request: Data, withReply reply: @escaping (Data) -> Void) {
        queue.async {
            let response: Reply
            do {
                guard request.count <= 256 * 1024 else { throw InputError("Request too large.") }
                let command = try JSONDecoder().decode(Command.self, from: request)
                response = self.service.run(command)
                self.changed(response)
            } catch {
                response = Reply(state: nil, error: error.localizedDescription)
            }
            reply((try? JSONEncoder().encode(response)) ?? Data())
        }
    }
}
