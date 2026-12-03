import SwiftUI

/// The minutes from start to end, running into the next day when end is not after start.
/// Equal times are a whole day.
func windowLength(_ start: Int, _ end: Int) -> Int {
    let minutes = (end - start + 1440) % 1440
    return minutes == 0 ? 1440 : minutes
}

/// Where the minutes of a day sit on the day track. Places run from 0 at the left end to 1440 at
/// the right end. The track starts at midnight, or at noon when that keeps a window in one piece.
struct DayLayout: Equatable {
    /// The minute of the day at the left end of the track: 0 or 720.
    var origin = 0

    func place(_ minute: Int) -> Int { (minute - origin + 1440) % 1440 }
    func minute(at place: Int) -> Int { (place + origin) % 1440 }

    /// The layout that shows the window in one piece: from midnight if it can, otherwise from noon.
    /// A window that runs past both midnight and noon keeps the current layout.
    static func fitting(start: Int, end: Int, current: DayLayout = DayLayout()) -> DayLayout {
        for origin in [0, 720] where !covers(origin, start: start, end: end) { return DayLayout(origin: origin) }
        return current
    }

    /// Whether a minute of the day lies inside the window, not at either end.
    static func covers(_ minute: Int, start: Int, end: Int) -> Bool {
        let offset = (minute - start + 1440) % 1440
        return offset > 0 && offset < windowLength(start, end)
    }
}

/// Moves a time to the next or previous multiple of the step, so 09.10 moves to 09.15 or 09.00.
func stepped(_ minute: Int, by delta: Int) -> Int {
    let size = abs(delta)
    let moved = delta > 0 ? (minute / size + 1) * size : ((minute + size - 1) / size - 1) * size
    return (moved % 1440 + 1440) % 1440
}

/// The time of a schedule on one track for the whole day, in the style of the duration slider on
/// the Active tab. The times above it are in large type, like the duration there.
struct DayTrack: View {
    @Binding var start: Int
    @Binding var end: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                BigTime(minute: start)
                Image(systemName: "arrow.right").font(.system(size: 15, weight: .semibold)).foregroundStyle(.secondary)
                    // Centred on the digits rather than sitting on their baseline.
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 10 }
                BigTime(minute: end)
                if end <= start {
                    Text("next day").font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                }
            }
            .contentTransition(.numericText())
            .animation(.snappy(duration: 0.15), value: start)
            .animation(.snappy(duration: 0.15), value: end)
            .accessibilityHidden(true)
            DayTrackBar(start: $start, end: $end)
        }
    }
}

/// A time in large type, with AM or PM smaller where the clock has them.
private struct BigTime: View {
    let minute: Int
    @Environment(\.locale) private var locale

    var body: some View {
        let style = Date.FormatStyle(locale: locale, timeZone: .gmt).hour(.twoDigits(amPM: .abbreviated)).minute(.twoDigits)
        var text = Date(timeIntervalSinceReferenceDate: Double(minute * 60)).formatted(style.attributed)
        for (field, range) in text.runs[AttributeScopes.FoundationAttributes.DateFieldAttribute.self] where field == .amPM {
            text[range].font = .system(size: 15, weight: .medium)
            text[range].foregroundColor = .secondary
        }
        return Text(text).font(.system(size: 30, weight: .semibold)).monospacedDigit()
    }
}

/// The track: drag either end, or drag the filled window to move it, in quarter-hour steps.
/// Clicking the track moves the nearer end there. A focused end moves 15 minutes with the arrow
/// keys, or an hour with Shift. When a drag ends the track is laid out again, so a window that
/// runs past midnight is shown from noon to noon in one piece.
struct DayTrackBar: View {
    @Binding var start: Int
    @Binding var end: Int
    @State private var layout: DayLayout
    @State private var dragging: Part?
    /// Where in the window a moving window was picked up, in minutes from its start.
    @State private var grab = 0
    @FocusState private var focused: Part?
    @Environment(\.locale) private var locale
    enum Part: Hashable { case start, end, window }
    static let knob: CGFloat = 22
    static let step = 15

    init(start: Binding<Int>, end: Binding<Int>) {
        _start = start
        _end = end
        _layout = State(initialValue: .fitting(start: start.wrappedValue, end: end.wrappedValue))
    }

