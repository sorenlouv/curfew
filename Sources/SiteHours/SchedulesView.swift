import Blocking
import SwiftUI

let orderedDays = [2, 3, 4, 5, 6, 7, 1]
let weekdays = Set(2...6)

func dayName(_ day: Int) -> String { Calendar.current.shortWeekdaySymbols[day - 1] }
func clockTime(_ minute: Int) -> String { String(format: "%02d:%02d", minute / 60, minute % 60) }

func daysLabel(_ days: Set<Int>) -> String {
    if days.count == 7 { return "Every day" }
    if days == weekdays { return "Weekdays" }
    return orderedDays.filter(days.contains).map(dayName).joined(separator: ", ")
}

func windowLabel(_ schedule: Schedule) -> String {
    switch schedule.end {
    case .localTime(let end):
        return "\(clockTime(schedule.start))–\(clockTime(end))" + (end <= schedule.start ? " next day" : "")
    case .duration(let minutes):
        return "\(clockTime(schedule.start)) for \(minutes) min"
    }
}

struct SchedulesView: View {
    @EnvironmentObject private var model: AppModel
    @State private var edit: Schedule?
    @State private var creating = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                ScreenTitle("Schedules")
                Spacer()
                Button { creating = true } label: { Label("Create schedule", systemImage: "plus") }
                    .buttonStyle(PrimaryAction()).disabled(model.state == nil || model.working)
            }
            if let state = model.state {
                if state.schedules.isEmpty {
                    Text("No schedules yet.").foregroundStyle(.secondary)
                }
                ForEach(state.schedules) { schedule in
                    HStack(alignment: .top, spacing: 12) {
                        SymbolTile(symbol: "calendar")
                        VStack(alignment: .leading, spacing: 5) {
                            Button { edit = schedule } label: {
                                HStack(spacing: 6) {
                                    Text(schedule.name).font(.title3.bold())
                                    Image(systemName: "pencil").font(.caption).foregroundStyle(.secondary)
                                }
                            }.buttonStyle(.plain).accessibilityLabel("Edit \(schedule.name)")
                            Text(windowLabel(schedule)).monospacedDigit()
                            Text("\(daysLabel(schedule.weekdays)) · \(status(schedule, state))")
                                .font(.callout).foregroundStyle(.secondary)
                            DisclosureGroup("\(schedule.sites.count) websites") {
                                Text(schedule.sites.joined(separator: ", ")).font(.callout).textSelection(.enabled)
                            }.font(.callout).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Button(schedule.paused ? "Resume" : "Pause") {
                            Task { await model.send(.pause(schedule.id, !schedule.paused)) }
                        }.disabled(model.working)
                    }.padding(16).background(Palette.surface, in: RoundedRectangle(cornerRadius: 14))
                }
            }
        }
        .sheet(isPresented: $creating) { ScheduleEditor(schedule: Schedule(), creating: true) }
        .sheet(item: $edit) { ScheduleEditor(schedule: $0, creating: false) }
    }

    private func status(_ schedule: Schedule, _ state: BlockState) -> String {
        if let end = state.sessions.filter({ $0.scheduleID == schedule.id }).map(\.expiry).max() {
            return "Active until \(relativeTime(end).lowercased())" + (schedule.paused ? " · Paused" : "")
        }
        if schedule.paused { return "Paused" }
        if let next = schedule.nextStart(after: Date(), calendar: localCalendar()) {
            return "Starts \(relativeTime(next).lowercased())"
        }
        return "No upcoming start"
    }
}
