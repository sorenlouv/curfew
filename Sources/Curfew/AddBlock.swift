import Blocking
import SwiftUI

/// Add block, a sheet like New schedule and New group. It starts from the groups and websites of the last
/// block started here. The chips choose groups, and the table lists each chosen group as one row, then the
/// websites typed besides them. Opening a group shows its websites, and removing one leaves it out of this
/// block alone: the group keeps it, and the next block starts with it again.
struct AddBlock: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var groups: GroupStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("duration") private var minutes = 30
    @State private var plan: BlockPlan
    /// The groups shown open in the table.
    @State private var expanded: Set<UUID>
    /// A website being typed, or a change to one. It is blocked with the rest even before Return adds it.
    @State private var draft: SiteDraft?
    @State private var requestError: String?

    /// Groups can be shown open, for pictures of the sheet.
    init(plan: BlockPlan, expanded: Set<UUID> = []) {
        _plan = State(initialValue: plan)
        _expanded = State(initialValue: expanded)
    }

    /// The plan with what is still being typed. Nil while that holds something that isn't a website.
    private var prepared: BlockPlan? { plan.applying(draft, groups: groups.groups) }

    private var canBlock: Bool {
        guard let prepared, !model.working else { return false }
        return !prepared.sites(in: groups.groups).isEmpty
    }

    var body: some View {
        let count = (prepared ?? plan).sites(in: groups.groups).count
        // A block can't be undone, so Return starts one from the duration alone, never from the websites.
        EditorSheet(title: "Add block", saveTitle: "Block for \(durationText(minutes))", canSave: canBlock,
                    error: requestError, save: block, returnSaves: false) {
            Field(label: "Websites") {
                WebsiteCount(count: count)
            } content: {
                GroupedSites(plan: $plan, expanded: $expanded, draft: $draft, subject: "block", focusFieldOnAppear: true)
            }
            TimelineView(.everyMinute) { context in
                Field(label: "Duration") {
                    ends(at: context.date)
                } content: {
                    VStack(alignment: .leading, spacing: 12) {
                        DurationReadout(minutes: minutes)
                        // Return on the slider starts the block, so the whole form can be filled in from the keyboard.
                        DurationSlider(minutes: $minutes, submit: block)
                    }
                }
            }
        }
    }

    private func ends(at now: Date) -> some View {
        let end = now.addingTimeInterval(Double(minutes) * 60)
        let sameDay = localCalendar().isDate(now, inSameDayAs: end)
        return Text(sameDay ? "Ends at \(clock(end))" : "Ends \(dayAndTime(end, from: now))")
            .font(.callout).monospacedDigit().foregroundStyle(.secondary)
    }

    private func block() {
        guard canBlock, let prepared else { return }
        let command = Command.start(id: UUID(), name: String(prepared.name(in: groups.groups).prefix(80)),
                                    sites: prepared.sites(in: groups.groups), minutes: minutes)
        Task {
            if await model.send(command) {
                // The next block starts from the same groups and websites, with nothing left out.
                groups.remember(prepared)
                dismiss()
            } else {
                requestError = model.warning
            }
        }
    }
}
