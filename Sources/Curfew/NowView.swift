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
                ActiveBlocks(sessions: sessions, schedules: model.state?.schedules ?? []) { composing = true }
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
    /// A website being typed. It is blocked with the rest even before Return adds it.
    @State private var typing = ""
    /// Why the field's text was refused, shown while the field still holds that text.
    @State private var problem: (text: String, message: String)?
    @FocusState private var fieldFocused: Bool
    /// The group or typed website the arrow keys are on.
    @State private var currentChoice: Choice?
    let activeCount: Int
    let showActive: () -> Void
    let openSchedules: () -> Void

    /// What pressing Block would block, including the websites still in the field.
    private var sites: [String] {
        let listed = groups.websites
        return listed + splitSites(typing).names.filter { !listed.contains($0) }
    }
    /// The chosen websites are already shown above, so the button names only the duration.
    private var action: String {
        sites.isEmpty ? "Choose websites to block" : "Block for \(durationText(minutes))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if activeCount > 0 {
                Button(action: showActive) {
                    Label("Active blocks (\(activeCount))", systemImage: "chevron.left")
                }.buttonStyle(LinkAction()).keyboardShortcut(.cancelAction)
            }
            Text(activeCount > 0 ? "Block more websites" : "Block websites").pageTitle()
            VStack(alignment: .leading, spacing: 20) {
                websites
                Divider().overlay(Palette.line)
                duration
            }.card()
            Button(action: block) {
                Text(action).lineLimit(1).minimumScaleFactor(0.85)
                    .contentTransition(.numericText()).animation(.snappy(duration: 0.2), value: action)
            }
            .buttonStyle(PrimaryAction(fullWidth: true))
            .disabled(!canBlock)
            if activeCount == 0, let schedules = model.state?.schedules {
                NextSchedule(schedules: schedules, open: openSchedules)
            }
        }
    }

    private var canBlock: Bool { !sites.isEmpty && !model.working }

    private func block() {
        guard canBlock else { return }
        // A website still in the field is added first, so it is part of the block and of its name.
        guard addTyped() else { return }
        // One block covers every chosen group and website, named after them.
        let command = Command.start(id: UUID(), name: String(groups.blockName.prefix(80)),
                                    sites: groups.websites, minutes: minutes)
        Task { if await model.send(command) { showActive() } }
    }

    /// A chip the keyboard can reach: a group, or a website in the list.
    enum Choice: Hashable {
        case group(UUID)
        case site(String)
    }

    /// The groups, then the websites.
    private var choices: [Choice] { groups.groups.map { .group($0.id) } + groups.websites.map { .site($0) } }

    /// Groups are chosen here and changed in the Groups tab. Choosing one adds the websites it is
    /// missing to the list below, where every website can be removed, whether it came from a group or
    /// was typed. A group shows as chosen while all of its websites are in the list.
    /// The chips take one Tab stop: the arrow keys move between them, Space chooses a group,
    /// Delete removes a website and Return starts the block.
    private var websites: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Websites").sectionLabel()
            if !groups.groups.isEmpty || !groups.websites.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    if !groups.groups.isEmpty {
                        Flow(spacing: 8) {
                            ForEach(groups.groups) { group in
                                let chosen = groups.isChosen(group)
                                Button(group.name) { groups.toggle(group) }
                                    .buttonStyle(Chip(selected: chosen))
                                    .focusRing(currentChoice == .group(group.id), Capsule(style: .circular))
                                    .accessibilityAddTraits(chosen ? .isSelected : [])
                            }
                        }
                    }
                    if !groups.websites.isEmpty {
                        Flow(spacing: 8) {
                            ForEach(groups.websites, id: \.self) { site in
                                SiteChip(site: site) { groups.remove(website: site) }
                                    .focusRing(currentChoice == .site(site), Capsule(style: .circular))
                            }
                        }
                    }
                }
                .choiceGroup(choices, current: $currentChoice, activate: { choice in
                    if case .group(let id) = choice, let group = groups.groups.first(where: { $0.id == id }) { groups.toggle(group) }
                }, remove: { choice in
                    if case .site(let name) = choice { groups.remove(website: name) }
                }, submit: block)
            }
            VStack(alignment: .leading, spacing: 6) {
                TextField("Add website", text: $typing, prompt: Text("Add website").foregroundColor(Palette.ink.opacity(0.4)))
                    .textFieldStyle(.plain).focused($fieldFocused)
                    // The page opens ready to type a website, rather than on the chips above the field.
                    .onAppear { DispatchQueue.main.async { fieldFocused = true } }
                    .padding(.horizontal, 10).frame(height: 32).field()
                    .onSubmit { if addTyped() { fieldFocused = true } }
                    // A comma ends a website, as in the schedule editor.
                    .onChange(of: typing) { _, text in if text.contains(",") { addTyped() } }
                if let problem, problem.text == typing {
                    Text(problem.message).font(.caption).foregroundStyle(.red)
                }
            }
        }
        .animation(.snappy(duration: 0.2), value: groups.websites)
    }

    /// Adds the websites in the field. Text that isn't a website stays there with an explanation,
    /// and the answer is false.
    @discardableResult
    private func addTyped() -> Bool {
        let typed = splitSites(typing)
        groups.add(websites: typed.names)
        typing = typed.rejected.joined(separator: " ")
        guard let first = typed.rejected.first else {
            problem = nil
            return true
        }
        problem = (typing, "“\(first.prefix(60))” isn’t a website. Enter a name such as reddit.com.")
        return false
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
            // Return on the slider starts the block, so the whole form can be filled in from the keyboard.
            DurationSlider(minutes: $minutes, submit: block)
        }
    }
}

