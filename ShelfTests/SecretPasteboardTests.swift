import Testing
import UIKit
@testable import Shelf

/// A sign-in link holds a password, so it must not stay on the clipboard.
@MainActor
struct SecretPasteboardTests {
    private let board = UIPasteboard.withUniqueName()

    @Test func leavesTheClipboardAfterAWhile() async throws {
        SecretPasteboard.copy("shelf://secret", to: board, clearAfter: .milliseconds(50))
        #expect(board.string == "shelf://secret")
        try await Task.sleep(for: .milliseconds(400))
        #expect(board.string == nil)
    }

    @Test func leavesTheClipboardWhenShelfQuits() {
        SecretPasteboard.copy("shelf://secret", to: board)
        NotificationCenter.default.post(name: UIApplication.willTerminateNotification, object: nil)
        #expect(board.string == nil)
    }

    @Test func leavesWhatWasCopiedSinceAlone() async throws {
        SecretPasteboard.copy("shelf://secret", to: board, clearAfter: .milliseconds(50))
        board.string = "Something else"
        try await Task.sleep(for: .milliseconds(400))
        #expect(board.string == "Something else")
    }
}
