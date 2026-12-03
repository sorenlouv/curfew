import AppKit
import SwiftUI
import XCTest
@testable import Blocking
@testable import Curfew

/// Fills in each form with the keyboard alone, with Keyboard navigation turned off in System
/// Settings as a Mac comes: Tab stops at text fields, lists and views that take focus themselves.
@MainActor
final class KeyboardTests: XCTestCase {
    private var keyboard: KeyboardWindow!

    override func tearDown() async throws {
        await MainActor.run {
            keyboard?.close()
            keyboard = nil
        }
    }

    private func open(_ view: some View, _ model: AppModel, groups: GroupStore? = nil) throws -> KeyboardWindow {
        TestApplication.start()
        guard NSApp is TestApplication else { throw XCTSkip("Another test created the application object first.") }
        guard !NSApp.isFullKeyboardAccessEnabled else { throw XCTSkip("Keyboard navigation is turned on in System Settings.") }
        keyboard = KeyboardWindow(view, model: model, groups: groups)
        return keyboard
    }

    /// Name, websites, days and time, then Return, as a new schedule is made from the keyboard.
    func testANewScheduleFromTheKeyboard() throws {
        let sent = SentCommands()
        let keyboard = try open(ScheduleEditor(schedule: Schedule(), creating: true), sent.model())
        XCTAssertEqual(keyboard.fieldName, "For example Evenings", "the name has the focus when the sheet opens")
        keyboard.type("Evenings")
        keyboard.press(.tab)
        XCTAssertEqual(keyboard.fieldName, "Add website…", "the empty list is passed by")
        keyboard.type("reddit.com")
        keyboard.press(.returnKey)
        keyboard.type("x.com")
        keyboard.press(.returnKey)
        XCTAssertNil(sent.saved, "Return adds a typed website instead of saving")
        XCTAssertEqual(keyboard.fieldName, "Add website…", "the field stays ready for the next website")
        keyboard.press(.tab)
        XCTAssertTrue(keyboard.inSwiftUIControl, "the days come next")
        keyboard.press(.space)
        keyboard.press(.right)
        keyboard.press(.space)
        keyboard.press(.tab)
        XCTAssertTrue(keyboard.inSwiftUIControl, "then the start of the time")
        keyboard.press(.right, times: 4)
        keyboard.press(.tab)
        XCTAssertTrue(keyboard.inSwiftUIControl, "then its end")
        keyboard.press(.right, times: 4)
        keyboard.press(.returnKey)
        keyboard.settle(0.5)
        let saved = try XCTUnwrap(sent.saved, "Return saves the schedule")
        XCTAssertEqual(saved.name, "Evenings")
        XCTAssertEqual(saved.sites, ["reddit.com", "x.com"])
        XCTAssertEqual(saved.weekdays, [1, 4, 5, 6, 7], "Monday and Tuesday were turned off")
        XCTAssertEqual(saved.start, 0)
        XCTAssertEqual(saved.end, .localTime(8 * 60))
    }

    /// The websites of a saved schedule are changed, removed and added without the mouse.
    func testChangingAScheduleWebsitesFromTheKeyboard() throws {
        let sent = SentCommands()
        let schedule = Schedule(name: "Social", sites: ["reddit.com", "x.com", "twitter.com"])
        let keyboard = try open(ScheduleEditor(schedule: schedule, creating: false), sent.model(BlockState(schedules: [schedule])))
        keyboard.press(.tab)
        XCTAssertTrue(keyboard.inList, "Tab goes from the name to the websites")
        keyboard.press(.down)
        keyboard.press(.returnKey)
        XCTAssertEqual(keyboard.fieldName, "Website, such as reddit.com", "Return changes the selected website")
        XCTAssertNil(sent.saved)
        keyboard.field?.currentEditor()?.selectAll(nil)
        keyboard.type("old.reddit.com")
        keyboard.press(.returnKey)
        XCTAssertTrue(keyboard.inList, "the list has the focus again after the change")
        XCTAssertNil(sent.saved)
        keyboard.press(.down)
        keyboard.press(.delete)
        keyboard.press(.delete)
        XCTAssertTrue(keyboard.inList)
        keyboard.press(.tab)
        XCTAssertEqual(keyboard.fieldName, "Add website…")
        keyboard.type("youtube.com")
        keyboard.press(.returnKey)
        keyboard.press(.backtab)
        XCTAssertTrue(keyboard.inList, "Shift-Tab goes back to the list")
        keyboard.press(.backtab)
        XCTAssertEqual(keyboard.fieldName, "For example Evenings")
        keyboard.press(.returnKey)
        keyboard.settle(0.5)
        let saved = try XCTUnwrap(sent.saved, "Return in the name saves")
        XCTAssertEqual(saved.sites, ["old.reddit.com", "youtube.com"], "x.com and twitter.com were removed one after the other")
    }

