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
struct DurationSlider: View {
    @Binding var minutes: Int
    /// The durations the knob can rest on, from the left end of the track.
    var stops = DurationScale.minutes
    var label = "Duration"
    /// Return on the focused slider: the form's action, such as starting the block.
    var submit: (() -> Void)?
    @FocusState private var focused: Bool
    private let knob: CGFloat = 22
    private var last: Int { stops.count - 1 }
    private var index: Int { DurationScale.index(of: minutes, in: stops) }

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { proxy in
                let span = max(1, proxy.size.width - knob)
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.line).frame(height: 6)
                    Capsule().fill(Palette.accent).frame(width: position(index, span) + knob / 2, height: 6)
                    ForEach(DurationScale.anchors, id: \.self) { anchor in
                        let stop = DurationScale.index(of: anchor, in: stops)
                        Circle().fill(stop < index ? Palette.onAccent.opacity(0.75) : Palette.ink.opacity(0.3))
                            .frame(width: 3, height: 3)
                            .offset(x: position(stop, span) + knob / 2 - 1.5)
                    }
                    Circle().fill(.white)
                        .shadow(color: .black.opacity(0.25), radius: 2.5, y: 1)
                        .overlay(Circle().strokeBorder(focused ? AnyShapeStyle(Palette.accent) : AnyShapeStyle(.black.opacity(0.08)),
                                                       lineWidth: focused ? 2 : 1))
                        .frame(width: knob, height: knob)
                        .offset(x: position(index, span))
                }
                .frame(height: knob)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    select(Int(((drag.location.x - knob / 2) / span * CGFloat(last)).rounded()))
                })
                .animation(.snappy(duration: 0.18), value: index)
            }
            .frame(height: knob)

            GeometryReader { proxy in
                let span = max(1, proxy.size.width - knob)
                ZStack(alignment: .topLeading) {
                    ForEach(DurationScale.anchors, id: \.self) { anchor in
                        let stop = DurationScale.index(of: anchor, in: stops)
                        Button { minutes = anchor } label: {
                            Text(anchor < 60 ? "\(anchor) min" : "\(anchor / 60) h")
                                .font(.system(size: 11, weight: minutes == anchor ? .semibold : .regular))
                                .foregroundStyle(minutes == anchor ? AnyShapeStyle(Palette.ink) : AnyShapeStyle(.secondary))
                                .fixedSize()
                        }
                        .buttonStyle(.plain)
                        // Centred under its stop. The last one ends flush with the track.
                        .frame(width: 1, alignment: stop == last ? .trailing : .center)
                        .offset(x: stop == last ? proxy.size.width - 1 : position(stop, span) + knob / 2)
                    }
                }
            }
            .frame(height: 14)
        }
        // The knob shows keyboard focus itself, in place of a ring around the whole control.
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(.leftArrow) { select(index - 1) }
        .onKeyPress(.rightArrow) { select(index + 1) }
        .onKeyPress(.downArrow) { select(index - 1) }
        .onKeyPress(.upArrow) { select(index + 1) }
        .onKeyPress(.return) {
            guard let submit else { return .ignored }
            // Run after the key press, which arrives while SwiftUI updates the view.
            DispatchQueue.main.async { submit() }
            return .handled
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(durationText(minutes))
        .accessibilityAdjustableAction { direction in
            _ = select(index + (direction == .increment ? 1 : -1))
        }
    }

    private func position(_ stop: Int, _ span: CGFloat) -> CGFloat {
        span * CGFloat(stop) / CGFloat(last)
    }

    @discardableResult
    private func select(_ stop: Int) -> KeyPress.Result {
        let value = stops[min(max(stop, 0), last)]
        if value != minutes { minutes = value }
        return .handled
    }
}
