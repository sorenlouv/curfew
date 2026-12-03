import Blocking
import SwiftUI

/// A website that is being typed into the table: a new row at its end, or a change to one website.
struct SiteDraft: Equatable {
    /// The website being changed, or nil for a new row.
    var original: String?
    var text = ""

    /// The websites with this draft applied, or nil while it holds something that isn't a website.
    /// A change takes the place of its website. Text with several websites adds all of them.
    func applied(to sites: [String]) -> [String]? {
        let typed = splitSites(text)
        guard typed.rejected.isEmpty else { return nil }
        var result = sites
        if let original, let index = result.firstIndex(of: original) {
            result.remove(at: index)
            for name in typed.names.reversed() where !result.contains(name) { result.insert(name, at: index) }
        } else {
            for name in typed.names where !result.contains(name) { result.append(name) }
        }
        return result
    }
}

/// Splits typed or pasted text into website names and reduces links to their address.
/// Parts that are not websites come back as they were typed.
func splitSites(_ text: String) -> (names: [String], rejected: [String]) {
    var names: [String] = [], rejected: [String] = []
    for part in text.components(separatedBy: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",")))
    where !part.isEmpty {
        if let name = (try? Sites.parse(part))?.first {
            if !names.contains(name) { names.append(name) }
        } else {
            rejected.append(part)
        }
    }
    return (names, rejected)
}

/// The websites as a table, like the lists in System Settings, with a field for new ones below it.
/// Return or a comma in the field adds what was typed. Select rows and press Delete or − to remove
/// them, and press Return or double-click a row to change it. Escape stops typing.
struct SiteTable: View {
    @Binding var sites: [String]
    /// What is being typed: new websites in the field, or a change to one website. The sheet keeps
    /// it, so saving includes a website that was typed but not added.
    @Binding var draft: SiteDraft?
    @State private var selection = Set<String>()
    @State private var problem: String?
    @FocusState private var listFocused: Bool
    /// Raised to put the keyboard focus in the field for new websites.
    @State private var fieldRequest = 0
    static let rowHeight: CGFloat = 26
    static let visibleRows = 5

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(spacing: 0) {
                if sites.isEmpty {
                    // In place of an empty list, which would be a Tab stop with nothing in it.
                    Text("No websites yet.").font(.callout).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity).frame(height: CGFloat(Self.visibleRows) * Self.rowHeight)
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
                else { Text("Press Return or double-click a website to change it. Pasted links work too.").foregroundStyle(.secondary) }
            }
            .font(.caption)
        }
        .claimsKeys(claimed)
    }

    private var list: some View {
        ScrollViewReader { scroller in
            List(selection: $selection) {
                ForEach(sites, id: \.self) { site in
                    Group {
                        if draft?.original == site { rowEditor } else { Text(site).lineLimit(1).truncationMode(.middle) }
                    }
                    .tag(site)
                }
            }
            .listStyle(.plain)
            .alternatingRowBackgrounds()
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, Self.rowHeight)
            .frame(height: CGFloat(Self.visibleRows) * Self.rowHeight)
            .focused($listFocused)
            .contextMenu(forSelectionType: String.self) { items in
                Button("Edit") { if let site = items.first { edit(site) } }.disabled(items.count != 1)
                Button(items.count > 1 ? "Remove \(items.count) websites" : "Remove", role: .destructive) { remove(items) }
            } primaryAction: { items in
                if items.count == 1, let site = items.first { edit(site) }
            }
            .onKeyPress(.return) {
                guard selection.count == 1, let site = selection.first else { return .ignored }
                edit(site)
                return .handled
            }
            .onDeleteCommand { remove(selection) }
            .onChange(of: sites) { old, new in
                if let added = new.last(where: { !old.contains($0) }) { scroller.scrollTo(added) }
            }
            .accessibilityLabel("Websites")
        }
    }

    /// Return and Escape belong to the table while something is typed, and Return also while the
    /// list has the focus and one website is selected, so it can be changed.
    private var claimed: ClaimedKeys {
        if let draft, draft.original != nil || !draft.text.isEmpty { return [.returnKey, .escape] }
        return listFocused && selection.count == 1 ? [.returnKey] : []
    }

    /// The field for new websites, between the buttons that add and remove them.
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
                .help("Remove the selected websites").accessibilityLabel("Remove the selected websites")
        }
        .buttonStyle(.borderless)
        .font(.system(size: 12, weight: .semibold))
        .frame(height: Self.rowHeight)
        .background(Palette.surface)
    }

    /// The field in place of a website that is being changed.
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
    private func addTyped() {
        guard let current = draft, current.original == nil else { return }
        let typed = splitSites(current.text)
        sites = SiteDraft(text: typed.names.joined(separator: " ")).applied(to: sites) ?? sites
        if let rejected = typed.rejected.first {
            draft?.text = typed.rejected.joined(separator: " ")
            problem = "“\(rejected.prefix(60))” isn’t a website. Enter a name such as reddit.com."
        } else {
            draft = nil
            problem = nil
        }
    }

    private func edit(_ site: String) {
        // Websites waiting in the field are added first. Text that isn't a website keeps the field.
        if draft?.original == nil { addTyped() }
        if draft?.original != nil { commitChange(keepFocus: false) }
        guard draft == nil else { return }
        selection = [site]
        draft = SiteDraft(original: site, text: site)
    }

    /// Applies a change to one website. Text that isn't a website stays in its row with an explanation.
    /// After Return the list keeps the keyboard focus, with the changed website selected.
    private func commitChange(keepFocus: Bool) {
        guard let current = draft, let original = current.original else { return }
        guard let result = current.applied(to: sites) else {
            problem = "“\(splitSites(current.text).rejected[0].prefix(60))” isn’t a website. Enter a name such as reddit.com."
            return
        }
        let index = sites.firstIndex(of: original) ?? 0
        let added = result.filter { !sites.contains($0) }
        problem = nil
        sites = result
        draft = nil
        if !added.isEmpty { selection = Set(added) }
        else if !result.contains(original) { selection = result.isEmpty ? [] : [result[min(index, result.count - 1)]] }
        if keepFocus { focusAfterChange() }
    }

    /// The list keeps the keyboard focus after a change, or the field does once the list is empty.
    private func focusAfterChange() {
        if sites.isEmpty { fieldRequest += 1 } else { listFocused = true }
    }

    /// The website that takes the place of the first one removed is selected, so Delete can be pressed again.
    private func remove(_ items: Set<String>) {
        guard let first = sites.firstIndex(where: items.contains) else { return }
        sites.removeAll(where: items.contains)
        if let original = draft?.original, items.contains(original) { draft = nil }
        selection = sites.isEmpty ? [] : [sites[min(first, sites.count - 1)]]
        if sites.isEmpty, listFocused { fieldRequest += 1 }
    }
}

