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

    /// Name, a group and websites, days and time, then Return, as a new schedule is made from the keyboard.
    func testANewScheduleFromTheKeyboard() throws {
        let sent = SentCommands()
        let groups = GroupStore(storage: nil)
        let keyboard = try open(ScheduleEditor(schedule: Schedule(), creating: true), sent.model(), groups: groups)
        XCTAssertEqual(keyboard.fieldName, "For example Evenings", "the name has the focus when the sheet opens")
        keyboard.type("Evenings")
        keyboard.press(.tab)
        XCTAssertTrue(keyboard.inSwiftUIControl, "the groups come next")
        XCTAssertNil(keyboard.table, "the empty list is passed by")
        keyboard.press(.space)
        keyboard.press(.tab)
        XCTAssertTrue(keyboard.inList, "Space chose Social, which is one row")
        XCTAssertEqual(keyboard.table?.numberOfRows, 1)
        keyboard.press(.tab)
        XCTAssertEqual(keyboard.fieldName, "Add website…")
        keyboard.type("youtube.com")
        keyboard.press(.returnKey)
        keyboard.type("twitch.tv")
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
        XCTAssertEqual(saved.sites, ["reddit.com", "twitch.tv", "twitter.com", "x.com", "youtube.com"])
        XCTAssertEqual(saved.plan, BlockPlan(groupIDs: [groups.groups[0].id], websites: ["youtube.com", "twitch.tv"]))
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
        XCTAssertTrue(keyboard.inSwiftUIControl, "Tab goes from the name to the groups")
        keyboard.press(.tab)
        XCTAssertTrue(keyboard.inList, "and on to the websites, listed one by one as the schedule was saved without groups")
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
        keyboard.press(.backtab)
        XCTAssertEqual(keyboard.fieldName, "For example Evenings")
        keyboard.press(.returnKey)
        keyboard.settle(0.5)
        let saved = try XCTUnwrap(sent.saved, "Return in the name saves")
        XCTAssertEqual(saved.sites, ["old.reddit.com", "youtube.com"], "x.com and twitter.com were removed one after the other")
    }

    /// A website of a group is left out of one schedule, and the group keeps it.
    func testAScheduleLeavesAWebsiteOutOfItsGroup() throws {
        let groups = GroupStore(storage: nil)
        let news = groups.groups[1]
        let schedule = Schedule(name: "Mornings", sites: try Sites.normalize(news.sites), plan: BlockPlan(groupIDs: [news.id]))
        let sent = SentCommands()
        let keyboard = try open(ScheduleEditor(schedule: schedule, creating: false), sent.model(BlockState(schedules: [schedule])),
                                groups: groups)
        keyboard.press(.tab)
        keyboard.press(.tab)
        XCTAssertTrue(keyboard.inList)
        XCTAssertEqual(keyboard.table?.numberOfRows, 1, "News is one row")
        keyboard.press(.down)
        keyboard.press(.returnKey)
        XCTAssertEqual(keyboard.table?.numberOfRows, 1 + news.sites.count, "Return opens it")
        XCTAssertNil(sent.saved, "and doesn't save")
        keyboard.press(.down)
        keyboard.press(.delete)
        XCTAssertEqual(keyboard.table?.numberOfRows, 1 + news.sites.count, "the website stays in the table, left out")
        keyboard.press(.backtab)
        keyboard.press(.backtab)
        XCTAssertEqual(keyboard.fieldName, "For example Evenings")
        keyboard.press(.returnKey)
        keyboard.settle(0.5)
        let saved = try XCTUnwrap(sent.saved, "Return in the name saves")
        XCTAssertEqual(saved.sites, try Sites.normalize(Array(news.sites.dropFirst())))
        XCTAssertEqual(saved.plan, BlockPlan(groupIDs: [news.id], leftOut: [news.id: [news.sites[0]]]))
        XCTAssertEqual(groups.groups[1].sites, news.sites, "the group keeps it")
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

    /// Escape cancels from the name, which has the focus when the sheet opens, even with a name typed.
    func testEscapeInTheNameCancels() throws {
        var closed = 0
        let keyboard = try open(GroupEditor(group: SiteGroup(name: "", sites: []), isNew: true) { closed += 1 },
                                SentCommands().model(), groups: GroupStore(storage: nil))
        XCTAssertEqual(keyboard.fieldName, "For example Video")
        keyboard.type("Video")
        keyboard.press(.escape)
        XCTAssertEqual(closed, 1)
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

    /// Groups are chosen, one opened and a website left out of it, all from the keyboard. Return in the
    /// website field never starts the block, and Return on the duration does.
    func testABlockFromTheKeyboard() throws {
        let groups = GroupStore(storage: nil)
        groups.choose([])
        groups.add(websites: ["facebook.com"])
        let sent = SentCommands()
        let keyboard = try open(AddBlock(plan: groups.plan), sent.model(), groups: groups)
        XCTAssertEqual(keyboard.fieldName, "Add website…", "the sheet opens ready to type a website")
        keyboard.press(.backtab)
        XCTAssertTrue(keyboard.inList, "the websites are above the field")
        keyboard.press(.backtab)
        XCTAssertTrue(keyboard.inSwiftUIControl, "and the groups above them")
        keyboard.press(.space)
        keyboard.press(.right)
        keyboard.press(.space)
        XCTAssertEqual(keyboard.table?.numberOfRows, 3, "Social and News are a row each, above facebook.com")
        keyboard.press(.tab)
        XCTAssertTrue(keyboard.inList)
        keyboard.press(.down)
        keyboard.press(.right)
        XCTAssertEqual(keyboard.table?.numberOfRows, 6, "Right opens Social")
        keyboard.press(.down)
        keyboard.press(.delete)
        XCTAssertEqual(keyboard.table?.numberOfRows, 6, "reddit.com stays in the table, left out")
        keyboard.press(.left)
        keyboard.press(.left)
        XCTAssertEqual(keyboard.table?.numberOfRows, 3, "Left goes up to Social and closes it")
        keyboard.press(.down)
        keyboard.press(.delete)
        XCTAssertEqual(keyboard.table?.numberOfRows, 2, "Delete on News unchooses it")
        keyboard.press(.tab)
        XCTAssertEqual(keyboard.fieldName, "Add website…")
        keyboard.type("linkedin.com")
        keyboard.press(.returnKey)
        XCTAssertEqual(keyboard.table?.numberOfRows, 3, "Return adds the website")
        keyboard.press(.returnKey)
        XCTAssertNil(sent.started, "Return in the field never starts a block")
        keyboard.press(.tab)
        XCTAssertTrue(keyboard.inSwiftUIControl, "the duration comes next")
        keyboard.press(.right)
        keyboard.press(.returnKey)
        keyboard.settle(0.5)
        let started = try XCTUnwrap(sent.started, "Return on the duration starts the block")
        XCTAssertEqual(started.sites, ["x.com", "twitter.com", "facebook.com", "linkedin.com"])
        XCTAssertEqual(started.name, ["Social", "facebook.com", "linkedin.com"].formatted(.list(type: .and)))
        XCTAssertGreaterThan(started.minutes, 0)
        XCTAssertEqual(groups.plan, BlockPlan(groupIDs: [groups.groups[0].id], websites: ["facebook.com", "linkedin.com"]),
                       "the next block starts from the same groups and websites, with nothing left out")
    }

    /// Typing a website that was left out of a group puts it back in the block.
    func testTypingALeftOutWebsitePutsItBack() throws {
        let groups = GroupStore(storage: nil)
        let sent = SentCommands()
        let keyboard = try open(AddBlock(plan: groups.plan), sent.model(), groups: groups)
        keyboard.press(.backtab)
        keyboard.press(.down)
        keyboard.press(.right)
        keyboard.press(.down)
        keyboard.press(.delete)
        keyboard.press(.tab)
        XCTAssertEqual(keyboard.fieldName, "Add website…")
        keyboard.type("reddit.com")
        keyboard.press(.tab)
        keyboard.press(.returnKey)
        keyboard.settle(0.5)
        XCTAssertEqual(sent.started?.sites, ["reddit.com", "x.com", "twitter.com"])
        XCTAssertEqual(sent.started?.name, "Social")
    }

    /// Several rows are selected in the table and removed together.
    func testSeveralRowsAreRemovedAtOnce() throws {
        let groups = GroupStore(storage: nil)
        groups.add(websites: ["facebook.com", "linkedin.com"])
        let keyboard = try open(AddBlock(plan: groups.plan), SentCommands().model(), groups: groups)
        keyboard.press(.backtab)
        XCTAssertTrue(keyboard.inList)
        XCTAssertEqual(keyboard.table?.numberOfRows, 3)
        // As Edit > Select All does.
        NSApp.sendAction(#selector(NSResponder.selectAll(_:)), to: nil, from: nil)
        keyboard.settle()
        keyboard.press(.delete)
        XCTAssertNil(keyboard.table, "Select All and Delete empty the list")
        XCTAssertEqual(keyboard.fieldName, "Add website…", "the field takes the focus once the list is empty")
        XCTAssertEqual(groups.chosenNames, ["Social"], "nothing is remembered until a block starts")
    }

    /// The groups take the keyboard focus from Tab, never from a click, so typing still goes to the field.
    func testClickingAGroupLeavesTheFocusInTheWebsiteField() throws {
        let groups = GroupStore(storage: nil)
        groups.choose([])
        let keyboard = try open(AddBlock(plan: groups.plan), SentCommands().model(), groups: groups)
        XCTAssertEqual(keyboard.fieldName, "Add website…")
        XCTAssertNil(keyboard.table)
        // Clicks down the left of the form until one lands on the first group.
        let top = try XCTUnwrap(keyboard.window.contentView).bounds.height
        for y in stride(from: top - 60, to: top - 160, by: -5) where keyboard.table == nil {
            click(keyboard.window, at: CGPoint(x: 50, y: y))
        }
        XCTAssertEqual(keyboard.table?.numberOfRows, 1, "Social is chosen")
        XCTAssertEqual(keyboard.fieldName, "Add website…")
    }

    /// A website still in the field is part of the block, and text that isn't a website stops it.
    func testTheBlockButtonIncludesAWebsiteStillBeingTyped() throws {
        let groups = GroupStore(storage: nil)
        groups.choose([])
        let sent = SentCommands()
        let keyboard = try open(AddBlock(plan: groups.plan), sent.model(), groups: groups)
        keyboard.type("facebook.com nope")
        click(keyboard.window, at: CGPoint(x: 440 - 24 - 20, y: 40))
        XCTAssertNil(sent.started, "nothing starts while the field holds something that isn't a website")
        XCTAssertEqual(keyboard.field?.stringValue, "facebook.com nope")
        keyboard.press(.delete, times: 5)
        click(keyboard.window, at: CGPoint(x: 440 - 24 - 20, y: 40))
        XCTAssertEqual(sent.started?.sites, ["facebook.com"])
        XCTAssertEqual(sent.started?.name, "facebook.com")
    }

    /// ⌘N in Active opens Add block as a sheet, ready to type a website.
    func testAddBlockOpensAsASheet() throws {
        let keyboard = try open(ActiveView {}.padding(24), SentCommands().model())
        keyboard.press(.command("n"))
        keyboard.settle(0.5)
        let sheet = try XCTUnwrap(keyboard.window.attachedSheet, "⌘N opens Add block")
        keyboard.focus(on: sheet)
        XCTAssertNotNil((sheet.firstResponder as? NSTextView)?.delegate as? NSTextField, "the sheet opens ready to type a website")
    }

    /// Escape closes Add block while nothing is typed, as Cancel does.
    func testEscapeClosesAddBlock() throws {
        let keyboard = try open(ActiveView {}.padding(24), SentCommands().model())
        keyboard.press(.command("n"))
        keyboard.settle(0.5)
        let sheet = try XCTUnwrap(keyboard.window.attachedSheet, "⌘N opens Add block")
        keyboard.focus(on: sheet)
        keyboard.press(.escape, in: sheet)
        keyboard.settle(0.5)
        XCTAssertNil(keyboard.window.attachedSheet, "Escape closes it")
    }

    /// ⌘N presses Add block. Return opens the block the arrow keys choose.
    func testABlockOpensFromTheKeyboard() throws {
        let now = Date()
        let news = Session(id: UUID(), scheduleID: nil, name: "News", sites: ["dr.dk"], start: now, expiry: now.addingTimeInterval(1800))
        let social = Session(id: UUID(), scheduleID: nil, name: "Social", sites: ["reddit.com"], start: now, expiry: now.addingTimeInterval(3600))
        var composed = 0
        let sent = SentCommands()
        let keyboard = try open(ActiveBlocks(sessions: [news, social]) { composed += 1 }.padding(24), sent.model())
        keyboard.press(.command("n"))
        XCTAssertEqual(composed, 1, "⌘N presses Add block")
        keyboard.press(.returnKey)
        XCTAssertEqual(composed, 1, "Return doesn't")
        XCTAssertNil(keyboard.window.attachedSheet, "and opens no block before one is chosen")
        keyboard.press(.tab)
        XCTAssertTrue(keyboard.inSwiftUIControl, "Tab goes to the blocks")
        keyboard.press(.down)
        keyboard.press(.returnKey)
        keyboard.settle(0.5)
        let sheet = try XCTUnwrap(keyboard.window.attachedSheet, "Return opens the chosen block")
        XCTAssertEqual(composed, 1)
        keyboard.focus(on: sheet)
        keyboard.type("x.com", in: sheet)
        keyboard.press(.returnKey, in: sheet)
        keyboard.press(.returnKey, in: sheet)
        keyboard.settle(0.5)
        XCTAssertEqual(sent.extended?.id, social.id, "the second block is the one opened")
    }

    /// Escape closes a running block's sheet, which opens ready to type a website.
    func testEscapeClosesABlock() throws {
        let now = Date()
        let news = Session(id: UUID(), scheduleID: nil, name: "News", sites: ["dr.dk"], start: now, expiry: now.addingTimeInterval(1800))
        let sent = SentCommands()
        let keyboard = try open(ActiveBlocks(sessions: [news]) {}.padding(24), sent.model())
        keyboard.press(.tab)
        XCTAssertTrue(keyboard.inSwiftUIControl, "Tab goes to the blocks")
        keyboard.press(.down)
        keyboard.press(.returnKey)
        keyboard.settle(0.5)
        let sheet = try XCTUnwrap(keyboard.window.attachedSheet, "Return opens the block")
        keyboard.focus(on: sheet)
        XCTAssertNotNil((sheet.firstResponder as? NSTextView)?.delegate as? NSTextField, "the sheet opens ready to type a website")
        keyboard.press(.escape, in: sheet)
        keyboard.settle(0.5)
        XCTAssertNil(keyboard.window.attachedSheet, "Escape closes it")
        XCTAssertTrue(sent.commands.isEmpty)
    }

    /// The blocks that start soon are only to look at, so the arrow keys move between running blocks alone.
    func testTheArrowKeysPassOverBlocksThatStartSoon() throws {
        let now = Date()
        let news = Session(id: UUID(), scheduleID: nil, name: "News", sites: ["dr.dk"], start: now, expiry: now.addingTimeInterval(1800))
        let soon = localCalendar().dateComponents([.hour, .minute], from: now.addingTimeInterval(20 * 60))
        let evening = Schedule(name: "Evening", sites: ["netflix.com"], start: soon.hour! * 60 + soon.minute!, end: .duration(60))
        let sent = SentCommands()
        let keyboard = try open(ActiveBlocks(sessions: [news], schedules: [evening]) {}.padding(24), sent.model())
        keyboard.press(.tab)
        XCTAssertTrue(keyboard.inSwiftUIControl, "Tab goes to the running blocks")
        keyboard.press(.down)
        keyboard.press(.returnKey)
        keyboard.settle(0.5)
        XCTAssertNotNil(keyboard.window.attachedSheet, "Down stays on the running block, which Return opens")
    }

    func testClickingABlockOpensIt() throws {
        let now = Date()
        let block = Session(id: UUID(), scheduleID: nil, name: "Social", sites: ["reddit.com"], start: now, expiry: now.addingTimeInterval(3600))
        var composed = 0
        let keyboard = try open(ActiveBlocks(sessions: [block]) { composed += 1 }.padding(24), SentCommands().model())
        // Clicks up the middle of the page, from below the list, until one lands on the block.
        // The Add block button sits above the list, so these clicks never reach it.
        for y in stride(from: 30, to: 160, by: 5) where keyboard.window.attachedSheet == nil {
            click(keyboard.window, at: CGPoint(x: 200, y: y))
        }
        XCTAssertNotNil(keyboard.window.attachedSheet, "a click opens the block")
        XCTAssertEqual(composed, 0)
    }

    /// Websites are added and taken out again, and the block made longer, without the mouse. Its own
    /// websites are left as they are, and the slider starts at the time it has left.
    func testExtendingABlockFromTheKeyboard() throws {
        let now = Date()
        let block = Session(id: UUID(), scheduleID: nil, name: "Social", sites: Sites.expanded(["reddit.com"]),
                            start: now, expiry: now.addingTimeInterval(32 * 60))
        let sent = SentCommands()
        let keyboard = try open(BlockEditor(session: block), sent.model(BlockState()))
        XCTAssertEqual(keyboard.fieldName, "Add website", "the sheet opens ready to type a website")
        keyboard.type("facebook.com")
        keyboard.press(.returnKey)
        XCTAssertNil(sent.extended, "Return adds a typed website instead of extending")
        keyboard.type("www.reddit.com, x.com")
        keyboard.press(.returnKey)
        keyboard.press(.backtab)
        XCTAssertTrue(keyboard.inSwiftUIControl, "the websites being added are above the field")
        keyboard.press(.right)
        keyboard.press(.delete)
        keyboard.press(.tab)
        XCTAssertEqual(keyboard.fieldName, "Add website")
        keyboard.type("instagram.com")
        keyboard.press(.tab)
        XCTAssertTrue(keyboard.inSwiftUIControl, "the time left comes next")
        keyboard.press(.left, times: 2)
        // From the 32 minutes left: 35, 40, 45, 50, 55 and 60 minutes.
        keyboard.press(.right, times: 6)
        keyboard.press(.returnKey)
        keyboard.settle(0.5)
        let extended = try XCTUnwrap(sent.extended, "Return on the slider makes the change")
        XCTAssertEqual(extended.id, block.id)
        XCTAssertEqual(extended.sites, ["facebook.com", "instagram.com"],
                       "www.reddit.com is already blocked, x.com was taken out, and the website in the field is included")
        XCTAssertEqual(extended.until.timeIntervalSinceNow, 60 * 60, accuracy: 10, "the block then has an hour left")
    }

    /// With nothing to add and the time left as it was, there is nothing to send. The slider doesn't go below the time left.
    func testAnUnchangedBlockSendsNothing() throws {
        let now = Date()
        let block = Session(id: UUID(), scheduleID: nil, name: "Social", sites: Sites.expanded(["reddit.com"]),
                            start: now, expiry: now.addingTimeInterval(90 * 60))
        let sent = SentCommands()
        let keyboard = try open(BlockEditor(session: block), sent.model(BlockState()))
        keyboard.type("reddit.com")
        keyboard.press(.returnKey)
        keyboard.press(.returnKey)
        keyboard.press(.tab)
        XCTAssertTrue(keyboard.inSwiftUIControl)
        keyboard.press(.left, times: 3)
        keyboard.press(.returnKey)
        keyboard.settle(0.3)
        XCTAssertTrue(sent.commands.isEmpty, "reddit.com is already blocked, and 90 minutes is the least the block can have left")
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

    /// The keyboard shortcuts close with Escape, as a sheet does.
    func testEscapeClosesTheKeyboardShortcuts() throws {
        var closed = 0
        let keyboard = try open(KeyboardShortcuts { closed += 1 }, SentCommands().model())
        keyboard.press(.escape)
        XCTAssertEqual(closed, 1)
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
