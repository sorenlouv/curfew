import AppKit
import SwiftUI
import XCTest
@testable import Blocking
@testable import Curfew

/// The application in tests. It answers as the active app, with the test's window as its key window,
/// so SwiftUI moves the keyboard focus with Tab the way it does on screen. It must be the first
/// application object of the test run, so every test that needs one starts it through here.
final class TestApplication: NSApplication {
    /// The window that is key while a test types into it.
    weak var keyboardWindow: NSWindow?
    override var isActive: Bool { true }
    /// Keyboard navigation as set in System Settings, or as a test sets it.
    var fullKeyboardAccess: Bool?
    override var isFullKeyboardAccessEnabled: Bool { fullKeyboardAccess ?? super.isFullKeyboardAccessEnabled }
    override var keyWindow: NSWindow? { keyboardWindow ?? super.keyWindow }
    override var mainWindow: NSWindow? { keyboardWindow ?? super.mainWindow }

    @discardableResult
    static func start() -> NSApplication { TestApplication.shared }
}

/// A view in an off-screen window that takes key presses the way the application delivers them: a
/// key with ⌘ goes to the shortcuts first, and any other key, Return and Escape included, goes to the
/// focused view first. The window offers a key the view doesn't handle to the shortcuts after that.
@MainActor
final class KeyboardWindow {
    private final class Window: NSWindow {
        override var canBecomeKey: Bool { true }
        override var isKeyWindow: Bool { true }
    }

    enum Key {
        case tab, backtab, returnKey, escape, space, delete, left, right, up, down
        case command(Character)

        var event: (characters: String, code: UInt16, flags: NSEvent.ModifierFlags) {
            let arrow: NSEvent.ModifierFlags = [.numericPad, .function]
            switch self {
            case .tab: return ("\t", 48, [])
            case .backtab: return ("\u{19}", 48, .shift)
            case .returnKey: return ("\r", 36, [])
            case .escape: return ("\u{1b}", 53, [])
            case .space: return (" ", 49, [])
            case .delete: return ("\u{7f}", 51, [])
            case .left: return ("\u{F702}", 123, arrow)
            case .right: return ("\u{F703}", 124, arrow)
            case .down: return ("\u{F701}", 125, arrow)
            case .up: return ("\u{F700}", 126, arrow)
            case .command(let character): return (String(character), 0, .command)
            }
        }
    }

    let window: NSWindow

    init(_ view: some View, model: AppModel, groups: GroupStore? = nil, width: CGFloat = 440) {
        let app = TestApplication.start()
        let root = view.frame(width: width).environmentObject(model).environmentObject(groups ?? GroupStore(storage: nil))
        let controller = NSHostingController(rootView: AnyView(root))
        window = Window(contentRect: CGRect(x: -4000, y: -4000, width: width, height: 800), styleMask: [.borderless],
                        backing: .buffered, defer: false)
        // A saved editor dismisses itself, which closes the window. The test still holds it.
        window.isReleasedWhenClosed = false
        window.contentViewController = controller
        window.setContentSize(controller.view.fittingSize)
        (app as? TestApplication)?.keyboardWindow = window
        window.orderFrontRegardless()
        window.makeKey()
        settle(0.5)
    }

    func close() {
        window.orderOut(nil)
        (NSApp as? TestApplication)?.keyboardWindow = nil
    }

    func settle(_ seconds: TimeInterval = 0.2) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    /// Presses a key in the window, or in `target`, such as a sheet the window opened.
    func press(_ key: Key, times: Int = 1, in target: NSWindow? = nil) {
        let window = target ?? window
        let (characters, code, flags) = key.event
        for _ in 0..<times {
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                let made = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: window.windowNumber, context: nil, characters: characters,
                                            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
                // Taken from the application's queue, so it is the current event while it is handled, as on screen.
                NSApp.postEvent(made, atStart: true)
                let event = NSApp.nextEvent(matching: type == .keyDown ? .keyDown : .keyUp, until: .distantPast, inMode: .default, dequeue: true) ?? made
                if type == .keyDown, flags.contains(.command), window.performKeyEquivalent(with: event) { continue }
                window.sendEvent(event)
            }
            settle()
        }
    }

    func type(_ text: String, in target: NSWindow? = nil) {
        let window = target ?? window
        for character in text {
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: window.windowNumber, context: nil, characters: String(character),
                                             charactersIgnoringModifiers: String(character), isARepeat: false, keyCode: 0)!
                window.sendEvent(event)
            }
            settle(0.03)
        }
        settle()
    }

    /// Makes a sheet the window opened the key window, so keys typed into it reach its fields.
    func focus(on sheet: NSWindow) {
        (NSApp as? TestApplication)?.keyboardWindow = sheet
        sheet.makeKey()
        settle(0.3)
    }

    /// The window as it looks now.
    func snapshot(_ path: String) {
        guard let view = window.contentView, let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    /// Where the keyboard focus is, for messages.
    var focus: String {
        guard let responder = window.firstResponder else { return "nothing" }
        if let name = fieldName { return "field '\(name)'" }
        let frame = (responder as? NSView).map { $0.convert($0.bounds, to: nil).integral } ?? .zero
        return "\(Swift.type(of: responder)) at \(frame)"
    }

    /// The text field being typed in, if any.
    var field: NSTextField? { (window.firstResponder as? NSTextView)?.delegate as? NSTextField }

    /// The placeholder of the text field being typed in, which tells the fields apart.
    var fieldName: String? {
        guard let field else { return nil }
        return field.placeholderString ?? field.placeholderAttributedString?.string
    }

    /// The first table in the window, such as the websites of Add block. Nil while it shows none.
    var table: NSTableView? { table(in: window.contentView) }

    private func table(in view: NSView?) -> NSTableView? {
        guard let view else { return nil }
        if let table = view as? NSTableView { return table }
        return view.subviews.lazy.compactMap { self.table(in: $0) }.first
    }

    /// Whether a list, such as the websites table, has the keyboard focus.
    var inList: Bool { window.firstResponder is NSTableView }

    /// Whether a view that SwiftUI makes focusable itself, such as a slider or the days, has the keyboard focus.
    var inSwiftUIControl: Bool { window.firstResponder.map { String(describing: Swift.type(of: $0)) } == "KeyViewProxy" }
}

/// Collects the commands the app sends to the helper.
@MainActor
final class SentCommands {
    var commands: [Command] = []

    func model(_ state: BlockState = BlockState()) -> AppModel {
        let model = AppModel { command in
            await MainActor.run { self.commands.append(command) }
            return Reply(state: state)
        }
        model.state = state
        return model
    }

    var saved: Schedule? {
        for command in commands.reversed() { if case .save(let schedule) = command { return schedule } }
        return nil
    }

    var extended: (id: UUID, sites: [String], until: Date)? {
        for command in commands.reversed() { if case let .extend(id, sites, until) = command { return (id, sites, until) } }
        return nil
    }

    var started: (name: String?, sites: [String], minutes: Int)? {
        for command in commands.reversed() { if case let .start(_, name, sites, minutes) = command { return (name, sites, minutes) } }
        return nil
    }
}
