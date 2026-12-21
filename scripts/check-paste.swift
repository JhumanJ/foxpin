import AppKit
import Foundation

// A different process reads the named test pasteboard after the writer has quit.
// Do not read, save, or restore the user's general pasteboard.
let fixture = try String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8)
guard let root = ProcessInfo.processInfo.environment["FOXPIN_HOME"] else { exit(2) }
let name = try String(contentsOfFile: root + "/pasteboard-name", encoding: .utf8)
guard name.hasPrefix("net.nahum.foxpin.tests.") else { exit(2) }
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let board = NSPasteboard(name: NSPasteboard.Name(name))
defer { board.releaseGlobally() }
let editor = NSTextView(frame: NSRect(x: 0, y: 0, width: 900, height: 650))
editor.isRichText = false
guard editor.string.isEmpty, board.pasteboardItems?.count == 1, board.pasteboardItems?.first?.types == [.string],
    editor.readSelection(from: board, type: .string), editor.string.utf8.elementsEqual(fixture.utf8)
else {
    print("Échec du collage de test", editor.string.utf8.count, "octets lus sur", fixture.utf8.count)
    board.releaseGlobally()
    exit(1)
}
print("Collage AppKit · éditeur vierge après fermeture · \(fixture.utf8.count) octets identiques")
