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
        // Most tests start from a nightly 23:00–07:00 Social schedule.
        try JSONEncoder().encode(BlockState(schedules: [.social])).write(to: stateFile)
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

    func testAFreshInstallHasNoSchedules() throws {
        try FileManager.default.removeItem(at: stateFile)
        restart()
        XCTAssertTrue(try submit().schedules.isEmpty)
        time("2026-12-01T23:30:00+01:00")
        XCTAssertTrue(try submit().sessions.isEmpty)
        XCTAssertEqual(try String(contentsOf: hosts), original)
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

    /// The app keeps the groups a schedule was made from with the schedule. The helper blocks its websites alone.
    func testAScheduleKeepsTheGroupsItWasMadeFrom() throws {
        var schedule = try XCTUnwrap(try submit().schedules.single)
        let group = UUID()
        schedule.plan = BlockPlan(groupIDs: [group], leftOut: [group: ["x.com"]], websites: ["facebook.com"])
        try submit(.save(schedule))
        restart()
        XCTAssertEqual(try submit().schedules.single?.plan, schedule.plan)
        schedule.plan = BlockPlan(websites: Array(repeating: "a.test", count: 257))
        XCTAssertNotNil(service.run(.save(schedule)).error)
    }

    /// A running block gains websites and ends later, never the other way, and a repeated request changes nothing.
    func testExtendingABlockOnlyAddsWebsitesAndTime() throws {
        let id = UUID()
        let started = try XCTUnwrap(try submit(.start(id: id, sites: ["reddit.com"], minutes: 30)).sessions.single)
        let later = started.expiry.addingTimeInterval(1800)
        let extended = try XCTUnwrap(try submit(.extend(id: id, sites: ["Facebook.com", "www.reddit.com"], until: later)).sessions.single)
        XCTAssertEqual(extended.expiry, later)
        XCTAssertEqual(extended.start, started.start)
        XCTAssertEqual(Set(extended.sites), Set(Sites.expanded(["reddit.com", "facebook.com"])))
        try assertHosts(Set(extended.sites))
        XCTAssertEqual(try submit(.extend(id: id, sites: ["facebook.com"], until: later)).sessions.single, extended, "a repeated request")
        XCTAssertEqual(try submit(.extend(id: id, sites: [], until: started.expiry)).sessions.single, extended, "an earlier end is ignored")
        for refused in [Command.extend(id: id, sites: ["not a website"], until: later),
                        .extend(id: id, sites: [], until: now.addingTimeInterval(7 * 86400 + 1)),
                        .extend(id: UUID(), sites: ["x.com"], until: later)] {
            let reply = service.run(refused)
            XCTAssertNotNil(reply.error)
            XCTAssertEqual(reply.state?.sessions.single, extended)
        }
        restart()
        XCTAssertEqual(try submit().sessions.single, extended)
        time("2026-12-01T23:49:59+01:00")
        XCTAssertNotNil(try submit().sessions.first { $0.id == id })
        time("2026-12-01T23:50:00+01:00")
        XCTAssertNil(try submit().sessions.first { $0.id == id })
        XCTAssertEqual(service.run(.extend(id: id, sites: [], until: now.addingTimeInterval(60))).error, "This block has ended.")
    }

    /// A scheduled block that is extended runs past its window, once, and the schedule itself is unchanged.
    func testExtendingAScheduledBlockOutlastsItsWindow() throws {
        time("2026-12-01T23:05:00+01:00")
        let initial = try submit()
        let session = try XCTUnwrap(initial.sessions.single)
        let later = session.expiry.addingTimeInterval(3600)
        try submit(.extend(id: session.id, sites: ["dr.dk"], until: later))
        time("2026-12-02T07:30:00+01:00")
        let state = try submit()
        XCTAssertEqual(state.sessions.single?.id, session.id, "no second block for the same window")
        XCTAssertEqual(state.schedules, initial.schedules)
        try assertHosts(Set(Sites.expanded(Sites.social + ["dr.dk"])))
        time("2026-12-02T08:00:00+01:00")
        XCTAssertTrue(try submit().sessions.isEmpty)
        XCTAssertEqual(try String(contentsOf: hosts), original)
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

    /// A shorter block for a website that a longer block has cannot end the longer block early.
    func testAShorterBlockDoesNotEndALongerOne() throws {
        try FileManager.default.removeItem(at: stateFile)
        restart()
        let long = UUID()
        let site = Set(Sites.expanded(["www.website.com"]))
        try submit(.start(id: long, sites: ["www.website.com"], minutes: 5 * 60))
        let started = try XCTUnwrap(try submit(.start(id: UUID(), sites: ["website.com"], minutes: 5)).sessions.first { $0.id == long })
        XCTAssertEqual(try submit(.start(id: long, sites: ["website.com"], minutes: 5)).sessions.first { $0.id == long },
                       started, "reusing the longer block's ID")
        XCTAssertEqual(try submit().sessions.count, 2)
        try assertHosts(site)
        let flushed = flushes
        time("2026-12-01T22:55:00+01:00")
        XCTAssertEqual(try submit().sessions.single?.id, long)
        try assertHosts(site)
        XCTAssertEqual(flushes, flushed, "the hosts file is untouched when the shorter block ends")
        restart()
        time("2026-12-02T03:49:59+01:00")
        XCTAssertEqual(try submit().sessions.single?.id, long)
        try assertHosts(site)
        time("2026-12-02T03:50:00+01:00")
        XCTAssertTrue(try submit().sessions.isEmpty)
        XCTAssertEqual(try String(contentsOf: hosts), original)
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

    func testDamagedMarkersAreRepairedWithoutLosingOtherEntries() throws {
        try submit(.delete(try XCTUnwrap(try submit().schedules.single).id))
        try submit(.start(id: UUID(), sites: ["dr.dk"], minutes: 30))
        let stale = "0.0.0.0\tgone.test\n::\tgone.test\n"
        let section = "# BEGIN CURFEW\n" + stale + "# END CURFEW\n"
        for damaged in [
            original + "\n# BEGIN CURFEW\nunexpected",                              // end marker deleted
            original + "\nunexpected\n" + stale + "# END CURFEW\n",                 // begin marker deleted
            original + "\n" + section + "unexpected\n" + section,                       // section duplicated
            original + "\n# END CURFEW\nunexpected\n# BEGIN CURFEW\n" + stale   // markers swapped
        ] {
            try Data(damaged.utf8).write(to: hosts)
            try submit()
            let repaired = try String(contentsOf: hosts)
            XCTAssertEqual(repaired.components(separatedBy: "# BEGIN CURFEW\n").count, 2, damaged)
            XCTAssertEqual(repaired.components(separatedBy: "# END CURFEW\n").count, 2, damaged)
            XCTAssertTrue(repaired.contains("\nunexpected\n"), damaged)
            XCTAssertFalse(repaired.contains("gone.test"), damaged)
            try assertHosts(Set(Sites.expanded(["dr.dk"])))
        }
        time("2026-12-01T23:20:00+01:00")
        XCTAssertTrue(try submit().sessions.isEmpty)
        XCTAssertEqual(try String(contentsOf: hosts), original + "\nunexpected\n")
    }

    func testSectionWrittenUnderTheSiteHoursNameIsReplaced() throws {
        try submit(.delete(try XCTUnwrap(try submit().schedules.single).id))
        let legacy = "\n# BEGIN SITE HOURS\n0.0.0.0\tgone.test\n::\tgone.test\n# END SITE HOURS\n"
        try Data((original + legacy).utf8).write(to: hosts)
        try submit()
        XCTAssertEqual(try String(contentsOf: hosts), original)
        try Data((original + legacy).utf8).write(to: hosts)
        try submit(.start(id: UUID(), sites: ["dr.dk"], minutes: 30))
        XCTAssertFalse(try String(contentsOf: hosts).contains("SITE HOURS"))
        try assertHosts(Set(Sites.expanded(["dr.dk"])))
        time("2026-12-01T23:20:00+01:00")
        XCTAssertTrue(try submit().sessions.isEmpty)
        XCTAssertEqual(try String(contentsOf: hosts), original)
    }

    func testDeletedHostsFileIsRecreatedDuringABlock() throws {
        try submit(.start(id: UUID(), sites: ["bt.dk"], minutes: 5))
        try FileManager.default.removeItem(at: hosts)
        try submit()
        let content = try String(contentsOf: hosts)
        XCTAssertTrue(content.hasPrefix("127.0.0.1\tlocalhost\n"))
        XCTAssertTrue(content.contains("0.0.0.0\twww.bt.dk\n::\twww.bt.dk\n"))
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: hosts.path)[.posixPermissions] as? Int, 0o644)
        XCTAssertEqual(flushes, 2)
    }

    func testHostsFileEditsAreRevertedWithoutWaitingForTheTimer() throws {
        try submit(.start(id: UUID(), sites: ["bt.dk"], minutes: 30))
        let blocked = try String(contentsOf: hosts)
        let queue = DispatchQueue(label: "watcher-test")
        let cal = calendar
        // The timer never fires again after start, so only the watcher can explain a repair.
        let scheduler = Scheduler(service: service, queue: queue, calendar: { cal },
                                  deadline: { _ in .distantFuture }, onError: { _ in })
        scheduler.start()
        scheduler.watch(hosts)
        queue.sync {}
        func awaitHosts(_ matches: @escaping (String) -> Bool) {
            let path = hosts
            let restored = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                (try? String(contentsOf: path)).map(matches) ?? false
            }, object: nil)
            wait(for: [restored], timeout: 10)
        }
        try Data(original.utf8).write(to: hosts)
        awaitHosts { $0 == blocked }
        try Data(original.utf8).write(to: hosts, options: .atomic)
        awaitHosts { $0 == blocked }
        try FileManager.default.removeItem(at: hosts)
        awaitHosts { $0.contains("0.0.0.0\tbt.dk\n") }
        withExtendedLifetime(scheduler) {}
    }

    func testUnreadableStateKeepsEnforcingWhatStillDecodes() throws {
        let session = try XCTUnwrap(try submit(.start(id: UUID(), sites: ["bt.dk"], minutes: 30)).sessions.single)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: stateFile)) as? [String: Any])
        let unknown: [Any] = [["id": "written by a newer version"]]
        object["schedules"] = unknown + (object["schedules"] as? [Any] ?? [])
        try JSONSerialization.data(withJSONObject: object).write(to: stateFile)
        restart()
        let reply = service.run(.status)
        XCTAssertNil(reply.error)
        XCTAssertEqual(reply.warning?.contains("state.json.unreadable"), true)
        XCTAssertEqual(reply.state?.sessions.single, session)
        XCTAssertEqual(reply.state?.schedules.map(\.name), ["Social"])
        try assertHosts(Set(Sites.expanded(["bt.dk"])))
        XCTAssertTrue(FileManager.default.fileExists(atPath: stateFile.path + ".unreadable"))
        XCTAssertNil(service.run(.status).warning)
        restart()
        XCTAssertNil(service.run(.status).warning)

        // Nothing decodes: start again from the defaults and leave no entries stranded in the hosts file.
        try Data("{".utf8).write(to: stateFile)
        restart()
        let fresh = try submit()
        XCTAssertTrue(fresh.sessions.isEmpty)
        XCTAssertTrue(fresh.schedules.isEmpty)
        XCTAssertEqual(try String(contentsOf: hosts), original)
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
        // Typed input may be a pasted address. Requests to the helper stay strict.
        XCTAssertEqual(try Sites.parse("https://x.com/home, http://me@Reddit.com:8080/r/all?sort=new#top"), ["reddit.com", "x.com"])
        XCTAssertThrowsError(try Sites.parse("https://"))
        XCTAssertTrue(Sites.expanded(["x.com"]).contains("pro.x.com"))
        let command = Command.start(id: UUID(), sites: ["bt.dk"], minutes: 5)
        let initial = try submit(command)
        XCTAssertEqual(try submit(command), initial)
        XCTAssertEqual(initial.sessions.map(\.name), ["Block Now"])
        let named = try JSONDecoder().decode(Command.self, from: JSONEncoder().encode(
            Command.start(id: UUID(), name: " Social ", sites: ["dr.dk"], minutes: 5)))
        XCTAssertEqual(try submit(named).sessions.map(\.name).sorted(), ["Block Now", "Social"])
    }

    func testDurationScaleIsFinerForShortBlocks() {
        let stops = DurationScale.minutes
        XCTAssertEqual(stops.count, 44)
        XCTAssertEqual(Array(stops.prefix(3)), [5, 10, 15])
        XCTAssertEqual(Array(stops[11...13]), [60, 75, 90])
        XCTAssertEqual(Array(stops[23...25]), [240, 300, 360])
        XCTAssertEqual(stops.last, 1440)
        XCTAssertEqual(stops, stops.sorted())
        // Four hours sits just past the middle of the track.
        XCTAssertEqual(DurationScale.anchors.map { DurationScale.index(of: $0) }, [2, 11, 23, 43])
        XCTAssertEqual(DurationScale.minutes[DurationScale.index(of: 1)], 5)
        XCTAssertEqual(DurationScale.minutes[DurationScale.index(of: 100)], 105)
        // The time a running block has left falls between stops.
        XCTAssertEqual(DurationScale.position(of: 47.5), 8.5)
        XCTAssertEqual(DurationScale.position(of: 60), 11)
        XCTAssertEqual(DurationScale.position(of: 2), 0)
        XCTAssertEqual(DurationScale.position(of: 3000), 43)
    }
}

private extension Array {
    var single: Element? { count == 1 ? first : nil }
}
