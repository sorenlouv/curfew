import AppKit
import SwiftUI
import XCTest
@testable import Blocking
@testable import Curfew

final class SiteTableTests: XCTestCase {
    func testTypedTextBecomesWebsites() {
        let typed = splitSites("https://www.YouTube.com/watch?v=1, reddit.com\nnot-a-site  x.com:443 reddit.com")
        XCTAssertEqual(typed.names, ["www.youtube.com", "reddit.com", "x.com"])
        XCTAssertEqual(typed.rejected, ["not-a-site"])
        XCTAssertEqual(splitSites("  ,, ").names, [])
    }

    func testANewRowAddsItsWebsitesAtTheEnd() {
        XCTAssertEqual(SiteDraft(text: "x.com, reddit.com").applied(to: ["reddit.com", "dr.dk"]), ["reddit.com", "dr.dk", "x.com"])
        XCTAssertEqual(SiteDraft(text: " ").applied(to: ["dr.dk"]), ["dr.dk"])
        XCTAssertNil(SiteDraft(text: "dr.dk nonsense").applied(to: []))
    }

    func testAChangeTakesThePlaceOfItsWebsite() {
        let sites = ["a.com", "b.com", "c.com"]
        XCTAssertEqual(SiteDraft(original: "b.com", text: "https://B.org/page").applied(to: sites), ["a.com", "b.org", "c.com"])
        XCTAssertEqual(SiteDraft(original: "b.com", text: "x.com y.com").applied(to: sites), ["a.com", "x.com", "y.com", "c.com"])
        XCTAssertEqual(SiteDraft(original: "b.com", text: "c.com").applied(to: sites), ["a.com", "c.com"])
        XCTAssertEqual(SiteDraft(original: "b.com", text: "").applied(to: sites), ["a.com", "c.com"])
        XCTAssertNil(SiteDraft(original: "b.com", text: "b").applied(to: sites))
    }
}

/// Types into a table hosted in an off-screen window, the way a person would with the keyboard.
@MainActor
final class SiteTableTypingTests: XCTestCase {
    private final class Box: ObservableObject {
        @Published var sites: [String]
        @Published var draft: SiteDraft?
        init(sites: [String], draft: SiteDraft?) {
            self.sites = sites
            self.draft = draft
        }
    }

    private struct Harness: View {
        @ObservedObject var box: Box
        var body: some View {
            SiteTable(sites: $box.sites, draft: $box.draft).padding(20).frame(width: 400)
        }
    }

    /// The table in an editor sheet, whose Return and Escape shortcuts are off while a row is typed.
    private struct SheetHarness: View {
        @ObservedObject var box: Box
        let save: () -> Void
        var body: some View {
            EditorSheet(title: "Edit schedule", saveTitle: "Save changes", canSave: true,
                        shortcuts: box.draft == nil, save: save) {
                SiteTable(sites: $box.sites, draft: $box.draft)
            }
        }
    }

    private final class KeyWindow: NSWindow {
        override var canBecomeKey: Bool { true }
    }

    private var window: NSWindow!

    override func tearDown() {
        window?.orderOut(nil)
        window = nil
    }

    private func host(_ box: Box, save: (() -> Void)? = nil) {
        _ = NSApplication.shared
        window = KeyWindow(contentRect: CGRect(x: -4000, y: -4000, width: 440, height: 420),
                           styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentViewController = save.map { NSHostingController(rootView: AnyView(SheetHarness(box: box, save: $0))) }
            ?? NSHostingController(rootView: AnyView(Harness(box: box)))
        window.orderFrontRegardless()
        window.makeKey()
        settle()
    }

    private func settle(_ seconds: TimeInterval = 0.25) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    private var editor: NSTextView? { window.firstResponder as? NSTextView }

    private func type(_ text: String) {
        for character in text {
            key(String(character), code: 0)
        }
    }

    /// Delivered the way the application delivers a key press: shortcuts get the key down first,
    /// and only an unclaimed key reaches the focused field.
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

    private func pressEscape() {
        key("\u{1b}", code: 53)
        settle()
    }

    func testReturnAndCommaAddWebsitesAndKeepTheRowOpen() throws {
        let box = Box(sites: ["reddit.com"], draft: SiteDraft())
        host(box)
        guard editor != nil else { throw XCTSkip("The new row did not take keyboard focus in an off-screen window.") }
        type("twitch.tv")
        XCTAssertEqual(box.draft?.text, "twitch.tv")
        pressReturn()
        XCTAssertEqual(box.sites, ["reddit.com", "twitch.tv"])
        XCTAssertEqual(box.draft, SiteDraft(), "the new row stays open for the next website")
        XCTAssertNotNil(editor, "the new row keeps keyboard focus")
        type("x.com,")
        XCTAssertEqual(box.sites, ["reddit.com", "twitch.tv", "x.com"])
        XCTAssertEqual(box.draft, SiteDraft())
        type("nope")
        pressReturn()
        XCTAssertEqual(box.sites, ["reddit.com", "twitch.tv", "x.com"])
        XCTAssertEqual(box.draft?.text, "nope", "text that isn't a website stays in its row")
        pressEscape()
        XCTAssertNil(box.draft, "Escape stops typing")
    }

    func testReturnOnAnEmptyNewRowClosesIt() throws {
        let box = Box(sites: ["reddit.com"], draft: SiteDraft())
        host(box)
        guard editor != nil else { throw XCTSkip("The new row did not take keyboard focus in an off-screen window.") }
        pressReturn()
        XCTAssertNil(box.draft)
        XCTAssertEqual(box.sites, ["reddit.com"])
    }

    func testLeavingTheRowAddsWhatWasTyped() throws {
        let box = Box(sites: ["reddit.com"], draft: SiteDraft())
        host(box)
        guard editor != nil else { throw XCTSkip("The new row did not take keyboard focus in an off-screen window.") }
        type("twitch.tv")
        window.makeFirstResponder(nil)
        settle()
        XCTAssertEqual(box.sites, ["reddit.com", "twitch.tv"])
        XCTAssertNil(box.draft)
    }

    func testReturnInARowAddsTheWebsiteInsteadOfSaving() throws {
        let box = Box(sites: ["reddit.com"], draft: SiteDraft())
        var saves = 0
        host(box) { saves += 1 }
        guard editor != nil else { throw XCTSkip("The new row did not take keyboard focus in an off-screen window.") }
        type("twitch.tv")
        pressReturn()
        XCTAssertEqual(box.sites, ["reddit.com", "twitch.tv"])
        XCTAssertEqual(saves, 0, "Return adds the website and leaves the sheet open")
        pressEscape()
        XCTAssertNil(box.draft)
        XCTAssertEqual(saves, 0, "Escape stops typing and leaves the sheet open")
        pressReturn()
        XCTAssertEqual(saves, 1, "once nothing is being typed, Return saves again")
    }

    func testChangingAWebsiteReplacesIt() throws {
        let box = Box(sites: ["reddit.com", "x.com"], draft: SiteDraft(original: "x.com", text: "x.com"))
        host(box)
        guard let editor else { throw XCTSkip("The row did not take keyboard focus in an off-screen window.") }
        editor.selectAll(nil)
        type("threads.net")
        pressReturn()
        XCTAssertEqual(box.sites, ["reddit.com", "threads.net"])
        XCTAssertNil(box.draft)
    }
}
