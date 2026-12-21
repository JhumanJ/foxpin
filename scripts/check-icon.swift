import Foundation
import ImageIO

// iconutil may re-encode PNG chunks. Compare the rendered, premultiplied RGBA
// values at native resolution, including partially transparent edges.
func pixels(_ path: String) -> Data {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil), image.width == 1024, image.height == 1024,
        let space = CGColorSpace(name: CGColorSpace.sRGB),
        let context = CGContext(
            data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 4096,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { fatalError("Icône Foxpin haute résolution illisible") }
    context.setBlendMode(.copy)
    context.draw(image, in: CGRect(x: 0, y: 0, width: 1024, height: 1024))
    return Data(bytes: context.data!, count: 4096 * 1024)
}
guard CommandLine.arguments.count == 3, pixels(CommandLine.arguments[1]) == pixels(CommandLine.arguments[2])
else {
    print("L’icône du bundle diffère du modèle validé.")
    exit(1)
}
