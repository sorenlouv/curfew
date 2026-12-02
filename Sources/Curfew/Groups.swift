import Blocking
import SwiftUI

/// A named set of websites to choose in Block now. Groups belong to the app and are kept in its
/// preferences. The helper only ever receives the websites of a block that is started.
struct SiteGroup: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var sites: [String]
}

@MainActor
final class GroupStore: ObservableObject {
    static let defaults = [SiteGroup(name: "Social", sites: ["reddit.com", "x.com", "twitter.com"]),
                           SiteGroup(name: "News", sites: Sites.news)]

    @Published private(set) var groups: [SiteGroup]
    /// Any number of groups can be chosen for one block.
    @Published var selection: Set<UUID> {
        didSet { storage?.set(selection.map(\.uuidString), forKey: "selectedGroups") }
    }
    private let storage: UserDefaults?

    /// Pass nil to keep the groups in memory only.
    init(storage: UserDefaults? = .standard) {
        self.storage = storage
        // Saved groups are used as they are, including an empty list after every group was removed.
        let stored = storage?.data(forKey: "groups").flatMap { try? JSONDecoder().decode([SiteGroup].self, from: $0) }
        let loaded = stored ?? Self.defaults
        groups = loaded
        let known = loaded.map(\.id)
        var chosen = Set(known.prefix(1))
        if let saved = storage?.stringArray(forKey: "selectedGroups") {
            chosen = Set(saved.compactMap(UUID.init))
        } else if let single = storage?.string(forKey: "selectedGroup").flatMap(UUID.init) {
            // Written by the version that allowed one group at a time.
            chosen = [single]
        }
        selection = chosen.intersection(known)
    }

    /// The chosen groups, in the order they are shown.
    var selected: [SiteGroup] { groups.filter { selection.contains($0.id) } }

    func toggle(_ group: SiteGroup) {
        if selection.contains(group.id) { selection.remove(group.id) } else { selection.insert(group.id) }
    }

    func save(_ group: SiteGroup) {
        if let index = groups.firstIndex(where: { $0.id == group.id }) {
            groups[index] = group
        } else {
            groups.append(group)
        }
        selection.insert(group.id)
        persist()
    }

    func remove(_ group: SiteGroup) {
        groups.removeAll { $0.id == group.id }
        selection.remove(group.id)
        persist()
    }

    private func persist() {
        storage?.set(try? JSONEncoder().encode(groups), forKey: "groups")
    }

    /// The app was called Site Hours, and its groups, choice and duration were kept under that
    /// name. They are copied once, while this app has saved none of its own.
    nonisolated static let keys = ["groups", "selectedGroups", "selectedGroup", "duration"]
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
    /// Off while a field in the form needs Return and Escape for itself.
    var shortcuts = true
    let save: () -> Void
    var delete: () -> Void = {}
    /// Replaces closing the sheet, for a form that is one step inside a larger sheet.
    var cancel: (() -> Void)?
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss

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
                    .keyboardShortcut(shortcuts ? .cancelAction : nil)
                Button(saveTitle, action: save).buttonStyle(PrimaryAction())
                    .keyboardShortcut(shortcuts ? .defaultAction : nil).disabled(!canSave)
            }
            .padding(.top, 4)
        }
        .padding(24).frame(width: 440)
        .background(Palette.paper).foregroundStyle(Palette.ink).tint(Palette.accent)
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

struct NameField: View {
    let prompt: String
    @Binding var text: String
    var body: some View {
        // A plain field draws its placeholder in the sheet's ink colour unless the prompt has its own.
        TextField(prompt, text: $text, prompt: Text(prompt).foregroundColor(Palette.ink.opacity(0.4))).textFieldStyle(.plain)
            .padding(.horizontal, 10).frame(height: 32).field()
    }
}

