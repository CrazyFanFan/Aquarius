//
//  HighlightedTextView.swift
//  Aquarius
//
//  Created by Kkk on 2026/6/20.
//

import AppKit
import SwiftUI

struct HighlightedTextView: NSViewRepresentable {
    enum Syntax { case ruby, json }
    @Environment(\.colorScheme) private var colorScheme
    let contents: String
    let syntax: Syntax
    let searchText: String
    let searchNavigationToken: Int
    let searchNavigationDirection: Int

    init(
        contents: String,
        syntax: Syntax,
        searchText: String = "",
        searchNavigationToken: Int = 0,
        searchNavigationDirection: Int = 1
    ) {
        self.contents = contents
        self.syntax = syntax
        self.searchText = searchText
        self.searchNavigationToken = searchNavigationToken
        self.searchNavigationDirection = searchNavigationDirection
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context _: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.wantsLayer = true
        scrollView.layer?.masksToBounds = true
        scrollView.contentView.wantsLayer = true
        scrollView.contentView.layer?.masksToBounds = true

        let textView = NSTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = true
        textView.drawsBackground = false
        textView.allowsUndo = false
        textView.textContainerInset = .zero
        textView.minSize = .zero
        textView.isHorizontallyResizable = false
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true

        scrollView.documentView = textView
        let lineNumberRuler = LineNumberRulerView(textView: textView)
        scrollView.hasVerticalRuler = true
        scrollView.rulersVisible = true
        scrollView.verticalRulerView = lineNumberRuler
        configureWrapping(for: textView, in: scrollView)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else {
            return
        }

        configureWrapping(for: textView, in: scrollView)

        let didUpdateContent = !context.coordinator.rendering.matches(contents: contents, syntax: syntax, colorScheme: colorScheme)
        if didUpdateContent {
            let attributedString = context.coordinator.rendering.render(contents: contents, syntax: syntax, colorScheme: colorScheme)
            let selectedRanges = textView.selectedRanges
            textView.textStorage?.setAttributedString(attributedString)
            textView.selectedRanges = selectedRanges.filter { range in
                let nsRange = range.rangeValue
                return nsRange.location != NSNotFound &&
                    nsRange.location + nsRange.length <= attributedString.length
            }
        }

        let didUpdateSearch = context.coordinator.searchText != searchText
        let didNavigate = context.coordinator.searchNavigationToken != searchNavigationToken
        if didUpdateContent || didUpdateSearch || didNavigate {
            filterNodes(
                in: textView,
                coordinator: context.coordinator,
                rebuildMatches: didUpdateContent || didUpdateSearch,
                navigates: didNavigate && !didUpdateSearch && !didUpdateContent,
                direction: searchNavigationDirection
            )
        }

        if didUpdateContent {
            (scrollView.verticalRulerView as? LineNumberRulerView)?.refresh()
        }
    }

    private func configureWrapping(for textView: NSTextView, in scrollView: NSScrollView) {
        let wrappingWidth = max(scrollView.contentSize.width, 1)

        textView.maxSize = NSSize(width: wrappingWidth, height: CGFloat.greatestFiniteMagnitude)
        textView.frame.size.width = wrappingWidth
        textView.textContainer?.containerSize = NSSize(
            width: wrappingWidth,
            height: CGFloat.greatestFiniteMagnitude
        )
    }

    @MainActor final class Coordinator {
        let rendering = SyntaxHighlightCache()
        var searchText = ""
        var searchNavigationToken = 0
        var selectedMatchIndex = 0
        var matchRanges: [NSRange] = []
    }
}

@MainActor final class SyntaxHighlightCache {
    private var contents: String?
    private var syntax: HighlightedTextView.Syntax?
    private var colorScheme: ColorScheme?
    private var attributedString: NSAttributedString?

    func matches(contents: String, syntax: HighlightedTextView.Syntax, colorScheme: ColorScheme) -> Bool {
        attributedString != nil && self.contents == contents && self.syntax == syntax && self.colorScheme == colorScheme
    }

