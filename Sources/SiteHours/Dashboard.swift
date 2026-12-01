import Blocking
import SwiftUI

enum AppSection: String, CaseIterable {
    case block = "Block now"
    case schedules = "Schedules"
}

struct Dashboard: View {
    @EnvironmentObject private var model: AppModel
    @State private var section = AppSection.block
    @State private var composing = false
    @State private var preset = WebsitePreset.news
    @State private var customSites = ""
    @State private var durationStop = 2.0

    var body: some View {
        VStack(spacing: 0) {
            if let warning = model.warning {
                HStack(alignment: .firstTextBaseline) {
                    Image(systemName: "exclamationmark.triangle")
                    Text(warning).font(.callout).textSelection(.enabled)
                    Spacer()
                    Button("Retry") { Task { await model.refresh() } }
                }
                .padding().background(.orange.opacity(0.13))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    switch section {
                    case .block:
                        if let sessions = model.state?.sessions, !sessions.isEmpty, !composing {
                            ActiveBlocks(sessions: sessions) { composing = true }
                        } else {
                            QuickBlock(preset: $preset, customSites: $customSites, stop: $durationStop) {
                                composing = false
                            }
                        }
                        if composing, let sessions = model.state?.sessions, !sessions.isEmpty {
                            Button { composing = false } label: {
                                Label("View active blocks (\(sessions.count))", systemImage: "lock")
                            }.buttonStyle(.link)
                        } else if let schedules = model.state?.schedules {
                            UpcomingSchedule(schedules: schedules) { section = .schedules }
                        }
                    case .schedules:
                        SchedulesView()
                    }
                }
                .padding(32)
                .frame(maxWidth: 820, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
        }
        .background(Palette.paper)
        .foregroundStyle(Palette.ink)
        .tint(Palette.accent)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                HStack(spacing: 8) {
                    SymbolTile(symbol: "hourglass", size: 26)
                    Text("Site Hours").font(.headline)
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Picker("Section", selection: $section) {
                    ForEach(AppSection.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.labelsHidden().pickerStyle(.segmented).fixedSize()
            }
        }
        .toolbarBackground(Palette.paper, for: .windowToolbar)
        .frame(minWidth: 610, minHeight: 470)
        .task {
            while !Task.isCancelled {
                await model.refresh()
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }
}

enum Palette {
    private static func adaptive(_ light: Int, _ dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(rgb >> 16) / 255,
                           green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }

    static let paper = adaptive(0xFCFCF8, 0x1B201F)
    static let ink = adaptive(0x20352E, 0xE9EFE9)
    static let accent = adaptive(0x176049, 0x98DBC0)
    static let onAccent = adaptive(0xFFFFFF, 0x112C23)
    static let wash = adaptive(0xEAF2E8, 0x27382F)
    static let surface = adaptive(0xF3F4EF, 0x272D29)
}

struct PrimaryAction: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline).padding(.horizontal, 16).padding(.vertical, 10)
            .foregroundStyle(Palette.onAccent)
            .background(Palette.accent, in: RoundedRectangle(cornerRadius: 9))
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
    }
}

struct SymbolTile: View {
    let symbol: String
    var size: CGFloat = 34
    var body: some View {
        Image(systemName: symbol).foregroundStyle(Palette.accent)
            .frame(width: size, height: size)
            .background(Palette.wash, in: RoundedRectangle(cornerRadius: size / 3.5))
            .accessibilityHidden(true)
    }
}

struct ScreenTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 34, weight: .semibold)).tracking(-1.3)
            .accessibilityAddTraits(.isHeader)
    }
}

struct WebsiteEditor: View {
    @Binding var text: String
    var body: some View {
        TextEditor(text: $text)
            .font(.body.monospaced()).scrollContentBackground(.hidden).padding(5)
            .frame(height: 74).background(.background, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary))
            .accessibilityLabel("Websites, separated by commas, spaces or new lines")
    }
}

struct UpcomingSchedule: View {
    let schedules: [Schedule]
    let open: () -> Void
    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = context.date
            if let (schedule, start) = schedules.compactMap({ schedule in
                schedule.nextStart(after: now, calendar: localCalendar()).map { (schedule, $0) }
            }).min(by: { $0.1 < $1.1 }) {
                VStack(spacing: 14) {
                    Divider()
                    Button(action: open) {
                        HStack(spacing: 12) {
                            SymbolTile(symbol: "calendar")
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Up next").font(.caption).foregroundStyle(.secondary)
                                Text(schedule.name).font(.headline)
                            }
                            Spacer()
                            Text(relativeTime(start, from: now)).monospacedDigit()
                            Image(systemName: "chevron.right").foregroundStyle(.secondary)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }
    }
}

func relativeTime(_ date: Date, from now: Date = Date()) -> String {
    let calendar = localCalendar()
    let time = date.formatted(date: .omitted, time: .shortened)
    if calendar.isDate(now, inSameDayAs: date) { return "Today at \(time)" }
    if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
       calendar.isDate(tomorrow, inSameDayAs: date) { return "Tomorrow at \(time)" }
    return date.formatted(date: .abbreviated, time: .shortened)
}

struct ActiveBlocks: View {
    let sessions: [Session]
    let compose: () -> Void
    var body: some View {
        HStack {
            ScreenTitle("Active blocks")
            Spacer()
            Button("Start another block", action: compose).buttonStyle(PrimaryAction())
        }
        ForEach(sessions.sorted { $0.expiry < $1.expiry }) { session in
            HStack(alignment: .top, spacing: 12) {
                SymbolTile(symbol: "lock")
                VStack(alignment: .leading, spacing: 8) {
                    Text(title(session)).font(.headline)
                    DisclosureGroup("\(session.sites.count) blocked hostnames") {
                        Text(session.sites.joined(separator: ", ")).font(.callout).textSelection(.enabled)
                    }.fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text("Until").font(.caption).foregroundStyle(.secondary)
                    Text(relativeTime(session.expiry)).monospacedDigit()
                }
            }.padding(16).background(Palette.surface, in: RoundedRectangle(cornerRadius: 14))
        }
    }

    private func title(_ session: Session) -> String {
        guard session.scheduleID == nil else { return session.name }
        if session.sites == Sites.expanded(Sites.news) { return "News" }
        if session.sites == Sites.expanded(Sites.social) { return "Social" }
        return session.name == "Block Now" ? "Custom block" : session.name
    }
}
