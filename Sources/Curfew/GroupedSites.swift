import Blocking
import SwiftUI

/// “3 websites”, beside the Websites label of a sheet.
struct WebsiteCount: View {
    let count: Int

    var body: some View {
        if count > 0 {
            Text(count == 1 ? "1 website" : "\(count) websites").font(.callout).monospacedDigit().foregroundStyle(.secondary)
        }
    }
}

/// The websites of Add block and of a schedule: chips that choose groups, above a table that lists each
/// chosen group as one row, then the websites typed besides them. `subject` names what the websites are
/// for, “block” or “schedule”. The groups themselves are changed in the Groups tab, never here.
struct GroupedSites: View {
    @EnvironmentObject private var groups: GroupStore
    @Binding var plan: BlockPlan
    /// The groups shown open in the table.
    @Binding var expanded: Set<UUID>
    /// What is being typed: new websites in the field, or a change to one typed website. The sheet keeps
    /// it, so a website that was typed but not added is still included.
    @Binding var draft: SiteDraft?
    let subject: String
    var focusFieldOnAppear = false
    /// The group the arrow keys are on.
    @State private var currentGroup: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !groups.groups.isEmpty { chips }
            PlanTable(plan: $plan, expanded: $expanded, draft: $draft, groups: groups.groups, subject: subject,
                      focusFieldOnAppear: focusFieldOnAppear)
        }
    }

    /// The groups take one Tab stop: the arrow keys move between them and Space chooses one.
    private var chips: some View {
        Flow(spacing: 8) {
            ForEach(groups.groups) { group in
                let chosen = plan.contains(group)
                Button(group.name) { toggle(group) }
                    .buttonStyle(Chip(selected: chosen))
                    .focusRing(currentGroup == group.id, Capsule(style: .circular))
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                    .help(group.sites.joined(separator: ", "))
            }
        }
        .animation(.snappy(duration: 0.2), value: plan.groupIDs)
        .choiceGroup(groups.groups.map(\.id), current: $currentGroup, activate: { id in
            if let group = groups.groups.first(where: { $0.id == id }) { toggle(group) }
        })
    }

    private func toggle(_ group: SiteGroup) {
        if plan.contains(group) { expanded.remove(group.id) }
        plan.toggle(group)
    }
}

/// Each chosen group as one row that opens to show its websites, then the websites typed besides the
/// groups, with a field for new ones below. Select rows and press Delete or − to remove them. Removing
/// a website of an open group leaves it out: it stays in the table, struck through, until Add back puts
/// it back. The group itself is never changed here. Right and Left open and close the selected group.
/// Return or a double-click opens a group, or changes a typed website.
struct PlanTable: View {
    @Binding var plan: BlockPlan
    @Binding var expanded: Set<UUID>
    @Binding var draft: SiteDraft?
    let groups: [SiteGroup]
    let subject: String
    var focusFieldOnAppear = false
    @State private var selection = Set<RowID>()
    @State private var problem: String?
    /// What the last change did, such as leaving a website out.
    @State private var notice: String?
    @FocusState private var listFocused: Bool
    /// Raised to put the keyboard focus in the field for new websites.
    @State private var fieldRequest = 0
    static let visibleRows = 5

    enum RowID: Hashable {
        case group(UUID)
        case member(UUID, String)
        case website(String)
    }

    struct Row: Identifiable {
        enum Kind {
            case group(SiteGroup)
            case member(SiteGroup, String)
            case leftOut(SiteGroup, String)
            case website(String)
        }

        let kind: Kind

        var id: RowID {
            switch kind {
            case .group(let group): return .group(group.id)
            case .member(let group, let site), .leftOut(let group, let site): return .member(group.id, site)
            case .website(let site): return .website(site)
            }
        }

        var selectable: Bool {
            if case .leftOut = kind { return false }
            return true
        }
    }

