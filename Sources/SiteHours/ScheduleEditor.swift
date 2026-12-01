import Blocking
import SwiftUI

struct ScheduleEditor: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    @State private var draft: Schedule
    @State private var sites: String
    @State private var duration: String
    @State private var endMinute: Int
    @State private var useDuration: Bool
    @State private var error: String?
    private let title: String

    init(schedule: Schedule) {
        title = schedule.name.isEmpty ? "New Schedule" : "Edit Schedule"
        _draft = State(initialValue: schedule)
        _sites = State(initialValue: schedule.sites.joined(separator: "\n"))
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

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.title2.bold())
            TextField("Schedule name", text: $draft.name)
            Text("Websites").font(.headline)
            WebsiteEditor(text: $sites)
            HStack {
                ForEach(orderedDays, id: \.self) { day in
                    Toggle(dayName(day), isOn: Binding(get: { draft.weekdays.contains(day) }, set: { on in
                        if on { draft.weekdays.insert(day) } else { draft.weekdays.remove(day) }
                    })).toggleStyle(.button)
                }
            }
            DatePicker("Local start", selection: timeBinding($draft.start), displayedComponents: .hourAndMinute)
                .environment(\.timeZone, .gmt)
            Picker("End", selection: $useDuration) {
                Text("Local end time").tag(false)
                Text("Duration").tag(true)
            }.pickerStyle(.segmented)
            if useDuration {
                HStack { TextField("Duration", text: $duration).frame(width: 72); Text("minutes") }
            } else {
                DatePicker(endMinute <= draft.start ? "Local end (next day)" : "Local end", selection: timeBinding($endMinute), displayedComponents: .hourAndMinute)
                    .environment(\.timeZone, .gmt)
            }
            if let error { Text(error).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction).disabled(model.working)
            }
        }.padding(24).frame(width: 460)
    }

    private func timeBinding(_ minute: Binding<Int>) -> Binding<Date> {
        // A fixed reference day in UTC lets the picker represent every civil minute.
        // The schedule interprets the selected hour and minute in the real local zone.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return Binding(get: { Date(timeIntervalSinceReferenceDate: Double(minute.wrappedValue * 60)) }, set: {
            minute.wrappedValue = calendar.component(.hour, from: $0) * 60 + calendar.component(.minute, from: $0)
        })
    }

    private func save() {
        do {
            draft.sites = try Sites.parse(sites)
            if useDuration {
                let minutes = Int(duration) ?? 0
                try validateDuration(minutes)
                draft.end = .duration(minutes)
            } else { draft.end = .localTime(endMinute) }
            let schedule = draft
            Task {
                if await model.send(.save(schedule)) { dismiss() } else { error = model.warning }
            }
        } catch { self.error = error.localizedDescription }
    }
}
