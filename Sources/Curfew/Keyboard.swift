import SwiftUI

// With Keyboard navigation turned off in System Settings, which is how a Mac comes, Tab only stops
// at text fields, lists and views that take focus themselves. Buttons are left out. The pieces here
// keep every part of a form within reach of Tab, and Return and Escape where people expect them.

/// Keys a field inside a sheet needs for itself, such as Return while a website is typed. The sheet
/// turns its own Return and Escape shortcuts off while a field claims them.
struct ClaimedKeys: OptionSet, Equatable {
    let rawValue: Int
    static let returnKey = ClaimedKeys(rawValue: 1)
    static let escape = ClaimedKeys(rawValue: 2)
}

struct ClaimedKeysPreference: PreferenceKey {
    static let defaultValue: ClaimedKeys = []
    static func reduce(value: inout ClaimedKeys, nextValue: () -> ClaimedKeys) { value.formUnion(nextValue()) }
}

extension View {
    func claimsKeys(_ keys: ClaimedKeys) -> some View { preference(key: ClaimedKeysPreference.self, value: keys) }
}

/// Several choices that take a single Tab stop, like the segments of a control. While the group has
/// the keyboard focus the arrow keys move between its items and the current one is ringed. Space acts
/// on it, Delete removes it where that is possible, and Return submits the form.
struct ChoiceGroup<ID: Hashable>: ViewModifier {
    let items: [ID]
    /// The ringed item. Nil while the group doesn't have the keyboard focus, and while it has it from
    /// a click or from a sheet or tab that just opened, until a key is pressed.
    @Binding var current: ID?
    let activate: (ID) -> Void
    var remove: ((ID) -> Void)?
    var submit: (() -> Void)?
    @FocusState private var focused: Bool
    /// Where the ring was, so it comes back there and stays in place when its item is removed.
    @State private var position = 0

    func body(content: Content) -> some View {
        // The keyboard focus is held by a layer behind the items that clicks pass through, so a click
        // on an item works as it always has and leaves the focus where it was, such as in a text field.
        content.background {
            Color.clear
                .focusable(!items.isEmpty)
                .focused($focused)
                .focusEffectDisabled()
                .allowsHitTesting(false)
                .onChange(of: focused) { _, focused in
                    // Like a focus ring in a browser, the ring shows when the focus came with a key, such as Tab.
                    current = focused && NSApp.currentEvent?.type == .keyDown ? item(at: position) : nil
                }
                .onChange(of: items) { _, _ in if current != nil { current = item(at: position) } }
                .onKeyPress(keys: [.leftArrow, .upArrow, .rightArrow, .downArrow]) { press in
                    let back = press.key == .leftArrow || press.key == .upArrow
                    current = item(at: position + (back ? -1 : 1))
                    return .handled
                }
                // Key presses arrive while SwiftUI updates the view, so the actions, which can change the
                // app's stores, run just after.
                .onKeyPress(.space) {
                    guard let item = item(at: position) else { return .ignored }
                    current = item
                    DispatchQueue.main.async { activate(item) }
                    return .handled
                }
                // The Delete key. Only a ringed item is removed, never one the person can't see.
                .onDeleteCommand(perform: remove.map { remove in { if let current { remove(current) } } })
                .onKeyPress(.return) {
                    guard let submit else { return .ignored }
                    DispatchQueue.main.async { submit() }
                    return .handled
                }
        }
    }

    private func item(at index: Int) -> ID? {
        guard !items.isEmpty else { return nil }
        position = min(max(index, 0), items.count - 1)
        return items[position]
    }
}

extension View {
    func choiceGroup<ID: Hashable>(_ items: [ID], current: Binding<ID?>, activate: @escaping (ID) -> Void,
                                   remove: ((ID) -> Void)? = nil, submit: (() -> Void)? = nil) -> some View {
        modifier(ChoiceGroup(items: items, current: current, activate: activate, remove: remove, submit: submit))
    }

    /// The ring around the current item of a choice group, just outside the item's own outline, or
    /// just inside it for a row in a list whose corners would cut it off.
    func focusRing(_ shown: Bool, _ shape: some InsettableShape, inside: Bool = false) -> some View {
        overlay {
            if shown { shape.inset(by: inside ? 4 : -3).strokeBorder(Palette.accent, lineWidth: 2).allowsHitTesting(false) }
        }
    }
}
