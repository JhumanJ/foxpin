import AppKit
import FoxpinCore

@MainActor package enum Clipboard {
    @discardableResult
    package static func write(_ text: String, to board: NSPasteboard = .general) -> Bool {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        let item = NSPasteboardItem()
        guard item.setString(text, forType: .string) else { return false }
        let generation = board.clearContents()
        guard board.writeObjects([item]) else { return false }
        // Verify ownership and type without reading the user's clipboard contents.
        return board.changeCount == generation && board.availableType(from: [.string]) == .string
            && board.pasteboardItems?.count == 1
    }
}
