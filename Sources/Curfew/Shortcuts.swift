import SwiftUI

/// A shortcut as the overview shows it. Several keys are alternatives, such as ↑ and ↓. A key with a
/// modifier is one key, such as ⌘N.
struct Shortcut: Identifiable {
    let keys: [String]
    let action: String
    var detail: String?
    var id: String { action }
}

struct ShortcutSection: Identifiable {
    let title: String
    let shortcuts: [Shortcut]
    var id: String { title }
}

let shortcutSections = [
    ShortcutSection(title: "Pages", shortcuts: [
        Shortcut(keys: ["⌘1", "⌘2", "⌘3"], action: "Active, Schedules and Groups"),
        Shortcut(keys: ["⌘N"], action: "Add block, New schedule or New group"),
        Shortcut(keys: ["⌘/"], action: "Keyboard shortcuts"),
        Shortcut(keys: ["⌘"], action: "Hold to show the shortcuts on the buttons")
    ]),
    ShortcutSection(title: "Moving around", shortcuts: [
        Shortcut(keys: ["Tab", "⇧Tab"], action: "Next or previous field or list"),
        Shortcut(keys: ["↑", "↓"], action: "Choose a row"),
        Shortcut(keys: ["←", "→"], action: "Choose a group or day, or change a duration or time"),
        Shortcut(keys: ["Space"], action: "Turn the chosen group or day on or off"),
        Shortcut(keys: ["Return"], action: "Open the chosen block, schedule or group")
    ]),
    ShortcutSection(title: "Sheets", shortcuts: [
        Shortcut(keys: ["Return"], action: "Save", detail: "Add block starts only from the duration."),
        Shortcut(keys: ["Esc"], action: "Cancel"),
        Shortcut(keys: ["Return", ","], action: "Add the website being typed"),
        Shortcut(keys: ["→", "←"], action: "Open or close the selected group"),
        Shortcut(keys: ["Delete"], action: "Remove the selected rows")
    ])
]

/// Every keyboard shortcut, in a window of its own, so ⌘/ opens it from anywhere, a sheet included.
/// Escape closes it, as it closes a sheet.
struct KeyboardShortcuts: View {
    static let windowID = "shortcuts"
    /// Replaces closing the window, to show the list somewhere else.
    var close: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Keyboard shortcuts").pageTitle()
            ForEach(shortcutSections) { section in
                VStack(alignment: .leading, spacing: 8) {
                    Text(section.title).sectionLabel().foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
                    VStack(spacing: 0) {
                        ForEach(Array(section.shortcuts.enumerated()), id: \.element.id) { index, shortcut in
                            if index > 0 { Divider().overlay(Palette.line).padding(.horizontal, 16) }
                            ShortcutRow(shortcut: shortcut)
                        }
                    }
                    .background(Palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
        }
        .padding(24).frame(width: 440)
        .background(Palette.paper).foregroundStyle(Palette.ink)
        // The list holds the keyboard focus, so Escape reaches it. A window with nothing focused only beeps.
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear { focused = true }
        .onExitCommand { (close ?? { dismiss() })() }
    }
}

struct ShortcutRow: View {
    let shortcut: Shortcut

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            HStack(spacing: 4) {
                ForEach(shortcut.keys, id: \.self) { KeyCap(key: $0) }
            }
            .frame(width: 112, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(shortcut.action)
                if let detail = shortcut.detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
            // The window takes the list's own height, so a long action wraps instead of being cut off.
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.callout)
        .padding(.horizontal, 16).padding(.vertical, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(shortcut.keys.joined(separator: " or ")): \(shortcut.action)")
    }
}

/// A key as it is printed on the keyboard.
struct KeyCap: View {
    let key: String

    var body: some View {
        Text(key)
            .font(.system(size: 12, weight: .medium)).monospacedDigit()
            .padding(.horizontal, 6).frame(minWidth: 24, minHeight: 22)
            .background(Palette.field, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Palette.line))
    }
}
