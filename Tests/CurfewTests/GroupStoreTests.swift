import XCTest
@testable import Blocking
@testable import Curfew

extension GroupStore {
    /// Chooses exactly the named groups for the next block.
    func choose(_ names: [String]) {
        var next = plan
        for group in groups where next.contains(group) != names.contains(group.name) { next.toggle(group) }
        remember(next)
    }

    /// Adds typed websites to the next block.
    func add(websites names: [String]) {
        var next = plan
        next.add(websites: names, groups: groups)
        remember(next)
    }

    /// The names of the groups the next block starts with.
    var chosenNames: [String] { plan.chosen(in: groups).map(\.name) }
}

final class GroupStoreTests: XCTestCase {
    private let social = ["reddit.com", "x.com", "twitter.com"]

    private func withStorage(_ test: (UserDefaults) throws -> Void) throws {
        let suite = "CurfewTests.\(UUID().uuidString)"
        let storage = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { storage.removePersistentDomain(forName: suite) }
        try test(storage)
    }

    @MainActor
    func testAFreshInstallStartsFromTheFirstGroup() throws {
        try withStorage { storage in
            let store = GroupStore(storage: storage)
            XCTAssertEqual(store.chosenNames, ["Social"])
            XCTAssertEqual(store.plan.websites, [])
            XCTAssertEqual(store.plan.sites(in: store.groups), social)
            XCTAssertEqual(storage.stringArray(forKey: "blockGroups"), [store.groups[0].id.uuidString])
        }
    }

    /// A block remembers its groups and typed websites for the next one, but not what it left out.
    @MainActor
    func testTheLastBlockIsRememberedWithNothingLeftOut() throws {
        try withStorage { storage in
            let store = GroupStore(storage: storage)
            let news = store.groups[1]
            var plan = store.plan
            plan.toggle(news)
            plan.leaveOut(news.sites[0], of: news)
            plan.add(websites: ["facebook.com"], groups: store.groups)
            store.remember(plan)

            let reopened = GroupStore(storage: storage)
            XCTAssertEqual(reopened.chosenNames, ["Social", "News"])
            XCTAssertEqual(reopened.plan.websites, ["facebook.com"])
            XCTAssertEqual(reopened.plan.leftOut, [:], "a website left out applied to that block only")
            XCTAssertEqual(reopened.groups[1].sites, news.sites, "the group keeps every website")
        }
    }

    @MainActor
    func testTheNextBlockFollowsChangesToItsGroups() {
        let store = GroupStore(storage: nil)
        let socialGroup = store.groups[0]

        // A new group is chosen straight away.
        store.save(SiteGroup(name: "Video", sites: ["youtube.com"]))
        XCTAssertEqual(store.chosenNames, ["Social", "Video"])

        // A changed group is used as it is now.
        store.save(SiteGroup(id: socialGroup.id, name: "Social", sites: ["reddit.com", "bsky.app"]))
        XCTAssertEqual(store.plan.sites(in: store.groups), ["reddit.com", "bsky.app", "youtube.com"])

        // A deleted group leaves the plan.
        store.remove(store.groups[0])
        XCTAssertEqual(store.chosenNames, ["Video"])
        XCTAssertEqual(store.plan.groupIDs, [store.groups[1].id])
    }

    /// A schedule made from groups is saved again when one of them changes or is deleted. One made
    /// before groups were kept is left alone.
    @MainActor
    func testSchedulesFollowTheirGroups() async throws {
        let store = GroupStore(storage: nil)
        let socialGroup = store.groups[0]
        var plan = BlockPlan()
        plan.toggle(socialGroup)
        plan.leaveOut("x.com", of: socialGroup)
        plan.add(websites: ["facebook.com"], groups: store.groups)
        let made = Schedule(name: "Evenings", sites: try Sites.normalize(plan.sites(in: store.groups)), plan: plan)
        let old = Schedule(name: "Old", sites: ["reddit.com"])
        let sent = SentCommands()
        let model = sent.model(BlockState(schedules: [made, old]))

        await model.follow(store.groups)
        XCTAssertTrue(sent.commands.isEmpty, "nothing changed")

        store.save(SiteGroup(id: socialGroup.id, name: "Social", sites: ["reddit.com", "x.com", "bsky.app"]))
        await model.follow(store.groups)
        XCTAssertEqual(sent.commands.count, 1)
        XCTAssertEqual(sent.saved?.id, made.id)
        XCTAssertEqual(sent.saved?.sites, ["bsky.app", "facebook.com", "reddit.com"], "x.com stays left out, and twitter.com left Social")

        sent.commands = []
        store.remove(store.groups[0])
        await model.follow(store.groups)
        XCTAssertEqual(sent.saved?.sites, made.sites, "the schedule keeps the websites of a deleted group")
        XCTAssertEqual(sent.saved?.plan, BlockPlan(websites: ["facebook.com", "reddit.com", "twitter.com"]))
    }

