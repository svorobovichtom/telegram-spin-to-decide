import UIKit
import CoreText

/// Message text drawn with Core Text, so layout is exact and a concept can reach every line and glyph
/// (`lineRects`, `glyphRects`) — e.g. to animate letters one by one.
/// Line height = ascent + descent, +12% between lines (InteractiveTextComponent default lineSpacing 0.12).
public final class MessageTextView: UIView {
    public struct Layout {
        public var size: CGSize
        public var lastLineWidth: CGFloat
        public var lineCount: Int
        fileprivate var frame: CTFrame
    }

    public private(set) var attributedText: NSAttributedString = NSAttributedString()
    public private(set) var layout: Layout?

    public override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError() }

    public static func attributedString(_ text: String, color: UIColor, font: UIFont = Metrics.messageFont) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = (font.ascender - font.descender) * Metrics.lineSpacingFactor
        paragraph.lineBreakMode = .byWordWrapping
        return NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: paragraph])
    }

    public static func measure(_ string: NSAttributedString, maxWidth: CGFloat) -> Layout {
        let framesetter = CTFramesetterCreateWithAttributedString(string)
        let suggested = CTFramesetterSuggestFrameSizeWithConstraints(framesetter, CFRange(), nil, CGSize(width: maxWidth, height: .greatestFiniteMagnitude), nil)
        let height = ceil(suggested.height)
        let path = CGPath(rect: CGRect(x: 0, y: 0, width: maxWidth, height: height + 1), transform: nil)
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(), path, nil)
        let lines = CTFrameGetLines(frame) as! [CTLine]
        var maxLineWidth: CGFloat = 0
        var lastLineWidth: CGFloat = 0
        for line in lines {
            let w = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line))
            maxLineWidth = max(maxLineWidth, w)
            lastLineWidth = w
        }
        return Layout(size: CGSize(width: ceil(maxLineWidth), height: height), lastLineWidth: ceil(lastLineWidth), lineCount: lines.count, frame: frame)
    }

    private var maxWidth: CGFloat = -1

    public func setText(_ string: NSAttributedString, maxWidth: CGFloat) {
        // The same text again (every layout of the chat sets it): nothing to redo, and a reveal in progress goes on.
        guard maxWidth != self.maxWidth || !string.isEqual(to: attributedText) else { return }
        self.maxWidth = maxWidth
        attributedText = string
        layout = Self.measure(string, maxWidth: maxWidth)
        if revealLayer != nil { rebuildReveal() }
        setNeedsDisplay()
    }

    public override func draw(_ rect: CGRect) {
        // While the text is being revealed it is drawn by `revealLayer` and the snippets.
        guard revealLayer == nil, let context = UIGraphicsGetCurrentContext() else { return }
        drawText(in: context)
    }

    private func drawText(in context: CGContext) {
        guard let layout else { return }
        let pathHeight = CTFramePathHeight(layout.frame)
        context.saveGState()
        context.textMatrix = .identity
        context.translateBy(x: 0, y: pathHeight)
        context.scaleBy(x: 1, y: -1)
        CTFrameDraw(layout.frame, context)
        context.restoreGState()
    }

    /// The height of one line of message text: what an empty message still takes.
    public static let lineHeight: CGFloat = measure(attributedString(" ", color: .black), maxWidth: 100).size.height

    /// The size the text takes while only its first `count` characters (UTF-16 units) are shown, and the width of
    /// the last line that has any (InteractiveTextComponent's `sizeForCharacterCount`).
    public static func size(of layout: Layout, characterCount count: Int) -> (size: CGSize, lastLineWidth: CGFloat) {
        let lines = CTFrameGetLines(layout.frame) as! [CTLine]
        guard count > 0, !lines.isEmpty else { return (.zero, 0) }
        var origins = [CGPoint](repeating: .zero, count: lines.count)
        CTFrameGetLineOrigins(layout.frame, CFRange(), &origins)
        let pathHeight = CTFramePathHeight(layout.frame)
        var width: CGFloat = 0, lastLineWidth: CGFloat = 0, height: CGFloat = 0
        for (line, origin) in zip(lines, origins) {
            let range = CTLineGetStringRange(line)
            guard count > range.location else { break }
            var descent: CGFloat = 0
            let full = CGFloat(CTLineGetTypographicBounds(line, nil, &descent, nil) - CTLineGetTrailingWhitespaceWidth(line))
            lastLineWidth = count >= range.location + range.length ? full : min(full, CTLineGetOffsetForStringIndex(line, count, nil))
            width = max(width, lastLineWidth)
            height = pathHeight - origin.y + descent
        }
        return (CGSize(width: ceil(width), height: min(layout.size.height, ceil(height))), ceil(lastLineWidth))
    }

    // MARK: Revealing streamed text

    /// How many characters (UTF-16 units) are shown; nil: the whole text, drawn as usual.
    public private(set) var revealedCount: Int?
    private var revealLayer: CALayer?
    private let revealMask = CAShapeLayer()
    private var snippets: [(index: Int, layer: CALayer)] = []
    private var revealImage: CGImage?
    private var characterRects: [Int: CGRect] = [:]

    /// Shows the first `count` characters; the ones that were not shown before come in one by one, as the text of
    /// a live typing draft does in Telegram: each rises 6pt, grows from half its size and fades in over 0.2 s
    /// (InteractiveTextComponent.swift:3103-3106; Telegram also takes a 2pt blur off them, which needs a private
    /// filter and is left out here). nil reveals the rest and then goes back to drawing the text as usual.
    /// Not `animated`: the characters are simply there (what a draft already showed).
    public func setRevealedCount(_ count: Int?, animated: Bool = true) {
        let total = attributedText.length
        if count == nil, revealLayer == nil { revealedCount = nil; return }
        if revealLayer == nil { startReveal(shown: 0) }
        let previous = revealedCount ?? total
        let current = min(count ?? total, total)
        revealedCount = count
        if animated, current > previous, let image = revealImage, let layout {
            let size = layout.size
            for index in previous ..< current {
                guard let rect = characterRects[index], rect.width >= 0.5, size.width > 0, size.height > 0 else { continue }
                let snippet = CALayer()
                snippet.contents = image
                snippet.contentsRect = CGRect(x: rect.minX / size.width, y: rect.minY / size.height,
                                              width: rect.width / size.width, height: rect.height / size.height)
                snippet.frame = rect
                layer.addSublayer(snippet)
                snippets.append((index, snippet))
                let group = CAAnimationGroup()
                let alpha = CABasicAnimation(keyPath: "opacity")
                alpha.fromValue = 0
                alpha.toValue = 1
                let rise = CABasicAnimation(keyPath: "position.y")
                rise.fromValue = 6
                rise.toValue = 0
                rise.isAdditive = true
                let grow = CABasicAnimation(keyPath: "transform.scale")
                grow.fromValue = 0.5
                grow.toValue = 1
                group.animations = [alpha, rise, grow]
                group.duration = 0.2
                group.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                CATransaction.begin()
                CATransaction.setCompletionBlock { [weak self, weak snippet] in
                    guard let self, let snippet else { return }
                    snippet.removeFromSuperlayer()
                    self.snippets.removeAll { $0.layer === snippet }
                    self.updateRevealMask()
                }
                snippet.add(group, forKey: "reveal")
                CATransaction.commit()
            }
        }
        updateRevealMask()
    }

    private func startReveal(shown: Int) {
        let reveal = CALayer()
        reveal.mask = revealMask
        layer.addSublayer(reveal)
        revealLayer = reveal
        revealedCount = shown
        rebuildReveal()
        setNeedsDisplay()
    }

    /// The text as an image, for the masked layer and the snippets, and where each character is.
    private func rebuildReveal() {
        guard let revealLayer, let layout else { return }
        let size = CGSize(width: max(layout.size.width, 1), height: max(layout.size.height, 1))
        let image = UIGraphicsImageRenderer(size: size).image { self.drawText(in: $0.cgContext) }
        revealImage = image.cgImage
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        revealLayer.frame = CGRect(origin: .zero, size: size)
        revealLayer.contents = revealImage
        revealLayer.contentsScale = image.scale
        CATransaction.commit()
        characterRects = Dictionary(glyphRects.map { ($0.index, $0.rect) }, uniquingKeysWith: { first, _ in first })
        updateRevealMask()
    }

    /// The mask shows the text up to the first character that is still coming in (the snippets show those).
    private func updateRevealMask() {
        guard let revealLayer, let layout else { return }
        let total = attributedText.length
        let limit = snippets.map(\.index).min() ?? (revealedCount ?? total)
        if revealedCount == nil, snippets.isEmpty {
            // Everything is in: back to the ordinary drawing.
            revealLayer.removeFromSuperlayer()
            self.revealLayer = nil
            revealImage = nil
            setNeedsDisplay()
            return
        }
        let lines = CTFrameGetLines(layout.frame) as! [CTLine]
        let path = CGMutablePath()
        for (line, rect) in zip(lines, lineRects) {
            let range = CTLineGetStringRange(line)
            guard limit > range.location else { break }
            let width = limit >= range.location + range.length ? rect.width + 4 : CTLineGetOffsetForStringIndex(line, limit, nil)
            path.addRect(CGRect(x: rect.minX - 2, y: rect.minY - 1, width: width + 2, height: rect.height + 2))
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        revealMask.frame = revealLayer.bounds
        revealMask.path = path
        CATransaction.commit()
    }

    /// Bounding rect of each line, in this view's coordinates.
    public var lineRects: [CGRect] {
        guard let layout else { return [] }
        let lines = CTFrameGetLines(layout.frame) as! [CTLine]
        var origins = [CGPoint](repeating: .zero, count: lines.count)
        CTFrameGetLineOrigins(layout.frame, CFRange(), &origins)
        let pathHeight = CTFramePathHeight(layout.frame)
        return zip(lines, origins).map { line, origin in
            var ascent: CGFloat = 0, descent: CGFloat = 0
            let width = CTLineGetTypographicBounds(line, &ascent, &descent, nil)
            return CGRect(x: origin.x, y: pathHeight - origin.y - ascent, width: CGFloat(width), height: ascent + descent)
        }
    }

    /// Rect of every character (UTF-16 index → rect), in this view's coordinates.
    public var glyphRects: [(index: Int, rect: CGRect)] {
        guard let layout else { return [] }
        let lines = CTFrameGetLines(layout.frame) as! [CTLine]
        var origins = [CGPoint](repeating: .zero, count: lines.count)
        CTFrameGetLineOrigins(layout.frame, CFRange(), &origins)
        let pathHeight = CTFramePathHeight(layout.frame)
        var result: [(Int, CGRect)] = []
        for (line, origin) in zip(lines, origins) {
            var ascent: CGFloat = 0, descent: CGFloat = 0
            _ = CTLineGetTypographicBounds(line, &ascent, &descent, nil)
            let range = CTLineGetStringRange(line)
            for i in range.location ..< range.location + range.length {
                let x0 = CTLineGetOffsetForStringIndex(line, i, nil)
                let x1 = CTLineGetOffsetForStringIndex(line, i + 1, nil)
                guard x1 > x0 else { continue }
                result.append((i, CGRect(x: origin.x + x0, y: pathHeight - origin.y - ascent, width: x1 - x0, height: ascent + descent)))
            }
        }
        return result
    }
}

private func CTFramePathHeight(_ frame: CTFrame) -> CGFloat {
    CTFrameGetPath(frame).boundingBox.height
}
