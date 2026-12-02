import XCTest
@testable import Curfew

final class GroupStoreTests: XCTestCase {
    @MainActor
    func testSeveralGroupsCanBeChosenAndTheChoiceIsRemembered() throws {
        let suite = "CurfewTests.\(UUID().uuidString)"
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

        // Changing a group that isn't chosen leaves it unchosen.
        store.save(SiteGroup(id: video.id, name: "Video", sites: ["youtube.com", "netflix.com"]))
        XCTAssertTrue(GroupStore(storage: storage).selected.isEmpty)
    }

    @MainActor
    func testTypedWebsitesAreBlockedWithTheGroupsAndRemembered() throws {
        let suite = "CurfewTests.\(UUID().uuidString)"
        let storage = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { storage.removePersistentDomain(forName: suite) }

        let store = GroupStore(storage: storage)
        XCTAssertEqual(store.chosenSites, ["reddit.com", "x.com", "twitter.com"])
        store.add(websites: ["facebook.com", "x.com", "facebook.com"])
        XCTAssertEqual(store.websites, ["facebook.com", "x.com"])
        XCTAssertEqual(store.chosenSites, ["reddit.com", "x.com", "twitter.com", "facebook.com"])
        // x.com is already in Social, so the name leaves it out.
        XCTAssertEqual(store.blockName, ["Social", "facebook.com"].formatted(.list(type: .and)))

        let reopened = GroupStore(storage: storage)
        XCTAssertEqual(reopened.websites, ["facebook.com", "x.com"])
        reopened.remove(website: "x.com")
        XCTAssertEqual(GroupStore(storage: storage).websites, ["facebook.com"])
    }

    @MainActor
    func testABlockIsNamedAfterItsGroupsAndTypedWebsites() {
        let store = GroupStore(storage: nil)
        store.add(websites: ["facebook.com", "linkedin.com"])
        XCTAssertEqual(store.blockName, ["Social", "facebook.com", "linkedin.com"].formatted(.list(type: .and)))
        store.add(websites: ["instagram.com"])
        XCTAssertEqual(store.blockName, ["Social", "3 websites"].formatted(.list(type: .and)))
        store.selection = []
        XCTAssertEqual(store.blockName, ["facebook.com", "2 more"].formatted(.list(type: .and)))
        XCTAssertEqual(store.chosenSites, ["facebook.com", "linkedin.com", "instagram.com"])
    }

    @MainActor
    func testBlockNowListsGroupWebsitesReadOnlyAndTypedWebsitesRemovable() {
        let store = GroupStore(storage: nil)
        func shown() -> [String] { store.shownSites.map { $0.typed ? "\($0.name) ×" : $0.name } }
        XCTAssertEqual(shown(), ["reddit.com", "x.com", "twitter.com"])
        // x.com is in Social too. It is listed once, as typed, so it can be removed.
        store.add(websites: ["facebook.com", "x.com"])
        XCTAssertEqual(shown(), ["reddit.com", "twitter.com", "facebook.com ×", "x.com ×"])
        XCTAssertEqual(Set(store.shownSites.map(\.name)), Set(store.chosenSites))
        store.remove(website: "x.com")
        XCTAssertEqual(shown(), ["reddit.com", "x.com", "twitter.com", "facebook.com ×"])
        store.selection = []
        XCTAssertEqual(shown(), ["facebook.com ×"])
    }

    @MainActor
    func testChoiceFromTheSingleSelectionVersionIsKept() throws {
        let suite = "CurfewTests.\(UUID().uuidString)"
        let storage = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { storage.removePersistentDomain(forName: suite) }
        let groups = [SiteGroup(name: "A", sites: ["a.test"]), SiteGroup(name: "B", sites: ["b.test"])]
        storage.set(try JSONEncoder().encode(groups), forKey: "groups")
        storage.set(groups[1].id.uuidString, forKey: "selectedGroup")
        XCTAssertEqual(GroupStore(storage: storage).selected.map(\.name), ["B"])
    }

    @MainActor
    func testChoicesSavedUnderTheSiteHoursNameAreAdoptedOnce() throws {
        let suite = "CurfewTests.\(UUID().uuidString)"
        let storage = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { storage.removePersistentDomain(forName: suite) }
        let groups = [SiteGroup(name: "Video", sites: ["youtube.com"])]
        let old: [String: Any] = ["groups": try JSONEncoder().encode(groups),
                                  "selectedGroups": [groups[0].id.uuidString], "duration": 90, "unrelated": true]
        GroupStore.adopt(old, into: storage)
        XCTAssertEqual(GroupStore(storage: storage).selected.map(\.name), ["Video"])
        XCTAssertEqual(storage.integer(forKey: "duration"), 90)
        XCTAssertNil(storage.object(forKey: "unrelated"))

        storage.set(30, forKey: "duration")
        GroupStore.adopt(old, into: storage)
        XCTAssertEqual(storage.integer(forKey: "duration"), 30)
    }
}