/// A text field for websites. It is AppKit's own field so that Return and Escape reach the table as
/// commands. Return and Escape that the table doesn't claim go on to the sheet, so Escape in the empty
/// field cancels and Return saves.
struct RowField: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let focusRequest: Int
    /// The field below the table: borderless, and it waits to be clicked or tabbed to. A row being
    /// changed has a field of its own, which takes the focus as soon as it appears.
    let inline: Bool
    /// The keys the table keeps for itself. The others go to the sheet's shortcuts.
    let claimed: ClaimedKeys
    let submit: () -> Void
    let cancel: () -> Void
    /// Focus moved elsewhere, with a click or Tab.
    let left: () -> Void

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: text)
        field.placeholderString = placeholder
        if inline {
            field.isBordered = false
            field.drawsBackground = false
            field.focusRingType = .none
            field.font = .systemFont(ofSize: NSFont.systemFontSize)
        } else {
            field.bezelStyle = .roundedBezel
        }
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingTail
        field.cell?.isScrollable = true
        field.delegate = context.coordinator
        field.setAccessibilityLabel(inline ? "New website" : "Website")
        if !inline { DispatchQueue.main.async { field.window?.makeFirstResponder(field) } }
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        if let editor = field.currentEditor() {
            if editor.string != text { editor.string = text }
        } else if field.stringValue != text {
            field.stringValue = text
        }
        if context.coordinator.focusRequest != focusRequest {
            context.coordinator.focusRequest = focusRequest
            if field.currentEditor() == nil { field.window?.makeFirstResponder(field) }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: RowField
        var focusRequest: Int

        init(_ parent: RowField) {
            self.parent = parent
            focusRequest = parent.focusRequest
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.insertNewline(_:)):
                if !parent.claimed.contains(.returnKey), passOn(from: control) { return true }
                parent.submit()
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                if !parent.claimed.contains(.escape), passOn(from: control) { return true }
                parent.cancel()
                return true
            default:
                return false
            }
        }

        /// Offers the key to the window's shortcuts, such as the sheet's Cancel and its primary action.
        /// AppKit gives Return and Escape to the field being edited first, and only a key that no view
        /// handles reaches the shortcuts.
        private func passOn(from control: NSControl) -> Bool {
            guard let event = NSApp.currentEvent, event.type == .keyDown, let window = control.window else { return false }
            return window.performKeyEquivalent(with: event)
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            parent.left()
        }
    }
}
