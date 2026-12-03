import Blocking
import SwiftUI

/// A named set of websites to choose in Add block. Groups belong to the app and are kept in its
/// preferences. The helper only ever receives the websites of a block that is started.
struct SiteGroup: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var sites: [String]
}

/// The groups, kept in the app's preferences, and what the next block starts from. The helper only
/// ever receives the websites of a block that is started.
@MainActor
final class GroupStore: ObservableObject {
    static let defaults = [SiteGroup(name: "Social", sites: ["reddit.com", "x.com", "twitter.com"]),
                           SiteGroup(name: "News", sites: Sites.news)]

    @Published private(set) var groups: [SiteGroup]
    /// What Add block starts from: the groups and websites of the last block started there, or the first
    /// group on a fresh install. Websites left out of a group are never remembered.
    @Published private(set) var plan: BlockPlan {
        didSet { storePlan() }
    }
    private let storage: UserDefaults?

    /// Pass nil to keep the groups in memory only.
    init(storage: UserDefaults? = .standard) {
        self.storage = storage
        // Saved groups are used as they are, including an empty list after every group was removed.
        let stored = storage?.data(forKey: "groups").flatMap { try? JSONDecoder().decode([SiteGroup].self, from: $0) }
        let loaded = stored ?? Self.defaults
        groups = loaded
        plan = Self.loadPlan(storage, groups: loaded)
        if storage?.object(forKey: "blockGroups") == nil {
            storePlan()
            for key in ["selectedGroups", "selectedGroup", "websites"] { storage?.removeObject(forKey: key) }
        }
    }

    /// The plan as it was saved, or as earlier versions of the app kept the choice.
    private static func loadPlan(_ storage: UserDefaults?, groups: [SiteGroup]) -> BlockPlan {
        if let ids = storage?.stringArray(forKey: "blockGroups") {
            let saved = Set(ids.compactMap(UUID.init))
            return BlockPlan(groupIDs: groups.map(\.id).filter(saved.contains),
                             websites: unique(storage?.stringArray(forKey: "blockWebsites") ?? []))
        }
        // The version before kept one list of websites, where a group counted as chosen while all of
        // its websites were in it. Those groups are chosen, and the rest of the list are typed websites.
        if let saved = storage?.stringArray(forKey: "blockWebsites") {
            let list = unique(saved)
            let chosen = groups.filter { !$0.sites.isEmpty && $0.sites.allSatisfy(list.contains) }
            let covered = Set(chosen.flatMap(\.sites))
            return BlockPlan(groupIDs: chosen.map(\.id), websites: list.filter { !covered.contains($0) })
        }
        // Earlier still, the chosen groups were kept apart from the typed websites. Until a choice was
        // saved, the first group was chosen, as it is on a fresh install.
        var chosen = Set(groups.prefix(1).map(\.id))
        if let saved = storage?.stringArray(forKey: "selectedGroups") {
            chosen = Set(saved.compactMap(UUID.init))
        } else if let single = storage?.string(forKey: "selectedGroup").flatMap(UUID.init) {
            // Written by the version that allowed one group at a time.
            chosen = [single]
        }
        let picked = groups.filter { chosen.contains($0.id) }
        let covered = Set(picked.flatMap(\.sites))
        let typed = unique(storage?.stringArray(forKey: "websites") ?? []).filter { !covered.contains($0) }
        return BlockPlan(groupIDs: picked.map(\.id), websites: typed)
    }

    /// Keeps the groups and websites of a block that was started, for the next one. What was left out of
    /// a group applied to that block only.
    func remember(_ plan: BlockPlan) {
        let kept = plan.remembered
        if kept != self.plan { self.plan = kept }
    }

    /// A new group is chosen for the next block straight away. A changed group needs nothing: the plan
    /// refers to it, so the next block uses it as it is then.
    func save(_ group: SiteGroup) {
        if let index = groups.firstIndex(where: { $0.id == group.id }) {
            groups[index] = group
        } else {
            groups.append(group)
            plan.toggle(group)
        }
        persist()
    }

