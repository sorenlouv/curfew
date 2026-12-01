import Blocking
import SwiftUI

private enum Repetition: String, CaseIterable {
    case daily = "Every day", weekdays = "Weekdays", choose = "Choose days"
}

struct ScheduleEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Schedule
    @State private var sites: String
    @State private var duration: String
    @State private var endMinute: Int
    @State private var useDuration: Bool
    @State private var repetition: Repetition
    @State private var confirmDelete = false
    @State private var requestError: String?
    private let creating: Bool
    private let savedName: String

    init(schedule: Schedule, creating: Bool) {
        self.creating = creating
        savedName = schedule.name
        _draft = State(initialValue: schedule)
        _sites = State(initialValue: schedule.sites.joined(separator: ", "))
        _repetition = State(initialValue: schedule.weekdays.count == 7 ? .daily : schedule.weekdays == weekdays ? .weekdays : .choose)
        switch schedule.end {
        case .localTime(let end):
            _duration = State(initialValue: "30")
            _endMinute = State(initialValue: end)
            _useDuration = State(initialValue: false)
        case .duration(let minutes):
            _duration = State(initialValue: String(minutes))
            _endMinute = State(initialValue: 420)
            _useDuration = State(initialValue: true)
        }
    }

    private var prepared: Schedule? {
        var schedule = draft
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...80).contains(name.count), !schedule.weekdays.isEmpty,
              let parsed = try? Sites.parse(sites) else { return nil }
        schedule.name = name
        schedule.sites = parsed
        if useDuration {
            guard let minutes = Int(duration), (try? validateDuration(minutes)) != nil else { return nil }
            schedule.end = .duration(minutes)
        } else { schedule.end = .localTime(endMinute) }
        return schedule
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                ScreenTitle(creating ? "New schedule" : "Edit schedule")
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("Name").font(.headline)
                TextField("e.g. Social", text: $draft.name).accessibilityLabel("Schedule name")
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("Websites").font(.headline)
                WebsiteEditor(text: $sites)
                if !sites.isEmpty, (try? Sites.parse(sites)) == nil {
                    Text("Enter domain names separated by commas, spaces or new lines.").font(.caption).foregroundStyle(.red)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Repeat").font(.headline)
                Picker("Repeat", selection: $repetition) {
                    ForEach(Repetition.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
                .onChange(of: repetition) { _, choice in
                    switch choice {
                    case .daily: draft.weekdays = Set(1...7)
                    case .weekdays: draft.weekdays = weekdays
                    case .choose: break
                    }
                }
                if repetition == .choose {
                    HStack(spacing: 5) {
                        ForEach(orderedDays, id: \.self) { day in
                            Toggle(dayName(day), isOn: Binding(get: { draft.weekdays.contains(day) }, set: { on in
                                if on { draft.weekdays.insert(day) } else { draft.weekdays.remove(day) }
                            })).toggleStyle(.button)
                        }
                    }
                }
            }
            HStack(alignment: .top, spacing: 32) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Start at").font(.headline)
                    timePicker("Start at", $draft.start)
                }
                VStack(alignment: .leading, spacing: 7) {
                    Picker("End rule", selection: $useDuration) {
                        Text("End at").tag(false)
                        Text("Duration").tag(true)
                    }.labelsHidden().pickerStyle(.segmented).fixedSize()
                    if useDuration {
                        HStack {
                            TextField("Minutes", text: $duration).frame(width: 68)
                            Text("minutes")
                        }
                    } else { timePicker("End at", $endMinute) }
                }
                Spacer()
            }
            if draft.weekdays.isEmpty {
                Text("Choose at least one day.").font(.callout).foregroundStyle(.red)
            } else if useDuration, Int(duration).map({ (try? validateDuration($0)) != nil }) != true {
                Text("Choose a duration between 1 minute and 7 days.").font(.callout).foregroundStyle(.red)
            } else {
                Label(summary, systemImage: "calendar").font(.callout)
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.wash, in: RoundedRectangle(cornerRadius: 8))
            }
            if let requestError { Text(requestError).font(.callout).foregroundStyle(.red) }
            Divider()
            HStack {
                if !creating {
                    Button("Delete schedule…", role: .destructive) { confirmDelete = true }
                        .buttonStyle(.borderless).disabled(model.working)
                }
                Spacer()
                Button(creating ? "Create schedule" : "Save changes") {
                    if let prepared { submit(.save(prepared)) }
                }.buttonStyle(PrimaryAction()).keyboardShortcut(.defaultAction)
                .disabled(prepared == nil || model.working)
            }
        }
        .padding(24).frame(width: 510).background(Palette.paper)
        .foregroundStyle(Palette.ink).tint(Palette.accent)
        .alert("Delete \(savedName)?", isPresented: $confirmDelete) {
            Button("Delete schedule", role: .destructive) { submit(.delete(draft.id)) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Active blocks keep their original expiry.") }
    }

    private var summary: String {
        var schedule = draft
        schedule.end = useDuration ? .duration(Int(duration) ?? 0) : .localTime(endMinute)
        return "\(daysLabel(draft.weekdays)) · \(windowLabel(schedule))"
    }

    private func timePicker(_ title: String, _ minute: Binding<Int>) -> some View {
        // Use UTC for the reference date so every civil minute can be selected, even on DST transition days.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let binding = Binding(get: { Date(timeIntervalSinceReferenceDate: Double(minute.wrappedValue * 60)) }, set: {
            minute.wrappedValue = calendar.component(.hour, from: $0) * 60 + calendar.component(.minute, from: $0)
        })
        return DatePicker(title, selection: binding, displayedComponents: .hourAndMinute)
            .environment(\.timeZone, .gmt).labelsHidden()
    }

    private func submit(_ command: Command) {
        Task {
            if await model.send(command) { dismiss() }
            else { requestError = model.warning }
        }
    }
}
