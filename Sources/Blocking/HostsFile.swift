import Foundation

/// A separate marker pair lets SelfControl or another hosts-file manager coexist with this app.
public final class HostsFile {
    private static let begin = "# BEGIN SITE HOURS"
    private static let end = "# END SITE HOURS"
    let file: URL
    private let flush: () throws -> Void
    private var needsFlush: Bool

    public init(file: URL, refreshOnStartup: Bool = false, flush: @escaping () throws -> Void) {
        self.file = file
        needsFlush = refreshOnStartup
        self.flush = flush
    }

    static func render(_ original: String, sites: Set<String>) throws -> String {
        let header = "\n" + begin + "\n"
        let footer = end + "\n"
        var base = original
        if original.contains(begin) || original.contains(end) {
            guard let from = original.range(of: header),
                  let to = original.range(of: "\n" + footer, range: from.upperBound..<original.endIndex) else {
                throw InputError("The Site Hours section in the hosts file has incomplete markers.")
            }
            base.removeSubrange(from.lowerBound..<to.upperBound)
            guard !base.contains(begin), !base.contains(end) else { throw InputError("Duplicate hosts-file markers.") }
        }
        guard !sites.isEmpty else { return base }
        let rules = sites.sorted().map { "0.0.0.0\t\($0)\n::\t\($0)\n" }.joined()
        return base + header + rules + footer
    }

    public func enforce(_ sites: Set<String>) throws {
        let original = try Data(contentsOf: file)
        guard let content = String(data: original, encoding: .utf8) else { throw InputError("Cannot read the hosts file as UTF-8.") }
        let desired = Data(try Self.render(content, sites: sites).utf8)
        if desired != original {
            // Stage on the same volume. replaceItemAt retains the original item's metadata.
            let temp = file.deletingLastPathComponent().appendingPathComponent(".site-hours-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: temp) }
            try desired.write(to: temp, options: .withoutOverwriting)
            guard try Data(contentsOf: file) == original else { throw InputError("The hosts file changed during an update. Retrying.") }
            _ = try FileManager.default.replaceItemAt(file, withItemAt: temp)
            needsFlush = true
        }
        if needsFlush {
            try flush()
            needsFlush = false
        }
    }
}
