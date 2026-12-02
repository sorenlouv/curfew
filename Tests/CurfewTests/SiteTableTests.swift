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
        init(sites: [String], draft: SiteDraft? = nil) {
            self.sites = sites
            self.draft = draft
        }
    }

    private struct Harness: View {
        @ObservedObject var box: Box
        var body: some View {
            SiteTable(sites: $box.sites, draft: $box.draft).padding(20)
        }
    }

    /// The table in an editor sheet, whose Return and Escape shortcuts give way while a website is typed.
    private struct SheetHarness: View {
        @ObservedObject var box: Box
        let save: () -> Void
        let cancel: () -> Void
        var body: some View {
            EditorSheet(title: "Edit schedule", saveTitle: "Save changes", canSave: true, save: save, cancel: cancel) {
                SiteTable(sites: $box.sites, draft: $box.draft)
            }
        }
    }

    private var keyboard: KeyboardWindow!

    override func tearDown() async throws {
        await MainActor.run {
            keyboard?.close()
            keyboard = nil
        }
    }

    /// Shows the view and puts the keyboard focus in the field for new websites.
    private func host(_ view: some View) throws {
        keyboard = KeyboardWindow(view, model: AppModel { _ in Reply(state: nil) })
        if keyboard.fieldName == nil, let field = newField(in: keyboard.window.contentView) {
            keyboard.window.makeFirstResponder(field)
            keyboard.settle()
        }
        guard keyboard.field != nil else { throw XCTSkip("The table's field did not take keyboard focus in an off-screen window.") }
    }

    private func newField(in view: NSView?) -> NSTextField? {
        guard let view else { return nil }
        if let field = view as? NSTextField, field.placeholderString == "Add a website, such as reddit.com" { return field }
        for child in view.subviews { if let found = newField(in: child) { return found } }
        return nil
    }

    func testReturnAndCommaAddWebsitesAndTheFieldStaysReady() throws {
        let box = Box(sites: ["reddit.com"])
        try host(Harness(box: box))
        keyboard.type("twitch.tv")
        XCTAssertEqual(box.draft?.text, "twitch.tv")
        keyboard.press(.returnKey)
        XCTAssertEqual(box.sites, ["reddit.com", "twitch.tv"])
        XCTAssertNil(box.draft)
        XCTAssertEqual(keyboard.fieldName, "Add a website, such as reddit.com", "the field keeps keyboard focus")
        keyboard.type("x.com,")
        XCTAssertEqual(box.sites, ["reddit.com", "twitch.tv", "x.com"])
        XCTAssertNil(box.draft)
        keyboard.type("nope")
        keyboard.press(.returnKey)
        XCTAssertEqual(box.sites, ["reddit.com", "twitch.tv", "x.com"])
        XCTAssertEqual(box.draft?.text, "nope", "text that isn't a website stays in the field")
        keyboard.press(.escape)
        XCTAssertNil(box.draft, "Escape clears the field")
    }

    func testLeavingTheFieldAddsWhatWasTyped() throws {
        let box = Box(sites: ["reddit.com"])
        try host(Harness(box: box))
        keyboard.type("twitch.tv")
        keyboard.window.makeFirstResponder(nil)
        keyboard.settle()
        XCTAssertEqual(box.sites, ["reddit.com", "twitch.tv"])
        XCTAssertNil(box.draft)
    }

    func testReturnInTheFieldAddsTheWebsiteInsteadOfSaving() throws {
        let box = Box(sites: ["reddit.com"])
        var saves = 0, cancels = 0
        try host(SheetHarness(box: box, save: { saves += 1 }, cancel: { cancels += 1 }))
        keyboard.type("twitch.tv")
        keyboard.press(.returnKey)
        XCTAssertEqual(box.sites, ["reddit.com", "twitch.tv"])
        XCTAssertEqual(saves, 0, "Return adds the website and leaves the sheet open")
        keyboard.type("nope")
        keyboard.press(.escape)
        XCTAssertNil(box.draft)
        XCTAssertEqual(cancels, 0, "Escape clears the field and leaves the sheet open")
        keyboard.press(.returnKey)
        XCTAssertEqual(saves, 1, "Return in the empty field saves")
    }

    func testChangingAWebsiteReplacesIt() throws {
        let box = Box(sites: ["reddit.com", "x.com"], draft: SiteDraft(original: "x.com", text: "x.com"))
        try host(Harness(box: box))
        XCTAssertEqual(keyboard.fieldName, "Website, such as reddit.com", "the changed row takes the focus")
        keyboard.field?.currentEditor()?.selectAll(nil)
        keyboard.type("threads.net")
        keyboard.press(.returnKey)
        XCTAssertEqual(box.sites, ["reddit.com", "threads.net"])
        XCTAssertNil(box.draft)
        XCTAssertTrue(keyboard.inList, "the list has the focus after the change")
    }
}
