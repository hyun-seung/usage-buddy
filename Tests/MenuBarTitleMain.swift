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
        expect(MenuBarTitle.widthLimit(screenWidth: 1460, topRight: notch, buttonRight: 900) == 110, "minimum")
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
        for width in stride(from: 110, through: 360, by: 10) {
            let label = title(crowded, CGFloat(width), names: false)
            let shown = label.components(separatedBy: "100%").count - 1
            expect(shown > 0 && label.contains("+\(64 - shown) "), "exact folded count at \(width)pt")
        }
        print("PASS: menu bar widths, names, ordered overflow, warnings, missing values and recovery")
    }
}
