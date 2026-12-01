import AppKit
import SwiftUI
import XCTest
@testable import Blocking
@testable import SiteHours

/// Renders every screen to a PNG so layout can be reviewed without installing the app.
/// It runs on request: SCREENSHOT_DIR=/path/to/folder swift test --filter Screenshot
final class ScreenshotTests: XCTestCase {
    @MainActor
    func testRenderEveryScreen() throws {
        guard let directory = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] else {
            throw XCTSkip("Set SCREENSHOT_DIR to render the screens.")
        }
        _ = NSApplication.shared
        let preferences = UserDefaults.standard
        let saved = preferences.object(forKey: "duration")
        defer { preferences.set(saved, forKey: "duration") }

        let social = Schedule.social
        let work = Schedule(name: "Deep work", sites: ["youtube.com", "news.ycombinator.com", "linkedin.com"],
                            weekdays: Set(2...6), start: 9 * 60, end: .duration(180), paused: true)
        let weekend = Schedule(name: "Weekend mornings", sites: ["dr.dk", "politiken.dk"],
                               weekdays: [7, 1], start: 8 * 60, end: .localTime(12 * 60))
        let now = Date()
        let calendar = localCalendar()
        let tomorrow = calendar.date(bySettingHour: 7, minute: 0, second: 0, of: calendar.date(byAdding: .day, value: 1, to: now)!)!
        func session(_ name: String, _ sites: [String], schedule: Schedule? = nil, began: TimeInterval, ends: Date) -> [String: Any] {
            var entry: [String: Any] = ["id": UUID().uuidString, "name": name, "sites": Sites.expanded(sites),
                                        "start": now.addingTimeInterval(-began).timeIntervalSinceReferenceDate,
                                        "expiry": ends.timeIntervalSinceReferenceDate]
            entry["scheduleID"] = schedule?.id.uuidString
            return entry
        }
        func state(_ schedules: [Schedule], _ sessions: [[String: Any]] = []) throws -> BlockState {
            var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(BlockState(schedules: schedules))) as? [String: Any])
            object["sessions"] = sessions
            return try JSONDecoder().decode(BlockState.self, from: JSONSerialization.data(withJSONObject: object))
        }
        let idle = try state([social, work, weekend])
        let one = try state([social, work, weekend], [session("News", Sites.news, began: 600, ends: now.addingTimeInterval(23 * 60))])
        let busy = try state([social, work, weekend], [
            session("News", Sites.news, began: 900, ends: now.addingTimeInterval(45)),
            session("Block Now", ["example.com"], began: 3000, ends: now.addingTimeInterval(118 * 60)),
            session("Social", Sites.social, schedule: social, began: 3600, ends: tomorrow)
        ])

        func model(_ state: BlockState?, warning: String? = nil) -> AppModel {
            let model = AppModel { _ in Reply(state: state, error: state == nil ? warning : nil, warning: warning) }
            model.state = state
            model.warning = warning
            return model
        }
        let many = GroupStore(storage: nil)
        for name in ["Video", "Shopping", "Work chat", "Games"] { many.save(SiteGroup(name: name, sites: ["example.com"])) }
        many.selection = [many.groups[1].id]
        let none = GroupStore(storage: nil)
        for group in none.groups { none.remove(group) }
        let both = GroupStore(storage: nil)
        both.selection = Set(both.groups.map(\.id))
        let unselected = GroupStore(storage: nil)
        unselected.selection = []

        var count = 0
        // `titleBar` renders the window as the app configures it: a hidden title bar over the content.
        func shoot(_ name: String, size: CGSize? = nil, dark: Bool = false, titleBar: Bool = false,
                   groups: GroupStore? = nil, _ view: some View, _ model: AppModel) throws {
            count += 1
            let root = view.environmentObject(model).environmentObject(groups ?? GroupStore(storage: nil))
            let controller = NSHostingController(rootView: AnyView(root))
            let style: NSWindow.StyleMask = titleBar ? [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView] : [.borderless]
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: size ?? CGSize(width: 440, height: 600)),
                                  styleMask: style, backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.contentViewController = controller
            window.setContentSize(size ?? controller.view.fittingSize)
            window.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.6))
            let target = try XCTUnwrap(titleBar ? window.contentView?.superview : window.contentView)
            target.layoutSubtreeIfNeeded()
            let bitmap = try XCTUnwrap(target.bitmapImageRepForCachingDisplay(in: target.bounds))
            target.cacheDisplay(in: target.bounds, to: bitmap)
            let file = String(format: "%@/%02d-%@.png", directory, count, name)
            try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: file))
        }

        let main = CGSize(width: 480, height: 640)
        preferences.set(30, forKey: "duration")
        try shoot("now", size: main, Dashboard(), model(idle))
        try shoot("now-dark", size: main, dark: true, Dashboard(), model(idle))
        preferences.set(75, forKey: "duration")
        try shoot("now-many-groups", size: CGSize(width: 440, height: 560), groups: many, Dashboard(), model(idle))
        preferences.set(1440, forKey: "duration")
        try shoot("now-no-groups", size: main, groups: none, Dashboard(), model(idle))
        preferences.set(240, forKey: "duration")
        try shoot("now-notice", size: main, Dashboard(),
                  model(idle, warning: "The firewall layer failed (pfctl -s info): pfctl: /dev/pf: Permission denied"))
        try shoot("blocking-one", size: main, Dashboard(), model(one))
        try shoot("blocking-three", size: main, Dashboard(), model(busy))
        try shoot("blocking-three-dark", size: main, dark: true, Dashboard(), model(busy))
        try shoot("block-more", size: main, Dashboard(composing: true), model(busy))
        try shoot("schedules", size: main, Dashboard(section: .schedules), model(busy))
        try shoot("schedules-dark", size: main, dark: true, Dashboard(section: .schedules), model(busy))
        try shoot("schedules-empty", size: main, Dashboard(section: .schedules), model(try state([])))
        try shoot("schedule-new", ScheduleEditor(schedule: Schedule(), creating: true), model(idle))
        try shoot("schedule-edit", ScheduleEditor(schedule: weekend, creating: false), model(idle))
        try shoot("schedule-edit-dark", dark: true, ScheduleEditor(schedule: work, creating: false), model(idle))
        try shoot("group-new", GroupsSheet(route: .new), model(idle))
        try shoot("group-edit", groups: many, GroupsSheet(route: .edit(many.groups[0])), model(idle))
        try shoot("groups", groups: many, GroupsSheet(), model(idle))
        try shoot("groups-dark", dark: true, GroupsSheet(), model(idle))
        try shoot("groups-empty", groups: none, GroupsSheet(), model(idle))
        preferences.set(30, forKey: "duration")
        try shoot("window", size: main, titleBar: true, Dashboard(), model(idle))
        try shoot("now-two-groups", size: main, groups: both, Dashboard(), model(idle))
        many.selection = Set(many.groups.map(\.id))
        try shoot("now-six-groups", size: main, groups: many, Dashboard(), model(idle))
        try shoot("now-none-chosen", size: main, groups: unselected, Dashboard(), model(idle))
        try shoot("helper-unavailable", size: main, Dashboard(),
                  model(nil, warning: "The helper did not answer. Couldn’t communicate with a helper application."))
    }
}