    func testEscapeClearsATypedWebsiteBeforeItCancels() throws {
        let sent = SentCommands()
        let groups = GroupStore(storage: nil)
        var closed = 0
        let keyboard = try open(GroupEditor(group: SiteGroup(name: "", sites: []), isNew: true) { closed += 1 }, sent.model(), groups: groups)
        keyboard.type("Video")
        keyboard.press(.tab)
        keyboard.type("youtube")
        keyboard.press(.escape)
        XCTAssertEqual(keyboard.field?.stringValue, "", "Escape clears the field")
        XCTAssertEqual(closed, 0, "and leaves the sheet open")
        keyboard.press(.escape)
        XCTAssertEqual(closed, 1, "a second Escape cancels")
    }

    func testANewGroupFromTheKeyboard() throws {
        let groups = GroupStore(storage: nil)
        let keyboard = try open(GroupEditor(group: SiteGroup(name: "", sites: []), isNew: true) {}, SentCommands().model(), groups: groups)
        keyboard.type("Video")
        keyboard.press(.tab)
        keyboard.type("youtube.com, twitch.tv")
        keyboard.press(.returnKey)
        keyboard.press(.returnKey)
        XCTAssertEqual(groups.groups.last?.name, "Video")
        XCTAssertEqual(groups.groups.last?.sites, ["twitch.tv", "youtube.com"])
    }

    /// A group is chosen and websites removed from the keyboard, then Return on the duration starts the block.
    func testABlockFromTheKeyboard() throws {
        let groups = GroupStore(storage: nil)
        groups.choose([])
        groups.add(websites: ["facebook.com"])
        let sent = SentCommands()
        let view = StartBlock(activeCount: 0, showActive: {}, openSchedules: {}).padding(24)
        let keyboard = try open(view, sent.model(), groups: groups)
        XCTAssertEqual(keyboard.fieldName, "Add website", "the page opens ready to type a website")
        keyboard.press(.backtab)
        XCTAssertTrue(keyboard.inSwiftUIControl, "the chips are above the field")
        keyboard.press(.space)
        XCTAssertEqual(groups.selected.map(\.name), ["Social"], "Space chooses the first group")
        XCTAssertEqual(groups.websites, ["facebook.com", "reddit.com", "x.com", "twitter.com"])
        keyboard.press(.right, times: 2)
        keyboard.press(.delete)
        XCTAssertEqual(groups.websites, ["reddit.com", "x.com", "twitter.com"], "Delete removes the typed website")
        XCTAssertEqual(groups.selected.map(\.name), ["Social"])
        keyboard.press(.delete)
        XCTAssertEqual(groups.websites, ["x.com", "twitter.com"], "a group's website is removed the same way")
        XCTAssertEqual(groups.selected.map(\.name), [], "and the group is no longer chosen")
        keyboard.press(.left, times: 2)
        keyboard.press(.space)
        XCTAssertEqual(groups.websites, ["x.com", "twitter.com", "reddit.com"], "choosing it again adds only what it was missing")
        keyboard.press(.tab)
        XCTAssertEqual(keyboard.fieldName, "Add website")
        keyboard.type("linkedin.com")
        keyboard.press(.tab)
        XCTAssertTrue(keyboard.inSwiftUIControl, "the duration comes next")
        keyboard.press(.right)
        keyboard.press(.returnKey)
        keyboard.settle(0.5)
        let started = try XCTUnwrap(sent.started, "Return on the duration starts the block")
        XCTAssertEqual(started.sites, ["x.com", "twitter.com", "reddit.com", "linkedin.com"])
        XCTAssertGreaterThan(started.minutes, 0)
    }

