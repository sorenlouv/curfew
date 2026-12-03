import Blocking
import SwiftUI

/// New schedule and Edit schedule. The websites are chosen as in Add block: groups by chip, each shown as
/// one row, and websites left out of a group stay out of this schedule only. The schedule follows later
/// changes to its groups.
struct ScheduleEditor: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var groups: GroupStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Schedule
    @State private var plan: BlockPlan
    /// The groups shown open in the table.
    @State private var expanded: Set<UUID>
    /// A website being typed into the table. It is saved with the rest, so nothing typed is lost.
    @State private var siteDraft: SiteDraft?
    @State private var endMinute: Int
    /// Set once the time is changed here, which turns a saved length into an end time.
    @State private var timeEdited = false
    @State private var confirmDelete = false
    @State private var requestError: String?
    /// The day the arrow keys are on.
    @State private var currentDay: Int?
    private let creating: Bool
    private let saved: Schedule

    /// Groups can be shown open, for pictures of the sheet.
    init(schedule: Schedule, creating: Bool, expanded: Set<UUID> = []) {
        self.creating = creating
        saved = schedule
        _draft = State(initialValue: schedule)
        _plan = State(initialValue: schedule.plan ?? BlockPlan(websites: schedule.sites))
        _expanded = State(initialValue: expanded)
        switch schedule.end {
        case .localTime(let end): _endMinute = State(initialValue: end)
        case .duration(let minutes): _endMinute = State(initialValue: (schedule.start + minutes) % 1440)
        }
    }

    private var prepared: Schedule? {
        var schedule = draft
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...80).contains(name.count), !schedule.weekdays.isEmpty,
              let next = plan.applying(siteDraft, groups: groups.groups),
              let parsed = try? Sites.normalize(next.sites(in: groups.groups)) else { return nil }
        schedule.name = name
        schedule.sites = parsed
        schedule.plan = next
        // A schedule saved with a length keeps it until its time is changed here. The track then
        // shows exactly what is saved.
        if case .localTime = saved.end { schedule.end = .localTime(endMinute) }
        else if timeEdited { schedule.end = .localTime(endMinute) }
        return schedule
    }

    var body: some View {
        EditorSheet(title: creating ? "New schedule" : "Edit schedule",
                    saveTitle: creating ? "Create schedule" : "Save changes",
                    canSave: prepared != nil && !model.working,
                    deleteTitle: creating ? nil : "Delete schedule…", error: requestError,
                    save: { if let prepared { submit(.save(prepared)) } },
                    delete: { confirmDelete = true }) {
            Field("Name") { NameField(prompt: "For example Evenings", text: $draft.name) }
            Field(label: "Websites") {
                WebsiteCount(count: (plan.applying(siteDraft, groups: groups.groups) ?? plan).sites(in: groups.groups).count)
            } content: {
                GroupedSites(plan: $plan, expanded: $expanded, draft: $siteDraft, subject: "schedule")
            }
            Field(label: "Days") {
                Text(draft.weekdays.isEmpty ? "Choose at least one day" : daysLabel(draft.weekdays))
                    .font(.callout).foregroundStyle(draft.weekdays.isEmpty ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
            } content: {
                HStack(spacing: 6) {
                    ForEach(orderedDays, id: \.self) { day in
                        let on = draft.weekdays.contains(day)
                        Button(dayName(day)) { toggle(day) }
                            .buttonStyle(DayChip(selected: on))
                            .focusRing(currentDay == day, RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .animation(.snappy(duration: 0.15), value: draft.weekdays)
                // One Tab stop for the week: the arrow keys choose a day and Space turns it on or off.
                .choiceGroup(orderedDays, current: $currentDay, activate: toggle)
            }
            Field(label: "Time") {
                Text(lengthText).font(.callout).monospacedDigit().foregroundStyle(.secondary)
            } content: {
                DayTrack(start: Binding(get: { draft.start }, set: {
                    draft.start = $0
                    timeEdited = true
                }), end: Binding(get: { endMinute }, set: {
                    endMinute = $0
                    timeEdited = true
                }))
            }
            if let prepared, let first = prepared.nextStart(after: Date(), calendar: localCalendar()) {
                Label("\(daysLabel(prepared.weekdays)), \(windowLabel(prepared)). First block \(dayAndTime(first)).",
                      systemImage: "calendar")
                    .font(.callout).monospacedDigit()
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.wash, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
        .alert("Delete \(saved.name)?", isPresented: $confirmDelete) {
            Button("Delete schedule", role: .destructive) { submit(.delete(draft.id)) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("A block that is already running keeps its end time.") }
        // The groups as they are now. One that was deleted leaves its websites behind as typed ones.
        .onAppear { plan = BlockPlan.of(saved, in: groups.groups) }
    }

    /// "3 hours". A saved length longer than a day is shown as it is until the time is changed.
    private var lengthText: String {
        if !timeEdited, case .duration(let minutes) = saved.end { return durationText(minutes) }
        return durationText(windowLength(draft.start, endMinute))
    }

    private func toggle(_ day: Int) {
        if draft.weekdays.contains(day) { draft.weekdays.remove(day) } else { draft.weekdays.insert(day) }
    }

    private func submit(_ command: Command) {
        Task {
            if await model.send(command) { dismiss() }
            else { requestError = model.warning }
        }
    }
}

struct DayChip: ButtonStyle {
    let selected: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium)).lineLimit(1)
            .frame(maxWidth: .infinity).frame(height: 30)
            .foregroundStyle(selected ? Palette.onAccent : Palette.ink)
            .background(selected ? Palette.accent : Palette.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(selected ? Palette.accent : Palette.line))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Rectangle())
    }
}

extension AppModel {
    /// A schedule made from groups follows them. When a group changes or is deleted, each schedule that
    /// has it is saved again with its websites as they are now. A block that is already running keeps
    /// its own websites, so this never shortens or loosens one.
    func follow(_ groups: [SiteGroup]) async {
        for schedule in state?.schedules ?? [] where schedule.plan != nil {
            let plan = BlockPlan.of(schedule, in: groups)
            guard let sites = try? Sites.normalize(plan.sites(in: groups)),
                  sites != schedule.sites || plan != schedule.plan else { continue }
            var updated = schedule
            updated.sites = sites
            updated.plan = plan
            while working { try? await Task.sleep(for: .milliseconds(100)) }
            guard await send(.save(updated)) else { return }
        }
    }
}