    func remove(_ group: SiteGroup) {
        groups.removeAll { $0.id == group.id }
        if plan.contains(group) { plan.toggle(group) }
        persist()
    }

    private func persist() {
        storage?.set(try? JSONEncoder().encode(groups), forKey: "groups")
    }

    private func storePlan() {
        storage?.set(plan.groupIDs.map(\.uuidString), forKey: "blockGroups")
        storage?.set(plan.websites, forKey: "blockWebsites")
    }

    private static func unique(_ names: [String]) -> [String] {
        var seen = Set<String>()
        return names.filter { seen.insert($0).inserted }
    }

    /// The app was called Site Hours, and its groups, choice and duration were kept under that
    /// name. They are copied once, while this app has saved none of its own.
    nonisolated static let keys = ["groups", "selectedGroups", "selectedGroup", "duration", "blockWebsites", "blockGroups"]
    nonisolated static func adopt(_ old: [String: Any]?, into storage: UserDefaults) {
        guard let old, !keys.contains(where: { storage.object(forKey: $0) != nil }) else { return }
        for key in keys { if let value = old[key] { storage.set(value, forKey: key) } }
    }
}

/// A sheet with a title, a form and one row of actions. Destructive actions sit on the left,
/// and Cancel and the primary action sit together on the right.
struct EditorSheet<Content: View>: View {
    let title: String
    let saveTitle: String
    let canSave: Bool
    var deleteTitle: String?
    var error: String?
    let save: () -> Void
    var delete: () -> Void = {}
    /// Replaces closing the sheet, for a form that is one step inside a larger sheet.
    var cancel: (() -> Void)?
    /// Whether Return presses the primary action. A form can leave it to one of its controls instead.
    var returnSaves = true
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss
    /// Return saves and Escape cancels, except while a field in the form claims them.
    @State private var claimed: ClaimedKeys = []

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(title).font(.system(size: 20, weight: .semibold)).accessibilityAddTraits(.isHeader)
            content
            if let error { Text(error).font(.callout).foregroundStyle(.red) }
            HStack(spacing: 8) {
                if let deleteTitle {
                    Button(deleteTitle, role: .destructive, action: delete)
                        .buttonStyle(.plain).font(.system(size: 13, weight: .medium)).foregroundStyle(.red)
                }
                Spacer()
                Button("Cancel") { (cancel ?? { dismiss() })() }.buttonStyle(SecondaryAction())
                    .shortcut(claimed.contains(.escape) ? nil : .cancelAction)
                Button(saveTitle, action: save).buttonStyle(PrimaryAction())
                    .shortcut(!returnSaves || claimed.contains(.returnKey) ? nil : .defaultAction).disabled(!canSave)
            }
            .padding(.top, 4)
        }
        .padding(24).frame(width: 440)
        .background(Palette.paper).foregroundStyle(Palette.ink).tint(Palette.accent)
        .showsShortcutHintsWhileCommandIsHeld()
        .onPreferenceChange(ClaimedKeysPreference.self) { claimed = $0 }
    }
}

/// A labelled form row.
struct Field<Content: View, Accessory: View>: View {
    let label: String
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(label).sectionLabel()
                Spacer()
                accessory
            }
            content
        }
    }
}

extension Field where Accessory == EmptyView {
    init(_ label: String, @ViewBuilder content: () -> Content) {
        self.init(label: label, accessory: { EmptyView() }, content: content)
    }
}

/// The first field of an editor. It has the keyboard focus when the sheet opens.
struct NameField: View {
    let prompt: String
    @Binding var text: String
    @FocusState private var focused: Bool
    var body: some View {
        // A plain field draws its placeholder in the sheet's ink colour unless the prompt has its own.
        TextField(prompt, text: $text, prompt: Text(prompt).foregroundColor(Palette.ink.opacity(0.4))).textFieldStyle(.plain)
            .focused($focused)
            .padding(.horizontal, 10).frame(height: 32).field()
            .onAppear { DispatchQueue.main.async { focused = true } }
    }
}

