import Blocking
import SwiftUI

// One spacing scale is used throughout: 4, 8, 12, 16, 20 and 24 points.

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
    static let wash = adaptive(0xE6F0E4, 0x27382F)
    static let surface = adaptive(0xF2F4EE, 0x252B28)
    static let field = adaptive(0xFFFFFF, 0x1B201F)
    static let raised = adaptive(0xFFFFFF, 0x3B4540)
    static let line = adaptive(0xDADFD6, 0x3B4540)
}

extension View {
    func pageTitle() -> some View {
        font(.system(size: 22, weight: .semibold)).accessibilityAddTraits(.isHeader)
    }

    func sectionLabel() -> some View {
        font(.system(size: 13, weight: .semibold))
    }

    func rowTitle() -> some View {
        font(.system(size: 15, weight: .semibold))
    }

    func card(padding: CGFloat = 20) -> some View {
        self.padding(padding).frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    /// The shared look of text fields and editors.
    func field() -> some View {
        background(Palette.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.line))
    }
}

/// The single call to action of a page or sheet. Its shortcut shows while ⌘ is held: at the trailing
/// edge of a wide button, and in place of the label of a narrow one.
struct PrimaryAction: ButtonStyle {
    var fullWidth = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .shortcutHint(inPlace: !fullWidth)
            .font(.system(size: fullWidth ? 15 : 13, weight: .semibold))
            .padding(.horizontal, 16).frame(height: fullWidth ? 44 : 32)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .shortcutHint(atTrailingEdge: fullWidth)
            .foregroundStyle(Palette.onAccent)
            .background(Palette.accent, in: RoundedRectangle(cornerRadius: fullWidth ? 12 : 8, style: .continuous))
            .opacity(enabled ? (configuration.isPressed ? 0.85 : 1) : 0.4)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
            .contentShape(Rectangle())
    }
}

struct SecondaryAction: ButtonStyle {
    var fullWidth = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .shortcutHint(inPlace: !fullWidth)
            .font(.system(size: fullWidth ? 15 : 13, weight: .medium))
            .padding(.horizontal, 16).frame(height: fullWidth ? 44 : 32)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .shortcutHint(atTrailingEdge: fullWidth)
            .foregroundStyle(Palette.ink)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: fullWidth ? 12 : 8, style: .continuous))
            .opacity(enabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
            .contentShape(Rectangle())
    }
}

/// A quiet text button for secondary actions such as Edit.
struct LinkAction: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Palette.accent)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Rectangle())
    }
}

/// Lays children out in rows and wraps them when a row is full.
struct Flow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(proposal.width ?? .infinity, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, point) in zip(subviews, arrange(bounds.width, subviews).points) {
            view.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
        }
    }

    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += row + spacing
                row = 0
            }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            row = max(row, size.height)
            widest = max(widest, x - spacing)
        }
        return (points, CGSize(width: widest, height: y + row))
    }
}

// MARK: - Wording

let orderedDays = [2, 3, 4, 5, 6, 7, 1]
let workdays = Set(2...6)

func dayName(_ day: Int) -> String { Calendar.current.shortWeekdaySymbols[day - 1] }

func daysLabel(_ days: Set<Int>) -> String {
    if days.count == 7 { return "Every day" }
    if days == workdays { return "Weekdays" }
    if days == [1, 7] { return "Weekends" }
    return orderedDays.filter(days.contains).map(dayName).joined(separator: ", ")
}

/// A time of day in the user's own format. Hours always have two digits, as in the time pickers,
/// so 07.00 reads the same in a list, a summary and a field.
func clock(_ date: Date, timeZone: TimeZone = .current) -> String {
    date.formatted(Date.FormatStyle(timeZone: timeZone).hour(.twoDigits(amPM: .abbreviated)).minute(.twoDigits))
}

func clock(minute: Int) -> String {
    clock(Date(timeIntervalSinceReferenceDate: Double(minute * 60)), timeZone: .gmt)
}

/// "30 min", "1 h 15 min", "2 hours", "3 days".
func durationText(_ minutes: Int) -> String {
    let hours = minutes / 60, rest = minutes % 60
    if minutes >= 2880, minutes % 1440 == 0 { return "\(minutes / 1440) days" }
    if hours == 0 { return "\(rest) min" }
    if rest == 0 { return hours == 1 ? "1 hour" : "\(hours) hours" }
    return "\(hours) h \(rest) min"
}

/// "today at 23.00", "tomorrow at 07.00", "Saturday at 08.00", "5 Dec at 08.00".
func dayAndTime(_ date: Date, from now: Date = Date()) -> String {
    let calendar = localCalendar()
    let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
    switch days {
    case 0: return "today at \(clock(date))"
    case 1: return "tomorrow at \(clock(date))"
    case 2...6: return "\(date.formatted(.dateTime.weekday(.wide))) at \(clock(date))"
    default: return "\(date.formatted(.dateTime.day().month(.abbreviated))) at \(clock(date))"
    }
}

/// "23.00–07.00". A window that runs longer than a day is given as a length.
func windowLabel(_ schedule: Schedule) -> String {
    switch schedule.end {
    case .localTime(let end):
        return "\(clock(minute: schedule.start))–\(clock(minute: end))"
    case .duration(let minutes) where minutes < 1440:
        return "\(clock(minute: schedule.start))–\(clock(minute: (schedule.start + minutes) % 1440))"
    case .duration(let minutes):
        return "\(clock(minute: schedule.start)) for \(durationText(minutes))"
    }
}

/// The websites a person entered, without the aliases the helper adds, such as www.
func mainSites(_ hostnames: [String]) -> [String] {
    let all = Set(hostnames)
    return hostnames.filter { name in
        var parent = name[...]
        while let dot = parent.firstIndex(of: ".") {
            parent = parent[parent.index(after: dot)...]
            if all.contains(String(parent)) { return false }
        }
        return true
    }
}
