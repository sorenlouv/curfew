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

struct ActiveBlocks: View {
    @EnvironmentObject private var model: AppModel
    let sessions: [Session]
    let compose: () -> Void
    /// The blocks whose rows show every website.
    @State private var expanded: Set<UUID> = []
    /// The blocks whose websites don't all fit on their line, and those expanded, in the order shown.
    @State private var expandable: [UUID] = []
    /// The row the arrow keys are on.
    @State private var current: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Blocking now").pageTitle()
            Button(action: compose) { Label("Block more websites", systemImage: "plus") }
                .buttonStyle(PrimaryAction(fullWidth: true)).keyboardShortcut(.defaultAction)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(spacing: 0) {
                    ForEach(Array(sessions.enumerated()), id: \.element.id) { index, session in
                        if index > 0 { Divider().overlay(Palette.line).padding(.leading, 70).padding(.trailing, 16) }
                        SessionRow(session: session, now: context.date, expanded: expanded.contains(session.id),
                                   current: current == session.id) { toggle(session.id) }
                    }
                }
                .frame(maxWidth: .infinity)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .onPreferenceChange(ExpandableRows.self) { expandable = $0 }
                // Tab to the list, choose a block with the arrow keys and press Space to show all its websites.
                .choiceGroup(expandable, current: $current, activate: toggle, submit: compose)
            }
        }
        // The helper is polled every few seconds. Ask again the moment the next block is due to end.
        .task(id: sessions.first?.expiry) {
            guard let expiry = sessions.first?.expiry else { return }
            try? await Task.sleep(for: .seconds(max(0, expiry.timeIntervalSinceNow) + 0.3))
            if !Task.isCancelled { await model.refresh() }
        }
    }

    private func toggle(_ id: UUID) {
        withAnimation(.snappy(duration: 0.25)) {
            if expanded.remove(id) == nil { expanded.insert(id) }
        }
    }
}

/// The blocks whose rows can show more websites than they do, or fewer.
private struct ExpandableRows: PreferenceKey {
    static let defaultValue: [UUID] = []
    static func reduce(value: inout [UUID], nextValue: () -> [UUID]) { value += nextValue() }
}

struct SessionRow: View {
    let session: Session
    let now: Date
    /// Every website shows, over as many lines as it takes.
    var expanded = false
    /// Ringed while the arrow keys are on this row.
    var current = false
    var toggle: () -> Void = {}
    /// How many websites don't fit on the row's one line.
    @State private var hidden = 0
    @State private var hovering = false

    /// A click shows the websites that don't fit, and a second click hides them again.
    private var expandable: Bool { expanded || hidden > 0 }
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
        Button { if expandable { toggle() } } label: {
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
                // The ring moves as one piece when a row above it expands. Without the group, the arc's
                // one-second animation would also carry its move, and it would trail behind the rest.
                .geometryGroup()
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(session.name == "Block Now" ? "Block" : session.name).rowTitle().lineLimit(1)
                    SiteSummary(sites: mainSites(session.sites), expanded: expanded)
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
            .padding(16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(expandable)
        .accessibilityRemoveTraits(expandable ? [] : .isButton)
        // While the row is expanded the summary counts nothing, so the count from before is kept.
        .onPreferenceChange(HiddenSites.self) { count in if !expanded { hidden = count } }
        .preference(key: ExpandableRows.self, value: expandable ? [session.id] : [])
        .focusRing(current, RoundedRectangle(cornerRadius: 10, style: .continuous), inside: true)
        .background(hovering && expandable ? Palette.ink.opacity(0.04) : .clear)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

/// The websites of a block on one line. Those that don't fit are counted at the end, as in
/// "reddit.com, x.com and 8 more". Expanded, every website shows, over as many lines as it takes.
struct SiteSummary: View {
    let sites: [String]
    var expanded = false

    var body: some View {
        Group {
            if expanded || sites.count < 2 {
                Text(sites.joined(separator: ", ")).lineLimit(expanded ? nil : 1)
            } else {
                // The longest line that fits: every website, then one fewer and a count of the rest.
                ViewThatFits(in: .horizontal) {
                    ForEach(0..<sites.count - 1, id: \.self) { hidden in
                        line(hiding: hidden).fixedSize().preference(key: HiddenSites.self, value: hidden)
                    }
                    // When not even the first website fits beside the count, its name is shortened.
                    HStack(spacing: 0) {
                        Text(sites[0]).lineLimit(1).truncationMode(.middle)
                        Text(" \(more(sites.count - 1))").fixedSize()
                    }
                    .preference(key: HiddenSites.self, value: sites.count - 1)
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

    /// Coloured like a link, since a click on the row shows the rest.
    private func more(_ count: Int) -> Text { Text("and \(count) more").foregroundStyle(Palette.accent) }
}

/// How many websites a summary leaves out.
private struct HiddenSites: PreferenceKey {
    static let defaultValue = 0
    static func reduce(value: inout Int, nextValue: () -> Int) { value += nextValue() }
}
