import Blocking
import SwiftUI

struct ScheduleEditor: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var groups: GroupStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Schedule
    @State private var sites: String
    @State private var endMinute: Int
    @State private var endEdited = false
    @State private var confirmDelete = false
    @State private var requestError: String?
    private let creating: Bool
    private let saved: Schedule

    init(schedule: Schedule, creating: Bool) {
        self.creating = creating
        saved = schedule
        _draft = State(initialValue: schedule)
        _sites = State(initialValue: schedule.sites.joined(separator: "\n"))
        switch schedule.end {
        case .localTime(let end): _endMinute = State(initialValue: end)
        case .duration(let minutes): _endMinute = State(initialValue: (schedule.start + minutes) % 1440)
        }
    }

    private var prepared: Schedule? {
        var schedule = draft
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...80).contains(name.count), !schedule.weekdays.isEmpty,
              let parsed = try? Sites.parse(sites) else { return nil }
        schedule.name = name
        schedule.sites = parsed
        // A schedule saved with a length keeps it until its end time is changed here.
        if case .localTime = saved.end { schedule.end = .localTime(endMinute) }
        else if endEdited { schedule.end = .localTime(endMinute) }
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
                if !groups.groups.isEmpty {
                    Menu("Use a group") {
                        ForEach(groups.groups) { group in
                            Button(group.name) {
                                sites = group.sites.joined(separator: "\n")
                                if draft.name.isEmpty { draft.name = group.name }
                            }
                        }
                    }
                    .menuStyle(.borderlessButton).fixedSize().font(.system(size: 13, weight: .medium))
                    .padding(.trailing, -5) // The menu's own inset, so its arrow ends at the field's edge.
                }
            } content: {
                WebsiteEditor(text: $sites)
            }
            Field(label: "Days") {
                Text(draft.weekdays.isEmpty ? "Choose at least one day" : daysLabel(draft.weekdays))
                    .font(.callout).foregroundStyle(draft.weekdays.isEmpty ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
            } content: {
                HStack(spacing: 6) {
                    ForEach(orderedDays, id: \.self) { day in
                        let on = draft.weekdays.contains(day)
                        Button(dayName(day)) {
                            if on { draft.weekdays.remove(day) } else { draft.weekdays.insert(day) }
                        }
                        .buttonStyle(DayChip(selected: on))
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .animation(.snappy(duration: 0.15), value: draft.weekdays)
            }
            Field("Time") {
                HStack(spacing: 8) {
                    Text("From")
                    timePicker("Start time", $draft.start)
                    Text("to").padding(.leading, 4)
                    timePicker("End time", Binding(get: { endMinute }, set: {
                        endMinute = $0
                        endEdited = true
                    }))
                    if endMinute <= draft.start { Text("the next day").foregroundStyle(.secondary) }
                    Spacer()
                }
                .font(.system(size: 13))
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
    }

    private func timePicker(_ title: String, _ minute: Binding<Int>) -> some View {
        // Use UTC for the reference date so every civil minute can be selected, even on DST transition days.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let binding = Binding(get: { Date(timeIntervalSinceReferenceDate: Double(minute.wrappedValue * 60)) }, set: {
            minute.wrappedValue = calendar.component(.hour, from: $0) * 60 + calendar.component(.minute, from: $0)
        })
        return DatePicker(title, selection: binding, displayedComponents: .hourAndMinute)
            .environment(\.timeZone, .gmt).labelsHidden().fixedSize()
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
