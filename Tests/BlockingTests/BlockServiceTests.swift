import XCTest
@testable import Blocking

final class BlockServiceTests: XCTestCase {
    // Includes an unrelated block from the original application, and no trailing newline.
    let original = "127.0.0.1 localhost\n# BEGIN SELFCONTROL BLOCK\n:: elsewhere.test\n# END SELFCONTROL BLOCK"
    var directory: URL!
    var calendar = Calendar(identifier: .gregorian)
    var now = Date()
    var service: BlockService!
    var flushes = 0

    var hosts: URL { directory.appendingPathComponent("hosts") }
    var stateFile: URL { directory.appendingPathComponent("state.json") }
    override func setUpWithError() throws {
        calendar.timeZone = TimeZone(identifier: "Europe/Copenhagen")!
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        try Data(original.utf8).write(to: hosts)
        time("2026-12-01T22:50:00+01:00")
        restart()
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at: directory) }

    func restart() {
        service = BlockService(file: stateFile, hosts: HostsFile(file: hosts, flush: { self.flushes += 1 }),
                               clock: { self.now }, calendar: { self.calendar })
    }
    func time(_ iso: String) { now = ISO8601DateFormatter().date(from: iso)! }
    @discardableResult
    func submit(_ command: Command = .status, file: StaticString = #filePath, line: UInt = #line) throws -> BlockState {
        let reply = service.run(command)
        XCTAssertNil(reply.error, file: file, line: line)
        return try XCTUnwrap(reply.state, file: file, line: line)
    }
    func assertHosts(_ expected: Set<String>, file: StaticString = #filePath, line: UInt = #line) throws {
        let content = try String(contentsOf: hosts)
        XCTAssertTrue(content.hasPrefix(original), file: file, line: line)
        let lines = content.dropFirst(original.count).split(separator: "\n")
        for family in ["0.0.0.0\t", "::\t"] {
            let names = Set(lines.filter { $0.hasPrefix(family) }.map { String($0.dropFirst(family.count)) })
            XCTAssertEqual(names, expected, file: file, line: line)
        }
    }

    func testNews2250Social2300IndependentExpiryAndRestart() throws {
        let expandedNews = Set(Sites.expanded(Sites.news))
        let expandedSocial = Set(Sites.expanded(Sites.social))
        XCTAssertTrue(expandedSocial.isSuperset(of: ["www.reddit.com", "old.reddit.com", "mobile.twitter.com", "www.x.com"]))
        XCTAssertTrue(expandedSocial.isDisjoint(with: expandedNews))
        let state = try submit(.start(id: UUID(), sites: Sites.news, minutes: 30))
        XCTAssertEqual(state.sessions.single?.expiry, now.addingTimeInterval(1800))
        try assertHosts(expandedNews)
        time("2026-12-01T23:00:00+01:00")
        XCTAssertEqual(try submit().sessions.count, 2)
        try assertHosts(expandedNews.union(expandedSocial))
        time("2026-12-01T23:19:59+01:00")
        restart()
        XCTAssertEqual(try submit().sessions.count, 2)
        time("2026-12-01T23:20:00+01:00")
        XCTAssertEqual(try submit().sessions.single?.name, "Social")
        try assertHosts(expandedSocial)
        time("2026-12-02T06:59:59+01:00")
        XCTAssertEqual(try submit().sessions.single?.expiry, now.addingTimeInterval(1))
        try assertHosts(expandedSocial)
        time("2026-12-02T07:00:00+01:00")
        XCTAssertTrue(try submit().sessions.isEmpty)
        XCTAssertEqual(try String(contentsOf: hosts), original)
        XCTAssertEqual(flushes, 4)
    }

    func testRestartInsideOrAfterMissedWindow() throws {
        let first = try submit()
        XCTAssertTrue(first.sessions.isEmpty)
        time("2026-12-02T06:45:00+01:00")
        restart()
        let caught = try XCTUnwrap(try submit().sessions.single)
        XCTAssertEqual(caught.expiry.timeIntervalSince(now), 15 * 60)
        XCTAssertEqual(try submit().sessions.single?.id, caught.id)
        time("2026-12-03T07:01:00+01:00")
        restart()
        XCTAssertTrue(try submit().sessions.isEmpty)
        try assertHosts([])
    }

    func testEditingPausingAndDeletingDoNotChangeSnapshots() throws {
        time("2026-12-01T23:05:00+01:00")
        let initial = try submit()
        let session = try XCTUnwrap(initial.sessions.single)
        var schedule = try XCTUnwrap(initial.schedules.single)
        schedule.sites = Sites.news
        schedule.end = .duration(10)
        XCTAssertEqual(try submit(.save(schedule)).sessions.single, session)
        XCTAssertEqual(try submit(.pause(schedule.id, true)).sessions.single, session)
        XCTAssertEqual(try submit(.pause(schedule.id, false)).sessions.single, session)
        XCTAssertEqual(try submit(.delete(schedule.id)).sessions.single, session)
        restart()
        XCTAssertEqual(try submit().sessions.single, session)
        time("2026-12-02T23:01:00+01:00")
        XCTAssertTrue(try submit().sessions.isEmpty)
        XCTAssertTrue(try submit().schedules.isEmpty)
    }

    func testSharedHostSurvivesFirstExpiry() throws {
        try submit(.start(id: UUID(), sites: ["dr.dk", "reddit.com"], minutes: 30))
        time("2026-12-01T23:00:00+01:00")
        XCTAssertEqual(try submit().sessions.count, 2)
        try assertHosts(Set(Sites.expanded(Sites.social + ["dr.dk"])))
        time("2026-12-01T23:20:00+01:00")
        try submit()
        try assertHosts(Set(Sites.expanded(Sites.social)))
    }

    func testWeekdayOvernightAndResumeOnlyAtFutureStart() throws {
        let only = try XCTUnwrap(try submit().schedules.single)
        try submit(.delete(only.id))
        var schedule = Schedule(name: "Tuesday", sites: ["bt.dk"], weekdays: [3])
        try submit(.save(schedule))
        time("2026-12-02T06:45:00+01:00")
        XCTAssertEqual(try submit().sessions.single?.expiry.timeIntervalSince(now), 900)
        time("2026-12-02T22:00:00+01:00")
        schedule.weekdays = Set(1...7)
        try submit(.save(schedule))
        try submit(.pause(schedule.id, true))
        time("2026-12-03T01:00:00+01:00")
        XCTAssertTrue(try submit(.pause(schedule.id, false)).sessions.isEmpty)
        XCTAssertEqual(schedule.nextStart(after: now, calendar: calendar)?.timeIntervalSince(now), 22 * 3600)
    }

    func testDSTWallEndVersusElapsedDuration() throws {
        for (start, hours) in [("2026-03-28T23:00:00+01:00", 7), ("2026-10-24T23:00:00+02:00", 9)] {
            time(start)
            let session = try XCTUnwrap(try submit().sessions.first { $0.name == "Social" })
            XCTAssertEqual(session.expiry.timeIntervalSince(session.start), Double(hours * 3600))
            XCTAssertEqual(calendar.component(.hour, from: session.expiry), 7)
            let elapsed = Schedule(name: "Duration", sites: ["bt.dk"], end: .duration(8 * 60))
            let block = try XCTUnwrap(try submit(.save(elapsed)).sessions.first { $0.scheduleID == elapsed.id })
            XCTAssertEqual(block.expiry.timeIntervalSince(block.start), 8 * 3600)
        }
    }

    func testMissingAndRepeatedLocalStart() throws {
        let s = Schedule(name: "DST", sites: Sites.news, start: 150, end: .duration(30))
        time("2026-03-29T03:12:00+02:00")
        XCTAssertEqual(s.currentWindows(at: now, calendar: calendar).single?.start.timeIntervalSince(now), -720)
        time("2026-10-25T02:45:00+02:00")
        XCTAssertEqual(s.currentWindows(at: now, calendar: calendar).single?.start.timeIntervalSince(now), -900)
        time("2026-10-25T02:45:00+01:00")
        XCTAssertTrue(s.currentWindows(at: now, calendar: calendar).isEmpty)
    }

    func testMalformedHostsPreservedAndFailedEnforcementRetried() throws {
        let broken = original + "\n# BEGIN SITE HOURS\nunexpected"
        try Data(broken.utf8).write(to: hosts)
        XCTAssertNotNil(service.run(.start(id: UUID(), sites: ["dr.dk"], minutes: 30)).error)
        XCTAssertEqual(try String(contentsOf: hosts), broken)
        restart()
        try Data(original.utf8).write(to: hosts)
        XCTAssertEqual(try submit().sessions.count, 1)
        try assertHosts(Set(Sites.expanded(["dr.dk"])))
    }

    func testPreservesPermissionsAndConcurrentUnrelatedEntries() throws {
        try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: hosts.path)
        try submit(.start(id: UUID(), sites: ["bt.dk"], minutes: 5))
        let attributes = try FileManager.default.attributesOfItem(atPath: hosts.path)
        XCTAssertEqual(attributes[.posixPermissions] as? Int, 0o640)
        let newEntry = "\n127.0.0.1 local.test\n"
        let content = try String(contentsOf: hosts)
        try Data((content + newEntry).utf8).write(to: hosts)
        time("2026-12-01T22:55:00+01:00")
        try submit()
        XCTAssertEqual(try String(contentsOf: hosts), original + newEntry)
    }

    func testDaemonTimerStartsAndExpiresScheduleWithoutClientRequests() throws {
        let start = expectation(description: "schedule starts while UI is closed")
        let end = expectation(description: "schedule expires while UI is closed")
        let path = hosts
        let writer = HostsFile(file: path) {
            let contents = try String(contentsOf: path)
            if contents.contains("::\ttimer.test\n") { start.fulfill() }
            else { end.fulfill() }
        }
        let realOrigin = Date()
        let virtualOrigin = now.addingTimeInterval(30)
        let speed = 60.0
        let cal = calendar
        let service = BlockService(file: stateFile, hosts: writer, clock: {
            virtualOrigin.addingTimeInterval(Date().timeIntervalSince(realOrigin) * speed)
        }, calendar: { cal })
        let schedule = Schedule(name: "Timer", sites: ["timer.test"], start: 22 * 60 + 51, end: .duration(1))
        XCTAssertNil(service.run(.save(schedule)).error)
        let scheduler = Scheduler(service: service, calendar: { cal }, deadline: { virtualDate in
            Scheduler.wallDeadline(realOrigin.addingTimeInterval(virtualDate.timeIntervalSince(virtualOrigin) / speed))
        }, onError: { XCTFail($0) })
        scheduler.start()
        withExtendedLifetime(scheduler) { wait(for: [start, end], timeout: 5, enforceOrder: true) }
        XCTAssertEqual(try String(contentsOf: hosts), original)
    }

    func testDomainValidationAndIdempotentRequest() throws {
        XCTAssertEqual(try Sites.parse(" BT.DK.,\ndr.dk bt.dk "), ["bt.dk", "dr.dk"])
        for name in ["localhost", "a..dk", "# header", "127.0.0.1", "x.com/path", "example.-dk", "x.com\n::1"] {
            XCTAssertThrowsError(try Sites.normalize([name]))
        }
        let command = Command.start(id: UUID(), sites: ["bt.dk"], minutes: 5)
        let initial = try submit(command)
        XCTAssertEqual(try submit(command), initial)
    }
}

private extension Array {
    var single: Element? { count == 1 ? first : nil }
}
