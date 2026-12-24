import FoxpinCore
import SwiftUI

extension HUDState {
    var showsHint: Bool { expanded || !pointing || siteOffer != nil || backupWarning != nil }
    var shortInvitation: Bool { chromePrompt == .offer && !showsHint }
    var accessorySize: CGSize? {
        guard state == .live, mode == .compact, showsHint || chromePrompt != nil else { return nil }
        if shortInvitation { return ChromePromptView.compactSize }
        let detailOnly = chromePrompt == nil && pointing && siteOffer == nil && backupWarning == nil
        var height: CGFloat = showsHint ? 44 : 0
        if chromePrompt != nil { height += ChromePromptView.height + (showsHint ? 6 : 0) }
        return CGSize(width: detailOnly ? 284 : 428, height: height)
    }
}

/// A distinct window leaves the area on either side of the control strip available for pointing.
struct PillAccessory: View {
    @ObservedObject var hud: HUDState
    let action: (HUDState.Action) -> Void
    var siteMenu: (SiteOffer) -> Void = { _ in }
    var connectChrome: () -> Void = {}
    var dismissChrome: () -> Void = {}

    var body: some View {
        if let size = hud.accessorySize {
            VStack(spacing: 6) {
                if let prompt = hud.chromePrompt {
                    ChromePromptView(
                        prompt: prompt, connect: connectChrome, dismiss: dismissChrome, compact: hud.shortInvitation)
                }
                if hud.showsHint { hint }
            }
            .frame(width: size.width, height: size.height)
        }
    }

    private var hint: some View {
        let text = hud.backupWarning ?? (hud.pointing && hud.expanded ? hud.lastMarker ?? hud.caption : hud.caption)
        return HStack(spacing: 10) {
            Image(systemName: !hud.pointing || hud.backupWarning != nil ? "exclamationmark.triangle.fill" : "scope")
                .foregroundStyle(Color.apricot)
            Text(verbatim: text).font(.system(size: 12.5, weight: .medium)).lineLimit(2)
                .minimumScaleFactor(0.85).help(text).frame(maxWidth: .infinity, alignment: .leading)
            if !hud.pointing && hud.action != .none {
                Button(hud.action == .pointingAccess ? localizedText("Accessibilité") : hud.action.title) {
                    action(hud.action)
                }.accessibilityLabel(hud.action.title)
            } else if let offer = hud.siteOffer {
                Button {
                    siteMenu(offer)
                } label: {
                    Label(localizedText("Autoriser"), systemImage: "globe")
                }
                .help(localizedText("Autoriser le site dans le menu"))
                .accessibilityLabel(localizedText("Accès au site"))
                .accessibilityValue(Text(verbatim: offer.origin))
            }
            if hud.expanded || hud.backupWarning != nil {
                Button {
                    hud.backupWarning = nil
                    hud.expanded = false
                } label: {
                    Image(systemName: "xmark").frame(width: 24, height: 28).contentShape(Rectangle())
                }.accessibilityLabel(localizedText("Fermer"))
            }
        }
        .buttonStyle(.plain)
        .font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.apricot)
        .padding(.horizontal, 15).frame(height: 44)
        .background(Color.ink, in: RoundedRectangle(cornerRadius: 16))
    }
}