    /// The chips take the keyboard focus from Tab, never from a click, so typing still goes to the field.
    func testClickingAGroupLeavesTheFocusInTheWebsiteField() throws {
        let groups = GroupStore(storage: nil)
        groups.choose([])
        let keyboard = try open(StartBlock(activeCount: 0, showActive: {}, openSchedules: {}).padding(24), SentCommands().model(), groups: groups)
        XCTAssertEqual(keyboard.fieldName, "Add website")
        // Clicks down the left of the form until one lands on the first group.
        let top = try XCTUnwrap(keyboard.window.contentView).bounds.height
        for y in stride(from: top - 60, to: top - 160, by: -5) where groups.selected.isEmpty {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                keyboard.window.sendEvent(NSEvent.mouseEvent(with: type, location: CGPoint(x: 70, y: y), modifierFlags: [],
                                                             timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: keyboard.window.windowNumber,
                                                             context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
            }
            keyboard.settle(0.1)
        }
        XCTAssertEqual(groups.selected.map(\.name), ["Social"])
        XCTAssertEqual(keyboard.fieldName, "Add website")
    }

    func testReturnInTheWebsiteFieldNeverStartsABlock() throws {
        let groups = GroupStore(storage: nil)
        let sent = SentCommands()
        let keyboard = try open(StartBlock(activeCount: 0, showActive: {}, openSchedules: {}).padding(24), sent.model(), groups: groups)
        XCTAssertEqual(keyboard.fieldName, "Add website")
        keyboard.press(.returnKey)
        keyboard.press(.returnKey)
        XCTAssertNil(sent.started)
    }

    /// A block whose websites don't fit on its line shows them all with Space, and hides them again.
    func testEveryWebsiteOfABlockFromTheKeyboard() throws {
        let now = Date()
        let news = Session(id: UUID(), scheduleID: nil, name: "News", sites: ["dr.dk"], start: now, expiry: now.addingTimeInterval(1800))
        let many = Session(id: UUID(), scheduleID: nil, name: "Distractions", sites: (1...10).map { "website-\($0).com" },
                           start: now, expiry: now.addingTimeInterval(3600))
        var composed = 0
        let keyboard = try open(ActiveBlocks(sessions: [news, many]) { composed += 1 }.padding(24), SentCommands().model())
        let height = { keyboard.window.contentView?.fittingSize.height ?? 0 }
        let collapsed = height()
        keyboard.press(.tab)
        XCTAssertTrue(keyboard.inSwiftUIControl, "Tab goes to the block whose websites don't fit")
        keyboard.press(.space)
        keyboard.settle(0.4)
        XCTAssertGreaterThan(height(), collapsed, "Space shows every website")
        if let path = ProcessInfo.processInfo.environment["EXPANDED_SNAPSHOT"] { keyboard.snapshot(path) }
        keyboard.press(.space)
        keyboard.settle(0.4)
        XCTAssertEqual(height(), collapsed, "and Space again hides them")
        keyboard.press(.returnKey)
        XCTAssertEqual(composed, 1, "Return still blocks more websites")
    }

    func testClickingABlockShowsEveryWebsite() throws {
        let now = Date()
        let many = Session(id: UUID(), scheduleID: nil, name: "Distractions", sites: (1...10).map { "website-\($0).com" },
                           start: now, expiry: now.addingTimeInterval(3600))
        var composed = 0
        let keyboard = try open(ActiveBlocks(sessions: [many]) { composed += 1 }.padding(24), SentCommands().model())
        let height = { keyboard.window.contentView?.fittingSize.height ?? 0 }
        let collapsed = height()
        // Clicks up the middle of the page, from below the list, until one lands on the block.
        // The button that blocks more websites sits above the list, so these clicks never reach it.
        var spot = CGPoint.zero
        for y in stride(from: 30, to: 160, by: 5) where height() == collapsed {
            spot = CGPoint(x: 200, y: y)
            click(keyboard.window, at: spot)
        }
        XCTAssertGreaterThan(height(), collapsed, "a click shows every website")
        let expanded = height()
        click(keyboard.window, at: spot)
        XCTAssertLessThan(height(), expanded, "and another click hides them")
        XCTAssertEqual(composed, 0)
    }

    func testBlocksWhoseWebsitesFitTakeNoTabStop() throws {
        let now = Date()
        let news = Session(id: UUID(), scheduleID: nil, name: "News", sites: ["dr.dk", "bt.dk"], start: now, expiry: now.addingTimeInterval(1800))
        let keyboard = try open(ActiveBlocks(sessions: [news]) {}.padding(24), SentCommands().model())
        keyboard.press(.tab)
        XCTAssertFalse(keyboard.inSwiftUIControl, "there is nothing more to show")
    }

    func testTheSchedulesListOpensAScheduleWithReturn() throws {
        let schedules = [Schedule(name: "Social", sites: ["x.com"]), Schedule(name: "News", sites: ["dr.dk"])]
        let keyboard = try open(SchedulesView().padding(24), SentCommands().model(BlockState(schedules: schedules)))
        keyboard.press(.tab)
        XCTAssertTrue(keyboard.inSwiftUIControl)
        keyboard.press(.down)
        keyboard.press(.returnKey)
        keyboard.settle(0.5)
        let sheet = try XCTUnwrap(keyboard.window.attachedSheet, "Return opens the schedule")
        XCTAssertTrue(sheet.contentView.map { texts($0) }?.contains("News") == true, "the second schedule is the one opened")
    }

    func testCommandNOpensANewSchedule() throws {
        let keyboard = try open(SchedulesView().padding(24), SentCommands().model())
        keyboard.press(.command("n"))
        keyboard.settle(0.5)
        XCTAssertNotNil(keyboard.window.attachedSheet)
    }

    private func click(_ window: NSWindow, at location: CGPoint) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            window.sendEvent(NSEvent.mouseEvent(with: type, location: location, modifierFlags: [],
                                                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
    }

    private func texts(_ view: NSView) -> [String] {
        let own = (view as? NSTextField)?.stringValue
        return (own.map { [$0] } ?? []) + view.subviews.flatMap(texts)
    }
}
