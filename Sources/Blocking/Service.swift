import Foundation

public let serviceName = "dk.sorenlouv.SiteHours.helper"

@objc public protocol BlockRPC {
    func perform(_ request: Data, withReply reply: @escaping (Data) -> Void)
}

public struct Reply: Codable {
    public let state: BlockState?
    public let error: String?
    public let evaluatedAt: Date?
    public init(state: BlockState?, error: String? = nil, evaluatedAt: Date? = nil) {
        self.state = state
        self.error = error
        self.evaluatedAt = evaluatedAt
    }
}

/// Single writer, always called on the daemon's serial queue.
public final class BlockService {
    private let file: URL
    private let hosts: HostsFile
    private var saved: BlockState?
    private let clock: () -> Date
    private let calendar: () -> Calendar

    public init(file: URL, hosts: HostsFile, clock: @escaping () -> Date = Date.init,
                calendar: @escaping () -> Calendar = localCalendar) {
        self.file = file
        self.hosts = hosts
        self.clock = clock
        self.calendar = calendar
    }

    private func read() throws -> BlockState {
        if let saved { return saved }
        do {
            let state = try JSONDecoder().decode(BlockState.self, from: Data(contentsOf: file))
            saved = state
            return state
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return BlockState()
        }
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
            try hosts.enforce(state.blockedSites)
            return Reply(state: state, error: mutationError, evaluatedAt: now)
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
