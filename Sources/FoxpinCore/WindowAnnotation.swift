import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A display-only overlay in top-down window pixels. Never use the padded crop as the target.
package struct WindowAnnotation {
    enum Target: Equatable {
        case frame(CGRect)
        case click(CGPoint)
    }

    let target: Target
    private let scale: CGFloat

    init?(_ marker: Marker, width: Int, height: Int) {
        guard marker.canHaveImage, !marker.warnings.contains(.targetChanged),
            let window = marker.app?.windowPt, window.valid,
            let point = marker.screenPointPt, window.contains(point),
            width > 0, height > 0,
            abs(window.width / Double(width) * Double(height) - window.height) < max(3, window.height * 0.02)
        else { return nil }

        let pixels = Box(0, 0, Double(width), Double(height))
        let sx = pixels.width / window.width
        let sy = pixels.height / window.height
        scale = min(3, max(1, sx))
        if marker.kind == .region {
            guard let region = marker.regionPt, region.valid, window.cg.contains(region.cg) else { return nil }
            target = .frame(region.projected(from: window, to: pixels).cg)
            return
        }

        let click = CGPoint(x: (point.x - window.x) * sx, y: (point.y - window.y) * sy)
        let element: CGRect?
        if let crop = marker.assets.cropRectPt, let local = marker.assets.targetInCropPx {
            // The crop comes from this same PNG. Only its origin needs converting from screen points.
            let origin = crop.projected(from: window, to: pixels)
            element = local.cg.offsetBy(dx: origin.x, dy: origin.y)
        } else {
            element = marker.ax?.rectPt?.projected(from: window, to: pixels).cg
        }
        if let element, element.insetBy(dx: -2 * sx, dy: -2 * sy).contains(click),
            element.width * element.height < pixels.width * pixels.height * 0.8,
            !element.intersection(pixels.cg).isEmpty
        {
            target = .frame(element.intersection(pixels.cg))
        } else {
            target = .click(click)
        }
    }

    package static func render(_ png: Data, for marker: Marker) -> Data? {
        guard let source = CGImageSourceCreateWithData(png as CFData, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
            image.width <= 65_536, image.height <= 65_536, image.width * image.height < 100_000_000,
            let outline = WindowAnnotation(marker, width: image.width, height: image.height)
        else { return nil }
        return outline.draw(on: image)
    }

    private func draw(on image: CGImage) -> Data? {
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpaceCreateDeviceRGB()
        guard
            let context = CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let canvas = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.draw(image, in: canvas)
        context.translateBy(x: 0, y: canvas.height)
        context.scaleBy(x: 1, y: -1)

        let path: CGPath
        switch target {
        case .frame(let rect):
            // Keep the stroke outside the selection wherever the window has room.
            let pad = 3 * scale
            let frame = rect.insetBy(dx: -pad, dy: -pad).intersection(canvas.insetBy(dx: pad, dy: pad))
            guard !frame.isEmpty else { return nil }
            let radius = min(pad, frame.width / 2, frame.height / 2)
            path = CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil)
        case .click(let point):
            let circle = CGRect(origin: point, size: .zero).insetBy(dx: -10 * scale, dy: -10 * scale)
            path = CGPath(ellipseIn: circle, transform: nil)
        }
        func stroke(_ width: CGFloat, _ color: CGColor) {
            context.addPath(path)
            context.setLineWidth(width * scale)
            context.setStrokeColor(color)
            context.strokePath()
        }
        stroke(5.5, CGColor(gray: 0, alpha: 0.45))
        stroke(4.5, CGColor(gray: 1, alpha: 1))
        stroke(2.5, CGColor(red: 1, green: 0.26, blue: 0.06, alpha: 1))

        let data = NSMutableData()
        guard let marked = context.makeImage(),
            let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, marked, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}