struct Chip: ButtonStyle {
    let selected: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, 14).frame(height: 30)
            .foregroundStyle(selected ? Palette.onAccent : Palette.ink)
            // A circular capsule, so the fill and the border follow exactly the same outline.
            .background(selected ? Palette.accent : Palette.field, in: Capsule(style: .circular))
            .overlay(Capsule(style: .circular).strokeBorder(selected ? Palette.accent : Palette.line))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Capsule(style: .circular))
    }
}

/// A website in Block now. It is always part of the block, so it has no off state, only a button
/// that removes it, whether it was typed or came with a group.
struct SiteChip: View {
    let site: String
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Text(site).lineLimit(1).truncationMode(.middle)
            Button(action: remove) {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                    .frame(width: 16, height: 16).contentShape(Circle())
            }
            .buttonStyle(.plain).foregroundStyle(.secondary)
            .help("Remove \(site)").accessibilityLabel("Remove \(site)")
        }
        .font(.system(size: 13, weight: .medium))
        .padding(.leading, 12).padding(.trailing, 7).frame(height: 30)
        .foregroundStyle(Palette.ink)
        .background(Palette.wash, in: Capsule(style: .circular))
        .overlay(Capsule(style: .circular).strokeBorder(Palette.accent.opacity(0.35)))
        .accessibilityElement(children: .contain)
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

/// Blocking now: the running blocks, and below them the blocks schedules start within the hour.
struct ActiveBlocks: View {
    @EnvironmentObject private var model: AppModel
    let sessions: [Session]
    var schedules: [Schedule] = []
    let compose: () -> Void
    /// The block whose sheet is open.
    @State private var editing: Session?
    /// The row the arrow keys are on.
    @State private var current: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Blocking now").pageTitle()
            Button(action: compose) { Label("Add block", systemImage: "plus") }
                .buttonStyle(PrimaryAction(fullWidth: true))
                // Return opens the block the arrow keys are on, and otherwise presses Add block.
                .keyboardShortcut(current == nil ? .defaultAction : nil)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let soon = blocksStartingSoon(schedules, at: context.date)
                VStack(alignment: .leading, spacing: 20) {
                    list {
                        ForEach(Array(sessions.enumerated()), id: \.element.id) { index, session in
                            if index > 0 { divider }
                            SessionRow(session: session, now: context.date, current: current == session.id) { editing = session }
                        }
                    }
                    // Tab to the list, choose a block with the arrow keys and press Return or Space to open it.
                    .choiceGroup(sessions.map(\.id), current: $current, activate: open, submit: { current.map(open) })
                    // Only to look at: a block that hasn't started can't be opened, and its schedule is changed in Schedules.
                    if !soon.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Blocking soon").sectionLabel().foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
                            list {
                                ForEach(Array(soon.enumerated()), id: \.element.id) { index, block in
                                    if index > 0 { divider }
                                    UpcomingRow(block: block, now: context.date)
                                }
                            }
                        }
                        .transition(.opacity)
                    }
                }
                // Blocks come and go from Blocking soon with the same motion as from Blocking now.
                .animation(.smooth(duration: 0.3), value: soon.map(\.id))
            }
        }
        .sheet(item: $editing) { BlockEditor(session: $0) }
        // A block that ends takes its sheet with it.
        .onChange(of: sessions.map(\.id)) { _, ids in
            if let editing, !ids.contains(editing.id) { self.editing = nil }
        }
        // The helper is polled every few seconds. Ask again the moment the next block is due to end, or a
        // schedule is due to start one, so a block that starts shows in Blocking now as it leaves Blocking soon.
        .task(id: nextChange) {
            guard let nextChange else { return }
            try? await Task.sleep(for: .seconds(max(0, nextChange.timeIntervalSinceNow) + 0.3))
            if !Task.isCancelled { await model.refresh() }
        }
    }

    /// When the next block ends or the next scheduled one starts.
    private var nextChange: Date? {
        let now = Date()
        return (sessions.map(\.expiry) + schedules.compactMap { $0.nextStart(after: now, calendar: localCalendar()) }).min()
    }

    private func list(@ViewBuilder rows: () -> some View) -> some View {
        VStack(spacing: 0, content: rows)
            .frame(maxWidth: .infinity)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var divider: some View { Divider().overlay(Palette.line).padding(.leading, 70).padding(.trailing, 16) }

    private func open(_ id: UUID) { editing = sessions.first { $0.id == id } }
}

/// How far ahead Blocking soon looks.
let soonHorizon: TimeInterval = 3600

