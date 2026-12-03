/// The stops of the Block Now duration slider. The scale is finer where durations are
/// commonly chosen, so the first four hours take up about half of the track.
public enum DurationScale {
    /// 5-minute steps to 1 hour, 15-minute steps to 4 hours, then hourly to 24 hours.
    public static let minutes = Array(stride(from: 5, through: 60, by: 5))
        + Array(stride(from: 75, through: 240, by: 15))
        + Array(stride(from: 300, through: 1440, by: 60))

    /// The labelled points below the track.
    public static let anchors = [15, 60, 240, 1440]

    /// The stop closest to a duration, so a remembered value from another scale still fits.
    public static func index(of duration: Int) -> Int {
        minutes.indices.min { abs(minutes[$0] - duration) < abs(minutes[$1] - duration) } ?? 0
    }

    /// Where a duration between stops falls on the track, counted in stops, such as 8.5 for 47 min 30 s,
    /// halfway from 45 to 50 minutes. The time a running block has left is rarely on a stop.
    public static func position(of duration: Double) -> Double {
        guard let next = minutes.firstIndex(where: { Double($0) > duration }) else { return Double(minutes.count - 1) }
        guard next > 0 else { return 0 }
        let low = Double(minutes[next - 1]), high = Double(minutes[next])
        return Double(next - 1) + (duration - low) / (high - low)
    }
}
