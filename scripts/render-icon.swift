import CoreGraphics
import Foundation
import ImageIO

@main
struct RenderIcon {
    static func render(_ pixels: Int, to url: URL) throws {
        let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
        let c = CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
            bytesPerRow: 0, space: rgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        BuddyIcon.draw(in: c, size: CGFloat(pixels), style: .artwork)
        guard let image = c.makeImage(),
            let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)
        else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { throw CocoaError(.fileWriteUnknown) }
    }
    static func main() throws {
        guard CommandLine.arguments.count == 2 else { exit(2) }
        let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        for points in [16, 32, 128, 256, 512] {
            for factor in [1, 2] {
                let name = "icon_\(points)x\(points)" + (factor == 2 ? "@2x" : "") + ".png"
                try render(points * factor, to: folder.appendingPathComponent(name))
            }
        }
    }
}
