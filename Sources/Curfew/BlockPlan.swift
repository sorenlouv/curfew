import Blocking
import Foundation

/// What a block or schedule covers: the chosen groups, less the websites left out of them, and the
/// websites typed besides them. Groups are kept by reference, so each is used as the Groups tab has it.
extension BlockPlan {
    func contains(_ group: SiteGroup) -> Bool { groupIDs.contains(group.id) }

    /// The chosen groups, in the order the Groups tab lists them.
    func chosen(in groups: [SiteGroup]) -> [SiteGroup] { groups.filter(contains) }

    func leftOut(of group: SiteGroup) -> [String] { leftOut[group.id] ?? [] }

    /// What the block blocks: the websites of each chosen group that aren't left out, then the typed
    /// ones, each once. A website left out of one group is still blocked when another chosen group has it.
    func sites(in groups: [SiteGroup]) -> [String] {
        var result: [String] = []
        for group in chosen(in: groups) {
            let out = leftOut(of: group)
            for site in group.sites where !out.contains(site) && !result.contains(site) { result.append(site) }
        }
        for site in websites where !result.contains(site) { result.append(site) }
        return result
    }

    /// The first chosen group that has the website.
    func group(having site: String, in groups: [SiteGroup]) -> SiteGroup? {
        chosen(in: groups).first { $0.sites.contains(site) }
    }

    /// Choosing a group takes in the typed websites it has, so none is listed twice. Unchoosing it
    /// forgets what was left out of it.
    mutating func toggle(_ group: SiteGroup) {
        if contains(group) {
            groupIDs.removeAll { $0 == group.id }
            leftOut[group.id] = nil
        } else {
            groupIDs.append(group.id)
            websites.removeAll(where: group.sites.contains)
        }
    }

    /// Leaves a website of a chosen group out of this block. A group with every website left out is unchosen.
    mutating func leaveOut(_ site: String, of group: SiteGroup) {
        guard contains(group), group.sites.contains(site) else { return }
        var out = leftOut(of: group)
        if !out.contains(site) { out.append(site) }
        if group.sites.allSatisfy(out.contains) { toggle(group) } else { leftOut[group.id] = out }
    }

    mutating func addBack(_ site: String, to group: SiteGroup) {
        let out = leftOut(of: group).filter { $0 != site }
        leftOut[group.id] = out.isEmpty ? nil : out
    }

    /// Adds typed websites after the others. A website a chosen group has isn't listed again, and is
    /// put back into the block if it was left out.
    mutating func add(websites names: [String], groups: [SiteGroup]) {
        for name in names {
            let owners = chosen(in: groups).filter { $0.sites.contains(name) }
            if owners.isEmpty {
                if !websites.contains(name) { websites.append(name) }
            } else {
                for owner in owners { addBack(name, to: owner) }
            }
        }
    }

    mutating func remove(website name: String) {
        websites.removeAll { $0 == name }
    }

    /// A block is named after its chosen groups, then the websites typed besides them, such as
    /// “Social and facebook.com” or “facebook.com and 2 more”.
    func name(in groups: [SiteGroup]) -> String {
        var parts = chosen(in: groups).map(\.name)
        if websites.count <= 2 { parts += websites }
        else if parts.isEmpty { parts = [websites[0], "\(websites.count - 1) more"] }
        else { parts.append("\(websites.count) websites") }
        return parts.formatted(.list(type: .and))
    }

    /// What the next block starts from: the same groups and websites, with nothing left out.
    var remembered: BlockPlan { BlockPlan(groupIDs: groupIDs, websites: websites) }
}

extension BlockPlan {
    /// The plan with what is being typed: new websites, or a change to one typed website. Nil while the
    /// text holds something that isn't a website.
    func applying(_ draft: SiteDraft?, groups: [SiteGroup]) -> BlockPlan? {
        guard let draft else { return self }
        let typed = splitSites(draft.text)
        guard typed.rejected.isEmpty else { return nil }
        var result = self
        guard let original = draft.original, var index = result.websites.firstIndex(of: original) else {
            result.add(websites: typed.names, groups: groups)
            return result
        }
        // A change takes the place of its website. A name a chosen group has is put back in the group instead.
        result.websites.remove(at: index)
        for name in typed.names where !result.websites.contains(name) {
            if result.group(having: name, in: groups) != nil {
                result.add(websites: [name], groups: groups)
            } else {
                result.websites.insert(name, at: index)
                index += 1
            }
        }
        return result
    }

    /// A schedule's plan with its groups as they are now. A group that no longer exists leaves its
    /// websites behind as typed ones, so the schedule still blocks them. A schedule saved before groups
    /// were kept lists all of its websites as typed ones.
    static func of(_ schedule: Schedule, in groups: [SiteGroup]) -> BlockPlan {
        guard var plan = schedule.plan else { return BlockPlan(websites: schedule.sites) }
        let known = Set(groups.map(\.id))
        if plan.groupIDs.contains(where: { !known.contains($0) }) {
            plan.groupIDs.removeAll { !known.contains($0) }
            let covered = Set(plan.sites(in: groups))
            for site in schedule.sites where !covered.contains(site) && !plan.websites.contains(site) { plan.websites.append(site) }
        }
        // Websites a group no longer has aren't left out of anything.
        var leftOut: [UUID: [String]] = [:]
        for group in plan.chosen(in: groups) {
            let out = plan.leftOut(of: group).filter(group.sites.contains)
            if !out.isEmpty { leftOut[group.id] = out }
        }
        plan.leftOut = leftOut
        return plan
    }
}
