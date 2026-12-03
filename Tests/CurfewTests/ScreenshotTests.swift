import AppKit
import SwiftUI
import XCTest
@testable import Blocking
@testable import Curfew

/// Renders every screen to a PNG so layout can be reviewed without installing the app.
/// It runs on request: SCREENSHOT_DIR=/path/to/folder swift test --filter Screenshot
final class ScreenshotTests: XCTestCase {
    @MainActor
    func testRenderEveryScreen() throws {
        guard let directory = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] else {
            throw XCTSkip("Set SCREENSHOT_DIR to render the screens.")
        }
        TestApplication.start()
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
        for (name, site) in [("Video", "youtube.com"), ("Shopping", "amazon.com"), ("Work chat", "slack.com"), ("Games", "twitch.tv")] {
            many.save(SiteGroup(name: name, sites: [site]))
        }
        many.choose(["News"])
        let none = GroupStore(storage: nil)
        for group in none.groups { none.remove(group) }
        let both = GroupStore(storage: nil)
        both.choose(both.groups.map(\.name))
        let unselected = GroupStore(storage: nil)
        unselected.choose([])
        let typed = GroupStore(storage: nil)
        typed.add(websites: ["facebook.com", "linkedin.com", "a-very-long-website-name-for-reading.example.com"])
        // News chosen and open, with one of its websites left out of this block.
        let leaving = GroupStore(storage: nil)
        var leavingOut = leaving.plan
        leavingOut.toggle(leaving.groups[1])
        leavingOut.leaveOut(Sites.news[1], of: leaving.groups[1])
        let typedOnly = GroupStore(storage: nil)
        for group in typedOnly.groups { typedOnly.remove(group) }
        typedOnly.add(websites: ["facebook.com"])

        var count = 0
        func shoot(_ name: String, size: CGSize? = nil, dark: Bool = false, titleBar: Bool = false,
                   groups: GroupStore? = nil, _ view: some View, _ model: AppModel) throws {
            count += 1
            let bitmap = try render(view, model, groups: groups ?? GroupStore(storage: nil), size: size, dark: dark, titleBar: titleBar)
            try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
                .write(to: URL(fileURLWithPath: String(format: "%@/%02d-%@.png", directory, count, name)))
        }

