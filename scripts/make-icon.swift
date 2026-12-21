import Foundation
import ImageIO
import UniformTypeIdentifiers

// The approved 1024 px master already includes its own shape, colour and shadow.
// Never composite an extra mask, background or effect onto it.
let master = URL(fileURLWithPath: "Resources/Brand/icone.png")
guard CommandLine.arguments.count == 2,
    let source = CGImageSourceCreateWithURL(master as CFURL, nil),
    let image = CGImageSourceCreateImageAtIndex(source, 0, nil), image.width == 1024, image.height == 1024
else { fatalError("Icône Foxpin 1024 × 1024 attendue") }
let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let size = base * scale
        let suffix = scale == 1 ? "" : "@2x"
        let url = folder.appendingPathComponent("icon_\(base)x\(base)\(suffix).png")
        if size == 1024 {
            try FileManager.default.copyItem(at: master, to: url)
            continue
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: size,
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
            thumbnail.width == size, thumbnail.height == size,
            let output = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { fatalError("Dérivé de l’icône indisponible") }
        CGImageDestinationAddImage(output, thumbnail, nil)
        guard CGImageDestinationFinalize(output) else { fatalError("Export de l’icône impossible") }
    }
}
