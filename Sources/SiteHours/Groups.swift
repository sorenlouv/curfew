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
                Button("Cancel") { dismiss() }.buttonStyle(SecondaryAction()).keyboardShortcut(.cancelAction)
                Button(saveTitle, action: save).buttonStyle(PrimaryAction())
                    .keyboardShortcut(.defaultAction).disabled(!canSave)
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
        TextField(prompt, text: $text).textFieldStyle(.plain)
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

struct GroupEditor: View {
    @EnvironmentObject private var groups: GroupStore
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var sites: String
    @State private var confirmDelete = false
    private let group: SiteGroup

    init(group: SiteGroup) {
        self.group = group
        _name = State(initialValue: group.name)
        _sites = State(initialValue: group.sites.joined(separator: "\n"))
    }

    private var isNew: Bool { !groups.groups.contains { $0.id == group.id } }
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
                    }, delete: { confirmDelete = true }) {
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
