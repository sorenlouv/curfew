import XCTest
@testable import Curfew

extension GroupStore {
    /// Chooses exactly the named groups. The websites of the others leave the list.
    func choose(_ names: [String]) {
        for group in groups where isChosen(group) && !names.contains(group.name) { toggle(group) }
        for group in groups where names.contains(group.name) && !isChosen(group) { toggle(group) }
    }
}

final class GroupStoreTests: XCTestCase {
    private let social = ["reddit.com", "x.com", "twitter.com"]

    /// The table in Block now hands back the whole list after each change.
    @MainActor
    func testTheTableReplacesTheList() throws {
        let suite = "CurfewTests.\(UUID().uuidString)"
        let storage = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { storage.removePersistentDomain(forName: suite) }

        let store = GroupStore(storage: storage)
        store.replace(websites: ["x.com", "facebook.com", "x.com"])
        XCTAssertEqual(store.websites, ["x.com", "facebook.com"], "a website is listed once")
        XCTAssertEqual(store.selected.map(\.name), [], "Social is missing reddit.com and twitter.com")
        XCTAssertEqual(GroupStore(storage: storage).websites, ["x.com", "facebook.com"], "the list is remembered")
        store.replace(websites: [])
        XCTAssertEqual(GroupStore(storage: storage).websites, [])
    }

    @MainActor
    func testChoosingAGroupAddsItsWebsitesAsOrdinaryEntries() throws {
        let suite = "CurfewTests.\(UUID().uuidString)"
        let storage = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { storage.removePersistentDomain(forName: suite) }

        let store = GroupStore(storage: storage)
        XCTAssertEqual(store.selected.map(\.name), ["Social"], "a fresh install starts from the first group")
        XCTAssertEqual(store.websites, social)
        let news = try XCTUnwrap(store.groups.last)
        store.toggle(news)
        XCTAssertEqual(store.selected.map(\.name), ["Social", "News"])
        XCTAssertEqual(store.websites, social + news.sites)

        // Any website can be removed, and its group is then no longer chosen.
        store.remove(website: "x.com")
        XCTAssertEqual(store.selected.map(\.name), ["News"])
        XCTAssertEqual(GroupStore(storage: storage).websites, ["reddit.com", "twitter.com"] + news.sites, "the list is remembered")

        // Choosing it again adds only the website it was missing.
        store.toggle(store.groups[0])
        XCTAssertEqual(store.websites, ["reddit.com", "twitter.com"] + news.sites + ["x.com"])
        XCTAssertEqual(store.selected.map(\.name), ["Social", "News"])

        // Unchoosing a group takes all of its websites out.
        store.toggle(news)
        XCTAssertEqual(store.websites, ["reddit.com", "twitter.com", "x.com"])
        XCTAssertEqual(GroupStore(storage: storage).selected.map(\.name), ["Social"])
    }

    @MainActor
    func testNoWebsiteIsListedTwice() {
        let store = GroupStore(storage: nil)
        store.add(websites: ["facebook.com", "x.com", "facebook.com"])
        XCTAssertEqual(store.websites, social + ["facebook.com"])

        // Two groups that share a website list it once, and unchoosing one takes it out with the rest.
        store.save(SiteGroup(name: "Microblogs", sites: ["x.com", "bsky.app"]))
        XCTAssertEqual(store.websites, social + ["facebook.com", "bsky.app"])
        XCTAssertEqual(store.selected.map(\.name), ["Social", "Microblogs"])
        store.toggle(store.groups[0])
        XCTAssertEqual(store.websites, ["facebook.com", "bsky.app"])
        XCTAssertEqual(store.selected.map(\.name), [])
        store.choose(["Social", "Microblogs"])
        XCTAssertEqual(store.websites, ["facebook.com", "bsky.app", "reddit.com", "x.com", "twitter.com"])
    }

