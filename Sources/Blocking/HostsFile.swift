import Foundation

/// A separate marker pair lets SelfControl or another hosts-file manager coexist with this app.
public final class HostsFile {
    private static let begin = "# BEGIN CURFEW"
    private static let end = "# END CURFEW"
    /// Written when the app was called Site Hours. Such a section is removed, never written.
    private static let markers = [(begin, end), ("# BEGIN SITE HOURS", "# END SITE HOURS")]
    private static let standard = "127.0.0.1\tlocalhost\n255.255.255.255\tbroadcasthost\n::1\tlocalhost\n"
    let file: URL
    private let flush: () throws -> Void
    private var needsFlush: Bool

    public init(file: URL, refreshOnStartup: Bool = false, flush: @escaping () throws -> Void) {
        self.file = file
        needsFlush = refreshOnStartup
        self.flush = flush
    }

    private static func sink(_ line: Substring, _ address: String) -> Substring? {
        line.hasPrefix(address + "\t") ? line.dropFirst(address.count + 1) : nil
    }

    /// Removes a section whose markers were edited, so a stray or missing marker cannot switch
    /// enforcement off. Lines that are not this app's entries are kept in their original order.
    static func repaired(_ original: String) -> String {
        var kept: [Substring] = []
        var inside = false
        for line in original.split(separator: "\n", omittingEmptySubsequences: false) {
            if markers.contains(where: { line.contains($0.0) }) {
                if kept.last == "" { kept.removeLast() }
                inside = true
            } else if markers.contains(where: { line.contains($0.1) }) {
                // Entries orphaned by a deleted begin marker sit directly above as address pairs.
                while !inside, kept.count >= 2, let name = sink(kept[kept.count - 1], "::"),
                      sink(kept[kept.count - 2], "0.0.0.0") == name {
                    kept.removeLast(2)
                }
                inside = false
            } else if !inside || (sink(line, "0.0.0.0") == nil && sink(line, "::") == nil) {
                inside = false
                kept.append(line)
            }
        }
        return kept.joined(separator: "\n")
    }

    static func render(_ original: String, sites: Set<String>) -> String {
        func marked(_ text: String) -> Bool { markers.contains { text.contains($0.0) || text.contains($0.1) } }
        var base = original
        if marked(original) {
            // An intact section is cut out byte for byte, which restores the file exactly at expiry.
            for (begin, end) in markers {
                if let from = base.range(of: "\n" + begin + "\n"),
                   let to = base.range(of: "\n" + end + "\n", range: from.upperBound..<base.endIndex) {
                    base.removeSubrange(from.lowerBound..<to.upperBound)
                }
            }
            if marked(base) { base = repaired(original) }
        }
        guard !sites.isEmpty else { return base }
        let header = "\n" + begin + "\n"
        let footer = end + "\n"
        let rules = sites.sorted().map { "0.0.0.0\t\($0)\n::\t\($0)\n" }.joined()
        return base + header + rules + footer
    }

    public func enforce(_ sites: Set<String>) throws {
        if FileManager.default.fileExists(atPath: file.path) {
            let original = try Data(contentsOf: file)
            guard let content = String(data: original, encoding: .utf8) else { throw InputError("Cannot read the hosts file as UTF-8.") }
            let desired = Data(Self.render(content, sites: sites).utf8)
            if desired != original {
                // Stage on the same volume. replaceItemAt retains the original item's metadata.
                let temp = file.deletingLastPathComponent().appendingPathComponent(".curfew-\(UUID().uuidString)")
                defer { try? FileManager.default.removeItem(at: temp) }
                try desired.write(to: temp, options: .withoutOverwriting)
                guard try Data(contentsOf: file) == original else { throw InputError("The hosts file changed during an update. Retrying.") }
                _ = try FileManager.default.replaceItemAt(file, withItemAt: temp)
                needsFlush = true
            }
        } else if !sites.isEmpty {
            // Deleting the hosts file must not end a block. Recreate it world-readable for the resolver.
            try Data(Self.render(Self.standard, sites: sites).utf8).write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
            needsFlush = true
        }
        if needsFlush {
            try flush()
            needsFlush = false
        }
    }
}