    func render(contents: String, syntax: HighlightedTextView.Syntax, colorScheme: ColorScheme) -> NSAttributedString {
        if matches(contents: contents, syntax: syntax, colorScheme: colorScheme), let attributedString {
            return attributedString
        }
        let result: NSAttributedString = switch syntax {
        case .ruby: RubyDSLHighlightedText.highlight(contents)
        case .json: JSONHighlightedText.highlight(contents) ?? HighlightedTextStyle.plain(contents)
        }
        self.contents = contents
        self.syntax = syntax
        self.colorScheme = colorScheme
        attributedString = result
        return result
    }
}

private final class LineNumberRulerView: NSRulerView {
    private weak var textView: NSTextView?

    private var textAttributes: [NSAttributedString.Key: Any] {
        [
            .font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular),
            .foregroundColor: NSColor.secondaryLabelColor
        ]
    }

    private var backgroundColor: NSColor {
        NSColor.secondaryLabelColor.withAlphaComponent(0.07)
    }

    init(textView: NSTextView) {
        self.textView = textView
        super.init(scrollView: textView.enclosingScrollView, orientation: .verticalRuler)
        clientView = textView
        updateRuleThickness()
        observeScrollBounds()
    }

    @available(*, unavailable)
    required init(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    func refresh() {
        updateRuleThickness()
        needsDisplay = true
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        backgroundColor.setFill()
        bounds.fill()

        guard let textView,
              let layoutManager = textView.layoutManager,
              let textContainer = textView.textContainer else {
            return
        }

        let text = textView.string as NSString
        guard text.length > 0 else {
            drawLineNumber(1, lineRect: textView.visibleRect, in: textView)
            return
        }

        layoutManager.ensureLayout(for: textContainer)

        let visibleGlyphRange = layoutManager.glyphRange(forBoundingRect: textView.visibleRect, in: textContainer)
        guard visibleGlyphRange.location != NSNotFound else {
            return
        }

        let visibleCharacterRange = layoutManager.characterRange(forGlyphRange: visibleGlyphRange, actualGlyphRange: nil)
        let visibleLineRange = text.lineRange(for: visibleCharacterRange)
        var lineStart = visibleLineRange.location
        var lineNumber = text.lineNumber(at: lineStart)

        while lineStart < NSMaxRange(visibleLineRange), lineStart < text.length {
            let glyphIndex = layoutManager.glyphIndexForCharacter(at: lineStart)
            let lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil)
            drawLineNumber(lineNumber, lineRect: lineRect, in: textView)

            var nextLineStart = 0
            text.getLineStart(nil, end: &nextLineStart, contentsEnd: nil, for: NSRange(location: lineStart, length: 0))
            guard nextLineStart > lineStart else {
                break
            }

            lineStart = nextLineStart
            lineNumber += 1
        }
    }

    private func drawLineNumber(_ lineNumber: Int, lineRect: NSRect, in textView: NSTextView) {
        let label = "\(lineNumber)" as NSString
        let labelSize = label.size(withAttributes: textAttributes)
        let textContainerOrigin = textView.textContainerOrigin
        let lineOriginInTextView = NSPoint(
            x: textContainerOrigin.x + lineRect.minX,
            y: textContainerOrigin.y + lineRect.minY
        )
        let lineOrigin = convert(lineOriginInTextView, from: textView)
        let labelX = max(2, ruleThickness - labelSize.width - 7)
        let labelY = lineOrigin.y + max(0, (lineRect.height - labelSize.height) / 2)

        label.draw(
            at: NSPoint(x: labelX, y: labelY),
            withAttributes: textAttributes
        )
    }

    private func updateRuleThickness() {
        let lineCount = max(1, textView?.string.lineCount ?? 1)
        let digits = max(2, String(lineCount).count)
        let sampleLabel = String(repeating: "8", count: digits) as NSString
        let desiredThickness = ceil(sampleLabel.size(withAttributes: textAttributes).width + 14)

        if abs(ruleThickness - desiredThickness) > 0.5 {
            ruleThickness = desiredThickness
        }
    }

    private func observeScrollBounds() {
        guard let contentView = scrollView?.contentView else {
            return
        }

        contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(scrollBoundsDidChange(_:)),
            name: NSView.boundsDidChangeNotification,
            object: contentView
        )
    }

    @objc private func scrollBoundsDidChange(_: Notification) {
        needsDisplay = true
    }
}