    /// The rows as they show: each chosen group followed by its websites while it is open, then the typed websites.
    private var rows: [Row] {
        var rows: [Row] = []
        for group in plan.chosen(in: groups) {
            rows.append(Row(kind: .group(group)))
            guard expanded.contains(group.id) else { continue }
            let out = plan.leftOut(of: group)
            rows += group.sites.map { Row(kind: out.contains($0) ? .leftOut(group, $0) : .member(group, $0)) }
        }
        return rows + plan.websites.map { Row(kind: .website($0)) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(spacing: 0) {
                if rows.isEmpty {
                    // In place of an empty list, which would be a Tab stop with nothing in it.
                    Text(groups.isEmpty ? "No websites yet." : "Choose a group above, or add a website below.")
                        .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal, 16)
                        .frame(maxWidth: .infinity).frame(height: CGFloat(Self.visibleRows) * SiteTable.rowHeight)
                } else {
                    list
                }
                Divider().overlay(Palette.line)
                bar
            }
            .field()
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            Group {
                if let problem { Text(problem).foregroundStyle(.red) }
                else if let notice { Text(notice).foregroundStyle(.secondary) }
                else if !plan.groupIDs.isEmpty { Text("Open a group to leave some of its websites out of this \(subject).").foregroundStyle(.secondary) }
                else if !plan.websites.isEmpty { Text("Press Return or double-click a website to change it. Pasted links work too.").foregroundStyle(.secondary) }
                else { Text("Pasted links work too.").foregroundStyle(.secondary) }
            }
            .font(.caption)
        }
        .claimsKeys(claimed)
        .onAppear { if focusFieldOnAppear { DispatchQueue.main.async { fieldRequest += 1 } } }
    }

    /// Return and Escape belong to the table while something is typed, and Return also while the list
    /// has the focus and one row is selected, so it opens the group or changes the website.
    private var claimed: ClaimedKeys {
        if let draft, draft.original != nil || !draft.text.isEmpty { return [.returnKey, .escape] }
        return listFocused && selection.count == 1 ? [.returnKey] : []
    }

    private var list: some View {
        ScrollViewReader { scroller in
            List(selection: $selection) {
                ForEach(rows) { row in
                    cell(row).tag(row.id).selectionDisabled(!row.selectable)
                }
            }
            .listStyle(.plain)
            .alternatingRowBackgrounds()
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, SiteTable.rowHeight)
            .frame(height: CGFloat(Self.visibleRows) * SiteTable.rowHeight)
            .focused($listFocused)
            .contextMenu(forSelectionType: RowID.self) { items in
                if items.count == 1, case .website(let site)? = items.first { Button("Edit") { edit(site) } }
                Button(items.count > 1 ? "Remove \(items.count) Rows" : "Remove", role: .destructive) { remove(items) }
            } primaryAction: { items in
                if items.count == 1, let item = items.first { activate(item) }
            }
            .onKeyPress(.return) {
                guard selection.count == 1, let item = selection.first else { return .ignored }
                activate(item)
                return .handled
            }
            .onDeleteCommand { remove(selection) }
            .onKeyPress(.rightArrow) { open(true) }
            .onKeyPress(.leftArrow) { open(false) }
            .onChange(of: plan.websites) { old, new in
                if let added = new.last(where: { !old.contains($0) }) { scroller.scrollTo(RowID.website(added)) }
            }
            .accessibilityLabel("Websites")
        }
    }

    @ViewBuilder
    private func cell(_ row: Row) -> some View {
        switch row.kind {
        case .group(let group):
            let open = expanded.contains(group.id)
            let total = group.sites.count, kept = total - plan.leftOut(of: group).count
            HStack(spacing: 6) {
                Button { toggleOpen(group.id) } label: {
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                        .rotationEffect(.degrees(open ? 90 : 0))
                        .frame(width: 12, height: 18).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(.secondary)
                .help(open ? "Hide the websites in \(group.name)" : "Show the websites in \(group.name)")
                .accessibilityLabel(open ? "Hide the websites in \(group.name)" : "Show the websites in \(group.name)")
                Image(systemName: "folder").font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 16)
                    .accessibilityHidden(true)
                Text(group.name).fontWeight(.medium).lineLimit(1)
                Spacer(minLength: 8)
                Text(kept < total ? "\(kept) of \(total) websites" : total == 1 ? "1 website" : "\(total) websites")
                    .foregroundStyle(.secondary).monospacedDigit()
            }
        case .member(_, let site):
            Text(site).lineLimit(1).truncationMode(.middle).padding(.leading, 40)
        case .leftOut(let group, let site):
            HStack(spacing: 8) {
                Text(site).strikethrough().foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    .accessibilityLabel("\(site), left out of this \(subject)")
                Spacer(minLength: 8)
                Button("Add back") { addBack(site, to: group) }
                    .buttonStyle(LinkAction()).help("Put \(site) back with \(group.name)")
            }
            .padding(.leading, 40)
        case .website(let site):
            // Under the groups' icons and names, so a website on its own reads as one of them.
            HStack(spacing: 6) {
                Image(systemName: "globe").font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 16)
                    .accessibilityHidden(true)
                if draft?.original == site { rowEditor } else { Text(site).lineLimit(1).truncationMode(.middle) }
            }
            .padding(.leading, 18)
        }
    }

    /// The field for new websites, between the buttons that add and remove rows.
    private var bar: some View {
        HStack(spacing: 0) {
            Button(action: add) { Image(systemName: "plus").frame(width: 26, height: 24) }
                .help("Add a website").accessibilityLabel("Add a website")
            RowField(text: Binding(get: { draft?.original == nil ? draft?.text ?? "" : "" },
                                   set: { text in
                                       guard draft?.original == nil else { return }
                                       draft = text.isEmpty ? nil : SiteDraft(text: text)
                                   }),
                     placeholder: "Add website…", focusRequest: fieldRequest, inline: true, claimed: claimed,
                     submit: { addTyped() },
                     cancel: {
                         if draft?.original == nil { draft = nil }
                         problem = nil
                     },
                     // Leaving the field with Tab or a click adds what was typed.
                     left: { DispatchQueue.main.async { if draft?.original == nil { addTyped() } } })
                .padding(.leading, 2)
                .onChange(of: draft?.original == nil ? draft?.text ?? "" : "") { _, text in
                    // A comma ends a website.
                    if text.contains(",") { addTyped() }
                }
            Divider().frame(height: 14)
            Button { remove(selection) } label: { Image(systemName: "minus").frame(width: 26, height: 24) }
                .disabled(selection.isEmpty)
                .help("Remove the selected rows").accessibilityLabel("Remove the selected rows")
        }
        .buttonStyle(.borderless)
        .font(.system(size: 12, weight: .semibold))
        .frame(height: SiteTable.rowHeight)
        .background(Palette.surface)
    }

    /// The field in place of a typed website that is being changed.
    private var rowEditor: some View {
        RowField(text: Binding(get: { draft?.text ?? "" }, set: { draft?.text = $0 }),
                 placeholder: "Website, such as reddit.com", focusRequest: 0, inline: false, claimed: claimed,
                 submit: { commitChange(keepFocus: true) },
                 cancel: {
                     draft = nil
                     problem = nil
                     focusAfterChange()
                 },
                 left: {
                     // Lost focus ends the change, unless it already ended with Return or Escape.
                     DispatchQueue.main.async { if draft?.original != nil { commitChange(keepFocus: false) } }
                 })
    }

    /// Adds what was typed in the field, or puts the keyboard focus there when it is empty.
    private func add() {
        if let draft, draft.original == nil { addTyped() } else { fieldRequest += 1 }
    }

    /// Adds the websites typed in the field. Text that isn't a website stays there with an explanation.
    /// A website a chosen group has is put back if it was left out, and isn't listed twice.
    private func addTyped() {
        guard let current = draft, current.original == nil else { return }
        let typed = splitSites(current.text)
        var message: String?
        for name in typed.names {
            guard let owner = plan.group(having: name, in: groups) else { continue }
            message = plan.leftOut(of: owner).contains(name) ? "\(name) is no longer left out of \(owner.name)."
                : "\(name) is already in \(owner.name)."
        }
        plan.add(websites: typed.names, groups: groups)
        notice = message
        if let rejected = typed.rejected.first {
            draft = SiteDraft(text: typed.rejected.joined(separator: " "))
            problem = "“\(rejected.prefix(60))” isn’t a website. Enter a name such as reddit.com."
        } else {
            draft = nil
            problem = nil
        }
    }

    /// Return or a double-click: a group opens or closes, and a typed website is changed.
    private func activate(_ item: RowID) {
        switch item {
        case .group(let id): toggleOpen(id)
        case .website(let site): edit(site)
        case .member: break
        }
    }

    private func edit(_ site: String) {
        // Websites waiting in the field are added first. Text that isn't a website keeps the field.
        if draft?.original == nil { addTyped() }
        if draft?.original != nil { commitChange(keepFocus: false) }
        guard draft == nil else { return }
        selection = [.website(site)]
        draft = SiteDraft(original: site, text: site)
    }

    /// Applies a change to one typed website. Text that isn't a website stays in its row with an
    /// explanation. After Return the list keeps the keyboard focus, with the changed website selected.
    private func commitChange(keepFocus: Bool) {
        guard let current = draft, let original = current.original else { return }
        guard let result = plan.applying(current, groups: groups) else {
            problem = "“\(splitSites(current.text).rejected[0].prefix(60))” isn’t a website. Enter a name such as reddit.com."
            return
        }
        let index = plan.websites.firstIndex(of: original) ?? 0
        let added = result.websites.filter { !plan.websites.contains($0) }
        problem = nil
        notice = nil
        plan = result
        draft = nil
        if !added.isEmpty {
            selection = Set(added.map(RowID.website))
        } else if !result.websites.contains(original) {
            selection = result.websites.isEmpty ? [] : [.website(result.websites[min(index, result.websites.count - 1)])]
        }
        if keepFocus { focusAfterChange() }
    }

    /// The list keeps the keyboard focus after a change, or the field does once the list is empty.
    private func focusAfterChange() {
        if rows.isEmpty { fieldRequest += 1 } else { listFocused = true }
    }

    private func toggleOpen(_ id: UUID) {
        if expanded.contains(id) {
            expanded.remove(id)
            selection = selection.filter { if case .member(id, _) = $0 { return false } else { return true } }
        } else {
            expanded.insert(id)
        }
    }

    /// Right opens the selected group and Left closes it. Left on a website of a group goes to the group.
    private func open(_ opening: Bool) -> KeyPress.Result {
        guard selection.count == 1, let id = selection.first else { return .ignored }
        switch id {
        case .group(let group):
            if opening != expanded.contains(group) { toggleOpen(group) }
            return .handled
        case .member(let group, _):
            guard !opening else { return .ignored }
            selection = [.group(group)]
            return .handled
        case .website:
            return .ignored
        }
    }

    private func addBack(_ site: String, to group: SiteGroup) {
        plan.addBack(site, to: group)
        notice = nil
        selection = [.member(group.id, site)]
    }

    /// Removing a group's row unchooses the group. Removing one of its websites leaves that website out,
    /// and the group keeps it. The row that takes the place of the first one removed is selected, so
    /// Delete can be pressed again.
    private func remove(_ items: Set<RowID>) {
        guard let first = rows.filter(\.selectable).firstIndex(where: { items.contains($0.id) }) else { return }
        if let original = draft?.original, items.contains(.website(original)) { draft = nil }
        for item in items {
            switch item {
            case .group(let id):
                if let group = groups.first(where: { $0.id == id }), plan.contains(group) {
                    plan.toggle(group)
                    expanded.remove(id)
                }
            case .website(let site):
                plan.remove(website: site)
            case .member:
                break
            }
        }
        var leftOut: [(group: SiteGroup, site: String)] = []
        for case .member(let id, let site) in items {
            guard let group = groups.first(where: { $0.id == id }), plan.contains(group) else { continue }
            plan.leaveOut(site, of: group)
            leftOut.append((group, site))
        }
        // A group with every website left out is no longer chosen.
        leftOut.removeAll { !plan.contains($0.group) }
        expanded = expanded.filter(plan.groupIDs.contains)
        let owners = leftOut.map(\.group.name).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        switch leftOut.count {
        case 0: notice = nil
        case 1: notice = "\(leftOut[0].site) is left out of this \(subject). \(owners[0]) still has it."
        default:
            notice = "\(leftOut.count) websites are left out of this \(subject). "
                + "\(owners.formatted(.list(type: .and))) still \(owners.count == 1 ? "has" : "have") them."
        }
        let after = rows.filter(\.selectable)
        selection = after.isEmpty ? [] : [after[min(first, after.count - 1)].id]
        if rows.isEmpty { fieldRequest += 1 }
    }
}