    private var startMark: Int { layout.place(start) }
    /// An end at the left end of the track is drawn at its right end: a window ends there.
    private var endMark: Int { layout.place(end) == 0 ? 1440 : layout.place(end) }

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { proxy in
                let span = max(1, proxy.size.width - Self.knob)
                ZStack(alignment: .leading) {
                    fill(span)
                    ForEach([3, 6, 9, 12, 15, 18, 21], id: \.self) { hour in
                        let inside = (layout.minute(at: hour * 60) - start + 1440) % 1440 < windowLength(start, end)
                        Circle().fill(inside ? Palette.onAccent.opacity(0.75) : Palette.ink.opacity(0.3))
                            .frame(width: 3, height: 3).offset(x: x(hour * 60, span) - 1.5)
                    }
                    handle(.start).offset(x: x(startMark, span) - Self.knob / 2)
                    handle(.end).offset(x: x(endMark, span) - Self.knob / 2)
                }
                .frame(height: Self.knob)
                .contentShape(Rectangle())
                .gesture(drag(span))
            }
            .frame(height: Self.knob)
            marks
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Time")
        // Keyboard and VoiceOver changes lay the track out straight away. A drag waits until it ends.
        .onChange(of: start) { if dragging == nil { refit() } }
        .onChange(of: end) { if dragging == nil { refit() } }
    }

    private func x(_ place: Int, _ span: CGFloat) -> CGFloat { Self.knob / 2 + span * CGFloat(place) / 1440 }

    private func place(atX x: CGFloat, _ span: CGFloat) -> Int { Int(((x - Self.knob / 2) / span * 1440).rounded()) }

    private func fill(_ span: CGFloat) -> some View {
        let pieces = endMark > startMark ? [startMark..<endMark] : [startMark..<1440, 0..<endMark]
        return ZStack(alignment: .leading) {
            Rectangle().fill(Palette.line)
            ForEach(pieces, id: \.lowerBound) { piece in
                Rectangle().fill(Palette.accent)
                    .frame(width: max(0, x(piece.upperBound, span) - x(piece.lowerBound, span)))
                    .offset(x: x(piece.lowerBound, span) - Self.knob / 2)
            }
        }
        .frame(width: span, height: 8)
        .clipShape(Capsule())
        .offset(x: Self.knob / 2)
    }

    private func handle(_ part: Part) -> some View {
        let isFocused = focused == part
        return Circle().fill(.white)
            .shadow(color: .black.opacity(0.25), radius: 2.5, y: 1)
            .overlay(Circle().strokeBorder(isFocused ? AnyShapeStyle(Palette.accent) : AnyShapeStyle(.black.opacity(0.08)),
                                           lineWidth: isFocused ? 2 : 1))
            .frame(width: Self.knob, height: Self.knob)
            .scaleEffect(dragging == part ? 1.12 : 1)
            .animation(.snappy(duration: 0.12), value: dragging)
            // Each end shows keyboard focus itself, in place of a ring around the whole track.
            .focusable()
            .focused($focused, equals: part)
            .focusEffectDisabled()
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
                let size = press.modifiers.contains(.shift) ? 60 : Self.step
                nudge(part, by: press.key == .leftArrow || press.key == .downArrow ? -size : size)
                return .handled
            }
            .accessibilityElement()
            .accessibilityLabel(part == .start ? "Start time" : "End time")
            .accessibilityValue(clock(minute: part == .start ? start : end))
            .accessibilityAdjustableAction { direction in
                nudge(part, by: direction == .increment ? Self.step : -Self.step)
            }
    }

    private func drag(_ span: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { drag in
                let spot = place(atX: drag.location.x, span)
                if dragging == nil {
                    let picked = place(atX: drag.startLocation.x, span)
                    let toStart = abs(drag.startLocation.x - x(startMark, span))
                    let toEnd = abs(drag.startLocation.x - x(endMark, span))
                    if min(toStart, toEnd) > Self.knob, DayLayout.covers(layout.minute(at: picked), start: start, end: end) {
                        dragging = .window
                        grab = (picked - startMark + 1440) % 1440
                    } else {
                        dragging = toStart <= toEnd ? .start : .end
                    }
                }
                switch dragging {
                case .start: moveStart(toPlace: snap(spot))
                case .end: moveEnd(toPlace: snap(spot))
                case .window: moveWindow(toPlace: snap(spot - grab))
                case nil: break
                }
            }
            .onEnded { _ in
                dragging = nil
                refit()
            }
    }

    private func snap(_ place: Int) -> Int { Int((Double(place) / Double(Self.step)).rounded()) * Self.step }

    /// A start sits anywhere but the right end, and never on the end.
    private func moveStart(toPlace place: Int) {
        let mark = min(max(place, 0), 1440 - Self.step)
        if mark != endMark { start = layout.minute(at: mark) }
    }

    /// An end sits anywhere but the left end, and never on the start.
    private func moveEnd(toPlace place: Int) {
        let mark = min(max(place, Self.step), 1440)
        if mark != startMark { end = layout.minute(at: mark) }
    }

    /// The window keeps its length. A window in one piece stays on the track; one that is split
    /// over the track's ends moves round, and is laid out again when the drag ends.
    private func moveWindow(toPlace place: Int) {
        let length = windowLength(start, end)
        let mark = endMark > startMark ? min(max(place, 0), 1440 - length) : (place % 1440 + 1440) % 1440
        start = layout.minute(at: mark)
        end = (start + length) % 1440
    }

    /// Moves one end by a step from the keyboard or VoiceOver. An end stops before it reaches the other.
    private func nudge(_ part: Part, by delta: Int) {
        switch part {
        case .start:
            let moved = stepped(start, by: delta)
            if moved != end { start = moved }
        case .end:
            let moved = stepped(end, by: delta)
            if moved != start { end = moved }
        case .window: break
        }
    }

    private func refit() {
        let fitted = DayLayout.fitting(start: start, end: end, current: layout)
        if fitted != layout { withAnimation(.smooth(duration: 0.35)) { layout = fitted } }
    }

    private var marks: some View {
        GeometryReader { proxy in
            let span = max(1, proxy.size.width - Self.knob)
            ZStack(alignment: .topLeading) {
                ForEach([0, 6, 12, 18, 24], id: \.self) { hour in
                    Text(mark(hour)).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize()
                        .frame(width: 1, alignment: hour == 0 ? .leading : hour == 24 ? .trailing : .center)
                        .offset(x: hour == 0 ? 0 : hour == 24 ? proxy.size.width - 1 : x(hour * 60, span))
                }
            }
        }
        .frame(height: 14)
        .accessibilityHidden(true)
    }

    /// The label for a place on the track, in hours from its left end.
    private func mark(_ hours: Int) -> String {
        let hour = hours == 24 && layout.origin == 0 ? 24 : (hours + layout.origin / 60) % 24
        let twelveHour = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale)?.contains("a") ?? false
        guard twelveHour else { return String(format: "%02d", hour) }
        switch hour % 24 {
        case 0: return "12 AM"
        case 12: return "Noon"
        default: return hour % 24 < 12 ? "\(hour % 24) AM" : "\(hour % 24 - 12) PM"
        }
    }
}