/// The Groups tab: every group, to add, change and delete. Groups are chosen in Add block and in schedules.
struct GroupsView: View {
    @EnvironmentObject private var groups: GroupStore
    @State private var editing: SiteGroup?
    /// The row the arrow keys are on.
    @State private var current: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Website groups").pageTitle()
            Button { editing = SiteGroup(name: "", sites: []) } label: { Label("New group", systemImage: "plus") }
                .buttonStyle(PrimaryAction(fullWidth: true))
                .shortcut(KeyboardShortcut("n", modifiers: .command)).help("New group (⌘N)")
            if groups.groups.isEmpty {
                Text("No groups yet. A group is a set of websites that you can choose together for a block or a schedule.")
                    .font(.callout).foregroundStyle(.secondary).card()
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(groups.groups.enumerated()), id: \.element.id) { index, group in
                        if index > 0 { Divider().overlay(Palette.line).padding(.horizontal, 16) }
                        GroupRow(group: group, current: current == group.id) { editing = group }
                    }
                }
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                // Tab to the list, choose a group with the arrow keys and press Return or Space to change it.
                .choiceGroup(groups.groups.map(\.id), current: $current, activate: edit, submit: { current.map(edit) })
            }
        }
        .sheet(item: $editing) { group in
            GroupEditor(group: group, isNew: !groups.groups.contains { $0.id == group.id }) { editing = nil }
        }
    }

    private func edit(_ id: UUID) { editing = groups.groups.first { $0.id == id } }
}

struct GroupRow: View {
    let group: SiteGroup
    /// Ringed while the arrow keys are on this row.
    var current = false
    let edit: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: edit) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(group.name).rowTitle().lineLimit(1)
                    Text(group.sites.joined(separator: ", ")).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(16).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusRing(current, RoundedRectangle(cornerRadius: 10, style: .continuous), inside: true)
        .background(hovering ? Palette.ink.opacity(0.04) : .clear)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .accessibilityLabel("Edit \(group.name)")
    }
}

struct GroupEditor: View {
    @EnvironmentObject private var groups: GroupStore
    @EnvironmentObject private var model: AppModel
    @State private var name: String
    @State private var sites: [String]
    /// A website being typed into the table. It is saved with the rest, so nothing typed is lost.
    @State private var siteDraft: SiteDraft?
    @State private var confirmDelete = false
    private let group: SiteGroup
    private let isNew: Bool
    private let dismiss: () -> Void

    init(group: SiteGroup, isNew: Bool, done: @escaping () -> Void) {
        self.group = group
        self.isNew = isNew
        dismiss = done
        _name = State(initialValue: group.name)
        _sites = State(initialValue: group.sites)
    }

    /// The schedules made with this group, which follow its changes.
    private var usedBy: [String] {
        (model.state?.schedules ?? []).filter { $0.plan?.groupIDs.contains(group.id) == true }.map(\.name)
    }

    private var prepared: SiteGroup? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...40).contains(name.count),
              let typed = siteDraft.map({ $0.applied(to: sites) }) ?? sites,
              let parsed = try? Sites.normalize(typed) else { return nil }
        return SiteGroup(id: group.id, name: name, sites: parsed)
    }

    var body: some View {
        EditorSheet(title: isNew ? "New group" : "Edit group", saveTitle: isNew ? "Add group" : "Save changes",
                    canSave: prepared != nil, deleteTitle: isNew ? nil : "Delete group…",
                    save: {
                        if let prepared { groups.save(prepared) }
                        dismiss()
                    }, delete: { confirmDelete = true }, cancel: dismiss) {
            Field("Name") { NameField(prompt: "For example Video", text: $name) }
            Field("Websites") { SiteTable(sites: $sites, draft: $siteDraft) }
            if !usedBy.isEmpty {
                Text("Used by \(usedBy.formatted(.list(type: .and))). Changes apply from the next block.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .alert("Delete \(group.name)?", isPresented: $confirmDelete) {
            Button("Delete group", role: .destructive) {
                groups.remove(group)
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Schedules that have this group keep its websites, and running blocks are not affected.") }
    }
}
