import Blocking
import Foundation
import OSLog
import SystemConfiguration

private let log = Logger(subsystem: serviceName, category: "daemon")

private func flushDNS() throws {
    for (binary, arguments) in [("/usr/bin/dscacheutil", ["-flushcache"]), ("/usr/bin/killall", ["-HUP", "mDNSResponder"])] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw InputError("Failed to refresh the system DNS cache.") }
    }
}

private final class Daemon: NSObject, NSXPCListenerDelegate {
    let scheduler: Scheduler

    init(directory: URL) {
        let queue = DispatchQueue(label: serviceName + ".sessions")
        let hosts = URL(fileURLWithPath: "/private/etc/hosts")
        let filter = PacketFilter(directory: directory, pfctl: { try execute("/sbin/pfctl", $0) },
                                  resolve: PacketFilter.resolver(on: queue))
        let service = BlockService(file: directory.appendingPathComponent("state.json"),
                                   hosts: HostsFile(file: hosts, refreshOnStartup: true, flush: flushDNS),
                                   filter: filter)
        scheduler = Scheduler(service: service, queue: queue) { error in
            log.error("Reconciliation: \(error, privacy: .public)")
        }
        scheduler.watch(hosts)
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        var consoleUID: uid_t = 0
        guard SCDynamicStoreCopyConsoleUser(nil, &consoleUID, nil) != nil,
              consoleUID != 0, connection.effectiveUserIdentifier == consoleUID else { return false }
        connection.exportedInterface = NSXPCInterface(with: BlockRPC.self)
        connection.exportedObject = scheduler.endpoint
        connection.resume()
        return true
    }
}

// The installer pins the signed UI's exact code hash in the root-owned launchd plist.
guard geteuid() == 0, CommandLine.arguments.count == 2 else { exit(EX_USAGE) }
let requirement = CommandLine.arguments[1]
guard requirement.range(of: #"^cdhash H"[a-f0-9]{40}"$"#, options: .regularExpression) != nil else { exit(EX_CONFIG) }
let storage = URL(fileURLWithPath: "/private/var/db/dk.sorenlouv.SiteHours", isDirectory: true)
umask(0o077)
try FileManager.default.createDirectory(at: storage, withIntermediateDirectories: true,
                                        attributes: [.posixPermissions: 0o700])
private let daemon = Daemon(directory: storage)
let listener = NSXPCListener(machServiceName: serviceName)
listener.setConnectionCodeSigningRequirement(requirement)
listener.delegate = daemon
daemon.scheduler.start()
listener.resume()
dispatchMain()