struct WebsiteEditor: View {
    @Binding var text: String
    var height: CGFloat = 76

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextEditor(text: $text)
                .font(.system(size: 13, design: .monospaced)).scrollContentBackground(.hidden)
                .padding(.horizontal, 5).padding(.vertical, 8)
                .frame(height: height).field()
                .accessibilityLabel("Websites")
            if !text.isEmpty, (try? Sites.parse(text)) == nil {
                Text("Enter website names such as reddit.com.").font(.caption).foregroundStyle(.red)
            } else {
                Text("One per line or separated by commas. Pasted links work too.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// Where the groups dialog opens: on the list of groups, or directly on one group's form.
enum GroupsRoute: Identifiable {
    case list
    case new
    case edit(SiteGroup)

    var id: String {
        switch self {
        case .list: "list"
        case .new: "new"
        case .edit(let group): group.id.uuidString
        }
    }
}

/// The one place where groups are added, changed and deleted. It shows the list of groups,
/// and a group's form takes the list's place while that group is edited.
struct GroupsSheet: View {
    @EnvironmentObject private var groups: GroupStore
    @Environment(\.dismiss) private var dismiss
    @State private var editing: SiteGroup?
    @State private var adding: Bool
    /// Opened on a form by a shortcut, so finishing the form closes the dialog.
    private let direct: Bool

    init(route: GroupsRoute = .list) {
        switch route {
        case .list:
            direct = false
            _editing = State(initialValue: nil)
            _adding = State(initialValue: false)
        case .new:
            direct = true
            _editing = State(initialValue: SiteGroup(name: "", sites: []))
            _adding = State(initialValue: true)
        case .edit(let group):
            direct = true
            _editing = State(initialValue: group)
            _adding = State(initialValue: false)
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            if let group = editing {
                GroupEditor(group: group, isNew: adding) {
                    if direct { dismiss() } else { editing = nil }
                }
                .id(group.id).transition(.opacity)
            } else {
                list.transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.2), value: editing?.id)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Website groups").font(.system(size: 20, weight: .semibold)).accessibilityAddTraits(.isHeader)
            if groups.groups.isEmpty {
                Text("No groups yet. A group is a set of websites that you block together.")
                    .font(.callout).foregroundStyle(.secondary).card(padding: 16)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(groups.groups.enumerated()), id: \.element.id) { index, group in
                        if index > 0 { Divider().overlay(Palette.line).padding(.horizontal, 16) }
                        GroupRow(group: group) {
                            adding = false
                            editing = group
                        }
                    }
                }
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            HStack(spacing: 8) {
                Button {
                    adding = true
                    editing = SiteGroup(name: "", sites: [])
                } label: { Label("New group", systemImage: "plus") }
                    .buttonStyle(LinkAction())
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(PrimaryAction()).keyboardShortcut(.defaultAction)
            }
            .padding(.top, 4)
        }
        .padding(24).frame(width: 440)
        .background(Palette.paper).foregroundStyle(Palette.ink).tint(Palette.accent)
    }
}

struct GroupRow: View {
    let group: SiteGroup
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
        .background(hovering ? Palette.ink.opacity(0.04) : .clear)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .accessibilityLabel("Edit \(group.name)")
    }
}

struct GroupEditor: View {
    @EnvironmentObject private var groups: GroupStore
    @State private var name: String
    @State private var sites: String
    @State private var confirmDelete = false
    private let group: SiteGroup
    private let isNew: Bool
    private let dismiss: () -> Void

    init(group: SiteGroup, isNew: Bool, done: @escaping () -> Void) {
        self.group = group
        self.isNew = isNew
        dismiss = done
        _name = State(initialValue: group.name)
        _sites = State(initialValue: group.sites.joined(separator: "\n"))
    }

    private var prepared: SiteGroup? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...40).contains(name.count), let parsed = try? Sites.parse(sites) else { return nil }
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
            Field("Websites") { WebsiteEditor(text: $sites, height: 128) }
        }
        .alert("Delete \(group.name)?", isPresented: $confirmDelete) {
            Button("Delete group", role: .destructive) {
                groups.remove(group)
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Blocks and schedules that already use these websites are not affected.") }
    }
}
