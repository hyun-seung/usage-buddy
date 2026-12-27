import AppKit

@MainActor
enum MenuBarTitle {
    // macOS doesn't publish the free space between other menu extras. Bound
    // our share of the screen, and respect the notch when the anchor is known.
    static func widthLimit(screenWidth: CGFloat, topRight: NSRect, buttonRight: CGFloat?) -> CGFloat {
        var budget = min(360, screenWidth * 0.20)
        if !topRight.isEmpty {
            budget = min(budget, topRight.width * 0.42)
            if let right = buttonRight, right > topRight.minX, right <= topRight.maxX {
                budget = min(budget, right - topRight.minX - 16)
            }
        }
        return max(110, floor(budget))
    }

    static func make(_ summaries: [MenuBarSummary], showNames: Bool, isDemo: Bool, maxWidth: CGFloat) -> NSAttributedString {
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
            attachment.bounds = NSRect(x: 0, y: size == 13 ? -2 : -1, width: size, height: size)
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
        for named in showNames ? [true, false] : [false] {
            let prefix = NSMutableAttributedString()
            for (index, summary) in summaries.enumerated() {
                if index > 0 { prefix.append(text(named ? "  ·  " : " · ")) }
                prefix.append(image(summary.color.symbolImage(summary.symbol), size: 13))
                if named { prefix.append(text(" " + summary.name)) }
                prefix.append(text(" " + summary.valueText))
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
            NSImage(systemSymbolName: "chart.bar.xaxis", accessibilityDescription: nil), size: 14))
        if !summaries.isEmpty { fallback.append(text(" +\(summaries.count)")) }
        if lastWarning != nil { appendWarning(to: fallback) }
        fallback.append(suffix)
        return fallback
    }
}
