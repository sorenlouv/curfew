import XCTest
@testable import Blocking
@testable import Curfew

/// Blocking soon lists the blocks schedules start within the hour, on the Copenhagen test clock.
final class BlockingSoonTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Copenhagen")!
        return calendar
    }

    /// Wednesday December 2, 2026, at the given local time.
    private func at(_ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: hour, minute: minute, second: second))!
    }

    private func schedule(_ name: String, at hour: Int, _ minute: Int, weekdays: Set<Int> = Set(1...7), paused: Bool = false) -> Schedule {
        Schedule(name: name, sites: ["\(name.lowercased()).com"], weekdays: weekdays, start: hour * 60 + minute,
                 end: .duration(60), paused: paused)
    }

    private func soon(_ schedules: [Schedule], at now: Date) -> [String] {
        blocksStartingSoon(schedules, at: now, calendar: calendar).map(\.schedule.name)
    }

    func testListsTheBlocksThatStartWithinTheHourSoonestFirst() {
        let schedules = [schedule("Social", at: 23, 0), schedule("News", at: 22, 45), schedule("Late", at: 23, 31)]
        XCTAssertEqual(soon(schedules, at: at(22, 30)), ["News", "Social"], "23.31 is more than an hour away")
        XCTAssertEqual(soon(schedules, at: at(22, 31)), ["News", "Social", "Late"], "exactly an hour away is soon")
        XCTAssertEqual(blocksStartingSoon(schedules, at: at(22, 30), calendar: calendar).first?.start, at(22, 45))
    }

    func testBlocksThatStartTogetherAreInOrderOfName() {
        let schedules = [schedule("Social", at: 23, 0), schedule("News", at: 23, 0)]
        XCTAssertEqual(soon(schedules, at: at(22, 30)), ["News", "Social"])
    }

    func testABlockThatHasStartedIsNoLongerSoon() {
        let social = schedule("Social", at: 23, 0)
        XCTAssertEqual(soon([social], at: at(22, 59, 59)), ["Social"])
        XCTAssertEqual(soon([social], at: at(23, 0)), [], "it is in Blocking now")
        XCTAssertEqual(soon([social], at: at(23, 10)), [])
    }

    func testPausedSchedulesAndOtherDaysStartNothing() {
        let paused = schedule("Paused", at: 23, 0, paused: true)
        let weekend = schedule("Weekend", at: 23, 0, weekdays: [1, 7])
        XCTAssertEqual(soon([paused, weekend], at: at(22, 30)), [])
    }

    func testABlockAfterMidnightIsSoon() {
        XCTAssertEqual(soon([schedule("Night", at: 0, 15)], at: at(23, 30)), ["Night"])
    }
}
