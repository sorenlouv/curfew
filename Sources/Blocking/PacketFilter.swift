import Foundation

/// Runs a system tool and returns its exit status with stdout and stderr combined.
public func execute(_ path: String, _ arguments: [String]) throws -> (status: Int32, output: String) {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = pipe
    process.standardError = pipe
    try process.run()
    let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    process.waitUntilExit()
    return (process.terminationStatus, output)
}

/// The second layer SelfControl uses: refuse packets to the addresses that blocked names resolve to.
/// It ends connections that were open before the block and covers software that skips the hosts file.
/// Always called on the daemon's serial queue.
public final class PacketFilter {
    public typealias Tool = ([String]) throws -> (status: Int32, output: String)
    /// Calls back on the daemon's queue with an answer for each name that DNS answered.
    public typealias Resolver = ([String], @escaping ([String: Set<String>]) -> Void) -> Void

    /// The stock /etc/pf.conf evaluates every anchor below com.apple, so the main ruleset,
    /// which system services extend at run time, is never edited or reloaded.
    static let anchor = "com.apple/dk.sorenlouv.SiteHours"
    private let rules: URL
    private let tokenFile: URL
    private let pfctl: Tool
    private let resolve: Resolver
    private let clock: () -> Date

    private var current: Set<String> = []
    private var addresses: [String: Set<String>] = [:]
    private var requested: Set<String> = []
    private var resolving = false
    private var attempted = Date.distantPast
    private var loaded: String?
    private var loadedAt = Date.distantPast
    private var cut: Set<String> = []
    private var token: String?
    /// Rules can remain in the kernel from an earlier helper process.
    private var stale = true
    private var failure: (at: Date, error: Error)?

    public init(directory: URL, pfctl: @escaping Tool, resolve: @escaping Resolver, clock: @escaping () -> Date = Date.init) {
        rules = directory.appendingPathComponent("pf.rules")
        tokenFile = directory.appendingPathComponent("pf.token")
        self.pfctl = pfctl
        self.resolve = resolve
        self.clock = clock
        token = try? String(contentsOf: tokenFile, encoding: .utf8)
    }

    public func enforce(_ sites: Set<String>) throws {
        current = sites
        addresses = addresses.filter { sites.contains($0.key) }
        guard !sites.isEmpty else {
            requested = []
            return try guarded(clear)
        }
        let now = clock()
        // Unanswered names are retried soon. Answers are refreshed because addresses rotate.
        let wait: TimeInterval = sites.isSubset(of: Set(addresses.keys)) ? 300 : 30
        if !resolving, !sites.isSubset(of: requested) || now.timeIntervalSince(attempted) >= wait {
            resolving = true
            requested = sites
            attempted = now
            resolve(sites.sorted()) { [weak self] in self?.merge($0) }
        }
        try guarded(load)
    }

    private func merge(_ found: [String: Set<String>]) {
        resolving = false
        for (name, answer) in found where current.contains(name) {
            let answer = answer.filter(Self.routable)
            let known = (addresses[name] ?? []).union(answer)
            addresses[name] = known.count > 64 ? answer : known
        }
        try? guarded(load)
    }

    /// A failing pfctl is retried every 30 seconds, not on each request from the app.
    private func guarded(_ work: () throws -> Void) throws {
        let now = clock()
        if let failure, now.timeIntervalSince(failure.at) < 30 { throw failure.error }
        do {
            try work()
            failure = nil
        } catch {
            failure = (now, error)
            throw error
        }
    }

    private func load() throws {
        let blocked = Set(addresses.values.joined()).sorted()
        guard !blocked.isEmpty else { return try clear() }
        let text = "table <blocked> const { \(blocked.joined(separator: ", ")) }\n"
            + "block return out quick proto { tcp, udp } from any to <blocked>\n"
        let now = clock()
        // The periodic reload restores rules that were flushed behind the helper's back.
        if text == loaded, now.timeIntervalSince(loadedAt) < 30 { return }
        stale = true
        try enable()
        try text.write(to: rules, atomically: true, encoding: .utf8)
        try run(["-a", Self.anchor, "-f", rules.path])
        // The rules reject new packets. State entries created by other rulesets would let
        // connections that are already open continue, so drop those for each new address.
        for address in blocked where !cut.contains(address) {
            _ = try? pfctl(["-k", address.contains(":") ? "::/0" : "0.0.0.0/0", "-k", address])
        }
        cut = Set(blocked)
        loaded = text
        loadedAt = now
    }

