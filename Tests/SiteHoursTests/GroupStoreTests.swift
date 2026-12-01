import XCTest
@testable import SiteHours

final class GroupStoreTests: XCTestCase {
    @MainActor
    func testSeveralGroupsCanBeChosenAndTheChoiceIsRemembered() throws {
        let suite = "SiteHoursTests.\(UUID().uuidString)"
        let storage = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { storage.removePersistentDomain(forName: suite) }

        let store = GroupStore(storage: storage)
        XCTAssertEqual(store.selected.map(\.name), ["Social"])
        let news = try XCTUnwrap(store.groups.last)
        store.toggle(news)
        XCTAssertEqual(store.selected.map(\.name), ["Social", "News"])

        let video = SiteGroup(name: "Video", sites: ["youtube.com"])
        store.save(video)
        XCTAssertEqual(GroupStore(storage: storage).selected.map(\.name), ["Social", "News", "Video"])

        store.remove(news)
        store.toggle(store.groups[0])
        XCTAssertEqual(GroupStore(storage: storage).selected.map(\.name), ["Video"])
        store.toggle(video)
        XCTAssertTrue(GroupStore(storage: storage).selected.isEmpty)
    }

    @MainActor
    func testChoiceFromTheSingleSelectionVersionIsKept() throws {
        let suite = "SiteHoursTests.\(UUID().uuidString)"
        let storage = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { storage.removePersistentDomain(forName: suite) }
        let groups = [SiteGroup(name: "A", sites: ["a.test"]), SiteGroup(name: "B", sites: ["b.test"])]
        storage.set(try JSONEncoder().encode(groups), forKey: "groups")
        storage.set(groups[1].id.uuidString, forKey: "selectedGroup")
        XCTAssertEqual(GroupStore(storage: storage).selected.map(\.name), ["B"])
    }
}
