import AppKit
import SwiftUI
import XCTest
@testable import Curfew

final class DayTrackTests: XCTestCase {
    func testWindowLength() {
        XCTAssertEqual(windowLength(10 * 60, 14 * 60), 240)
        XCTAssertEqual(windowLength(22 * 60, 2 * 60), 240)
        XCTAssertEqual(windowLength(18 * 60, 0), 360)
        XCTAssertEqual(windowLength(9 * 60, 9 * 60), 1440)
    }

    func testTheLayoutKeepsAWindowInOnePiece() {
        XCTAssertEqual(DayLayout.fitting(start: 10 * 60, end: 14 * 60).origin, 0)
        XCTAssertEqual(DayLayout.fitting(start: 18 * 60, end: 0).origin, 0, "a window that ends at midnight fits from midnight")
        XCTAssertEqual(DayLayout.fitting(start: 22 * 60, end: 2 * 60).origin, 720)
        XCTAssertEqual(DayLayout.fitting(start: 0, end: 0).origin, 0, "a whole day from midnight")
        XCTAssertEqual(DayLayout.fitting(start: 20 * 60, end: 14 * 60, current: DayLayout(origin: 720)).origin, 720,
                       "a window past both midnight and noon keeps its layout")
        XCTAssertEqual(DayLayout.fitting(start: 20 * 60, end: 14 * 60).origin, 0)
    }

    func testPlacesOnANoonToNoonTrack() {
        let noon = DayLayout(origin: 720)
        XCTAssertEqual(noon.place(22 * 60), 600)
        XCTAssertEqual(noon.place(2 * 60), 840)
        XCTAssertEqual(noon.minute(at: 600), 22 * 60)
        XCTAssertEqual(noon.minute(at: 1440 % 1440), 720)
    }

    func testStepsLandOnQuarterHours() {
        XCTAssertEqual(stepped(9 * 60, by: 15), 9 * 60 + 15)
        XCTAssertEqual(stepped(9 * 60 + 10, by: 15), 9 * 60 + 15)
        XCTAssertEqual(stepped(9 * 60 + 10, by: -15), 9 * 60)
        XCTAssertEqual(stepped(0, by: -15), 23 * 60 + 45)
        XCTAssertEqual(stepped(23 * 60 + 45, by: 15), 0)
        XCTAssertEqual(stepped(9 * 60 + 10, by: 60), 10 * 60)
    }
}

/// Drags on a track hosted in an off-screen window, the way a person would.
@MainActor
final class DayTrackInputTests: XCTestCase {
    private final class Box: ObservableObject {
        @Published var start: Int
        @Published var end: Int
        init(_ start: Int, _ end: Int) {
            self.start = start
            self.end = end
        }
    }

    private struct Harness: View {
        @ObservedObject var box: Box
        var body: some View {
            DayTrackBar(start: $box.start, end: $box.end)
                .frame(width: Self.width)
                .environment(\.locale, Locale(identifier: "da_DK"))
        }
        static let width: CGFloat = 400
    }

    private var window: NSWindow!
    private let height: CGFloat = 60

    override func tearDown() {
        window?.orderOut(nil)
        window = nil
    }

    /// A borderless window never becomes key, so it takes clicks as they come. A window that can
    /// become key would treat the first click of an inactive app as activating it.
    private func host(_ box: Box) {
        _ = NSApplication.shared
        window = NSWindow(contentRect: CGRect(x: -4000, y: -4000, width: Harness.width, height: height),
                          styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentViewController = NSHostingController(rootView: Harness(box: box))
        window.orderFrontRegardless()
        settle()
    }

    private func settle(_ seconds: TimeInterval = 0.2) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    /// The point in the window over a place on the track, in minutes from its left end.
    private func point(_ place: Int) -> CGPoint {
        let knob = DayTrackBar.knob
        let span = Harness.width - knob
        // Window coordinates start at the bottom, and the track is the top row of the view.
        let top = window.contentView?.bounds.height ?? height
        return CGPoint(x: knob / 2 + span * CGFloat(place) / 1440, y: top - knob / 2)
    }

    private func mouse(_ type: NSEvent.EventType, _ location: CGPoint) {
        let event = NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        window.sendEvent(event)
        settle(0.03)
    }

    private func drag(from: Int, to: Int) {
        mouse(.leftMouseDown, point(from))
        for step in 1...6 { mouse(.leftMouseDragged, point(from + (to - from) * step / 6)) }
        mouse(.leftMouseUp, point(to))
        // Lets the track lay itself out again.
        settle(0.5)
    }

    func testTenToTwo() {
        let box = Box(10 * 60, 12 * 60)
        host(box)
        drag(from: 12 * 60, to: 14 * 60)
        XCTAssertEqual(box.start, 10 * 60)
        XCTAssertEqual(box.end, 14 * 60)
    }

    func testTenInTheEveningToTwoAtNightFromADaytimeWindow() {
        let box = Box(10 * 60, 14 * 60)
        host(box)
        drag(from: 10 * 60, to: 22 * 60)
        XCTAssertEqual(box.start, 22 * 60)
        drag(from: 14 * 60, to: 2 * 60)
        XCTAssertEqual(box.end, 2 * 60)
        // The night is now drawn from noon to noon: 22.00 sits 10 hours from the left end.
        drag(from: 10 * 60, to: 11 * 60)
        XCTAssertEqual(box.start, 23 * 60, "the start is where the noon-to-noon track draws it")
        XCTAssertEqual(box.end, 2 * 60)
    }

    func testANightOpensFromNoonAndItsEndsCanBeDragged() {
        let box = Box(23 * 60, 7 * 60)
        host(box)
        // 23.00 is 11 hours from noon, 07.00 is 19 hours from noon.
        drag(from: 19 * 60, to: 14 * 60)
        XCTAssertEqual(box.end, 2 * 60)
        drag(from: 11 * 60, to: 10 * 60)
        XCTAssertEqual(box.start, 22 * 60)
    }

    func testDraggingTheWindowMovesBothEnds() {
        let box = Box(10 * 60, 14 * 60)
        host(box)
        drag(from: 12 * 60, to: 15 * 60)
        XCTAssertEqual(box.start, 13 * 60)
        XCTAssertEqual(box.end, 17 * 60)
        drag(from: 15 * 60, to: 23 * 60)
        XCTAssertEqual(box.start, 20 * 60, "the window stops at the end of the track")
        XCTAssertEqual(box.end, 0)
    }

    func testADragThatStartsNearAnEndMovesThatEnd() {
        let box = Box(10 * 60, 14 * 60)
        host(box)
        drag(from: 13 * 60 + 45, to: 16 * 60)
        XCTAssertEqual(box.start, 10 * 60)
        XCTAssertEqual(box.end, 16 * 60)
    }

    func testClickingTheTrackMovesTheNearerEnd() {
        let box = Box(10 * 60, 14 * 60)
        host(box)
        drag(from: 18 * 60, to: 18 * 60)
        XCTAssertEqual(box.start, 10 * 60)
        XCTAssertEqual(box.end, 18 * 60)
    }

    func testAnEndStopsBeforeTheOther() {
        let box = Box(10 * 60, 14 * 60)
        host(box)
        drag(from: 14 * 60, to: 10 * 60)
        XCTAssertNotEqual(box.end, box.start)
    }
}
