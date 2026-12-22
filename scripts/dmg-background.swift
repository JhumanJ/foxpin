import AppKit

// The two spaces either side of the arrow belong to Finder, which draws the
// draggable app and the real Applications folder, including localized labels.
let width = 664
let height = 400
let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
if CommandLine.arguments.count == 3 {
    let bookmark = try Data(contentsOf: output.appendingPathComponent("image.bookmark"))
    var stale = false
    let resolved = try URL(
        resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting],
        relativeTo: nil, bookmarkDataIsStale: &stale)
    let target = URL(fileURLWithPath: CommandLine.arguments[2]).appendingPathComponent(".background.tiff")
    guard resolved.standardizedFileURL == target.standardizedFileURL,
        let image = NSImage(contentsOf: resolved), image.size == NSSize(width: width, height: height),
        Set(image.representations.map(\.pixelsWide)) == [width, 2 * width]
    else { fatalError("Missing or invalid Finder background") }
    print("Finder background verified at 1× and 2×")
    exit(0)
}

let brand = NSImage(contentsOfFile: "Resources/Brand/symbole.svg")!

func color(_ hex: Int, alpha: CGFloat = 1) -> NSColor {
    NSColor(
        srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255,
        blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func lettering(_ text: String, size: CGFloat, weight: NSFont.Weight, ink: Int, y: CGFloat, offset: CGFloat = 0) {
    let font = NSFont.systemFont(ofSize: size, weight: weight)
    let rounded = NSFont(descriptor: font.fontDescriptor.withDesign(.rounded)!, size: size)!
    let line = NSAttributedString(string: text, attributes: [.font: rounded, .foregroundColor: color(ink)])
    line.draw(at: NSPoint(x: ((664 - line.size().width) / 2).rounded() + offset, y: y))
}

func draw() {
    let canvas = NSRect(x: 0, y: 0, width: width, height: height)
    NSGradient(starting: color(0xFFF9F1), ending: color(0xFFEAD8))!.draw(in: canvas, angle: -90)
    // Pale contour lines and two warm pools of light keep the labels legible.
    for x: CGFloat in [0, 664] {
        for radius: CGFloat in [116, 128, 140, 152, 164] {
            let y: CGFloat = x == 0 ? 420 : -20
            let ring = NSBezierPath(ovalIn: NSRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius))
            color(0xFF8A4C, alpha: 0.19).setStroke()
            ring.lineWidth = 1
            ring.stroke()
        }
    }
    for x: CGFloat in [166, 498] {
        NSGradient(starting: color(0xFFFFFF), ending: color(0xFFFFFF, alpha: 0))!
            .draw(
                fromCenter: NSPoint(x: x, y: 231), radius: 32, toCenter: NSPoint(x: x, y: 231), radius: 165,
                options: [.drawsBeforeStartingLocation])
    }
    brand.draw(in: NSRect(x: 237, y: 310, width: 68, height: 68))
    lettering("Foxpin", size: 36, weight: .bold, ink: 0x361B11, y: 324, offset: 31)

    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 265, y: 227))
    arrow.curve(
        to: NSPoint(x: 395, y: 227), controlPoint1: NSPoint(x: 304, y: 252), controlPoint2: NSPoint(x: 356, y: 252))
    arrow.move(to: NSPoint(x: 388, y: 250))
    arrow.line(to: NSPoint(x: 397, y: 226))
    arrow.line(to: NSPoint(x: 372, y: 221))
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    arrow.lineWidth = 6
    color(0xF24D15).setStroke()
    arrow.stroke()

    lettering("Drag Foxpin to Applications", size: 21, weight: .semibold, ink: 0x361B11, y: 85)
    lettering("Glissez Foxpin dans Applications", size: 15, weight: .medium, ink: 0x80472D, y: 59)
}

for scale in 1...2 {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: width * scale, pixelsHigh: height * scale, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    bitmap.size = NSSize(width: width, height: height)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    draw()
    NSGraphicsContext.restoreGraphicsState()
    try bitmap.representation(using: .png, properties: [:])!.write(
        to: output.appendingPathComponent("background-\(scale).png"))
}
