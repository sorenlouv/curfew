import Blocking
import SwiftUI

/// The Now tab: a countdown while something is blocked, otherwise the form that starts a block.
struct NowView: View {
    @EnvironmentObject private var model: AppModel
    @Binding var composing: Bool
    let openSchedules: () -> Void

    private var sessions: [Session] { (model.state?.sessions ?? []).sorted { $0.expiry < $1.expiry } }

    var body: some View {
        let active = !sessions.isEmpty && !composing
        ZStack(alignment: .top) {
            if active {
                ActiveBlocks(sessions: sessions) { composing = true }
                    .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
            } else {
                StartBlock(activeCount: sessions.count, showActive: { composing = false }, openSchedules: openSchedules)
                    .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
            }
        }
        .animation(.smooth(duration: 0.3), value: active)
        .onChange(of: sessions.isEmpty) { _, empty in
            if empty { composing = false }
        }
    }
}

struct StartBlock: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var groups: GroupStore
    @AppStorage("duration") private var minutes = 30
    @State private var editing: SiteGroup?
    let activeCount: Int
    let showActive: () -> Void
    let openSchedules: () -> Void

    /// The websites of every chosen group, without repeats.
    private var sites: [String] {
        var seen = Set<String>()
        return groups.selected.flatMap(\.sites).filter { seen.insert($0).inserted }
    }
    private var names: String { groups.selected.map(\.name).formatted(.list(type: .and)) }
    private var action: String {
        switch groups.selected.count {
        case 0: "Choose websites to block"
        case 1, 2: "Block \(names) for \(durationText(minutes))"
        default: "Block \(groups.selected.count) groups for \(durationText(minutes))"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if activeCount > 0 {
                Button(action: showActive) {
                    Label("Active blocks (\(activeCount))", systemImage: "chevron.left")
                }.buttonStyle(LinkAction())
            }
            Text(activeCount > 0 ? "Block more websites" : "Start a block").pageTitle()
            VStack(alignment: .leading, spacing: 20) {
                websites
                Divider().overlay(Palette.line)
                duration
            }.card()
            VStack(spacing: 12) {
                Button {
                    // One block covers every chosen group, named after them.
                    let command = Command.start(id: UUID(), name: String(names.prefix(80)), sites: sites, minutes: minutes)
                    Task { if await model.send(command) { showActive() } }
                } label: {
                    Text(action).lineLimit(1).minimumScaleFactor(0.85)
                        .contentTransition(.numericText()).animation(.snappy(duration: 0.2), value: action)
                }
                .buttonStyle(PrimaryAction(fullWidth: true))
                .disabled(sites.isEmpty || model.working)
                Text("A block can't be ended early.").font(.caption).foregroundStyle(.secondary)
            }
            if activeCount == 0, let schedules = model.state?.schedules {
                NextSchedule(schedules: schedules, open: openSchedules)
            }
        }
        .sheet(item: $editing) { GroupEditor(group: $0) }
    }

    private var websites: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Websites").sectionLabel()
            Flow(spacing: 8) {
                ForEach(groups.groups) { group in
                    Button(group.name) { groups.toggle(group) }
                        .buttonStyle(Chip(selected: groups.selection.contains(group.id)))
                        .accessibilityAddTraits(groups.selection.contains(group.id) ? .isSelected : [])
                        .contextMenu {
                            Button("Edit…") { editing = group }
                            Button("Delete", role: .destructive) { groups.remove(group) }
                        }
                }
                Button { editing = SiteGroup(name: "", sites: []) } label: {
                    Image(systemName: "plus").font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(Chip(selected: false, symbol: true))
                .help("New group").accessibilityLabel("New group")
            }
            .animation(.snappy(duration: 0.2), value: groups.selection)
            if groups.selected.isEmpty {
                Text(groups.groups.isEmpty ? "Add a group of websites with the plus button." : "Choose one or more groups.")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(sites.joined(separator: ", "))
                        .font(.callout).foregroundStyle(.secondary).lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let only = groups.selected.first, groups.selected.count == 1 {
                        Button("Edit") { editing = only }.buttonStyle(LinkAction())
                            .accessibilityLabel("Edit \(only.name)")
                    } else {
                        // With several groups chosen, Edit asks which one.
                        Menu("Edit") {
                            ForEach(groups.selected) { group in
                                Button("\(group.name)…") { editing = group }
                            }
                        }
                        .menuStyle(.borderlessButton).fixedSize().font(.system(size: 13, weight: .medium))
                        .padding(.trailing, -5) // The menu's own inset, so its arrow ends at the card's text edge.
                    }
                }
            }
        }
    }

    private var duration: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Duration").sectionLabel()
                Spacer()
                TimelineView(.everyMinute) { context in
                    let end = context.date.addingTimeInterval(Double(minutes) * 60)
                    let sameDay = localCalendar().isDate(context.date, inSameDayAs: end)
                    Text(sameDay ? "Ends at \(clock(end))" : "Ends \(dayAndTime(end, from: context.date))")
                        .font(.callout).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            DurationReadout(minutes: minutes)
            DurationSlider(minutes: $minutes)
        }
    }
}

