import AppKit
import FoxpinCore
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

enum Images {
    private static func png(_ image: CGImage) throws -> Data {
        guard image.width > 0, image.height > 0, image.width * image.height < 200_000_000,
            let thumbnail = CGContext(
                data: nil, width: 12, height: 12, bitsPerComponent: 8, bytesPerRow: 48,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw Reason.assetMissing }
        thumbnail.interpolationQuality = .medium
        thumbnail.draw(image, in: CGRect(x: 0, y: 0, width: 12, height: 12))
        guard let memory = thumbnail.data else { throw Reason.assetMissing }
        let bytes = memory.assumingMemoryBound(to: UInt8.self)
        guard
            (0..<144).contains(where: {
                bytes[$0 * 4 + 3] > 16 && (bytes[$0 * 4] > 2 || bytes[$0 * 4 + 1] > 2 || bytes[$0 * 4 + 2] > 2)
            })
        else { throw Reason.assetMissing }
        let data = NSMutableData()
        guard let dst = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            throw Reason.assetMissing
        }
        CGImageDestinationAddImage(dst, image, nil)
        guard CGImageDestinationFinalize(dst), data.length > 0 else { throw Reason.assetMissing }
        return data as Data
    }

    static func encode(
        _ image: CGImage, mode: ImageMode, window: Box, point: Point, region: Box?,
        element: Box?
    ) throws -> (ImagePair, Assets) {
        let pixels = Box(0, 0, Double(image.width), Double(image.height))
        guard mode != .off,
            abs(window.width / pixels.width * pixels.height - window.height) < max(3, window.height * 0.02),
            let area = Geometry.crop(point: point, region: region, element: element, window: window, pixels: pixels),
            let crop = image.cropping(to: area.px.cg)
        else { throw Reason.assetMissing }
        let bytes = try png(crop)
        var assets = Assets()
        assets.cropRectPt = area.pt
        assets.pointInCropPx = Point(
            (point.x - area.pt.x) * pixels.width / window.width, (point.y - area.pt.y) * pixels.height / window.height)
        let local = Box(0, 0, Double(crop.width), Double(crop.height))
        if let rect = region ?? element, rect.valid, rect.cg.intersects(area.pt.cg) {
            assets.targetInCropPx = rect.projected(from: area.pt, to: local)
        }
        let full = mode == .window ? try png(image) : nil
        return (ImagePair(crop: bytes, window: full), assets)
    }

    /// Redact the source once, before either PNG is produced. The capture is
    /// top-down in screen coordinates, while CGContext draws from the bottom.
    static func redacted(_ image: CGImage, window: Box, masks: [Box]) throws -> CGImage {
        guard !masks.isEmpty else { return image }
        guard window.valid,
            let surface = CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw Reason.assetMissing }
        let pixels = Box(0, 0, Double(image.width), Double(image.height))
        surface.interpolationQuality = .none
        surface.setShouldAntialias(false)
        surface.setBlendMode(.copy)
        surface.draw(image, in: pixels.cg)
        surface.setFillColor(red: 0.25, green: 0.23, blue: 0.22, alpha: 1)
        for mask in masks {
            guard mask.valid, window.cg.intersects(mask.cg) else { throw Reason.assetMissing }
            let projected = mask.projected(from: window, to: pixels)
            surface.fill(projected.appKit(primaryHeight: pixels.height).integral)
        }
        guard let result = surface.makeImage() else { throw Reason.assetMissing }
        return result
    }

    static func candidate(_ window: WindowTarget, mode: ImageMode) async -> SCWindow? {
        guard mode != .off, Permissions.screen, !Task.isCancelled else { return nil }
        let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        return content?.windows.first(where: {
            $0.windowID == window.id && $0.owningApplication?.processID == window.pid
        })
    }
    static func capture(
        _ selected: SCWindow?, window: WindowTarget, mode: ImageMode,
        point: Point, region: Box?, element: Box?, selfAssessment: SelfCapture.Assessment? = nil
    ) async throws -> (ImagePair, Assets) {
        guard mode != .off, let selected, !Task.isCancelled else { throw Reason.assetMissing }
        if window.pid == getpid() {
            if selfAssessment?.sensitive == true { throw Reason.sensitive }
            guard selfAssessment?.allowPixels == true else { throw Reason.assetMissing }
        }
        guard selected.windowID == window.id, selected.owningApplication?.processID == window.pid,
            window.matches(point), abs(selected.frame.width - window.bounds.width) < 3,
            abs(selected.frame.height - window.bounds.height) < 3
        else { throw Reason.targetChanged }
        // Desktop-independent capture includes exactly one window, never our panels or a neighbour.
        let filter = SCContentFilter(desktopIndependentWindow: selected)
        let config = SCStreamConfiguration()
        let ratio = max(1, Double(filter.pointPixelScale))
        config.width = Int((window.bounds.width * ratio).rounded())
        config.height = Int((window.bounds.height * ratio).rounded())
        guard config.width > 0, config.height > 0, config.width * config.height < 100_000_000 else {
            throw Reason.assetMissing
        }
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        config.ignoreGlobalClipSingleWindow = true
        if #available(macOS 14.2, *) { config.includeChildWindows = false }
        var image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        try Task.checkCancellation()
        guard window.matches(point) else { throw Reason.targetChanged }
        if window.pid == getpid() {
            let current = await SelfCapture.assessment(window, point: point, region: region)
            if current.sensitive { throw Reason.sensitive }
            guard current.allowPixels, current == selfAssessment,
                image.width == config.width, image.height == config.height
            else { throw Reason.targetChanged }
            try Task.checkCancellation()
            image = try redacted(image, window: window.bounds, masks: current.masks)
        }
        return try encode(image, mode: mode, window: window.bounds, point: point, region: region, element: element)
    }
}
