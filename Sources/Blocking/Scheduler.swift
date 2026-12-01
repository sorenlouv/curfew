import Foundation

/// Runs the same reconciliation path for launch, wall-clock deadlines and XPC requests.
public final class Scheduler {
    private let queue = DispatchQueue(label: serviceName + ".sessions")
    private let service: BlockService
    private let deadline: (Date) -> DispatchWallTime
    private let calendar: () -> Calendar
    private let onError: (String) -> Void
    private var lastError: String?
    private let timer: DispatchSourceTimer
    public private(set) lazy var endpoint = ServiceEndpoint(service: service, queue: queue) { [weak self] in
        self?.arm(after: $0)
    }

    public init(service: BlockService, calendar: @escaping () -> Calendar = localCalendar,
                deadline: @escaping (Date) -> DispatchWallTime = Scheduler.wallDeadline,
                onError: @escaping (String) -> Void) {
        self.service = service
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

    private func arm(after reply: Reply) {
        if let error = reply.error, lastError != error { onError(error) }
        lastError = reply.error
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
