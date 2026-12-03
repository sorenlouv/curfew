import Blocking
import SwiftUI

/// The chosen duration in large type. Digits roll when the value changes.
struct DurationReadout: View {
    let minutes: Int

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            if minutes >= 60 { part(minutes / 60, "h") }
            if minutes < 60 || minutes % 60 != 0 { part(minutes % 60, "min") }
        }
        .contentTransition(.numericText(value: Double(minutes)))
        .animation(.snappy(duration: 0.2), value: minutes)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func part(_ value: Int, _ unit: String) -> some View {
        Text(verbatim: "\(value)").font(.system(size: 34, weight: .semibold)).monospacedDigit()
        Text(unit).font(.system(size: 15, weight: .medium)).foregroundStyle(.secondary).padding(.trailing, 4)
    }
}

/// A slider over the stops of `DurationScale`. It has no tick marks. A few labelled anchors show
/// the scale, and clicking one jumps to it.
///
/// With a minimum, such as the time a running block has left, the knob rests on the minimum or on a
/// stop at least a minute past it, and never below. The track up to the minimum is filled in a paler
/// colour, as time that is already committed, and the anchors below it can't be chosen.
struct DurationSlider: View {
    /// The chosen stop. With a minimum, 0 stands for the minimum itself.
    @Binding var minutes: Int
    /// In minutes. It need not be on a stop.
    var minimum: Double?
    var label = "Duration"
    /// Return on the focused slider: the form's action, such as starting the block.
    var submit: (() -> Void)?
    @FocusState private var focused: Bool
    private let knob: CGFloat = 22
    private let last = DurationScale.minutes.count - 1

    /// Where the knob can rest, as positions on the track counted in stops, with the value each stands for.
    private var rests: [(place: Double, minutes: Int)] {
        let stops = DurationScale.minutes.enumerated().map { (place: Double($0.offset), minutes: $0.element) }
        guard let minimum else { return stops }
        return [(DurationScale.position(of: minimum), 0)] + stops.filter { Double($0.minutes) >= minimum + 1 }
    }
    /// The rest the knob is on: the chosen stop, or the closest one to a remembered value from another scale.
    private var current: Int {
        let rests = rests
        return rests.indices.min { abs(rests[$0].minutes - minutes) < abs(rests[$1].minutes - minutes) } ?? 0
    }
    private var place: Double { rests[current].place }
    private var locked: Double? { minimum.map(DurationScale.position) }

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { proxy in
                let span = max(1, proxy.size.width - knob)
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.line).frame(height: 6)
                    Capsule().fill(Palette.accent).frame(width: x(place, span) + knob / 2, height: 6)
                    if let locked {
                        Capsule().fill(Palette.line).overlay(Capsule().fill(Palette.accent.opacity(0.45)))
                            .frame(width: x(locked, span) + knob / 2, height: 6)
                    }
                    ForEach(DurationScale.anchors, id: \.self) { anchor in
                        let stop = Double(DurationScale.index(of: anchor))
                        Circle().fill(stop < place ? Palette.onAccent.opacity(0.75) : Palette.ink.opacity(0.3))
                            .frame(width: 3, height: 3)
                            .offset(x: x(stop, span) + knob / 2 - 1.5)
                    }
                    Circle().fill(.white)
                        .shadow(color: .black.opacity(0.25), radius: 2.5, y: 1)
                        .overlay(Circle().strokeBorder(focused ? AnyShapeStyle(Palette.accent) : AnyShapeStyle(.black.opacity(0.08)),
                                                       lineWidth: focused ? 2 : 1))
                        .frame(width: knob, height: knob)
                        .offset(x: x(place, span))
                }
                .frame(height: knob)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    let target = Double((drag.location.x - knob / 2) / span) * Double(last)
                    let rests = rests
                    if let nearest = rests.indices.min(by: { abs(rests[$0].place - target) < abs(rests[$1].place - target) }) {
                        select(nearest)
                    }
                })
                .animation(.snappy(duration: 0.18), value: current)
            }
            .frame(height: knob)

            GeometryReader { proxy in
                let span = max(1, proxy.size.width - knob)
                ZStack(alignment: .topLeading) {
                    ForEach(DurationScale.anchors, id: \.self) { anchor in
                        let stop = DurationScale.index(of: anchor)
                        let rest = rests.firstIndex { $0.minutes == anchor }
                        Button { if let rest { select(rest) } } label: {
                            Text(anchor < 60 ? "\(anchor) min" : "\(anchor / 60) h")
                                .font(.system(size: 11, weight: minutes == anchor ? .semibold : .regular))
                                .foregroundStyle(minutes == anchor ? AnyShapeStyle(Palette.ink)
                                                 : rest == nil ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.secondary))
                                .fixedSize()
                        }
                        .buttonStyle(.plain)
                        .disabled(rest == nil)
                        // Centred under its stop. The last one ends flush with the track.
                        .frame(width: 1, alignment: stop == last ? .trailing : .center)
                        .offset(x: stop == last ? proxy.size.width - 1 : x(Double(stop), span) + knob / 2)
                    }
                }
            }
            .frame(height: 14)
        }
        // The knob shows keyboard focus itself, in place of a ring around the whole control.
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(.leftArrow) { select(current - 1) }
        .onKeyPress(.rightArrow) { select(current + 1) }
        .onKeyPress(.downArrow) { select(current - 1) }
        .onKeyPress(.upArrow) { select(current + 1) }
        .onKeyPress(.return) {
            guard let submit else { return .ignored }
            // Run after the key press, which arrives while SwiftUI updates the view.
            DispatchQueue.main.async { submit() }
            return .handled
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(durationText(minutes == 0 ? Int((minimum ?? 0).rounded(.up)) : minutes))
        .accessibilityAdjustableAction { direction in
            _ = select(current + (direction == .increment ? 1 : -1))
        }
    }

    private func x(_ place: Double, _ span: CGFloat) -> CGFloat {
        span * CGFloat(place) / CGFloat(last)
    }

    @discardableResult
    private func select(_ rest: Int) -> KeyPress.Result {
        let rests = rests
        let value = rests[min(max(rest, 0), rests.count - 1)].minutes
        if value != minutes { minutes = value }
        return .handled
    }
}
