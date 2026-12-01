import Foundation

/// Runs the same reconciliation path for launch, wall-clock deadlines and XPC requests.
public final class Scheduler {
    private let queue: DispatchQueue
    private let service: BlockService
    private var watcher: DispatchSourceFileSystemObject?
    private let deadline: (Date) -> DispatchWallTime
    private let calendar: () -> Calendar
    private let onError: (String) -> Void
    private var lastError: String?
    private let timer: DispatchSourceTimer
    public private(set) lazy var endpoint = ServiceEndpoint(service: service, queue: queue) { [weak self] in
        self?.arm(after: $0)
    }

    public init(service: BlockService, queue: DispatchQueue = DispatchQueue(label: serviceName + ".sessions"),
                calendar: @escaping () -> Calendar = localCalendar,
                deadline: @escaping (Date) -> DispatchWallTime = Scheduler.wallDeadline,
                onError: @escaping (String) -> Void) {
        self.service = service
        self.queue = queue
        self.calendar = calendar
        self.deadline = deadline
        self.onError = onError
        timer = DispatchSource.makeTimerSource(queue: queue)
    }

    public static func wallDeadline(_ date: Date) -> DispatchWallTime {
        let seconds = date.timeIntervalSince1970
        return DispatchWallTime(timespec: timespec(tv_sec: Int(seconds),
                                                   tv_nsec: Int(seconds.truncatingRemainder(dividingBy: 1) * 1e9)))
    }

    public func start() {
        // Initialize the shared endpoint before the listener can start accepting connections.
        _ = endpoint
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            arm(after: service.run(.status))
        }
        timer.schedule(wallDeadline: .now())
        timer.resume()
    }

    /// Reconciles as soon as the hosts file is edited, replaced or deleted, as SelfControl does.
    /// The periodic reconciliation remains the fallback.
    public func watch(_ file: URL) {
        queue.async { [weak self] in self?.observe(file) }
    }

    private func observe(_ file: URL) {
        watcher?.cancel()
        watcher = nil
        let descriptor = open(file.path, O_EVTONLY)
        guard descriptor >= 0 else {
            // The file is missing. The next reconciliation recreates it during a block.
            queue.asyncAfter(deadline: .now() + 1) { [weak self] in self?.observe(file) }
            return
        }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .extend, .delete, .rename, .link, .revoke], queue: queue)
        source.setEventHandler { [weak self, unowned source] in
            guard let self else { return }
            // A replaced file is a new inode, so follow the path again before reconciling.
            if !source.data.isDisjoint(with: [.delete, .rename, .link, .revoke]) { observe(file) }
            arm(after: service.run(.status))
        }
        source.setCancelHandler { close(descriptor) }
        watcher = source
        source.resume()
    }

    private func arm(after reply: Reply) {
        let problem = reply.error ?? reply.warning
        if let problem, lastError != problem { onError(problem) }
        lastError = problem
        let now = reply.evaluatedAt ?? Date()
        // A wall timer fires after missed sleep deadlines. Also retry failures and observe
        // changes to the time zone, clock, and hosts file while the GUI is closed.
        let cal = calendar()
        var boundary = now.addingTimeInterval(reply.error == nil ? 30 : 2)
        if let state = reply.state {
            for expiry in state.sessions.map(\.expiry) { boundary = min(boundary, expiry) }
            for schedule in state.schedules {
                if let next = schedule.nextStart(after: now, calendar: cal) { boundary = min(boundary, next) }
            }
        }
        timer.schedule(wallDeadline: deadline(boundary), leeway: .milliseconds(50))
    }
}