    @MainActor
    func testAChosenGroupFollowsItsChanges() {
        let store = GroupStore(storage: nil)
        let socialGroup = store.groups[0]
        store.add(websites: ["facebook.com"])

        // A new group is chosen straight away.
        let video = SiteGroup(name: "Video", sites: ["youtube.com"])
        store.save(video)
        XCTAssertEqual(store.websites, social + ["facebook.com", "youtube.com"])

        // A website taken out of a chosen group leaves the list, and a new one joins it.
        store.save(SiteGroup(id: socialGroup.id, name: "Social", sites: ["reddit.com", "x.com", "bsky.app"]))
        XCTAssertEqual(store.websites, ["reddit.com", "x.com", "facebook.com", "youtube.com", "bsky.app"])
        XCTAssertEqual(store.selected.map(\.name), ["Social", "Video"])

        // A group that isn't chosen leaves the list alone when it changes or is deleted.
        store.remove(website: "youtube.com")
        store.save(SiteGroup(id: video.id, name: "Video", sites: ["youtube.com", "netflix.com"]))
        store.remove(store.groups[1])
        XCTAssertEqual(store.websites, ["reddit.com", "x.com", "facebook.com", "bsky.app"])

        // Deleting a chosen group takes its websites out, except those another chosen group has.
        store.save(SiteGroup(name: "Microblogs", sites: ["x.com", "threads.net"]))
        store.remove(store.groups[0])
        XCTAssertEqual(store.websites, ["x.com", "facebook.com", "threads.net"])
    }

    @MainActor
    func testABlockIsNamedAfterItsGroupsAndOtherWebsites() {
        let store = GroupStore(storage: nil)
        store.add(websites: ["facebook.com", "linkedin.com"])
        XCTAssertEqual(store.blockName, ["Social", "facebook.com", "linkedin.com"].formatted(.list(type: .and)))
        store.add(websites: ["instagram.com"])
        XCTAssertEqual(store.blockName, ["Social", "3 websites"].formatted(.list(type: .and)))
        // A group with a website removed isn't named, and its other websites count as websites.
        store.remove(website: "x.com")
        XCTAssertEqual(store.blockName, ["reddit.com", "4 more"].formatted(.list(type: .and)))
        store.remove(website: "reddit.com")
        store.remove(website: "twitter.com")
        XCTAssertEqual(store.blockName, ["facebook.com", "2 more"].formatted(.list(type: .and)))
        XCTAssertEqual(store.websites, ["facebook.com", "linkedin.com", "instagram.com"])
    }

    @MainActor
    func testTheChoiceOfEarlierVersionsBecomesTheList() throws {
        let suite = "CurfewTests.\(UUID().uuidString)"
        let storage = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { storage.removePersistentDomain(forName: suite) }
        let groups = [SiteGroup(name: "A", sites: ["a.test", "c.test"]), SiteGroup(name: "B", sites: ["b.test"])]
        storage.set(try JSONEncoder().encode(groups), forKey: "groups")
        storage.set([groups[0].id.uuidString], forKey: "selectedGroups")
        storage.set(["c.test", "d.test"], forKey: "websites")

        let store = GroupStore(storage: storage)
        XCTAssertEqual(store.websites, ["a.test", "c.test", "d.test"])
        XCTAssertEqual(store.selected.map(\.name), ["A"])
        for key in ["selectedGroups", "selectedGroup", "websites"] { XCTAssertNil(storage.object(forKey: key)) }
        store.remove(website: "d.test")
        XCTAssertEqual(GroupStore(storage: storage).websites, ["a.test", "c.test"])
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
        XCTAssertEqual(GroupStore(storage: storage).websites, ["youtube.com"])
        XCTAssertEqual(storage.integer(forKey: "duration"), 90)
        XCTAssertNil(storage.object(forKey: "unrelated"))

        storage.set(30, forKey: "duration")
        GroupStore.adopt(old, into: storage)
        XCTAssertEqual(storage.integer(forKey: "duration"), 30)
    }
}