    /// Holds this app's own enable reference, so pf stays on when another tool releases its own.
    private func enable() throws {
        let enabled = try run(["-s", "info"]).contains("Status: Enabled")
        if enabled, token != nil { return }
        do {
            let output = try run(["-E"])
            if let line = output.split(separator: "\n").first(where: { $0.hasPrefix("Token : ") }) {
                let value = String(line.dropFirst(8))
                token = value
                try value.write(to: tokenFile, atomically: true, encoding: .utf8)
            }
        } catch {
            if !enabled { throw error }
        }
    }

    private func clear() throws {
        guard stale else { return }
        _ = try? pfctl(["-a", Self.anchor, "-F", "rules"])
        _ = try? pfctl(["-a", Self.anchor, "-F", "Tables"])
        // Flushing an anchor that was never loaded may report an error. Judge by what remains.
        if let left = try? pfctl(["-a", Self.anchor, "-s", "rules"]), left.output.contains("block ") {
            throw InputError("The firewall rules of an ended block could not be removed.")
        }
        if let token { _ = try? pfctl(["-X", token]) }
        try? FileManager.default.removeItem(at: tokenFile)
        token = nil
        loaded = nil
        cut = []
        stale = false
    }

    @discardableResult
    private func run(_ arguments: [String]) throws -> String {
        let result = try pfctl(arguments)
        guard result.status == 0 else {
            throw InputError("The firewall layer failed (pfctl \(arguments.joined(separator: " "))): "
                             + result.output.suffix(300).trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return result.output
    }

    /// Public unicast addresses only. A filtering DNS server can answer with a sink, a loopback
    /// or its own LAN address, and blocking those would cut off unrelated local services.
    static func routable(_ text: String) -> Bool {
        var v4 = in_addr()
        var v6 = in6_addr()
        if inet_pton(AF_INET, text, &v4) == 1 {
            let a = UInt32(bigEndian: v4.s_addr) >> 24
            let b = (UInt32(bigEndian: v4.s_addr) >> 16) & 0xff
            return !(a == 0 || a == 10 || a == 127 || a >= 224 || (a == 100 && (64...127).contains(b))
                     || (a == 169 && b == 254) || (a == 172 && (16...31).contains(b)) || (a == 192 && b == 168))
        }
        if inet_pton(AF_INET6, text, &v6) == 1 {
            let bytes = withUnsafeBytes(of: v6) { Array($0) }
            // Global unicast, or an IPv4 address behind the well-known NAT64 prefix.
            return bytes[0] & 0xe0 == 0x20 || Array(bytes[0..<4]) == [0x00, 0x64, 0xff, 0x9b]
        }
        return false
    }

    /// Asks DNS directly. The system resolver would return the sink addresses from the hosts file.
    /// Returns nil when no server answered.
    public static func lookup(_ name: String) -> Set<String>? {
        guard name.contains("."), name.range(of: #"^[a-z0-9]([a-z0-9.-]*[a-z0-9])?$"#, options: .regularExpression) != nil,
              let result = try? execute("/usr/bin/dig", ["+short", "+time=2", "+tries=2", name, "A", name, "AAAA"]),
              result.status == 0 else { return nil }
        return Set(result.output.split(separator: "\n").map(String.init))
    }

    /// Resolves in the background, so a slow DNS server never delays replies to the app.
    public static func resolver(on queue: DispatchQueue) -> Resolver {
        { names, done in
            DispatchQueue.global(qos: .utility).async {
                var found: [String: Set<String>] = [:]
                for name in names {
                    // After a failure DNS is unreachable. Report what was answered and retry later.
                    guard let answer = lookup(name) else { break }
                    found[name] = answer
                }
                queue.async { done(found) }
            }
        }
    }
}