private extension NSString {
    func lineNumber(at location: Int) -> Int {
        guard location > 0 else {
            return 1
        }

        var lineNumber = 1
        let prefixRange = NSRange(location: 0, length: min(location, length))
        enumerateSubstrings(in: prefixRange, options: [.byLines, .substringNotRequired]) { _, _, enclosingRange, _ in
            if NSMaxRange(enclosingRange) <= location {
                lineNumber += 1
            }
        }
        return lineNumber
    }
}

private extension String {
    var lineCount: Int {
        reduce(1) { count, character in
            character == "\n" ? count + 1 : count
        }
    }
}

private extension HighlightedTextView {
    static var searchHighlightColor: NSColor {
        NSColor.systemYellow.withAlphaComponent(0.35)
    }

    static var selectedSearchHighlightColor: NSColor {
        NSColor.systemOrange.withAlphaComponent(0.45)
    }

    func filterNodes(in textView: NSTextView, coordinator: Coordinator,
                     rebuildMatches: Bool, navigates: Bool, direction: Int) {
        guard let layout = textView.layoutManager else {
            return
        }
        let oldRange = coordinator.matchRanges.indices.contains(coordinator.selectedMatchIndex)
            ? coordinator.matchRanges[coordinator.selectedMatchIndex] : nil
        let didClearSearch = !coordinator.searchText.isEmpty && searchText.isEmpty
        coordinator.searchText = searchText
        coordinator.searchNavigationToken = searchNavigationToken

        if rebuildMatches {
            layout.removeTemporaryAttribute(.backgroundColor, forCharacterRange: NSRange(location: 0, length: textView.string.utf16.count))
            coordinator.matchRanges = searchRanges(in: textView.string, searchText: searchText)
            coordinator.selectedMatchIndex = 0
            for range in coordinator.matchRanges {
                layout.addTemporaryAttribute(.backgroundColor, value: Self.searchHighlightColor, forCharacterRange: range)
            }
        } else if let oldRange {
            layout.addTemporaryAttribute(.backgroundColor, value: Self.searchHighlightColor, forCharacterRange: oldRange)
        }

        guard !coordinator.matchRanges.isEmpty else {
            coordinator.selectedMatchIndex = 0
            if didClearSearch {
                textView.setSelectedRange(NSRange(location: 0, length: 0))
            }
            return
        }
        if navigates {
            let offset = direction >= 0 ? 1 : -1
            coordinator.selectedMatchIndex = (coordinator.selectedMatchIndex + offset + coordinator.matchRanges.count)
                % coordinator.matchRanges.count
        }
        let selectedRange = coordinator.matchRanges[coordinator.selectedMatchIndex]
        layout.addTemporaryAttribute(.backgroundColor, value: Self.selectedSearchHighlightColor, forCharacterRange: selectedRange)
        textView.setSelectedRange(selectedRange)
        textView.scrollRangeToVisible(selectedRange)
    }

    func searchRanges(in string: String, searchText: String) -> [NSRange] {
        guard !searchText.isEmpty else {
            return []
        }

        var ranges: [NSRange] = []
        var start = string.startIndex
        while start < string.endIndex,
              let range = string[start...].range(of: searchText, options: [.caseInsensitive, .diacriticInsensitive]) {
            ranges.append(NSRange(range, in: string))
            start = range.upperBound < string.endIndex ? range.upperBound : string.endIndex
        }
        return ranges
    }
}

enum HighlightedTextStyle {
    static var font: NSFont {
        NSFont.monospacedSystemFont(
            ofSize: NSFont.systemFontSize,
            weight: .regular
        )
    }

    static var emphasizedFont: NSFont {
        NSFont.monospacedSystemFont(
            ofSize: NSFont.systemFontSize,
            weight: .semibold
        )
    }

    static var baseAttributes: [NSAttributedString.Key: Any] {
        [
            .font: font,
            .foregroundColor: NSColor.labelColor
        ]
    }

    static func plain(_ contents: String) -> NSAttributedString {
        NSAttributedString(string: contents, attributes: baseAttributes)
    }
}
