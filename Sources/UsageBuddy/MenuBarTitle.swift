import AppKit

@MainActor
enum MenuBarTitle {
    static func automaticStyle(on screen: NSScreen?) -> MenuBarStyle {
        let number = screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        let builtIn = number.map { CGDisplayIsBuiltin($0.uint32Value) != 0 } ?? false
        return MenuBarStyle.automatic.resolved(builtIn: builtIn, width: Double(screen?.frame.width ?? 1440))
    }

    // Draw the track even at zero. An unknown value uses a dash instead of an empty arc.
    private static func ring(_ summary: MenuBarSummary) -> NSImage {
        let color = summary.color.nsColor
        let percent = summary.percent
        let icon = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { _ in
            let track = NSBezierPath(ovalIn: NSRect(x: 1.5, y: 1.5, width: 13, height: 13))
            track.lineWidth = 2.5
            color.withAlphaComponent(0.32).setStroke()
            track.stroke()
            color.setStroke()
            let path = NSBezierPath()
            path.lineWidth = 2.5
            if let percent, percent.isFinite, (0...100).contains(percent) {
                if percent == 100 { track.stroke() }
                else if percent > 0 {
                    path.appendArc(withCenter: NSPoint(x: 8, y: 8), radius: 6.5,
                                   startAngle: 90, endAngle: 90 - 3.6 * percent, clockwise: true)
                }
            } else {
                path.move(to: NSPoint(x: 5, y: 8))
                path.line(to: NSPoint(x: 11, y: 8))
            }
            path.stroke()
            return true
        }
        icon.isTemplate = false
        return icon
    }
    private static func buddy(_ summary: MenuBarSummary) -> NSImage {
        let percent = summary.percent
        let character = summary.character
        let background = summary.color.nsColor.withAlphaComponent(1).cgColor
        let image = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            BuddyIcon.draw(in: context, size: 16, style: .level(percent), character: character,
                           background: background, compact: true)
            return true
        }
        image.isTemplate = false
        return image
    }

    // macOS doesn't publish the free space between other menu extras. Bound
    // our share of the screen, and respect the notch when the anchor is known.
    private static let recoveryIconWidth: CGFloat = 14

    static func widthLimit(screenWidth: CGFloat, topRight: NSRect, buttonRight: CGFloat?) -> CGFloat {
        var budget = min(360, screenWidth * 0.20)
        if !topRight.isEmpty {
            budget = min(budget, topRight.width * 0.42)
            if let right = buttonRight, right >= topRight.minX, right <= topRight.maxX {
                // Do not let the ordinary 110pt floor push the item back under the notch.
                return max(recoveryIconWidth, floor(min(budget, right - topRight.minX - 16)))
            }
        }
        return max(110, floor(budget))
    }

    static func make(_ summaries: [MenuBarSummary], showNames: Bool, isDemo: Bool, maxWidth: CGFloat,
                     style: MenuBarStyle = .regular) -> NSAttributedString {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor.labelColor
        ]
        func text(_ string: String) -> NSAttributedString {
            NSAttributedString(string: string, attributes: attributes)
        }
        func image(_ image: NSImage?, size: CGFloat) -> NSAttributedString {
            let attachment = NSTextAttachment()
            attachment.image = image
            attachment.bounds = NSRect(x: 0, y: size == 16 ? -3.5 : (size == 13 ? -2 : -1), width: size, height: size)
            return NSAttributedString(attachment: attachment)
        }
        func appendWarning(to title: NSMutableAttributedString) {
            let warning = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(hierarchicalColor: .labelColor))
            title.append(text(" "))
            title.append(image(warning, size: 10))
        }

        let suffix = text(isDemo ? " · 예시" : "")
        let lastWarning = summaries.lastIndex { $0.warning != nil }
        var best: NSAttributedString?
        // Only consider complete account entries. An overflow warning refers
        // to the folded group, never to the last visible account.
        for named in showNames && style == .regular ? [true, false] : [false] {
            let prefix = NSMutableAttributedString()
            for (index, summary) in summaries.enumerated() {
                if index > 0 {
                    prefix.append(text(style == .regular ? (named ? "  ·  " : " · ") : (style == .compact ? "  " : " ")))
                }
                if style == .rings || style == .characters {
                    prefix.append(image(style == .rings ? ring(summary) : buddy(summary), size: 16))
                } else {
                    prefix.append(image(summary.color.symbolImage(summary.symbol), size: 13))
                    if named { prefix.append(text(" " + summary.name)) }
                    let value = summary.valueText
                    if style == .compact {
                        prefix.append(text(" " + value.replacingOccurrences(of: "%", with: "")))
                    } else { prefix.append(text(" " + value)) }
                }
                if summary.warning != nil { appendWarning(to: prefix) }
                if prefix.size().width + suffix.size().width > maxWidth { break }

                let remaining = summaries.count - index - 1
                if named && remaining > 0 { continue }
                let title = NSMutableAttributedString(attributedString: prefix)
                if remaining > 0 {
                    title.append(text("  +\(remaining)"))
                    if let lastWarning, lastWarning > index { appendWarning(to: title) }
                }
                title.append(suffix)
                if ceil(title.size().width) <= maxWidth {
                    if remaining == 0 { return title }
                    best = title
                }
            }
        }
        if let best { return best }

        let fallback = NSMutableAttributedString(attributedString: image(
            NSImage(systemSymbolName: "chart.bar.xaxis", accessibilityDescription: nil), size: recoveryIconWidth))
        if !summaries.isEmpty { fallback.append(text(" +\(summaries.count)")) }
        if lastWarning != nil { appendWarning(to: fallback) }
        fallback.append(suffix)
        if ceil(fallback.size().width) <= maxWidth { return fallback }

        // Never display a partial percentage or make a single account look like the whole group.
        let symbol = lastWarning != nil ? "exclamationmark.triangle" : (isDemo ? "flask" : "chart.bar.xaxis")
        return image(NSImage(systemSymbolName: symbol, accessibilityDescription: nil), size: recoveryIconWidth)
    }
}
