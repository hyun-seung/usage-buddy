import AppKit

@main
struct MenuBarTitleChecks {
    @MainActor
    static func main() {
        func expect(_ condition: Bool, _ label: String) {
            if !condition { print("FAIL: " + label); exit(EXIT_FAILURE) }
        }
        let notch = NSRect(x: 860, y: 870, width: 600, height: 32)
        expect(MenuBarTitle.widthLimit(screenWidth: 1440, topRight: .zero, buttonRight: nil) == 288, "screen budget")
        expect(MenuBarTitle.widthLimit(screenWidth: 2560, topRight: .zero, buttonRight: nil) == 360, "wide screen cap")
        expect(MenuBarTitle.widthLimit(screenWidth: 1460, topRight: notch, buttonRight: nil) == 252, "notch budget")
        expect(MenuBarTitle.widthLimit(screenWidth: 1460, topRight: notch, buttonRight: 1030) == 154, "notch clearance")
        expect(MenuBarTitle.widthLimit(screenWidth: 1460, topRight: notch, buttonRight: 900) == 24, "narrow notch clearance")
        expect(MenuBarTitle.widthLimit(screenWidth: 1460, topRight: notch, buttonRight: 867) == 14, "one recovery icon")
        let shifted = notch.offsetBy(dx: -1460, dy: 0)
        expect(MenuBarTitle.widthLimit(screenWidth: 1460, topRight: shifted, buttonRight: -560) == 24, "negative screen origin")
        func row(_ index: Int, _ percent: Double?, warning: Bool = false) -> MenuBarSummary {
            MenuBarSummary(id: "test-\(index)", name: "계정이름\(index)", symbol: "star",
                           percent: percent, color: .blue, limitLabel: "5시간", warning: warning ? "조회 실패" : nil)
        }
        func title(_ accounts: [MenuBarSummary], _ width: CGFloat, names: Bool = true, demo: Bool = false) -> String {
            let result = MenuBarTitle.make(accounts, showNames: names, isDemo: demo, maxWidth: width)
            expect(ceil(result.size().width) <= width, "measured width fits \(width)pt")
            return result.string
        }
        let pair = [row(1, 32), row(2, 76)]
        expect(MenuBarStyle.automatic.resolved(builtIn: true, width: 1800) == .compact, "built-in screen at high scaling")
        expect(MenuBarStyle.automatic.resolved(builtIn: false, width: 1440) == .compact, "narrow external")
        expect(MenuBarStyle.automatic.resolved(builtIn: false, width: 1920) == .regular, "wide external")
        for style in [MenuBarStyle.regular, .compact, .rings, .characters] {
            expect(style.resolved(builtIn: true, width: 1200) == style, "manual choice overrides screen")
        }
        func render(_ rows: [MenuBarSummary], _ style: MenuBarStyle, width: CGFloat = 360) -> NSAttributedString {
            let result = MenuBarTitle.make(rows, showNames: true, isDemo: false, maxWidth: width, style: style)
            expect(ceil(result.size().width) <= width, "layout respects budget")
            return result
        }
        let tight = render(pair, .compact)
        expect(!tight.string.contains("%") && !tight.string.contains("계정") &&
               tight.string.contains("32") && tight.string.contains("76"), "short numeric values")
        let characters = render(pair, .characters)
        expect(characters.string == render(pair, .rings).string, "one character per account")
        expect(MenuBarSummary.lowestRemaining(in: pair, mode: .remaining)?.value == 32, "lowest remaining")
        expect(MenuBarSummary.lowestRemaining(in: pair, mode: .used)?.value == 24, "used mode still tracks remaining")
        expect(MenuBarSummary.lowestRemaining(in: [row(1, nil), row(2, .nan), row(3, 0, warning: true)],
                                               mode: .remaining) == nil, "unknown and stale are not zero")
        expect(MenuBarSummary.lowestRemaining(in: [row(1, 0), row(2, 100)], mode: .remaining)?.value == 0,
               "known zero is retained")
        func yellowPixels(_ value: Double?, _ character: BuddyCharacter = .duck) -> Int {
            let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
            let c = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 256,
                              space: rgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            BuddyIcon.draw(in: c, size: 64, style: .level(value), character: character)
            let pixels = c.data!.assumingMemoryBound(to: UInt8.self)
            return stride(from: 0, to: 64 * 256, by: 4).filter {
                pixels[$0] > 240 && pixels[$0 + 1] > 200 && pixels[$0 + 2] < 140
            }.count
        }
        for character in BuddyCharacter.allCases {
            let levels = [0.0, 10, 25, 50, 75, 90, 100].map { yellowPixels($0, character) }
            expect(levels[0] == 0 && zip(levels, levels.dropFirst()).allSatisfy { $0 < $1 }, "buddy drains with quota")
        }
        expect(yellowPixels(nil) == 0 && yellowPixels(.nan) == 0, "no fake fill for unavailable data")
        let rings = render(pair, .rings)
        expect(rings.string.filter { $0 == "\u{fffc}" }.count == 2 && !rings.string.contains("32"), "two ring attachments")
        expect(rings.size().width < tight.size().width && tight.size().width < render(pair, .regular).size().width,
               "compact and ring titles each save space")
        print("Sample title widths:", [MenuBarStyle.regular, .compact, .rings, .characters].map { ceil(render(pair,$0).size().width) })
        let boundaries = [row(1,0.2), row(2,99.9), row(3,nil,warning:true)]
        let values = render(boundaries, .compact).string
        expect(values.contains("<1") && values.contains(">99") && values.contains("—"), "tiny and missing compact values")
        let wide = title(pair, 360)
        expect(wide.contains("계정이름1 32%") && wide.contains("계정이름2 76%"), "names when space permits")
        let compact = title(pair, 140)
        expect(!compact.contains("계정") && compact.contains("32%") && compact.contains("76%"), "names omitted before values")
        expect(title(pair, 360, names: false) == compact, "explicit name hiding")
        expect(title(pair, 360) == wide, "expand when space returns")
        let many = pair + [row(3, 100), row(4, nil, warning: true)]
        let folded = title(many, 155)
        expect(folded.contains("32%") && folded.contains("76%") && folded.contains("+2") && !folded.contains("100%"), "ordered overflow")
        expect(folded.hasSuffix("+2 \u{fffc}"), "warning on folded group")
        expect(title([row(1, nil, warning: true)], 110).contains("— \u{fffc}"), "missing data and warning")
        expect(title([], 110) == "\u{fffc}", "empty state keeps recovery icon")
        expect(title(pair, 110, demo: true).hasSuffix(" · 예시"), "sample remains identified")
        let crowded = (0..<64).map { row($0, 100, warning: true) }
        for style in [MenuBarStyle.compact, .rings, .characters] {
            expect(render(crowded, style, width: 110).string.contains("+"), "overflow visible")
            expect(render(crowded, style, width: 110).string.hasSuffix(" \u{fffc}"), "overflow warning")
            expect(render([], style).string == "\u{fffc}", "empty recovery icon")
        }
        for style in [MenuBarStyle.regular, .compact, .rings, .characters] {
            for rows in [[], [row(1, 100)], pair, boundaries, crowded] {
                for width in [14, 18, 24, 32, 42, 54, 72, 85, 99, 109] {
                    let result = render(rows, style, width: CGFloat(width))
                    expect(result.length > 0, "narrow status item always has a target")
                }
            }
            expect(render(crowded, style, width: 24).string == "\u{fffc}", "warning alone fits")
            expect(render(pair, style, width: 24).string == "\u{fffc}", "no misleading partial account")
        }
        expect(title(pair, 24, demo: true) == "\u{fffc}", "no unlabeled example values")
        expect(title(pair, 360) == wide, "return to full width after severe compression")
        for width in stride(from: 110, through: 360, by: 10) {
            let label = title(crowded, CGFloat(width), names: false)
            let shown = label.components(separatedBy: "100%").count - 1
            expect(shown > 0 && label.contains("+\(64 - shown) "), "exact folded count at \(width)pt")
        }
        print("PASS: menu bar widths, names, ordered overflow, warnings, missing values and recovery")
    }
}