    @MainActor
    func testAnUnknownGroupIsDropped() throws {
        try withStorage { storage in
            storage.set([UUID().uuidString], forKey: "blockGroups")
            storage.set(["a.test", "a.test"], forKey: "blockWebsites")
            let store = GroupStore(storage: storage)
            XCTAssertEqual(store.chosenNames, [])
            XCTAssertEqual(store.plan.websites, ["a.test"])
        }
    }

    /// The last version kept one list of websites. A group whose websites were all in it is chosen.
    @MainActor
    func testTheListOfTheLastVersionBecomesGroupsAndWebsites() throws {
        try withStorage { storage in
            storage.set(social + ["facebook.com", Sites.news[0]], forKey: "blockWebsites")
            let store = GroupStore(storage: storage)
            XCTAssertEqual(store.chosenNames, ["Social"])
            XCTAssertEqual(store.plan.websites, ["facebook.com", Sites.news[0]], "News was missing websites")
            XCTAssertEqual(GroupStore(storage: storage).chosenNames, ["Social"], "the plan is saved")
        }
    }

    @MainActor
    func testTheChoiceOfEarlierVersionsBecomesThePlan() throws {
        try withStorage { storage in
            let groups = [SiteGroup(name: "A", sites: ["a.test", "c.test"]), SiteGroup(name: "B", sites: ["b.test"])]
            storage.set(try JSONEncoder().encode(groups), forKey: "groups")
            storage.set([groups[0].id.uuidString], forKey: "selectedGroups")
            storage.set(["c.test", "d.test"], forKey: "websites")

            let store = GroupStore(storage: storage)
            XCTAssertEqual(store.chosenNames, ["A"])
            XCTAssertEqual(store.plan.websites, ["d.test"], "c.test is in A")
            for key in ["selectedGroups", "selectedGroup", "websites"] { XCTAssertNil(storage.object(forKey: key)) }
            XCTAssertEqual(GroupStore(storage: storage).plan, store.plan)
        }
    }

    @MainActor
    func testChoiceFromTheSingleSelectionVersionIsKept() throws {
        try withStorage { storage in
            let groups = [SiteGroup(name: "A", sites: ["a.test"]), SiteGroup(name: "B", sites: ["b.test"])]
            storage.set(try JSONEncoder().encode(groups), forKey: "groups")
            storage.set(groups[1].id.uuidString, forKey: "selectedGroup")
            XCTAssertEqual(GroupStore(storage: storage).chosenNames, ["B"])
        }
    }

    @MainActor
    func testChoicesSavedUnderTheSiteHoursNameAreAdoptedOnce() throws {
        try withStorage { storage in
            let groups = [SiteGroup(name: "Video", sites: ["youtube.com"])]
            let old: [String: Any] = ["groups": try JSONEncoder().encode(groups),
                                      "selectedGroups": [groups[0].id.uuidString], "duration": 90, "unrelated": true]
            GroupStore.adopt(old, into: storage)
            let store = GroupStore(storage: storage)
            XCTAssertEqual(store.plan.sites(in: store.groups), ["youtube.com"])
            XCTAssertEqual(storage.integer(forKey: "duration"), 90)
            XCTAssertNil(storage.object(forKey: "unrelated"))

            storage.set(30, forKey: "duration")
            GroupStore.adopt(old, into: storage)
            XCTAssertEqual(storage.integer(forKey: "duration"), 30)
        }
    }
}
