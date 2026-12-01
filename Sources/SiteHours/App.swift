import Blocking
import SwiftUI

@main
struct SiteHoursApp: App {
    @StateObject private var model = AppModel()
    var body: some Scene {
        Window("Site Hours", id: "main") {
            Dashboard().environmentObject(model)
        }
        .defaultSize(width: 780, height: 570)
        .windowToolbarStyle(.unified(showsTitle: false))
    }
}

@MainActor
final class AppModel: ObservableObject {
    @Published var state: BlockState?
    @Published var warning: String?
    @Published var working = false
    private var refreshing = false
    private var revision = 0

    func refresh() async {
        guard !working, !refreshing else { return }
        refreshing = true
        let before = revision
        defer { refreshing = false }
        let response = await request(.status)
        if revision == before { display(response) }
    }

    @discardableResult
    func send(_ command: Command) async -> Bool {
        guard !working else { return false }
        revision += 1
        working = true
        defer { working = false }
        let response = await request(command)
        display(response)
        return response.error == nil
    }

    private func display(_ response: Reply) {
        if let value = response.state, state != value { state = value }
        let notice = response.error ?? response.warning
        if warning != notice { warning = notice }
    }

    private func request(_ command: Command) async -> Reply {
        do {
            return try await Self.call(command)
        } catch {
            return Reply(state: nil, error: "Cannot reach the blocking helper. Install Site Hours using its installer package, then reopen the app. \(error.localizedDescription)")
        }
    }

    private static func call(_ command: Command) async throws -> Reply {
        let data = try JSONEncoder().encode(command)
        let connection = NSXPCConnection(machServiceName: serviceName, options: .privileged)
        connection.remoteObjectInterface = NSXPCInterface(with: BlockRPC.self)
        connection.resume()
        defer { connection.invalidate() }
        return try await withCheckedThrowingContinuation { continuation in
            let pending = PendingReply(continuation)
            guard let remote = connection.remoteObjectProxyWithErrorHandler({ pending.finish(.failure($0)) }) as? BlockRPC else {
                pending.finish(.failure(InputError("Invalid helper interface.")))
                return
            }
            remote.perform(data) { bytes in
                pending.finish(Result { try JSONDecoder().decode(Reply.self, from: bytes) })
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + 10) {
                pending.finish(.failure(InputError("The helper did not reply in time.")))
            }
        }
    }
}

private final class PendingReply: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Reply, Error>?
    init(_ continuation: CheckedContinuation<Reply, Error>) { self.continuation = continuation }
    func finish(_ result: Result<Reply, Error>) {
        lock.lock()
        let current = continuation
        continuation = nil
        lock.unlock()
        current?.resume(with: result)
    }
}
