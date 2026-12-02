import AppKit
import XCTest
@testable import Curfew

final class AboutTests: XCTestCase {
    func testTheAboutPanelShowsTheCommitInPlaceOfTheBuildNumber() {
        let info: [String: Any] = ["CFBundleShortVersionString": "1.1", "CFBundleVersion": "2", "CurfewRevision": "21e8e5c"]
        XCTAssertEqual(aboutPanelOptions(info)[.version] as? String, "21e8e5c")
        XCTAssertNil(aboutPanelOptions(info)[.applicationVersion], "the version itself comes from the app as usual")
    }

    @MainActor
    func testTheStandardPanelDisplaysTheCommit() throws {
        let app = TestApplication.start()
        let before = Set(app.windows.map(ObjectIdentifier.init))
        app.orderFrontStandardAboutPanel(options: aboutPanelOptions(["CurfewRevision": "21e8e5c"]))
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let panel = try XCTUnwrap(app.windows.first { !before.contains(ObjectIdentifier($0)) })
        defer { panel.close() }
        func texts(_ view: NSView) -> [String] {
            let own = (view as? NSTextField)?.stringValue ?? (view as? NSTextView)?.string
            return (own.map { [$0] } ?? []) + view.subviews.flatMap(texts)
        }
        let shown = texts(try XCTUnwrap(panel.contentView))
        XCTAssertTrue(shown.contains { $0.hasPrefix("Version ") && $0.hasSuffix("(21e8e5c)") }, "\(shown)")
    }

    func testABuildWithoutACommitShowsTheBuildNumber() {
        XCTAssertTrue(aboutPanelOptions(["CFBundleVersion": "2"]).isEmpty)
        XCTAssertTrue(aboutPanelOptions(["CurfewRevision": ""]).isEmpty)
        XCTAssertTrue(aboutPanelOptions(nil).isEmpty)
    }
}
