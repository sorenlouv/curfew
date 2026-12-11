import Blocking
import SwiftUI

@main
struct CurfewApp: App {
    private static let dashboardID = "main"
    @NSApplicationDelegateAdaptor(CurfewAppDelegate.self) private var delegate
    @Environment(\.openWindow) private var openWindow
    @StateObject private var model = AppModel()
    @StateObject private var groups = GroupStore()

    init() {
        GroupStore.adopt(UserDefaults.standard.persistentDomain(forName: "dk.sorenlouv.SiteHours"), into: .standard)
    }

    var body: some Scene {
        delegate.openDashboard = { [openWindow] in openWindow(id: Self.dashboardID) }
        return windows
    }

    @SceneBuilder private var windows: some Scene {
        Window("Curfew", id: Self.dashboardID) {
            Dashboard().environmentObject(model).environmentObject(groups)
        }
        .defaultSize(width: 480, height: 640)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About Curfew") {
                    NSApp.orderFrontStandardAboutPanel(options: aboutPanelOptions(Bundle.main.infoDictionary))
                }
            }
            HelpCommands()
        }

        Window("Keyboard Shortcuts", id: KeyboardShortcuts.windowID) {
            KeyboardShortcuts()
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
    }
}

@MainActor
final class CurfewAppDelegate: NSObject, NSApplicationDelegate {
    var openDashboard: (() -> Void)?

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard !flag, let openDashboard else { return true }
        openDashboard()
        return false
    }
}

/// Curfew has no help book. In its place the Help menu opens the keyboard shortcuts, with ⌘/.
struct HelpCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .help) {
            Button("Keyboard Shortcuts") { openWindow(id: KeyboardShortcuts.windowID) }
                .keyboardShortcut("/", modifiers: .command)
        }
    }
}

/// The About panel shows the version and, in place of the build number, the commit the app was
/// built from, such as “Version 1.1 (21e8e5c)”, so a running copy can be traced to its source.
/// The commit is written into the app by scripts/package.sh. A build without one shows the build number.
func aboutPanelOptions(_ info: [String: Any]?) -> [NSApplication.AboutPanelOptionKey: Any] {
    guard let revision = info?["CurfewRevision"] as? String, !revision.isEmpty else { return [:] }
    return [.version: revision]
}

@MainActor
final class AppModel: ObservableObject {
    @Published var state: BlockState?
    @Published var warning: String?
    @Published var working = false
    private var refreshing = false
    private var revision = 0
    private let call: (Command) async throws -> Reply

    /// The transport can be replaced to show the interface without a helper.
    init(call: @escaping (Command) async throws -> Reply = AppModel.helper) {
        self.call = call
    }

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
        // Blocks start and end, and schedules change, with the same motion wherever they are shown.
        if let value = response.state, state != value { withAnimation(.smooth(duration: 0.3)) { state = value } }
        let notice = response.error ?? response.warning
        if warning != notice { warning = notice }
    }

    private func request(_ command: Command) async -> Reply {
        do {
            return try await call(command)
        } catch {
            return Reply(state: nil, error: "The helper did not answer. \(error.localizedDescription)")
        }
    }

    nonisolated static func helper(_ command: Command) async throws -> Reply {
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
