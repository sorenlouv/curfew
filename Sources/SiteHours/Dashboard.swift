import Blocking
import SwiftUI

private enum SectionChoice: String, CaseIterable {
    case now = "Block Now", schedules = "Schedules"
    var icon: String { self == .now ? "hourglass" : "calendar" }
}

struct Dashboard: View {
    @EnvironmentObject var model: AppModel
    @State private var section: SectionChoice? = .now

    var body: some View {
        NavigationSplitView {
            List(SectionChoice.allCases, id: \.self, selection: $section) { item in
                Label(item.rawValue, systemImage: item.icon).tag(item)
            }
            .navigationSplitViewColumnWidth(ideal: 165)
        } detail: {
            VStack(alignment: .leading, spacing: 0) {
                if let warning = model.warning {
                    HStack(alignment: .top) {
                        Image(systemName: "exclamationmark.triangle")
                        Text(warning).font(.callout).textSelection(.enabled)
                        Spacer()
                        Button("Retry") { Task { await model.refresh() } }
                    }
                    .padding().background(.orange.opacity(0.13))
                }
                if section == .schedules { SchedulesView() } else { BlockNowView() }
            }
            .navigationTitle(section?.rawValue ?? "Block Now")
        }
        .frame(minWidth: 680, minHeight: 490)
        .task {
            while !Task.isCancelled {
                await model.refresh()
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }
}

struct WebsiteEditor: View {
    @Binding var text: String
    var body: some View {
        TextEditor(text: $text)
            .font(.body.monospaced())
            .frame(minHeight: 76, idealHeight: 98)
            .padding(4)
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(.quaternary))
            .accessibilityLabel("Websites, one domain per line")
    }
}

struct BlockNowView: View {
    @EnvironmentObject var model: AppModel
    @State private var sites = ""
    @State private var minutes = "30"
    @State private var inputError: String?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Websites").font(.headline)
                    Spacer()
                    Menu("Fill from preset") {
                        Button("News") { sites = Sites.news.joined(separator: "\n") }
                        Button("Social") { sites = Sites.social.joined(separator: "\n") }
                    }.fixedSize()
                }
                WebsiteEditor(text: $sites)
                HStack {
                    Text("Duration")
                    TextField("Minutes", text: $minutes).frame(width: 66)
                    Text("minutes").foregroundStyle(.secondary)
                    Spacer()
                    Button("Start") {
                        do {
                            let domains = try Sites.parse(sites)
                            let length = Int(minutes) ?? 0
                            try validateDuration(length)
                            inputError = nil
                            Task { await model.send(.start(id: UUID(), sites: domains, minutes: length)) }
                        } catch { inputError = error.localizedDescription }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.working || model.state == nil)
                }
                if let inputError { Text(inputError).foregroundStyle(.red) }
                Divider().padding(.vertical, 8)
                Text("Active blocks").font(.title3.bold())
                if let state = model.state {
                    if state.sessions.isEmpty { Text("No active blocks").foregroundStyle(.secondary) }
                    ForEach(state.sessions.sorted { $0.expiry < $1.expiry }) { session in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(session.name).font(.headline)
                                Spacer()
                                Text("Until \(displayDate(session.expiry))")
                                    .foregroundStyle(.secondary)
                            }
                            DisclosureGroup("\(session.sites.count) hostnames") {
                                Text(session.sites.joined(separator: ", ")).frame(maxWidth: .infinity, alignment: .leading)
                                    .font(.callout).textSelection(.enabled)
                            }
                        }
                        Divider()
                    }
                }
            }.padding(24)
        }
    }
}

func displayDate(_ date: Date) -> String {
    date.formatted(date: .abbreviated, time: .shortened)
}

struct SchedulesView: View {
    @EnvironmentObject var model: AppModel
    @State private var edit: Schedule?
    @State private var deletion: Schedule?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Weekly schedules").font(.title3.bold())
                    Spacer()
                    Button { edit = Schedule() } label: { Label("New Schedule", systemImage: "plus") }
                        .disabled(model.state == nil)
                }
                if let state = model.state {
                    if state.schedules.isEmpty { Text("No schedules").foregroundStyle(.secondary) }
                    ForEach(state.schedules) { schedule in
                        GroupBox {
                            VStack(alignment: .leading, spacing: 9) {
                                HStack {
                                    Text(schedule.name).font(.headline)
                                    Spacer()
                                    Menu {
                                        Button("Edit…") { edit = schedule }
                                        Button(schedule.paused ? "Resume" : "Pause") {
                                            Task { await model.send(.pause(schedule.id, !schedule.paused)) }
                                        }
                                        Button("Delete…", role: .destructive) { deletion = schedule }
                                    } label: { Image(systemName: "ellipsis.circle") }
                                    .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Manage \(schedule.name)")
                                }
                                Text(summary(schedule))
                                Text(status(schedule, state)).font(.callout).foregroundStyle(.secondary)
                                Text(schedule.sites.joined(separator: ", ")).font(.callout).textSelection(.enabled)
                            }.padding(6).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }.padding(24)
        }
        .sheet(item: $edit) { schedule in ScheduleEditor(schedule: schedule) }
        .alert("Delete \(deletion?.name ?? "schedule")?", isPresented: Binding(get: { deletion != nil }, set: { if !$0 { deletion = nil } })) {
            Button("Delete", role: .destructive) {
                if let deletion { Task { await model.send(.delete(deletion.id)) } }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Active occurrences will continue until their original expiry.") }
    }

    private func status(_ schedule: Schedule, _ state: BlockState) -> String {
        var lines: [String] = []
        if let expiry = state.sessions.filter({ $0.scheduleID == schedule.id }).map(\.expiry).max() {
            lines.append("Active until \(displayDate(expiry))")
        }
        if schedule.paused { lines.append("Paused") }
        else if lines.isEmpty, let next = schedule.nextStart(after: Date(), calendar: localCalendar()) {
            lines.append("Next start \(displayDate(next))")
        }
        return lines.joined(separator: " · ")
    }

    private func summary(_ schedule: Schedule) -> String {
        let days = schedule.weekdays.count == 7 ? "Every day" : orderedDays.filter(schedule.weekdays.contains).map(dayName).joined(separator: ", ")
        let time: String
        switch schedule.end {
        case .localTime(let end): time = "\(clockTime(schedule.start))–\(clockTime(end))"
        case .duration(let minutes): time = "\(clockTime(schedule.start)) for \(minutes) min"
        }
        return "\(days) · \(time)"
    }
}

let orderedDays = [2, 3, 4, 5, 6, 7, 1]
func dayName(_ day: Int) -> String { Calendar.current.shortWeekdaySymbols[day - 1] }
func clockTime(_ minute: Int) -> String { String(format: "%02d:%02d", minute / 60, minute % 60) }
