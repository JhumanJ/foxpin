import AppKit
import FoxpinCore
import FoxpinMac
import Testing

@MainActor
struct PermissionDragTests {
    private let fm = FileManager.default

    private func withBundle(_ body: (URL) throws -> Void) throws {
        let home = fm.temporaryDirectory.appendingPathComponent("Foxpin glissé \(UUID())", isDirectory: true)
        defer { try? fm.removeItem(at: home) }
        let app = home.appendingPathComponent("Foxpin.app", isDirectory: true)
        let executable = app.appendingPathComponent("Contents/MacOS/Foxpin")
        try fm.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: executable)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        try writeInfo(app)
        try body(app)
    }

    private func writeInfo(_ app: URL, id: String = Product.bundleID, executable: String = "Foxpin") throws {
        let plist = [
            "CFBundleIdentifier": id, "CFBundleExecutable": executable, "CFBundleName": "Foxpin",
            "CFBundleVersion": "1", "CFBundlePackageType": "APPL",
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: app.appendingPathComponent("Contents/Info.plist"))
    }

    @Test func dragCarriesOneResolvedFileURLAndNoImage() throws {
        try withBundle { app in
            let alias = app.deletingLastPathComponent().appendingPathComponent("Essai.app")
            try fm.createSymbolicLink(at: alias, withDestinationURL: app)
            let view = PermissionDragIcon(bundleURL: alias)
            let item = try #require(view.makeDraggingItem())
            let writer = try #require(item.item as? NSURL)
            let expected = app.resolvingSymlinksInPath().standardizedFileURL
            #expect(writer.isFileURL && writer.path == expected.path)
            #expect(item.draggingFrame.width >= 80 && item.draggingFrame.height >= 80)
            #expect(item.imageComponents?.count == 1)

            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            board.clearContents()
            try #require(board.writeObjects([writer]))
            let entries = try #require(board.pasteboardItems)
            try #require(entries.count == 1)
            #expect(entries[0].types.contains(.fileURL))
            #expect(!entries[0].types.contains(.png) && !entries[0].types.contains(.tiff))
            let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
            #expect(files?.count == 1 && files?.first?.path == expected.path)
        }
    }

    @Test func rejectsInvalidOrReplacedBundles() throws {
        let remote = try #require(URL(string: "https://example.org/Foxpin.app"))
        #expect(PermissionDragIcon(bundleURL: remote).makeDraggingItem() == nil)
        try withBundle { app in
            let view = PermissionDragIcon(bundleURL: app)
            try #require(view.makeDraggingItem() != nil)
            try writeInfo(app, id: "org.example.other")
            #expect(view.makeDraggingItem() == nil)
            try writeInfo(app, executable: "Other")
            #expect(view.makeDraggingItem() == nil)
            try writeInfo(app)
            let executable = app.appendingPathComponent("Contents/MacOS/Foxpin")
            try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: executable.path)
            #expect(view.makeDraggingItem() == nil)
            try fm.removeItem(at: executable)
            #expect(view.makeDraggingItem() == nil)
            try fm.createSymbolicLink(at: executable, withDestinationURL: URL(fileURLWithPath: "/usr/bin/true"))
            #expect(view.makeDraggingItem() == nil)
            try fm.removeItem(at: app)
            #expect(view.makeDraggingItem() == nil)
        }
    }

    @Test func accessibilityAndKeyboardUseFinderFallback() throws {
        try withBundle { app in
            let view = PermissionDragIcon(bundleURL: app)
            #expect(view.acceptsFirstMouse(for: nil))
            #expect(!view.needsPanelToBecomeKey && !view.mouseDownCanMoveWindow)
            #expect(view.acceptsFirstResponder && view.accessibilityRole() == .button)
            #expect(!view.accessibilityPerformPress())
            var calls = 0
            view.onAccessibleAction = { calls += 1 }
            #expect(view.accessibilityPerformPress())
            for (key, code) in [(" ", UInt16(49)), ("\r", UInt16(36))] {
                let event = try #require(
                    NSEvent.keyEvent(
                        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                        context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code
                    ))
                view.keyDown(with: event)
            }
            #expect(calls == 3)
        }
    }
}
