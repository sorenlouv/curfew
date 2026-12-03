import Blocking
import SwiftUI

/// A running block, opened from its row in Active. A block is a commitment, so it can only grow: websites
/// can be added and its end moved later. The websites it has carry a lock instead of a button that
/// removes them. The duration slider shows the time the block has left and can't go below it, so a
/// longer block is chosen as the time it then has left, without adding anything up.
struct BlockEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let session: Session
    /// Websites to add, in the order they were typed. Each can be taken out again until the change is made.
    @State private var added: [String] = []
    /// A website being typed. It is added with the rest even before Return adds it.
    @State private var typing = ""
    /// Why the field's text was refused, shown while the field still holds that text.
    @State private var problem: (text: String, message: String)?
    /// The time left that was chosen, from now, on the slider's stops. 0 keeps the block's end.
    @State private var minutes = 0
    @State private var requestError: String?
    /// The added website the arrow keys are on.
    @State private var currentChoice: String?
    @FocusState private var fieldFocused: Bool

    /// A change can be shown already made, for pictures of the sheet.
    init(session: Session, adding: [String] = [], minutes: Int = 0) {
        self.session = session
        _added = State(initialValue: adding)
        _minutes = State(initialValue: minutes)
    }

    /// The websites the block has, as they were entered.
    private var blocked: [String] { mainSites(session.sites) }

    /// What the change adds: the websites listed and those still in the field, less those the block has.
    private var adding: [String] { new(in: added + splitSites(typing).names) }

    /// The minutes the block has left at a moment, without the change.
    private func left(at now: Date) -> Double { max(0, session.expiry.timeIntervalSince(now)) / 60 }

    /// Whether a longer block was chosen. A stop must be at least a minute past the time left.
    private func extending(at now: Date) -> Bool { minutes > 0 && Double(minutes) >= left(at: now) + 1 }

    /// When the block ends with the change.
    private func until(at now: Date) -> Date {
        extending(at: now) ? now.addingTimeInterval(Double(minutes) * 60) : session.expiry
    }

    private var canSave: Bool { (!adding.isEmpty || extending(at: Date())) && !model.working }

    private var saveTitle: String {
        switch (adding.isEmpty, extending(at: Date())) {
        case (false, true): return "Add websites and extend"
        case (false, false): return adding.count == 1 ? "Add website" : "Add websites"
        default: return "Extend block"
        }
    }

    var body: some View {
        EditorSheet(title: session.name == "Block Now" ? "Block" : session.name, saveTitle: saveTitle,
                    canSave: canSave, error: requestError, save: save) {
            Field("Websites") { websites }
            // The time left counts down while the sheet is open.
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let left = left(at: context.date)
                Field(label: "Time left") { ends(at: context.date) } content: {
                    VStack(alignment: .leading, spacing: 12) {
                        DurationReadout(minutes: extending(at: context.date) ? minutes : Int(left.rounded(.up)))
                        // Return on the slider makes the change, so the whole form can be filled in from the keyboard.
                        DurationSlider(minutes: $minutes, minimum: left, label: "Time left", submit: save)
                    }
                }
            }
        }
    }

    /// The block's websites, then the ones being added, which can be taken out again with their button
    /// or, from the keyboard, with the arrow keys and Delete. Return in the field adds what was typed.
    private var websites: some View {
        VStack(alignment: .leading, spacing: 12) {
            chips.choiceGroup(added, current: $currentChoice, activate: { _ in }, remove: remove, submit: save)
            VStack(alignment: .leading, spacing: 6) {
                TextField("Add website", text: $typing, prompt: Text("Add website").foregroundColor(Palette.ink.opacity(0.4)))
                    .textFieldStyle(.plain).focused($fieldFocused)
                    // The sheet opens ready to type a website.
                    .onAppear { DispatchQueue.main.async { fieldFocused = true } }
                    .padding(.horizontal, 10).frame(height: 32).field()
                    // Return adds what was typed, and in the empty field makes the change. A field with
                    // onSubmit keeps Return from the sheet's own shortcut.
                    .onSubmit { if typing.isEmpty { save() } else if addTyped() { fieldFocused = true } }
                    // A comma ends a website, as in Add block.
                    .onChange(of: typing) { _, text in if text.contains(",") { addTyped() } }
                Group {
                    if let problem, problem.text == typing { Text(problem.message).foregroundStyle(.red) }
                    else { Text("Websites can be added to a running block, not removed.").foregroundStyle(.secondary) }
                }
                .font(.caption)
            }
        }
        .animation(.snappy(duration: 0.2), value: added)
        // Return in the field adds the website instead of making the change.
        .claimsKeys(typing.isEmpty ? [] : [.returnKey])
    }

    /// A block can have hundreds of websites. Past a few rows the chips scroll, so the sheet still fits.
    @ViewBuilder
    private var chips: some View {
        let flow = Flow(spacing: 8) {
            ForEach(blocked, id: \.self) { LockedChip(site: $0) }
            ForEach(added, id: \.self) { site in
                SiteChip(site: site) { remove(site) }
                    .focusRing(currentChoice == site, Capsule(style: .circular))
            }
        }
        if blocked.count + added.count > 24 {
            ScrollView { flow.padding(3).frame(maxWidth: .infinity, alignment: .leading) }.frame(height: 200)
        } else {
            flow
        }
    }

    private func ends(at now: Date) -> some View {
        let until = until(at: now)
        let sameDay = localCalendar().isDate(now, inSameDayAs: until)
        return Text(sameDay ? "Ends at \(clock(until))" : "Ends \(dayAndTime(until, from: now))")
            .font(.callout).monospacedDigit().foregroundStyle(.secondary)
    }

    /// The names the block doesn't have yet, each once. A name it covers, such as www.reddit.com
    /// beside reddit.com, is left out.
    private func new(in names: [String]) -> [String] {
        let covered = Set(session.sites)
        var result: [String] = []
        for name in names where !covered.contains(name) && !result.contains(name) { result.append(name) }
        return result
    }

    /// Adds the websites in the field. Text that isn't a website stays there with an explanation,
    /// and the answer is false.
    @discardableResult
    private func addTyped() -> Bool {
        let typed = splitSites(typing)
        added = new(in: added + typed.names)
        typing = typed.rejected.joined(separator: " ")
        guard let first = typed.rejected.first else {
            problem = nil
            return true
        }
        problem = (typing, "“\(first.prefix(60))” isn’t a website. Enter a name such as reddit.com.")
        return false
    }

    private func remove(_ site: String) {
        added.removeAll { $0 == site }
    }

    private func save() {
        // A website still in the field is added first, so it is part of the change.
        guard canSave, addTyped() else { return }
        let command = Command.extend(id: session.id, sites: added, until: until(at: Date()))
        Task {
            if await model.send(command) { dismiss() }
            else { requestError = model.warning }
        }
    }
}

/// A website a running block has. In place of a button that removes it, it shows a lock.
struct LockedChip: View {
    let site: String

    var body: some View {
        HStack(spacing: 6) {
            Text(site).lineLimit(1).truncationMode(.middle)
            Image(systemName: "lock.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                .frame(width: 16, height: 16).accessibilityHidden(true)
        }
        .font(.system(size: 13, weight: .medium))
        .padding(.leading, 12).padding(.trailing, 7).frame(height: 30)
        .foregroundStyle(Palette.ink)
        .background(Palette.surface, in: Capsule(style: .circular))
        .overlay(Capsule(style: .circular).strokeBorder(Palette.line))
        .help("\(site) stays blocked until the block ends")
    }
}
