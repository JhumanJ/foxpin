import AppKit
import FoxpinCore
import FoxpinMac
import SwiftUI

struct Card<Content: View>: View {
    private let content: Content
    init(@ViewBuilder _ body: () -> Content) { content = body() }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.sectionFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: .black.opacity(0.035), radius: 5, y: 2)
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.line, lineWidth: 0.7))
    }
}
struct Row<Accessory: View>: View {
    var symbol: String
    var title: String
    var detail: String
    let accessory: Accessory
    let verticalPadding: CGFloat
    init(
        _ symbol: String, _ title: String, _ detail: String = "", verticalPadding: CGFloat = 14,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.verticalPadding = verticalPadding
        self.symbol = symbol
        self.title = title
        self.detail = detail
        self.accessory = accessory()
    }
    var body: some View {
        HStack(spacing: 13) {
            Image(systemName: symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(Color.muted)
                .frame(width: 24, alignment: .center).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 13.5, weight: .semibold))
                if !detail.isEmpty {
                    Text(detail).font(.system(size: 12)).foregroundStyle(Color.muted).fixedSize(
                        horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 6)
            accessory.fixedSize()
        }.padding(.horizontal, 16).padding(.vertical, verticalPadding)
    }
}
struct Rule: View {
    var body: some View {
        Color.line.frame(height: 1).padding(.leading, 54).padding(.trailing, 16).accessibilityHidden(true)
    }
}
struct LabelTitle: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        Text(title).font(.system(size: 13, weight: .semibold)).padding(.top, 3).padding(.leading, 1)
    }
}
struct Hint: View {
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 12)).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
            .lineSpacing(2)
    }
}
struct KeyBadge: View {
    let value: String
    init(_ value: String) { self.value = value }
    var body: some View {
        Text(value).font(.system(size: 12, weight: .semibold, design: .rounded))
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.line, lineWidth: 0.7))
    }
}
struct Readiness: View {
    var label: String
    var ready: Bool?
    init(_ label: String, _ ready: Bool?) {
        self.label = label
        self.ready = ready
    }
    var body: some View {
        HStack(spacing: 5) {
            Image(
                systemName: ready == true
                    ? "checkmark.circle.fill" : ready == false ? "exclamationmark.circle" : "minus.circle")
            Text(label)
        }.font(.system(size: 12, weight: .medium)).foregroundStyle(
            ready == true ? Color.success : ready == false ? Color.rust : Color.muted)
    }
}
struct TextSetting: View {
    var label: String
    var hint: String
    var placeholder: String
    @Binding var value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(label).fontWeight(.medium)
            TextField(placeholder, text: $value, axis: .vertical).lineLimit(1...4).textFieldStyle(SoftFieldStyle())
                .autocorrectionDisabled()
            Hint(hint)
        }.padding(16)
    }
}

extension WorkspaceView {
    @ViewBuilder var notices: some View {
        if !studio.settingsAvailable {
            HStack {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(Color.rust)
                Text(
                    localizedText(
                        "Réglages illisibles. Les modifications restent temporaires et la suppression automatique est suspendue."
                    )
                )
                .font(.callout).fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button(localizedText("Afficher le fichier")) {
                    NSWorkspace.shared.activateFileViewerSelecting([
                        studio.archive.root.appendingPathComponent("preferences.json")
                    ])
                }
            }.padding(12).background(Color.mandarine.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
                .padding(.horizontal, 22).padding(.bottom, 12)
        }
        if let notice = studio.notice {
            HStack(spacing: 8) {
                Image(systemName: "info.circle.fill").foregroundStyle(Color.rust)
                Text(notice).font(.callout).fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button {
                    studio.notice = nil
                } label: {
                    Image(systemName: "xmark").font(.caption)
                }.buttonStyle(.plain).accessibilityLabel(localizedText("Fermer"))
            }.padding(11).background(Color.mandarine.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
                .padding(.horizontal, 22).padding(.bottom, 12)
        }
    }
}

@MainActor final class WorkspaceWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    func open(_ screen: Screen, studio: Studio) {
        studio.screen = screen
        studio.refreshPermissions()
        if screen == .history { studio.refreshHistory(focus: studio.failureID) }
        if window == nil {
            let win = Self.make(studio: studio)
            win.center()
            win.setFrameAutosaveName("FoxpinWorkspace")
            win.delegate = self
            window = win
        }
        guard let window else { return }
        if NSApp.isHidden { NSApp.unhide(nil) }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    static func make(studio: Studio, origin: NSPoint = .zero) -> NSWindow {
        let frame = NSRect(origin: origin, size: NSSize(width: 980, height: 710))
        let win = NSWindow(
            contentRect: frame, styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        win.title = "Foxpin"
        win.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.titlebarSeparatorStyle = .none
        win.backgroundColor = NSColor(Color.surface)
        win.isReleasedWhenClosed = false
        win.isMovableByWindowBackground = false
        win.contentView = NSHostingView(rootView: WorkspaceView(studio: studio))
        win.setContentSize(frame.size)
        win.contentMinSize = NSSize(width: 900, height: 610)
        return win
    }
}

struct SoftFieldStyle: TextFieldStyle {
    @FocusState private var active: Bool
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration.textFieldStyle(.plain)
            .focused($active)
            .padding(.vertical, 8).padding(.horizontal, 10)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 9))
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(active ? Color.mandarine : Color.line, lineWidth: active ? 1.5 : 1))
    }
}

struct ChoiceBar: View {
    private let first: String
    private let last: String
    @Binding var second: Bool
    init(_ first: String, _ last: String, second: Binding<Bool>) {
        self.first = first
        self.last = last
        _second = second
    }
    var body: some View {
        HStack(spacing: 0) {
            option(first, selected: !second) { second = false }
            option(last, selected: second) { second = true }
        }
        .padding(3).background(Color.controlFill, in: RoundedRectangle(cornerRadius: 11))
        .accessibilityElement(children: .contain)
    }
    private func option(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 12.5, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? Color.primary : Color.muted)
                .padding(.horizontal, 14).frame(height: 27)
                .background {
                    if selected {
                        RoundedRectangle(cornerRadius: 8).fill(Color.elevated)
                            .shadow(color: .black.opacity(0.10), radius: 2, y: 1)
                    }
                }
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }
}
