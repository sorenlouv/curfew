import Foundation

/// What a block started from Add block covers: the chosen groups, less the websites left out of them for
/// this block alone, and the websites typed besides them. Groups are kept by reference, so a block uses
/// each group as the Groups tab has it when the block starts.
struct BlockPlan: Equatable {
    /// The chosen groups.
    var groupIDs: [UUID] = []
    /// Websites of a chosen group that this block leaves out. The group itself keeps them.
    var leftOut: [UUID: [String]] = [:]
    /// Websites typed besides the groups, in the order they were added, each once.
    var websites: [String] = []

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
