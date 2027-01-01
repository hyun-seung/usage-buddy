import CoreGraphics
import Foundation

// Shared by the Finder artwork, the live popover and menu-bar attachments.
enum BuddyCharacter: String, CaseIterable, Sendable {
    case duck, bunny, bear
    var title: String {
        switch self {
        case .duck: "오리"
        case .bunny: "토끼"
        case .bear: "곰"
        }
    }
}

enum BuddyIcon {
    enum Style {
        case artwork
        case level(Double?)
    }

    static func draw(
        in c: CGContext, size: CGFloat, style: Style, character: BuddyCharacter = .duck,
        background: CGColor? = nil, compact: Bool = false
    ) {
        c.saveGState()
        defer { c.restoreGState() }
        let scale = size / (compact ? 824 : 1024)
        c.scaleBy(x: scale, y: scale)
        if compact { c.translateBy(x: -100, y: -100) }
        let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
        func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
            let parts = [16, 8, 0].map { CGFloat((hex >> $0) & 255) / 255 }
            return CGColor(colorSpace: rgb, components: parts + [alpha])!
        }
        func fill(_ path: CGPath, _ ink: CGColor) {
            c.addPath(path)
            c.setFillColor(ink)
            c.fillPath()
        }
        func line(_ path: CGPath, _ width: CGFloat) -> CGPath {
            path.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 1)
        }
        let tile = CGPath(
            roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
            cornerWidth: 188, cornerHeight: 188, transform: nil)
        if case .artwork = style {
            c.saveGState()
            c.setShadow(offset: CGSize(width: 0, height: -17 * scale), blur: 26 * scale, color: color(0x24367F, 0.32))
            fill(tile, color(0x6796FF))
            c.restoreGState()
        }
        c.addPath(tile)
        c.clip()
        if let background {
            fill(tile, background)
        } else {
            let gradient = CGGradient(
                colorsSpace: rgb, colors: [color(0x5BEBDC), color(0x13B6C6)] as CFArray, locations: nil)!
            c.drawLinearGradient(
                gradient, start: CGPoint(x: 335, y: 920), end: CGPoint(x: 680, y: 108),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        c.addPath(tile)
        c.setLineWidth(13)
        c.setStrokeColor(color(0xFFFFFF, 0.34))
        c.strokePath()

        func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGPath {
            CGPath(ellipseIn: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h), transform: nil)
        }
        let shape: CGPath
        switch character {
        case .duck:
            let beak = CGMutablePath()
            beak.move(to: CGPoint(x: 692, y: 619))
            beak.addLine(to: CGPoint(x: 819, y: 595))
            beak.addQuadCurve(to: CGPoint(x: 703, y: 510), control: CGPoint(x: 831, y: 540))
            fill(line(beak, 24), color(0xFF8533))
            fill(beak, color(0xFF8533))
            let duck = CGMutablePath()
            duck.move(to: CGPoint(x: 206, y: 532))
            duck.addCurve(
                to: CGPoint(x: 451, y: 517), control1: CGPoint(x: 263, y: 455), control2: CGPoint(x: 407, y: 495))
            duck.addCurve(
                to: CGPoint(x: 631, y: 254), control1: CGPoint(x: 550, y: 540), control2: CGPoint(x: 809, y: 357))
            duck.addCurve(
                to: CGPoint(x: 206, y: 532), control1: CGPoint(x: 450, y: 171), control2: CGPoint(x: 219, y: 254))
            duck.closeSubpath()
            let head = CGPath(ellipseIn: CGRect(x: 416.5, y: 430.5, width: 349, height: 349), transform: nil)
            shape = duck.union(line(duck, 37)).union(head)
        case .bunny:
            shape = oval(512, 445, 632, 498)
                .union(oval(384, 651, 148, 368)).union(oval(640, 651, 148, 368))
        case .bear:
            shape = oval(512, 465, 630, 555)
                .union(oval(311, 671, 230, 230)).union(oval(713, 671, 230, 230))
        }
        c.addPath(shape)
        c.clip()
        let ink = color(0x23344A)
        if case .artwork = style {
            fill(shape, color(0xFFFFFF, 0.60))
        } else {
            fill(shape, color(0xDEF4FF))
        }
        switch style {
        case .artwork:
            let wave = CGMutablePath()
            wave.move(to: CGPoint(x: 150, y: 342))
            wave.addCurve(
                to: CGPoint(x: 855, y: 357), control1: CGPoint(x: 356, y: 258), control2: CGPoint(x: 538, y: 443))
            wave.addLine(to: CGPoint(x: 855, y: 900))
            wave.addLine(to: CGPoint(x: 150, y: 900))
            fill(wave, color(0xFFED85))
        case .level(let value):
            if let value, value.isFinite, (0...100).contains(value) {
                let fraction = CGFloat(value / 100)
                let bounds = shape.boundingBoxOfPath
                let y = bounds.minY + fraction * bounds.height
                let amplitude = min(90, min(fraction, 1 - fraction) * bounds.height)
                let wave = CGMutablePath()
                wave.move(to: CGPoint(x: 150, y: y))
                wave.addCurve(
                    to: CGPoint(x: 855, y: y), control1: CGPoint(x: 360, y: y - amplitude),
                    control2: CGPoint(x: 540, y: y + amplitude))
                wave.addLine(to: CGPoint(x: 855, y: 100))
                wave.addLine(to: CGPoint(x: 150, y: 100))
                fill(wave, color(0xFFE465))
            } else {
                let dash = CGPath(
                    roundedRect: CGRect(x: 360, y: 300, width: 232, height: 59),
                    cornerWidth: 31, cornerHeight: 31, transform: nil)
                fill(dash, ink)
            }
        }
        if character == .duck {
            fill(oval(660, 633, 47, 47), ink)
        } else {
            for x in [CGFloat(391), 633] {
                fill(oval(x, 490, 52, 52), ink)
            }
            if character == .bear {
                fill(oval(512, 434, 73, 48), ink)
            }
        }
    }
}
