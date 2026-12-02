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
        let chosen = groups.chosenSites
        return chosen + splitSites(typing).names.filter { !chosen.contains($0) }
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
                                    sites: groups.chosenSites, minutes: minutes)
        Task { if await model.send(command) { showActive() } }
    }

    /// A chip the keyboard can reach: a group, or a typed website.
    enum Choice: Hashable {
        case group(UUID)
        case site(String)
    }

    /// The groups, then the typed websites. A chosen group's websites can't be changed here, so the
    /// keyboard passes them by.
    private var choices: [Choice] { groups.groups.map { .group($0.id) } + groups.websites.map { .site($0) } }

    /// Groups are chosen here and changed in the Groups tab. Below them is every website the block
    /// covers: the chosen groups' websites, read-only, then the typed ones, which can be removed.
    /// The chips take one Tab stop: the arrow keys move between them, Space chooses a group,
    /// Delete removes a typed website and Return starts the block.
    private var websites: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Websites").sectionLabel()
            if !groups.groups.isEmpty || !groups.shownSites.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    if !groups.groups.isEmpty {
                        Flow(spacing: 8) {
                            ForEach(groups.groups) { group in
                                Button(group.name) { groups.toggle(group) }
                                    .buttonStyle(Chip(selected: groups.selection.contains(group.id)))
                                    .focusRing(currentChoice == .group(group.id), Capsule(style: .circular))
                                    .accessibilityAddTraits(groups.selection.contains(group.id) ? .isSelected : [])
                            }
                        }
                    }
                    if !groups.shownSites.isEmpty {
                        Flow(spacing: 8) {
                            ForEach(groups.shownSites) { site in
                                SiteChip(site: site.name, remove: site.typed ? { groups.remove(website: site.name) } : nil)
                                    .focusRing(currentChoice == .site(site.name), Capsule(style: .circular))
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
        .animation(.snappy(duration: 0.2), value: groups.selection)
        .animation(.snappy(duration: 0.2), value: groups.shownSites)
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

/// A website in Block now. It is always part of the block, so it has no off state. A typed website
/// has a button that removes it. A chosen group's website has none: it goes when the group is deselected.
struct SiteChip: View {
    let site: String
    var remove: (() -> Void)?

    var body: some View {
        HStack(spacing: 6) {
            Text(site).lineLimit(1).truncationMode(.middle)
            if let remove {
                Button(action: remove) {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                        .frame(width: 16, height: 16).contentShape(Circle())
                }
                .buttonStyle(.plain).foregroundStyle(.secondary)
                .help("Remove \(site)").accessibilityLabel("Remove \(site)")
            }
        }
        .font(.system(size: 13, weight: .medium))
        .padding(.leading, 12).padding(.trailing, remove == nil ? 12 : 7).frame(height: 30)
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
            Button("Block more websites", action: compose).buttonStyle(SecondaryAction(fullWidth: true))
                .keyboardShortcut(.defaultAction)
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