/// The next block of a schedule.
struct UpcomingBlock: Identifiable, Equatable {
    let schedule: Schedule
    let start: Date
    var id: UUID { schedule.id }
}

/// The blocks that schedules start within the hour after `now`, soonest first. A paused schedule starts none.
func blocksStartingSoon(_ schedules: [Schedule], at now: Date, calendar: Calendar = localCalendar()) -> [UpcomingBlock] {
    schedules
        .compactMap { schedule in schedule.nextStart(after: now, calendar: calendar).map { UpcomingBlock(schedule: schedule, start: $0) } }
        .filter { $0.start.timeIntervalSince(now) <= soonHorizon }
        .sorted { ($0.start, $0.schedule.name) < ($1.start, $1.schedule.name) }
}

/// A block a schedule starts within the hour: how soon, and the hours the schedule blocks. It is laid
/// out like a running block, with an empty ring, and takes no clicks.
struct UpcomingRow: View {
    let block: UpcomingBlock
    let now: Date

    /// Rounded up, as the time left of a block is, so the last minute reads "In 1 min" until seconds take over.
    private var startsIn: String {
        let seconds = Int(max(0, block.start.timeIntervalSince(now)).rounded(.up))
        return seconds < 60 ? "In \(seconds) s" : "In \((seconds + 59) / 60) min"
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                Circle().stroke(Palette.line, lineWidth: 4)
                Image(systemName: "clock").font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
            }
            .frame(width: 40, height: 40)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(block.schedule.name).rowTitle().lineLimit(1)
                SiteSummary(sites: block.schedule.sites, linked: false)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 4) {
                Text(startsIn).rowTitle().monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.snappy(duration: 0.25), value: startsIn)
                Text(windowLabel(block.schedule)).font(.callout).monospacedDigit().foregroundStyle(.secondary)
            }
            .fixedSize()
        }
        .padding(16)
        .help(block.schedule.sites.joined(separator: ", "))
        .accessibilityElement(children: .combine)
    }
}

/// A running block. A click opens it, to add websites or make it longer.
struct SessionRow: View {
    let session: Session
    let now: Date
    /// Ringed while the arrow keys are on this row.
    var current = false
    var open: () -> Void = {}
    @State private var hovering = false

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
        Button(action: open) {
            HStack(alignment: .top, spacing: 14) {
                ZStack {
                    Circle().stroke(Palette.line, lineWidth: 4)
                    Circle().trim(from: 0, to: fraction)
                        .stroke(Palette.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 1), value: fraction)
                    Image(systemName: "lock.fill").font(.system(size: 12)).foregroundStyle(Palette.accent)
                }
                .frame(width: 40, height: 40)
                // The ring moves as one piece when the rows above it change. Without the group, the arc's
                // one-second animation would also carry its move, and it would trail behind the rest.
                .geometryGroup()
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(session.name == "Block Now" ? "Block" : session.name).rowTitle().lineLimit(1)
                    SiteSummary(sites: mainSites(session.sites))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 12) {
                    VStack(alignment: .trailing, spacing: 4) {
                        Text(remainingText).rowTitle().monospacedDigit()
                            .contentTransition(.numericText(countsDown: true))
                            .animation(.snappy(duration: 0.25), value: remainingText)
                        Text(until).font(.callout).monospacedDigit().foregroundStyle(.secondary)
                    }
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 40)
                .fixedSize()
            }
            .padding(16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Add websites or make the block longer")
        .focusRing(current, RoundedRectangle(cornerRadius: 10, style: .continuous), inside: true)
        .background(hovering ? Palette.ink.opacity(0.04) : .clear)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

/// The websites of a block on one line. Those that don't fit are counted at the end, as in
/// "reddit.com, x.com and 8 more". The block's sheet lists every one.
struct SiteSummary: View {
    let sites: [String]
    /// The count is coloured like a link where a click on the row opens the block.
    var linked = true

    var body: some View {
        Group {
            if sites.count < 2 {
                Text(sites.joined(separator: ", ")).lineLimit(1)
            } else {
                // The longest line that fits: every website, then one fewer and a count of the rest.
                ViewThatFits(in: .horizontal) {
                    ForEach(0..<sites.count - 1, id: \.self) { hidden in
                        line(hiding: hidden).fixedSize()
                    }
                    // When not even the first website fits beside the count, its name is shortened.
                    HStack(spacing: 0) {
                        Text(sites[0]).lineLimit(1).truncationMode(.middle)
                        Text(" \(more(sites.count - 1))").fixedSize()
                    }
                }
            }
        }
        .font(.callout).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityLabel(sites.joined(separator: ", "))
    }

    private func line(hiding hidden: Int) -> Text {
        let shown = Text(sites.dropLast(hidden).joined(separator: ", "))
        return hidden == 0 ? shown : Text("\(shown) \(more(hidden))")
    }

    /// Coloured like a link where a click on the row opens the block with every website.
    private func more(_ count: Int) -> Text {
        let text = Text("and \(count) more")
        return linked ? text.foregroundStyle(Palette.accent) : text
    }
}
