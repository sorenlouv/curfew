import XCTest
@testable import Blocking
@testable import Curfew

final class BlockPlanTests: XCTestCase {
    private let news = SiteGroup(name: "News", sites: ["cnn.com", "bbc.com", "dr.dk"])
    private let social = SiteGroup(name: "Social", sites: ["reddit.com", "x.com"])
    private var groups: [SiteGroup] { [social, news] }

    /// The use case: block nine of the ten websites in News, and keep all ten in the group.
    func testAWebsiteLeftOutIsNotBlockedAndTheGroupKeepsIt() {
        var plan = BlockPlan()
        plan.toggle(news)
        plan.leaveOut("bbc.com", of: news)
        XCTAssertEqual(plan.sites(in: groups), ["cnn.com", "dr.dk"])
        XCTAssertEqual(plan.chosen(in: groups).map(\.name), ["News"], "the group stays chosen")
        XCTAssertEqual(plan.name(in: groups), "News")
        plan.addBack("bbc.com", to: news)
        XCTAssertEqual(plan.sites(in: groups), news.sites)
        XCTAssertEqual(plan.leftOut, [:])
    }

    func testLeavingOutEveryWebsiteUnchoosesTheGroup() {
        var plan = BlockPlan()
        plan.toggle(social)
        plan.leaveOut("reddit.com", of: social)
        plan.leaveOut("x.com", of: social)
        XCTAssertEqual(plan.groupIDs, [])
        XCTAssertEqual(plan.leftOut, [:])
    }

    func testAWebsiteAnotherChosenGroupHasStaysBlocked() {
        let microblogs = SiteGroup(name: "Microblogs", sites: ["x.com", "bsky.app"])
        var plan = BlockPlan()
        plan.toggle(social)
        plan.toggle(microblogs)
        plan.leaveOut("x.com", of: social)
        XCTAssertEqual(plan.sites(in: [social, microblogs]), ["reddit.com", "x.com", "bsky.app"])
    }

    func testChoosingAGroupTakesInTheWebsitesTypedFromIt() {
        var plan = BlockPlan()
        plan.add(websites: ["x.com", "facebook.com", "x.com"], groups: groups)
        XCTAssertEqual(plan.websites, ["x.com", "facebook.com"], "a website is listed once")
        plan.toggle(social)
        XCTAssertEqual(plan.websites, ["facebook.com"])
        XCTAssertEqual(plan.sites(in: groups), ["reddit.com", "x.com", "facebook.com"])

        // Typing a website a chosen group has doesn't list it again, and puts it back if it was left out.
        plan.leaveOut("x.com", of: social)
        plan.add(websites: ["x.com"], groups: groups)
        XCTAssertEqual(plan.websites, ["facebook.com"])
        XCTAssertEqual(plan.leftOut, [:])
    }

    func testUnchoosingAGroupForgetsWhatWasLeftOut() {
        var plan = BlockPlan()
        plan.toggle(news)
        plan.leaveOut("dr.dk", of: news)
        plan.toggle(news)
        plan.toggle(news)
        XCTAssertEqual(plan.sites(in: groups), news.sites)
    }

    func testABlockIsNamedAfterItsGroupsAndTypedWebsites() {
        var plan = BlockPlan()
        plan.add(websites: ["facebook.com", "linkedin.com"], groups: groups)
        XCTAssertEqual(plan.name(in: groups), ["facebook.com", "linkedin.com"].formatted(.list(type: .and)))
        plan.add(websites: ["instagram.com"], groups: groups)
        XCTAssertEqual(plan.name(in: groups), ["facebook.com", "2 more"].formatted(.list(type: .and)))
        plan.toggle(social)
        XCTAssertEqual(plan.name(in: groups), ["Social", "3 websites"].formatted(.list(type: .and)))
        plan.remove(website: "instagram.com")
        XCTAssertEqual(plan.name(in: groups), ["Social", "facebook.com", "linkedin.com"].formatted(.list(type: .and)))
    }

    func testATypedWebsiteIsChangedInPlace() throws {
        var plan = BlockPlan()
        plan.toggle(social)
        plan.leaveOut("x.com", of: social)
        plan.add(websites: ["facebook.com", "linkedin.com"], groups: groups)
        let changed = try XCTUnwrap(plan.applying(SiteDraft(original: "facebook.com", text: "instagram.com"), groups: groups))
        XCTAssertEqual(changed.websites, ["instagram.com", "linkedin.com"])
        // A change to a website a chosen group has puts it back in the group.
        let back = try XCTUnwrap(plan.applying(SiteDraft(original: "facebook.com", text: "x.com"), groups: groups))
        XCTAssertEqual(back.websites, ["linkedin.com"])
        XCTAssertEqual(back.leftOut, [:])
        XCTAssertNil(plan.applying(SiteDraft(original: "facebook.com", text: "nope"), groups: groups))
        XCTAssertEqual(plan.applying(SiteDraft(text: "bsky.app"), groups: groups)?.websites, ["facebook.com", "linkedin.com", "bsky.app"])
    }

    /// A schedule is shown with its groups as they are now. A deleted group leaves its websites behind
    /// as typed ones, so the schedule still blocks them.
    func testAScheduleIsShownWithItsGroupsAsTheyAreNow() {
        var plan = BlockPlan()
        plan.toggle(social)
        plan.toggle(news)
        plan.leaveOut("bbc.com", of: news)
        plan.leaveOut("x.com", of: social)
        plan.add(websites: ["facebook.com"], groups: groups)
        let schedule = Schedule(name: "Evenings", sites: ["cnn.com", "dr.dk", "facebook.com", "reddit.com"], plan: plan)
        XCTAssertEqual(BlockPlan.of(schedule, in: groups), plan)

        let shrunk = SiteGroup(id: news.id, name: "News", sites: ["cnn.com", "dr.dk"])
        XCTAssertEqual(BlockPlan.of(schedule, in: [social, shrunk]).leftOut, [social.id: ["x.com"]], "bbc.com is no longer in News")

        let left = BlockPlan.of(schedule, in: [news])
        XCTAssertEqual(left.groupIDs, [news.id])
        XCTAssertEqual(left.websites, ["facebook.com", "reddit.com"], "Social was deleted, and reddit.com stays")
        XCTAssertEqual(BlockPlan.of(Schedule(name: "Old", sites: ["a.test", "b.test"]), in: groups), BlockPlan(websites: ["a.test", "b.test"]))
    }

    func testWhatIsRememberedLeavesNothingOut() {
        var plan = BlockPlan()
        plan.toggle(news)
        plan.leaveOut("cnn.com", of: news)
        plan.add(websites: ["facebook.com"], groups: groups)
        XCTAssertEqual(plan.remembered, BlockPlan(groupIDs: [news.id], websites: ["facebook.com"]))
    }
}
