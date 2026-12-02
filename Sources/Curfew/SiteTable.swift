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

/// The websites as a table, like the lists in System Settings. Select rows and press Delete or −
/// to remove them, click + to type a new one, and double-click a row to change it. Return or a
/// comma adds what was typed and opens the next row. Escape stops typing.
struct SiteTable: View {
    @Binding var sites: [String]
    /// The row being typed. The sheet keeps it, so saving includes a website that was typed but not added.
    @Binding var draft: SiteDraft?
    @State private var selection = Set<String>()
    @State private var problem: String?
    /// Set while the new row takes focus again after a website was added from it.
    @State private var refocusing = false
    /// Raised to put the keyboard focus back into the row being typed.
    @State private var focusRequest = 0
    /// The id of the new row. No website name can contain a space.
    private static let newRow = "new row"
    static let rowHeight: CGFloat = 26
    static let visibleRows = 5

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(spacing: 0) {
                ScrollViewReader { scroller in
                    List(selection: $selection) {
                        ForEach(sites, id: \.self) { site in
                            Group {
                                if draft?.original == site { editor } else { Text(site).lineLimit(1).truncationMode(.middle) }
                            }
                            .tag(site)
                        }
                        if let draft, draft.original == nil { editor.id(Self.newRow) }
                    }
                    .listStyle(.plain)
                    .alternatingRowBackgrounds()
                    .scrollContentBackground(.hidden)
                    .environment(\.defaultMinListRowHeight, Self.rowHeight)
                    .frame(height: CGFloat(Self.visibleRows) * Self.rowHeight)
                    .contextMenu(forSelectionType: String.self) { items in
                        Button("Edit") { if let site = items.first { edit(site) } }.disabled(items.count != 1)
                        Button(items.count > 1 ? "Remove \(items.count) websites" : "Remove", role: .destructive) { remove(items) }
                    } primaryAction: { items in
                        if items.count == 1, let site = items.first { edit(site) }
                    }
                    .onDeleteCommand { remove(selection) }
                    .onChange(of: sites.count) { old, new in
                        if new > old, draft?.original == nil { scroller.scrollTo(Self.newRow, anchor: .bottom) }
                    }
                    .overlay {
                        if sites.isEmpty, draft == nil {
                            Text("No websites yet. Click + to add one.").font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityLabel("Websites")
                }
                Divider().overlay(Palette.line)
                bar
            }
            .field()
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            Group {
                if let problem { Text(problem).foregroundStyle(.red) }
                else { Text("Double-click a website to change it. Pasted links work too.").foregroundStyle(.secondary) }
            }
            .font(.caption)
        }
    }

    private var bar: some View {
        HStack(spacing: 0) {
            Button(action: add) { Image(systemName: "plus").frame(width: 26, height: 24) }
                .help("Add a website").accessibilityLabel("Add a website")
            Divider().frame(height: 14)
            Button { remove(selection) } label: { Image(systemName: "minus").frame(width: 26, height: 24) }
                .disabled(selection.isEmpty)
                .help("Remove the selected websites").accessibilityLabel("Remove the selected websites")
            Spacer()
        }
        .buttonStyle(.borderless)
        .font(.system(size: 12, weight: .semibold))
        .frame(height: 26)
        .background(Palette.surface)
    }

    private var editor: some View {
        RowField(text: Binding(get: { draft?.text ?? "" }, set: { draft?.text = $0 }),
                 placeholder: "Website, such as reddit.com", focusRequest: focusRequest,
                 submit: { commit() },
                 cancel: {
                     draft = nil
                     problem = nil
                 },
                 left: {
                     // A new row can be redrawn as the row above it is added, so wait a moment before
                     // treating lost focus as the end of typing.
                     DispatchQueue.main.async { if !refocusing, draft != nil { commit(clicked: true) } }
                 })
            .onChange(of: draft?.text ?? "") { _, text in
                // A comma ends a new website. A change to one website ends with Return.
                if draft?.original == nil, text.contains(",") { commit() }
            }
    }

    private func add() {
        if let draft, draft.original == nil { focusRequest += 1; return }
        if draft != nil { commit(clicked: true) }
        guard draft == nil else { return }
        selection = []
        draft = SiteDraft()
    }

    private func edit(_ site: String) {
        if draft != nil { commit(clicked: true) }
        guard draft == nil else { return }
        selection = [site]
        draft = SiteDraft(original: site, text: site)
    }

    /// Applies the draft. A new row stays open for the next website, unless it was empty or the
    /// person moved elsewhere. Text that isn't a website stays in its row with an explanation.
    private func commit(clicked: Bool = false) {
        guard let current = draft else { return }
        guard let result = current.applied(to: sites) else {
            let rejected = splitSites(current.text).rejected
            // Keep what was typed in its row, without the websites that are fine.
            if current.original == nil {
                sites = SiteDraft(text: splitSites(current.text).names.joined(separator: " ")).applied(to: sites) ?? sites
                draft?.text = rejected.joined(separator: " ")
            }
            problem = "“\(rejected[0].prefix(60))” isn’t a website. Enter a name such as reddit.com."
            return
        }
        problem = nil
        let added = result.filter { !sites.contains($0) }
        sites = result
        if current.original == nil, !clicked, !current.text.trimmingCharacters(in: .whitespaces).isEmpty {
            draft = SiteDraft()
            refocusing = true
            DispatchQueue.main.async {
                focusRequest += 1
                DispatchQueue.main.async { refocusing = false }
            }
        } else {
            draft = nil
            if !added.isEmpty { selection = Set(added) }
        }
    }

    private func remove(_ items: Set<String>) {
        sites.removeAll(where: items.contains)
        selection.subtract(items)
        if let original = draft?.original, items.contains(original) { draft = nil }
    }
}

/// The text field of a row being typed. It is AppKit's own field so that Return and Escape reach
/// the table as commands. SwiftUI's TextField never passes Escape on while it is being edited.
private struct RowField: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let focusRequest: Int
    let submit: () -> Void
    let cancel: () -> Void
    /// Focus moved elsewhere, with a click or Tab.
    let left: () -> Void

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: text)
        field.placeholderString = placeholder
        field.bezelStyle = .roundedBezel
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingTail
        field.cell?.isScrollable = true
        field.delegate = context.coordinator
        field.setAccessibilityLabel("Website")
        DispatchQueue.main.async { field.window?.makeFirstResponder(field) }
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
                parent.submit()
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                parent.cancel()
                return true
            default:
                return false
            }
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            parent.left()
        }
    }
}
