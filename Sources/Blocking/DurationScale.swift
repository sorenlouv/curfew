/// The stops of the Block Now duration slider. The scale is finer where durations are
/// commonly chosen, so the first four hours take up about half of the track.
public enum DurationScale {
    /// 5-minute steps to 1 hour, 15-minute steps to 4 hours, then hourly to 24 hours.
    public static let minutes = Array(stride(from: 5, through: 60, by: 5))
        + Array(stride(from: 75, through: 240, by: 15))
        + Array(stride(from: 300, through: 1440, by: 60))

    /// The stops of the slider that extends a running block. It starts at no extension, for a
    /// change that only adds websites.
    public static let extensions = [0] + minutes

    /// The labelled points below the track.
    public static let anchors = [15, 60, 240, 1440]

    /// The stop closest to a duration, so a remembered value from another scale still fits.
    public static func index(of duration: Int, in stops: [Int] = minutes) -> Int {
        stops.indices.min { abs(stops[$0] - duration) < abs(stops[$1] - duration) } ?? 0
    }
}
