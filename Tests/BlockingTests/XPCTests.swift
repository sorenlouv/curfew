import XCTest
@testable import Blocking

final class XPCTests: XCTestCase {
    final class Delegate: NSObject, NSXPCListenerDelegate {
        let endpoint: ServiceEndpoint
        init(_ endpoint: ServiceEndpoint) { self.endpoint = endpoint }
        func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
            connection.exportedInterface = NSXPCInterface(with: BlockRPC.self)
            connection.exportedObject = endpoint
            connection.resume()
            return true
        }
    }

    func testAppProtocolOverAnonymousMachConnection() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let hosts = directory.appendingPathComponent("hosts")
        try Data("127.0.0.1 localhost\n".utf8).write(to: hosts)
        let service = BlockService(file: directory.appendingPathComponent("state"), hosts: HostsFile(file: hosts, flush: {}))
        let delegate = Delegate(ServiceEndpoint(service: service, queue: DispatchQueue(label: "test.session")))
        let listener = NSXPCListener.anonymous()
        listener.delegate = delegate
        listener.resume()
        defer { listener.invalidate() }
        let client = NSXPCConnection(listenerEndpoint: listener.endpoint)
        client.remoteObjectInterface = NSXPCInterface(with: BlockRPC.self)
        client.resume()
        defer { client.invalidate() }
        let ack = expectation(description: "ad hoc session persisted and applied")
        let stub = client.remoteObjectProxyWithErrorHandler { error in
            XCTFail(error.localizedDescription)
            ack.fulfill()
        } as! BlockRPC
        let request = try JSONEncoder().encode(Command.start(id: UUID(), sites: Sites.news, minutes: 30))
        stub.perform(request) { bytes in
            do {
                let reply = try JSONDecoder().decode(Reply.self, from: bytes)
                XCTAssertNil(reply.error)
                XCTAssertTrue(try XCTUnwrap(reply.state).blockedSites.isSuperset(of: Sites.news))
                XCTAssertTrue(try String(contentsOf: hosts).contains("::\tdr.dk\n"))
            } catch { XCTFail(error.localizedDescription) }
            ack.fulfill()
        }
        withExtendedLifetime(delegate) { wait(for: [ack], timeout: 5) }
    }
}
