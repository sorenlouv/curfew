import AppKit
import SwiftUI
import XCTest
@testable import Blocking
@testable import Curfew

/// Types into the Now tab's website field in a real window, the way a person would.
@MainActor
final class StartBlockTypingTests: XCTestCase {
    private final class KeyWindow: NSWindow {
        override var canBecomeKey: Bool { true }
    }

    private final class Sent {
        var commands: [Command] = []
    }

    private var window: NSWindow!
    private var storage: UserDefaults!
    private var suite = ""

    override func setUp() async throws {
        suite = "CurfewTests.\(UUID().uuidString)"
        storage = try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    override func tearDown() async throws {
        window?.orderOut(nil)
        window = nil
        storage.removePersistentDomain(forName: suite)
    }

    /// Shows Block now and puts the keyboard focus in its website field. The window fits the form
    /// exactly, so the Block button is its last row. The model has no state, so no schedule row follows it.
    private func host(_ groups: GroupStore, sent: Sent) throws -> NSTextField {
        TestApplication.start()
        let model = AppModel { command in
            await MainActor.run { sent.commands.append(command) }
            return Reply(state: BlockState())
        }
        let view = StartBlock(activeCount: 0, showActive: {}, openSchedules: {})
            .padding(24).frame(width: 440).environmentObject(model).environmentObject(groups)
        let controller = NSHostingController(rootView: view)
        window = KeyWindow(contentRect: CGRect(x: -4000, y: -4000, width: 440, height: 600),
                           styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentViewController = controller
        window.setContentSize(controller.view.fittingSize)
        window.orderFrontRegardless()
        window.makeKey()
        settle()
        guard let field = textField(in: window.contentView), window.makeFirstResponder(field) else {
            throw XCTSkip("The website field did not take keyboard focus in an off-screen window.")
        }
        settle()
        return field
    }

    private func textField(in view: NSView?) -> NSTextField? {
        guard let view else { return nil }
        if let field = view as? NSTextField, field.isEditable { return field }
        for child in view.subviews { if let found = textField(in: child) { return found } }
        return nil
    }

    /// Clicks the middle of the Block button: 44 points tall, 24 points above the window's bottom edge.
    private func pressBlock() {
        let point = CGPoint(x: window.frame.width / 2, y: 24 + 22)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            window.sendEvent(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                                                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        }
        settle(0.5)
    }

    private func settle(_ seconds: TimeInterval = 0.25) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    private func type(_ text: String) {
        for character in text { key(String(character), code: 0) }
    }

    private func key(_ characters: String, code: UInt16) {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                         windowNumber: window.windowNumber, context: nil, characters: characters,
                                         charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
            if type == .keyDown, window.performKeyEquivalent(with: event) { continue }
            window.sendEvent(event)
        }
        settle(0.05)
    }

    private func pressReturn() {
        key("\r", code: 36)
        settle()
    }

    func testReturnAndCommaAddWebsitesAndTheFieldStaysReady() throws {
        let groups = GroupStore(storage: storage)
        let social = ["reddit.com", "x.com", "twitter.com"]
        let field = try host(groups, sent: Sent())
        type("facebook.com")
        pressReturn()
        XCTAssertEqual(groups.websites, social + ["facebook.com"])
        XCTAssertEqual(field.stringValue, "")
        XCTAssertNotNil(field.currentEditor(), "the field keeps keyboard focus for the next website")
        type("https://www.linkedin.com/feed,")
        XCTAssertEqual(groups.websites, social + ["facebook.com", "www.linkedin.com"])
        XCTAssertEqual(field.stringValue, "")
        type("x.com facebook.com")
        pressReturn()
        XCTAssertEqual(groups.websites, social + ["facebook.com", "www.linkedin.com"], "websites already listed aren't added again")
        XCTAssertEqual(field.stringValue, "")
        type("nope")
        pressReturn()
        XCTAssertEqual(groups.websites, social + ["facebook.com", "www.linkedin.com"])
        XCTAssertEqual(field.stringValue, "nope", "text that isn't a website stays in the field")
        XCTAssertEqual(GroupStore(storage: storage).websites, social + ["facebook.com", "www.linkedin.com"], "the list is remembered")
    }

    func testBlockIncludesAWebsiteThatIsStillBeingTyped() throws {
        let groups = GroupStore(storage: storage)
        groups.choose([])
        let sent = Sent()
        let field = try host(groups, sent: sent)
        type("facebook.com")
        pressBlock()
        XCTAssertEqual(groups.websites, ["facebook.com"])
        XCTAssertEqual(field.stringValue, "")
        guard case let .start(_, name, sites, _)? = sent.commands.first(where: { if case .start = $0 { true } else { false } }) else {
            return XCTFail("No block was started: \(sent.commands)")
        }
        XCTAssertEqual(name, "facebook.com")
        XCTAssertEqual(sites, ["facebook.com"])
    }

    func testBlockDoesNotStartWhileTheFieldHoldsSomethingElse() throws {
        let groups = GroupStore(storage: storage)
        let sent = Sent()
        let field = try host(groups, sent: sent)
        type("facebook.com nope")
        pressBlock()
        XCTAssertEqual(groups.websites, ["reddit.com", "x.com", "twitter.com", "facebook.com"],
                       "the website is added, the rest stays to be corrected")
        XCTAssertEqual(field.stringValue, "nope")
        XCTAssertFalse(sent.commands.contains { if case .start = $0 { true } else { false } })
    }
}
