import Blocking
import SwiftUI

struct SchedulesView: View {
    @EnvironmentObject private var model: AppModel
    @State private var editing: Schedule?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Schedules").pageTitle()
            if let state = model.state {
                if state.schedules.isEmpty {
                    Text("No schedules yet. A schedule blocks a set of websites at the same time every week.")
                        .font(.callout).foregroundStyle(.secondary).card()
                } else {
                    TimelineView(.everyMinute) { context in
                        VStack(spacing: 0) {
                            ForEach(Array(state.schedules.enumerated()), id: \.element.id) { index, schedule in
                                if index > 0 { Divider().overlay(Palette.line).padding(.horizontal, 16) }
                                ScheduleRow(schedule: schedule, now: context.date,
                                            activeUntil: state.sessions.filter { $0.scheduleID == schedule.id }.map(\.expiry).max(),
                                            edit: { editing = schedule })
                            }
                        }
                        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
            }
            Button { editing = Schedule() } label: { Label("New schedule", systemImage: "plus") }
                .buttonStyle(PrimaryAction(fullWidth: true)).disabled(model.state == nil)
        }
        .sheet(item: $editing) { schedule in
            ScheduleEditor(schedule: schedule, creating: model.state?.schedules.contains { $0.id == schedule.id } != true)
        }
    }
}

struct ScheduleRow: View {
    @EnvironmentObject private var model: AppModel
    let schedule: Schedule
    let now: Date
    let activeUntil: Date?
    let edit: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 12) {
            Button(action: edit) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(schedule.name).rowTitle().lineLimit(1)
                    Text("\(daysLabel(schedule.weekdays)) · \(windowLabel(schedule)) · \(schedule.sites.count == 1 ? "1 website" : "\(schedule.sites.count) websites")")
                        .font(.callout).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
                    status.padding(.top, 2)
                }
                .opacity(schedule.paused && activeUntil == nil ? 0.55 : 1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(schedule.sites.joined(separator: ", "))
            .accessibilityLabel("Edit \(schedule.name)")
            Toggle("\(schedule.name) is on", isOn: Binding(get: { !schedule.paused }, set: { on in
                Task { await model.send(.pause(schedule.id, !on)) }
            }))
            .toggleStyle(.switch).labelsHidden().controlSize(.small).disabled(model.working)
        }
        .padding(16)
        .background(hovering ? Palette.ink.opacity(0.04) : .clear)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }

    @ViewBuilder
    private var status: some View {
        if let activeUntil {
            let until = localCalendar().isDate(now, inSameDayAs: activeUntil) ? clock(activeUntil) : dayAndTime(activeUntil, from: now)
            Label(schedule.paused ? "Blocking until \(until), then paused" : "Blocking until \(until)", systemImage: "lock.fill")
                .font(.system(size: 12, weight: .medium)).monospacedDigit().foregroundStyle(Palette.accent)
        } else if schedule.paused {
            Label("Paused", systemImage: "pause.fill").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
        } else if let next = schedule.nextStart(after: now, calendar: localCalendar()) {
            Label("Next \(dayAndTime(next, from: now))", systemImage: "clock")
                .font(.system(size: 12, weight: .medium)).monospacedDigit().foregroundStyle(.secondary)
        }
    }
}
