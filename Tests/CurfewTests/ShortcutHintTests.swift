import AppKit
import SwiftUI
import XCTest
@testable import Curfew

@MainActor
final class ShortcutHintTests: XCTestCase {
    func testHintsWriteShortcutsAsOnTheKeyboard() {
        XCTAssertEqual(hintKeys(KeyboardShortcut("n", modifiers: .command)), ["⌘", "N"])
        XCTAssertEqual(hintKeys(KeyboardShortcut("1", modifiers: .command)), ["⌘", "1"])
        XCTAssertEqual(hintKeys(.defaultAction), ["return"])
        XCTAssertEqual(hintKeys(.cancelAction), ["esc"])
        XCTAssertEqual(hintKeys(KeyboardShortcut("z", modifiers: [.command, .shift])), ["⇧", "⌘", "Z"])
    }

    /// ⌘ on its own shows the hints after a moment, and they stay through ⌘ shortcuts until ⌘ is let go.
    /// A key pressed before they show, or another modifier, keeps them hidden.
    func testHoldingCommandAloneShowsTheHints() {
        let command = CommandKey(delay: 0.1)
        command.handle(flags(.command))
        XCTAssertFalse(command.held, "not at once, so a quick ⌘N doesn't flash them")
        wait(0.3)
        XCTAssertTrue(command.held)
        command.handle(key("2"))
        XCTAssertTrue(command.held, "⌘2 keeps them, so the next shortcut can be read")
        command.handle(flags([.command, .capsLock]))
        XCTAssertTrue(command.held, "Caps Lock doesn't hide them")
        command.handle(click())
        XCTAssertFalse(command.held, "a click hides them")
        command.handle(flags([]))
        command.handle(flags(.command))
        command.handle(key("n"))
        wait(0.3)
        XCTAssertFalse(command.held, "a key pressed before the moment passed keeps them hidden")
        command.handle(flags([.command, .shift]))
        wait(0.3)
        XCTAssertFalse(command.held, "⌘ with another modifier is a shortcut being typed")
        command.handle(flags([.command, .capsLock]))
        wait(0.3)
        XCTAssertTrue(command.held, "Caps Lock doesn't count")
        command.handle(flags([]))
        XCTAssertFalse(command.held, "releasing ⌘ hides them")
    }

    private func wait(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    private func flags(_ modifiers: NSEvent.ModifierFlags) -> NSEvent {
        NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
                         characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 55)!
    }

    private func click() -> NSEvent {
        NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil,
                           eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    private func key(_ character: String) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil,
                         characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: 45)!
    }
}