struct Chip: ButtonStyle {
    let selected: Bool
    var symbol = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, symbol ? 0 : 14).frame(width: symbol ? 30 : nil, height: 30)
            .foregroundStyle(selected ? Palette.onAccent : Palette.ink)
            // A circular capsule, so the fill and the border follow exactly the same outline.
            .background(selected ? Palette.accent : Palette.field, in: Capsule(style: .circular))
            .overlay(Capsule(style: .circular).strokeBorder(selected ? Palette.accent : Palette.line))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Capsule(style: .circular))
    }
}

/// A quiet pointer to the next scheduled block.
struct NextSchedule: View {
    let schedules: [Schedule]
    let open: () -> Void

    var body: some View {
        TimelineView(.everyMinute) { context in
            let upcoming = schedules.compactMap { schedule in
                schedule.nextStart(after: context.date, calendar: localCalendar()).map { (schedule, $0) }
            }.min { $0.1 < $1.1 }
            if let (schedule, start) = upcoming {
                Button(action: open) {
                    HStack(spacing: 8) {
                        Image(systemName: "calendar").foregroundStyle(.secondary)
                        Text("Next schedule").foregroundStyle(.secondary)
                        Text("\(schedule.name), \(dayAndTime(start, from: context.date))").monospacedDigit().lineLimit(1)
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .font(.callout).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct ActiveBlocks: View {
    @EnvironmentObject private var model: AppModel
    let sessions: [Session]
    let compose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Blocking now").pageTitle()
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(spacing: 0) {
                    ForEach(Array(sessions.enumerated()), id: \.element.id) { index, session in
                        if index > 0 { Divider().overlay(Palette.line).padding(.leading, 54) }
                        SessionRow(session: session, now: context.date)
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 4)
                .frame(maxWidth: .infinity)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            VStack(spacing: 12) {
                Button("Block more websites", action: compose).buttonStyle(SecondaryAction(fullWidth: true))
                Text("A block can't be ended early.").font(.caption).foregroundStyle(.secondary)
            }
        }
        // The helper is polled every few seconds. Ask again the moment the next block is due to end.
        .task(id: sessions.first?.expiry) {
            guard let expiry = sessions.first?.expiry else { return }
            try? await Task.sleep(for: .seconds(max(0, expiry.timeIntervalSinceNow) + 0.3))
            if !Task.isCancelled { await model.refresh() }
        }
    }
}

struct SessionRow: View {
    let session: Session
    let now: Date

    private var remaining: TimeInterval { max(0, session.expiry.timeIntervalSince(now)) }
    private var fraction: Double {
        let length = session.expiry.timeIntervalSince(session.start)
        return length > 0 ? min(1, remaining / length) : 0
    }
    private var remainingText: String {
        let seconds = Int(remaining.rounded(.up))
        if seconds < 60 { return "\(seconds) s left" }
        // Round up, so the last minute reads "1 min left" until seconds take over.
        let minutes = (seconds + 59) / 60
        return minutes < 60 ? "\(minutes) min left" : "\(minutes / 60) h \(minutes % 60) min left"
    }
    private var until: String {
        localCalendar().isDate(now, inSameDayAs: session.expiry) ? "Until \(clock(session.expiry))"
            : "Until \(dayAndTime(session.expiry, from: now))"
    }

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().stroke(Palette.line, lineWidth: 4)
                Circle().trim(from: 0, to: fraction)
                    .stroke(Palette.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 1), value: fraction)
                Image(systemName: "lock.fill").font(.system(size: 12)).foregroundStyle(Palette.accent)
            }
            .frame(width: 40, height: 40).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(session.name == "Block Now" ? "Block" : session.name).rowTitle().lineLimit(1)
                Text(mainSites(session.sites).joined(separator: ", "))
                    .font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 4) {
                Text(remainingText).rowTitle().monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.snappy(duration: 0.25), value: remainingText)
                Text(until).font(.callout).monospacedDigit().foregroundStyle(.secondary)
            }
            .fixedSize()
        }
        .padding(.vertical, 14)
        .help(session.sites.joined(separator: ", "))
        .accessibilityElement(children: .combine)
    }
}
