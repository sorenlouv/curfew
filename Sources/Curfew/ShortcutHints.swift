import AppKit
import SwiftUI

// Holding ⌘ shows each button's shortcut on the button, set as code. A wide button keeps its label and
// shows the shortcut at its trailing edge, where a menu shows it. A narrow one, such as a tab or Cancel,
// shows the shortcut in place of its label. Nothing changes size.

/// Whether ⌘ is held on its own. It counts only after a moment, so a quick ⌘N doesn't flash the hints.
/// From then on ⌘ shortcuts such as ⌘2 keep it, so one can be read after another, and a click, another
/// modifier or letting go of ⌘ ends it.
@MainActor
final class CommandKey: ObservableObject {
    static let shared = CommandKey()
    @Published private(set) var held = false
    private let delay: TimeInterval
    private var pending: Task<Void, Never>?
    private var monitor: Any?
    private var resign: NSObjectProtocol?

    init(delay: TimeInterval = 0.25) {
        self.delay = delay
    }

    /// Watches the app's own events. Called by each window that shows hints, and only the first call does anything.
    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown]) { [weak self] event in
            self?.handle(event)
            return event
        }
        resign = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil,
                                                        queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.release() }
        }
    }

    func handle(_ event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if held, modifiers == .command, event.type == .keyDown || event.type == .flagsChanged { return }
        release()
        guard event.type == .flagsChanged, modifiers == .command else { return }
        pending = Task { [weak self, delay] in
            try? await Task.sleep(for: .seconds(delay))
            if !Task.isCancelled { self?.held = true }
        }
    }

    private func release() {
        pending?.cancel()
        pending = nil
        if held { held = false }
    }
}

private struct ShortcutHintsShownKey: EnvironmentKey { static let defaultValue = false }
private struct ButtonShortcutKey: EnvironmentKey { static let defaultValue: KeyboardShortcut? = nil }

extension EnvironmentValues {
    /// Whether buttons show their shortcuts.
    var shortcutHintsShown: Bool {
        get { self[ShortcutHintsShownKey.self] }
        set { self[ShortcutHintsShownKey.self] = newValue }
    }

    /// The shortcut of the button being drawn, for its style to show.
    fileprivate var buttonShortcut: KeyboardShortcut? {
        get { self[ButtonShortcutKey.self] }
        set { self[ButtonShortcutKey.self] = newValue }
    }
}

/// Shows the hints in this window while ⌘ is held and the window is the key window, so a sheet shows
/// its own and the window behind it shows none.
private struct CommandKeyHints: ViewModifier {
    @ObservedObject private var command = CommandKey.shared
    @Environment(\.controlActiveState) private var activeState
    @Environment(\.shortcutHintsShown) private var shownAbove

    func body(content: Content) -> some View {
        content
            .environment(\.shortcutHintsShown, shownAbove || (command.held && activeState == .key))
            .onAppear { command.start() }
    }
}

/// A shortcut as the hints write it, one key at a time: ⌘ N, ⇧ ⌘ Z, return, esc.
func hintKeys(_ shortcut: KeyboardShortcut) -> [String] {
    let modifiers: [(EventModifiers, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
    let names: [KeyEquivalent: String] = [.return: "return", .escape: "esc", .delete: "delete", .tab: "tab", .space: "space",
                                          .upArrow: "↑", .downArrow: "↓", .leftArrow: "←", .rightArrow: "→"]
    return modifiers.filter { shortcut.modifiers.contains($0.0) }.map(\.1)
        + [names[shortcut.key] ?? String(shortcut.key.character).uppercased()]
}

/// A shortcut set as code, in the colour of the label it stands for.
struct ShortcutChip: View {
    let shortcut: KeyboardShortcut

    var body: some View {
        // A hair apart, so ⌘N reads as two keys rather than one glyph.
        HStack(spacing: 2) {
            ForEach(Array(hintKeys(shortcut).enumerated()), id: \.offset) { Text($0.element) }
        }
        .font(.system(size: 12, weight: .semibold, design: .monospaced))
        .padding(.horizontal, 6).frame(height: 20)
        .background(.foreground.opacity(0.14), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.foreground.opacity(0.22)))
        .fixedSize()
        .accessibilityHidden(true)
    }
}

private struct ShortcutHint: ViewModifier {
    /// In place of the label, or at the trailing edge of a wide button.
    let replacesLabel: Bool
    @Environment(\.shortcutHintsShown) private var shown
    @Environment(\.buttonShortcut) private var shortcut

    func body(content: Content) -> some View {
        let hint = shown ? shortcut : nil
        Group {
            if replacesLabel {
                content
                    .opacity(hint == nil ? 1 : 0)
                    .overlay { if let hint { ShortcutChip(shortcut: hint) } }
            } else {
                content.overlay(alignment: .trailing) { if let hint { ShortcutChip(shortcut: hint).padding(.trailing, 14) } }
            }
        }
        .animation(.easeOut(duration: 0.15), value: hint == nil)
    }
}

extension View {
    /// Shows the shortcut hints of this window's buttons while ⌘ is held. Set at the root of each window and sheet.
    func showsShortcutHintsWhileCommandIsHeld() -> some View { modifier(CommandKeyHints()) }

    /// The button's keyboard shortcut, which its style also shows while ⌘ is held. Nil turns both off.
    func shortcut(_ shortcut: KeyboardShortcut?) -> some View {
        keyboardShortcut(shortcut).environment(\.buttonShortcut, shortcut)
    }

    /// For a button's label: shows the button's shortcut in place of the label while hints are shown.
    @ViewBuilder
    func shortcutHint(inPlace: Bool = true) -> some View {
        if inPlace { modifier(ShortcutHint(replacesLabel: true)) } else { self }
    }

    /// For a wide button's frame: shows the button's shortcut at its trailing edge while hints are shown.
    @ViewBuilder
    func shortcutHint(atTrailingEdge: Bool) -> some View {
        if atTrailingEdge { modifier(ShortcutHint(replacesLabel: false)) } else { self }
    }
}