        let main = CGSize(width: 480, height: 640)
        preferences.set(30, forKey: "duration")
        try shoot("active", size: main, Dashboard(), model(idle))
        try shoot("active-dark", size: main, dark: true, Dashboard(), model(idle))
        try shoot("add-block", AddBlock(plan: GroupStore(storage: nil).plan), model(idle))
        try shoot("add-block-dark", dark: true, AddBlock(plan: GroupStore(storage: nil).plan), model(idle))
        try shoot("add-block-left-out", groups: leaving, AddBlock(plan: leavingOut, expanded: [leaving.groups[1].id]), model(idle))
        try shoot("add-block-left-out-dark", dark: true, groups: leaving,
                  AddBlock(plan: leavingOut, expanded: [leaving.groups[1].id]), model(idle))
        preferences.set(75, forKey: "duration")
        try shoot("add-block-many-groups", groups: many, AddBlock(plan: many.plan), model(idle))
        preferences.set(1440, forKey: "duration")
        try shoot("add-block-no-groups", groups: none, AddBlock(plan: none.plan), model(idle))
        preferences.set(240, forKey: "duration")
        try shoot("active-notice", size: main, Dashboard(),
                  model(idle, warning: "The firewall layer failed (pfctl -s info): pfctl: /dev/pf: Permission denied"))
        try shoot("blocking-one", size: main, Dashboard(), model(one))
        try shoot("blocking-three", size: main, Dashboard(), model(busy))
        try shoot("blocking-three-dark", size: main, dark: true, Dashboard(), model(busy))
        let crowded = try state([social, work, weekend], [
            session("Distractions", ["reddit.com", "x.com", "facebook.com", "instagram.com", "tiktok.com", "youtube.com",
                                     "twitch.tv", "netflix.com", "news.ycombinator.com", "linkedin.com"],
                    began: 600, ends: now.addingTimeInterval(50 * 60)),
            session("Block Now", ["a-very-long-website-name-for-reading-at-length.example.org", "example.com"], began: 300, ends: now.addingTimeInterval(20 * 60))
        ])
        // Two schedules start within the hour, and one after it, which Blocking soon leaves out.
        func starting(in minutes: Double) -> Int {
            let time = calendar.dateComponents([.hour, .minute], from: now.addingTimeInterval(minutes * 60))
            return time.hour! * 60 + time.minute!
        }
        let evening = Schedule(name: "Evening", sites: ["netflix.com", "twitch.tv", "youtube.com", "primevideo.com", "disneyplus.com"],
                               start: starting(in: 13), end: .duration(150))
        let gaming = Schedule(name: "Gaming", sites: ["steampowered.com"], start: starting(in: 48), end: .localTime(starting(in: 108)))
        let later = Schedule(name: "Later", sites: ["example.org"], start: starting(in: 90), end: .duration(30))
        let soon = try state([social, work, weekend, evening, gaming, later], [
            session("News", Sites.news, began: 600, ends: now.addingTimeInterval(23 * 60)),
            session("Social", Sites.social, schedule: social, began: 3600, ends: tomorrow)
        ])
        try shoot("blocking-soon", size: main, Dashboard(), model(soon))
        try shoot("blocking-soon-dark", size: main, dark: true, Dashboard(), model(soon))
        try shoot("blocking-many-websites", size: main, Dashboard(), model(crowded))
        try shoot("blocking-many-websites-dark", size: main, dark: true, Dashboard(), model(crowded))
        let running = try XCTUnwrap(crowded.sessions.first)
        try shoot("block-extend", BlockEditor(session: running), model(crowded))
        try shoot("block-extend-adding", BlockEditor(session: busy.sessions[1], adding: ["facebook.com", "instagram.com"], minutes: 240),
                  model(busy))
        try shoot("block-extend-adding-dark", dark: true,
                  BlockEditor(session: busy.sessions[0], adding: ["a-very-long-website-name-for-reading.example.com"], minutes: 30), model(busy))
        try shoot("block-extend-long", BlockEditor(session: busy.sessions[2]), model(busy))
        try shoot("schedules", size: main, Dashboard(section: .schedules), model(busy))
        try shoot("schedules-dark", size: main, dark: true, Dashboard(section: .schedules), model(busy))
        try shoot("schedules-empty", size: main, Dashboard(section: .schedules), model(try state([])))
        try shoot("schedule-new", ScheduleEditor(schedule: Schedule(), creating: true), model(idle))
        try shoot("schedule-edit", ScheduleEditor(schedule: weekend, creating: false), model(idle))
        try shoot("schedule-edit-dark", dark: true, ScheduleEditor(schedule: work, creating: false), model(idle))
        // Made from groups: Social, open with x.com left out, News, and a website typed besides them.
        let made = GroupStore(storage: nil)
        var madePlan = BlockPlan()
        madePlan.toggle(made.groups[0])
        madePlan.toggle(made.groups[1])
        madePlan.leaveOut("x.com", of: made.groups[0])
        madePlan.add(websites: ["youtube.com"], groups: made.groups)
        let grouped = Schedule(name: "Evenings", sites: try Sites.normalize(madePlan.sites(in: made.groups)), weekdays: Set(2...6),
                               start: 19 * 60, end: .localTime(22 * 60), plan: madePlan)
        try shoot("schedule-edit-groups", groups: made,
                  ScheduleEditor(schedule: grouped, creating: false, expanded: [made.groups[0].id]), model(idle))
        try shoot("schedule-edit-groups-dark", dark: true, groups: made,
                  ScheduleEditor(schedule: grouped, creating: false, expanded: [made.groups[0].id]), model(idle))
        try shoot("group-new", GroupEditor(group: SiteGroup(name: "", sites: []), isNew: true) {}, model(idle))
        try shoot("group-edit", groups: many, GroupEditor(group: many.groups[0], isNew: false) {}, model(idle))
        try shoot("groups", size: main, groups: many, Dashboard(section: .groups), model(idle))
        try shoot("groups-dark", size: main, dark: true, Dashboard(section: .groups), model(idle))
        try shoot("groups-empty", size: main, groups: none, Dashboard(section: .groups), model(idle))
        preferences.set(30, forKey: "duration")
        try shoot("add-block-typed", groups: typed, AddBlock(plan: typed.plan), model(idle))
        try shoot("add-block-typed-dark", dark: true, groups: typed, AddBlock(plan: typed.plan), model(idle))
        try shoot("add-block-only-typed", groups: typedOnly, AddBlock(plan: typedOnly.plan), model(idle))
        try shoot("window", size: main, titleBar: true, Dashboard(), model(idle))
        try shoot("add-block-two-groups", groups: both, AddBlock(plan: both.plan, expanded: Set(both.plan.groupIDs)), model(idle))
        many.choose(many.groups.map(\.name))
        try shoot("add-block-six-groups", groups: many, AddBlock(plan: many.plan), model(idle))
        try shoot("add-block-none-chosen", groups: unselected, AddBlock(plan: unselected.plan), model(idle))
        // While ⌘ is held: wide buttons keep their label, and narrow ones show the shortcut in its place.
        try shoot("hints", size: main, Dashboard().environment(\.shortcutHintsShown, true), model(one))
        try shoot("hints-dark", size: main, dark: true, Dashboard().environment(\.shortcutHintsShown, true), model(one))
        try shoot("hints-group-edit", groups: many,
                  GroupEditor(group: many.groups[0], isNew: false) {}.environment(\.shortcutHintsShown, true), model(idle))
        try shoot("hints-group-edit-dark", dark: true, groups: many,
                  GroupEditor(group: many.groups[0], isNew: false) {}.environment(\.shortcutHintsShown, true), model(idle))
        try shoot("hints-helper-unavailable", size: main, Dashboard().environment(\.shortcutHintsShown, true),
                  model(nil, warning: "The helper did not answer."))
        try shoot("keyboard-shortcuts", KeyboardShortcuts(), model(idle))
        try shoot("keyboard-shortcuts-dark", dark: true, KeyboardShortcuts(), model(idle))
        try shoot("helper-unavailable", size: main, Dashboard(),
                  model(nil, warning: "The helper did not answer. Couldn’t communicate with a helper application."))
    }

    /// Renders the images shown in the README, with realistic websites, into docs/images.
    /// It runs on request: README_IMAGES=1 swift test --filter Screenshot
    @MainActor
    func testRenderReadmeImages() throws {
        guard ProcessInfo.processInfo.environment["README_IMAGES"] != nil else {
            throw XCTSkip("Set README_IMAGES to render the README images.")
        }
        let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../docs/images").standardizedFileURL.path
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        TestApplication.start()
        let preferences = UserDefaults.standard
        let saved = preferences.object(forKey: "duration")
        defer { preferences.set(saved, forKey: "duration") }

        let social = Schedule.social
        let work = Schedule(name: "Deep work", sites: ["youtube.com", "news.ycombinator.com", "linkedin.com"],
                            weekdays: Set(2...6), start: 9 * 60, end: .duration(180))
        let weekend = Schedule(name: "Weekend mornings", sites: ["netflix.com", "twitch.tv"],
                               weekdays: [7, 1], start: 8 * 60, end: .localTime(12 * 60), paused: true)
        let schedules = [social, work, weekend]
        let now = Date()
        let calendar = localCalendar()
        let morning = calendar.date(bySettingHour: 7, minute: 0, second: 0, of: calendar.date(byAdding: .day, value: 1, to: now)!)!
        func session(_ name: String, _ sites: [String], schedule: Schedule? = nil, began: TimeInterval, ends: Date) -> [String: Any] {
            var entry: [String: Any] = ["id": UUID().uuidString, "name": name, "sites": Sites.expanded(sites),
                                        "start": now.addingTimeInterval(-began).timeIntervalSinceReferenceDate,
                                        "expiry": ends.timeIntervalSinceReferenceDate]
            entry["scheduleID"] = schedule?.id.uuidString
            return entry
        }
        func state(_ sessions: [[String: Any]] = []) throws -> BlockState {
            var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(BlockState(schedules: schedules))) as? [String: Any])
            object["sessions"] = sessions
            return try JSONDecoder().decode(BlockState.self, from: JSONSerialization.data(withJSONObject: object))
        }
        func model(_ state: BlockState) -> AppModel {
            let model = AppModel { _ in Reply(state: state, error: nil, warning: nil) }
            model.state = state
            return model
        }
        let idle = try state()
        let blocking = try state([
            session("Video", ["youtube.com", "netflix.com", "twitch.tv"], began: 1800, ends: now.addingTimeInterval(52 * 60)),
            session("Social", Sites.social, schedule: social, began: 3600, ends: morning)
        ])
        let groups = GroupStore(storage: nil)
        groups.save(SiteGroup(name: "Video", sites: ["youtube.com", "netflix.com", "twitch.tv"]))
        groups.save(SiteGroup(name: "Shopping", sites: ["amazon.com", "ebay.com", "etsy.com"]))
        groups.choose(["Social", "Video"])
        // Social open, with twitter.com left out of this block.
        var plan = groups.plan
        plan.leaveOut("twitter.com", of: groups.groups[0])

        // The size the app opens at.
        let window = CGSize(width: 480, height: 640)
        func shoot(size: CGSize? = nil, dark: Bool = false, titleBar: Bool = false,
                   _ view: some View, _ model: AppModel) throws -> NSBitmapImageRep {
            try render(view, model, groups: groups, size: size, dark: dark, titleBar: titleBar)
        }
        func save(_ name: String, _ windows: NSBitmapImageRep...) throws {
            try framed(windows).write(to: URL(fileURLWithPath: "\(directory)/\(name).png"))
        }
        preferences.set(90, forKey: "duration")
        let adding = AddBlock(plan: plan, expanded: [groups.groups[0].id])
        try save("hero", sheet(shoot(dark: false, adding, model(idle)), over: shoot(size: window, titleBar: true, Dashboard(), model(idle))),
                 sheet(shoot(dark: true, adding, model(idle)), over: shoot(size: window, dark: true, titleBar: true, Dashboard(), model(idle))))
        try save("blocking", shoot(size: window, titleBar: true, Dashboard(), model(blocking)))
        try save("schedules", shoot(size: window, titleBar: true, Dashboard(section: .schedules), model(blocking)))
        // Deep work as it would be made now: Social and Video, and two websites typed besides them.
        var deepWorkPlan = BlockPlan()
        deepWorkPlan.toggle(groups.groups[0])
        deepWorkPlan.toggle(groups.groups[2])
        deepWorkPlan.add(websites: ["news.ycombinator.com", "linkedin.com"], groups: groups.groups)
        var deepWork = work
        deepWork.sites = try Sites.normalize(deepWorkPlan.sites(in: groups.groups))
        deepWork.plan = deepWorkPlan
        try save("schedule-editor", shoot(ScheduleEditor(schedule: deepWork, creating: false), model(idle)))
        try save("groups", shoot(size: window, titleBar: true, Dashboard(section: .groups), model(idle)))
    }

    /// A sheet as it opens over a window: below the title bar, centred, with rounded corners and a shadow.
    private func sheet(_ sheet: NSBitmapImageRep, over window: NSBitmapImageRep) throws -> NSBitmapImageRep {
        let scale = CGFloat(window.pixelsWide) / window.size.width
        let context = try XCTUnwrap(CGContext(data: nil, width: window.pixelsWide, height: window.pixelsHigh, bitsPerComponent: 8,
                                              bytesPerRow: 0, space: try XCTUnwrap(window.colorSpace.cgColorSpace),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let height = CGFloat(window.pixelsHigh)
        context.draw(try XCTUnwrap(window.cgImage), in: CGRect(x: 0, y: 0, width: CGFloat(window.pixelsWide), height: height))
        let rect = CGRect(x: (CGFloat(window.pixelsWide - sheet.pixelsWide)) / 2, y: height - 28 * scale - CGFloat(sheet.pixelsHigh),
                          width: CGFloat(sheet.pixelsWide), height: CGFloat(sheet.pixelsHigh))
        let shape = CGPath(roundedRect: rect, cornerWidth: 10 * scale, cornerHeight: 10 * scale, transform: nil)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -8 * scale), blur: 30 * scale, color: CGColor(gray: 0, alpha: 0.3))
        context.addPath(shape)
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fillPath()
        context.restoreGState()
        context.saveGState()
        context.addPath(shape)
        context.clip()
        context.draw(try XCTUnwrap(sheet.cgImage), in: rect)
        context.restoreGState()
        context.addPath(shape)
        context.setStrokeColor(CGColor(gray: 0.5, alpha: 0.35))
        context.setLineWidth(scale)
        context.strokePath()
        let result = NSBitmapImageRep(cgImage: try XCTUnwrap(context.makeImage()))
        result.size = window.size
        return result
    }

    /// Lays windows out side by side with rounded corners and a soft shadow on a transparent background.
    private func framed(_ windows: [NSBitmapImageRep]) throws -> Data {
        let margin = 96, gap = 64, radius: CGFloat = 32
        let width = windows.map(\.pixelsWide).reduce(0, +) + gap * (windows.count - 1) + 2 * margin
        let height = (windows.map(\.pixelsHigh).max() ?? 0) + 2 * margin
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: try XCTUnwrap(windows.first?.colorSpace.cgColorSpace),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        var x = margin
        for window in windows {
            let image = try XCTUnwrap(window.cgImage)
            let rect = CGRect(x: x, y: height - margin - window.pixelsHigh, width: window.pixelsWide, height: window.pixelsHigh)
            let shape = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
            context.saveGState()
            context.setShadow(offset: CGSize(width: 0, height: -24), blur: 64, color: CGColor(gray: 0, alpha: 0.28))
            context.addPath(shape)
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fillPath()
            context.restoreGState()
            context.saveGState()
            context.addPath(shape)
            context.clip()
            context.draw(image, in: rect)
            context.restoreGState()
            context.addPath(shape)
            context.setStrokeColor(CGColor(gray: 0.5, alpha: 0.35))
            context.setLineWidth(2)
            context.strokePath()
            x += window.pixelsWide + gap
        }
        let output = NSBitmapImageRep(cgImage: try XCTUnwrap(context.makeImage()))
        return try XCTUnwrap(output.representation(using: .png, properties: [:]))
    }

    /// Renders one view as a bitmap. `titleBar` renders the window as the app configures it: a hidden title bar over the content.
    @MainActor
    private func render(_ view: some View, _ model: AppModel, groups: GroupStore, size: CGSize?, dark: Bool,
                        titleBar: Bool) throws -> NSBitmapImageRep {
        let root = view.environmentObject(model).environmentObject(groups)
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
        // The pictures show layout, without the selection of a field that has the focus as a sheet opens.
        window.makeFirstResponder(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        let target = try XCTUnwrap(titleBar ? window.contentView?.superview : window.contentView)
        target.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(target.bitmapImageRepForCachingDisplay(in: target.bounds))
        target.cacheDisplay(in: target.bounds, to: bitmap)
        return bitmap
    }
}
