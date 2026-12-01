import XCTest
@testable import Blocking

final class PacketFilterTests: XCTestCase {
    var directory: URL!
    var now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    var calls: [[String]] = []
    var answers: [String: Set<String>] = [:]
    var enabled = false
    var failing = false
    var filter: PacketFilter!

    var rulesFile: URL { directory.appendingPathComponent("pf.rules") }
    var tokenFile: URL { directory.appendingPathComponent("pf.token") }
    var rules: String? { try? String(contentsOf: rulesFile) }
    var load: [String] { ["-a", PacketFilter.anchor, "-f", rulesFile.path] }
    let clearing = [["-a", PacketFilter.anchor, "-F", "rules"], ["-a", PacketFilter.anchor, "-F", "Tables"],
                    ["-a", PacketFilter.anchor, "-s", "rules"]]
    func table(_ addresses: String) -> String {
        "table <blocked> const { \(addresses) }\nblock return out quick proto { tcp, udp } from any to <blocked>\n"
    }

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        restart()
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at: directory) }

    /// A new helper process: memory is lost, the kernel's pf state and the token file remain.
    func restart() {
        filter = PacketFilter(directory: directory, pfctl: { [unowned self] arguments in
            calls.append(arguments)
            if failing { return (1, "pfctl: /dev/pf: Permission denied\n") }
            switch arguments {
            case ["-s", "info"]: return (0, "Status: \(enabled ? "Enabled for 0 days 00:00:05" : "Disabled")\n")
            case ["-E"]:
                enabled = true
                return (0, "No ALTQ support in kernel\npf enabled\nToken : 42\n")
            default: return (0, "")
            }
        }, resolve: { [unowned self] names, done in
            done(answers.filter { names.contains($0.key) })
        }, clock: { [unowned self] in now })
    }

    func testBlocksPublicAddressesReloadsPeriodicallyAndReleasesAtExpiry() throws {
        answers = ["reddit.com": ["151.101.1.140", "2a04:4e42::396", "0.0.0.0", "127.0.0.1", "192.168.1.2", "10.0.0.1",
                                  "100.64.0.1", "169.254.1.1", "::", "::1", "fe80::1", "fd00::1", "x.com.", ";; timed out"],
                   "www.reddit.com": []]
        try filter.enforce(["reddit.com", "www.reddit.com"])
        XCTAssertEqual(rules, table("151.101.1.140, 2a04:4e42::396"))
        XCTAssertEqual(calls, [["-s", "info"], ["-E"], load,
                               ["-k", "0.0.0.0/0", "-k", "151.101.1.140"], ["-k", "::/0", "-k", "2a04:4e42::396"]])
        XCTAssertEqual(try String(contentsOf: tokenFile), "42")
        // The real parser accepts the generated rules. A dry run needs no privileges.
        let check = try execute("/sbin/pfctl", ["-n", "-f", rulesFile.path])
        XCTAssertEqual(check.status, 0, check.output)

        calls = []
        now += 10
        try filter.enforce(["reddit.com", "www.reddit.com"])
        XCTAssertEqual(calls, [])
        now += 30
        try filter.enforce(["reddit.com", "www.reddit.com"])
        XCTAssertEqual(calls, [["-s", "info"], load])

        calls = []
        try filter.enforce([])
        XCTAssertEqual(calls, clearing + [["-X", "42"]])
        XCTAssertFalse(FileManager.default.fileExists(atPath: tokenFile.path))
        calls = []
        try filter.enforce([])
        XCTAssertEqual(calls, [])
    }

    func testAccumulatesRotatingAddressesAndForgetsUnblockedNames() throws {
        answers = ["a.test": ["1.1.1.1"], "b.test": ["8.8.8.8"]]
        try filter.enforce(["a.test", "b.test"])
        answers["a.test"] = ["1.0.0.1"]
        now += 301
        try filter.enforce(["a.test", "b.test"])
        XCTAssertEqual(rules, table("1.0.0.1, 1.1.1.1, 8.8.8.8"))
        try filter.enforce(["a.test"])
        XCTAssertEqual(rules, table("1.0.0.1, 1.1.1.1"))
    }

    func testUnansweredNamesAreRetriedAndNoRulesAreLoadedMeanwhile() throws {
        try filter.enforce(["a.test"])
        XCTAssertNil(rules)
        XCTAssertEqual(calls, clearing)
        answers = ["a.test": ["1.1.1.1"]]
        now += 10
        try filter.enforce(["a.test"])
        XCTAssertNil(rules)
        now += 30
        try filter.enforce(["a.test"])
        XCTAssertEqual(rules, table("1.1.1.1"))
    }

    func testHelperRestartKeepsItsEnableReferenceAndRemovesLeftoverRules() throws {
        answers = ["a.test": ["1.1.1.1"]]
        try filter.enforce(["a.test"])
        restart()
        calls = []
        try filter.enforce(["a.test"])
        XCTAssertEqual(calls, [["-s", "info"], load, ["-k", "0.0.0.0/0", "-k", "1.1.1.1"]])
        restart()
        calls = []
        try filter.enforce([])
        XCTAssertEqual(calls, clearing + [["-X", "42"]])
    }

    func testFirewallFailureIsAWarningAndLeavesHostsEntriesInForce() throws {
        let hosts = directory.appendingPathComponent("hosts")
        try Data("127.0.0.1 localhost\n".utf8).write(to: hosts)
        let service = BlockService(file: directory.appendingPathComponent("state.json"),
                                   hosts: HostsFile(file: hosts, flush: {}), filter: filter, clock: { self.now })
        answers = ["bt.dk": ["1.1.1.1"]]
        failing = true
        let reply = service.run(.start(id: UUID(), sites: ["bt.dk"], minutes: 5))
        XCTAssertNil(reply.error)
        XCTAssertEqual(reply.warning?.hasPrefix("The firewall layer failed (pfctl -s info)"), true)
        XCTAssertEqual(reply.state?.sessions.contains { $0.sites.contains("www.bt.dk") }, true)
        XCTAssertTrue(try String(contentsOf: hosts).contains("0.0.0.0\tbt.dk\n"))
        // A failing pfctl is not run again for every request from the app.
        calls = []
        XCTAssertNotNil(service.run(.status).warning)
        XCTAssertEqual(calls, [])
        failing = false
        now += 31
        XCTAssertNil(service.run(.status).warning)
        XCTAssertEqual(rules, table("1.1.1.1"))
    }

    /// Needs the network, so it only runs on request: SITE_HOURS_LIVE_DNS=1 swift test --filter LiveLookup
    func testLiveLookupAsksDNSInsteadOfTheHostsFile() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SITE_HOURS_LIVE_DNS"] != nil)
        let done = expectation(description: "resolved")
        var found: [String: Set<String>] = [:]
        PacketFilter.resolver(on: DispatchQueue(label: "lookup-test"))(["reddit.com", "x.com", "missing.invalid"]) {
            found = $0
            done.fulfill()
        }
        wait(for: [done], timeout: 30)
        for name in ["reddit.com", "x.com"] {
            XCTAssertEqual(found[name]?.contains(where: PacketFilter.routable), true, "\(name): \(found[name] ?? [])")
        }
        XCTAssertEqual(found["missing.invalid"]?.contains(where: PacketFilter.routable), false)
        XCTAssertNil(PacketFilter.lookup("-x"))
        XCTAssertNil(PacketFilter.lookup("localhost"))
    }

    func testOnlyPublicUnicastAddressesAreBlocked() {
        for address in ["172.66.0.227", "104.244.42.1", "2606:4700::6810:1", "64:ff9b::ac42:e3"] {
            XCTAssertTrue(PacketFilter.routable(address), address)
        }
        for address in ["172.16.0.1", "172.31.255.255", "224.0.0.1", "255.255.255.255", "fc00::1", "ff02::1",
                        "::ffff:10.0.0.1", "1.2.3", "reddit.com", "1.1.1.1 }\npass all"] {
            XCTAssertFalse(PacketFilter.routable(address), address)
        }
    }
}
