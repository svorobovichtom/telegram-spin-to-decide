import UIKit

/// The round play / pause control of a voice message: a 44pt disc in the bubble's media colour with the glyph cut out
/// of it, so the bubble shows through (a white glyph on the accent disc in Day's incoming bubbles).
/// Sources: ChatMessageInteractiveFileNode.swift:876 (44pt), :1841-1856 (colours),
///          SemanticStatusNodeIconContext.swift:43-81 (the glyphs: play 15 × 18 moved 1.5 right, pause 15 × 16).
public final class VoicePlayButton: UIControl {
    public enum Icon { case play, pause }
    public private(set) var icon: Icon = .play
    /// The disc; nil glyph: cut out.
    private var fill: UIColor = .white
    private var glyph: UIColor?

    public override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError() }

    public func apply(fill: UIColor, glyph: UIColor?) {
        self.fill = fill
        self.glyph = glyph
        setNeedsDisplay()
    }

    public func setIcon(_ icon: Icon, animated: Bool) {
        guard icon != self.icon else { return }
        self.icon = icon
        if animated {
            // SemanticStatusNode cross-fades its states over 0.2 s.
            UIView.transition(with: self, duration: 0.2, options: [.transitionCrossDissolve, .allowUserInteraction]) { self.setNeedsDisplay(); self.layer.displayIfNeeded() }
        } else {
            setNeedsDisplay()
        }
    }

    public override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let diameter = bounds.width
        fill.setFill()
        context.fillEllipse(in: bounds)
        let path = icon == .play ? Self.playPath : Self.pausePath
        let size = icon == .play ? CGSize(width: 15, height: 18) : CGSize(width: 15, height: 16)
        let offset: CGFloat = icon == .play ? 1.5 : 0
        context.translateBy(x: (diameter - size.width) / 2 + offset, y: (diameter - size.height) / 2)
        context.addPath(path)
        if let glyph {
            glyph.setFill()
        } else {
            context.setBlendMode(.clear)
        }
        context.fillPath()
    }

    /// The SVG paths SemanticStatusNodeIconContext draws.
    private static let playPath: CGPath = {
        let p = UIBezierPath()
        p.move(to: CGPoint(x: 1.71891969, y: 0.209353049))
        p.addCurve(to: CGPoint(x: 0, y: 1.18800046), controlPoint1: CGPoint(x: 0.769586558, y: -0.350676705), controlPoint2: CGPoint(x: 0, y: 0.0908839327))
        p.addLine(to: CGPoint(x: 0, y: 16.8564753))
        p.addCurve(to: CGPoint(x: 1.67393713, y: 17.7519379), controlPoint1: CGPoint(x: 0, y: 17.9569971), controlPoint2: CGPoint(x: 0.750549162, y: 18.357187))
        p.addLine(to: CGPoint(x: 14.1073836, y: 9.60224049))
        p.addCurve(to: CGPoint(x: 14.062401, y: 7.49100858), controlPoint1: CGPoint(x: 15.0318735, y: 8.99626906), controlPoint2: CGPoint(x: 15.0094718, y: 8.04970371))
        p.close()
        return p.cgPath
    }()

    private static let pausePath: CGPath = {
        let p = UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: 5, height: 16), cornerRadius: 1)
        p.append(UIBezierPath(roundedRect: CGRect(x: 10, y: 0, width: 5, height: 16), cornerRadius: 1))
        return p.cgPath
    }()
}

/// A voice message's waveform as Telegram draws it in the bubble: 2pt bars 4pt apart, standing on the bottom of an
/// 18pt band, the played part in the active colour (AudioWaveformComponent.swift:524-628). Dragging along it seeks,
/// once the message is the one that is loaded.
public final class VoiceWaveformView: UIView, UIGestureRecognizerDelegate {
    /// Telegram's 100 samples, 0...31.
    public var samples: [UInt8] = [] { didSet { setNeedsDisplay() } }
    /// 0...1: how much of it is drawn as played.
    public var progress: CGFloat = 0 { didSet { if progress != oldValue { setNeedsDisplay() } } }
    public private(set) var activeColor: UIColor = .white
    public private(set) var inactiveColor: UIColor = UIColor(white: 1, alpha: 0.4)

    /// The drag along the waveform. A concept that draws the scrubbing itself adds its own target here and turns
    /// `handlesScrubbing` off.
    public let panRecognizer = UIPanGestureRecognizer()
    public var handlesScrubbing = true
    /// Whether the drag is allowed to begin: Telegram takes it only for the loaded message
    /// (ChatMessageInteractiveFileNode.swift:1759, :1794).
    public var isScrubbingEnabled = false
    /// While the user drags: the position the drag has reached (seconds). The bars show it; nothing else does.
    public private(set) var scrubbingPosition: TimeInterval?
    /// Where the playback is and how long the message is, asked when a drag begins.
    public var playback: (() -> (position: TimeInterval, duration: TimeInterval))?
    /// The drag ended on this position.
    public var onSeek: ((TimeInterval) -> Void)?
    /// Grows the area that takes the drag beyond the 18pt band (negative insets, as Telegram's `hitTestSlop`).
    public var hitTestSlop: UIEdgeInsets = .zero

    public override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.inset(by: hitTestSlop).contains(point)
    }

    private var scrubbingStart: TimeInterval = 0

    public override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        panRecognizer.addTarget(self, action: #selector(handlePan(_:)))
        panRecognizer.delegate = self
        addGestureRecognizer(panRecognizer)
    }

    required init?(coder: NSCoder) { fatalError() }

    public func apply(active: UIColor, inactive: UIColor) {
        activeColor = active
        inactiveColor = inactive
        setNeedsDisplay()
    }

    public override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === panRecognizer else { return true }
        guard isScrubbingEnabled else { return false }
        let velocity = panRecognizer.velocity(in: self)
        return abs(velocity.x) > abs(velocity.y)
    }

    /// The drag is relative: the position moves from where the playback was by the finger's travel, the waveform's
    /// width being the whole message (AudioWaveformComponent.swift:262-301, :337-339). It is applied when the finger
    /// lifts.
    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        guard handlesScrubbing, let playback = playback?(), playback.duration > 0, bounds.width > 0 else { return }
        switch recognizer.state {
        case .began:
            scrubbingStart = playback.position
            scrubbingPosition = scrubbingStart
        case .changed:
            let delta = recognizer.translation(in: self).x / bounds.width
            scrubbingPosition = max(0, min(playback.duration, scrubbingStart + playback.duration * Double(delta)))
            progress = CGFloat(scrubbingPosition! / playback.duration)
        case .ended:
            if let position = scrubbingPosition { onSeek?(position) }
            scrubbingPosition = nil
        case .cancelled, .failed:
            scrubbingPosition = nil
        default:
            break
        }
    }

    /// The bars for a band of this width: the loudest of Telegram's samples that fall on each bar, as heights in
    /// 0...1 of the band. A concept that redraws the waveform starts from the same bars.
    public static func bars(samples: [UInt8], width: CGFloat) -> [CGFloat] {
        let count = Int(floor(width / 4))
        guard count > 0, !samples.isEmpty else { return [] }
        var peaks = [UInt8](repeating: 0, count: count)
        for (i, sample) in samples.enumerated() {
            let index = i * count / samples.count
            peaks[index] = max(peaks[index], sample)
        }
        let top = CGFloat(max(1, samples.max() ?? 1))
        return peaks.map { CGFloat($0) / top }
    }

    public override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let sampleWidth: CGFloat = 2, distance: CGFloat = 2, peakHeight: CGFloat = 18
        let bars = Self.bars(samples: samples, width: bounds.width)
        let height = bounds.height
        for (i, value) in bars.enumerated() {
            let x = CGFloat(i) * (sampleWidth + distance)
            let start = CGFloat(i) / CGFloat(bars.count), next = CGFloat(i + 1) / CGFloat(bars.count)
            let mix = progress > start ? max(0, min(1, (progress - start) / (next - start))) : 0
            context.setFillColor(Self.mix(inactiveColor, activeColor, mix).cgColor)
            // A bar is its sample's height less 3pt; anything that leaves 2pt or less is a dot.
            let adjusted = min(peakHeight, value * peakHeight) - sampleWidth * 1.5
            if adjusted <= sampleWidth {
                context.fillEllipse(in: CGRect(x: x, y: height - sampleWidth, width: sampleWidth, height: sampleWidth))
            } else {
                let bar = CGRect(x: x, y: height - adjusted, width: sampleWidth, height: adjusted - 1)
                context.fillEllipse(in: CGRect(x: x, y: bar.minY - 1, width: sampleWidth, height: sampleWidth))
                context.fillEllipse(in: CGRect(x: x, y: bar.maxY - 1, width: sampleWidth, height: sampleWidth))
                context.fill(bar)
            }
        }
    }

    static func mix(_ a: UIColor, _ b: UIColor, _ t: CGFloat) -> UIColor {
        guard t > 0 else { return a }
        guard t < 1 else { return b }
        var ar: CGFloat = 0, ag: CGFloat = 0, ab: CGFloat = 0, aa: CGFloat = 0
        var br: CGFloat = 0, bg: CGFloat = 0, bb: CGFloat = 0, ba: CGFloat = 0
        a.getRed(&ar, green: &ag, blue: &ab, alpha: &aa)
        b.getRed(&br, green: &bg, blue: &bb, alpha: &ba)
        return UIColor(red: ar + (br - ar) * t, green: ag + (bg - ag) * t, blue: ab + (bb - ab) * t, alpha: aa + (ba - aa) * t)
    }
}

/// The pulse around a voice message's pause button while it plays: Telegram's VoiceBlobView with no small blob
/// (AudioBlob/Sources/BlobView.swift; set up at ChatMessageInteractiveFileNode.swift:1938-1961). Two soft shapes in the
/// button's colour, at 30% and 15%, 12pt larger than the button on every side at full size. Each is a closed curve
/// through 8 points that sit between 91% and 100% of the radius and keep drifting to new places; its size follows the
/// loudness, the middle one between 70% and 80% of the frame, the big one between 80% and 90%. The loudness is
/// smoothed (a tenth of the way to the new value every frame) and is full at 0.3. The button's own disc is cut out.
final class VoiceLevelBlobView: UIView {
    private final class Blob {
        let layer = CAShapeLayer()
        let range: (min: CGFloat, max: CGFloat)
        var points: [CGPoint] = []
        init(range: (CGFloat, CGFloat)) { self.range = range }
    }
    private let blobs = [Blob(range: (0.7, 0.8)), Blob(range: (0.8, 0.9))]
    private let cutout = CAShapeLayer()
    private var level: CGFloat = 0
    private var isAnimating = false
    static let size: CGFloat = 68

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        for blob in blobs {
            blob.layer.frame = CGRect(x: 0, y: 0, width: Self.size, height: Self.size)
            blob.points = Self.shape()
            blob.layer.path = Self.path(blob.points)
            blob.layer.transform = CATransform3DMakeScale(blob.range.min, blob.range.min, 1)
            layer.addSublayer(blob.layer)
        }
        let whole = CGRect(x: 0, y: 0, width: Self.size, height: Self.size)
        let path = UIBezierPath(rect: whole)
        path.append(UIBezierPath(ovalIn: whole.insetBy(dx: 12, dy: 12)))
        cutout.frame = whole
        cutout.fillRule = .evenOdd
        cutout.path = path.cgPath
        layer.mask = cutout
        alpha = 0
    }

    required init?(coder: NSCoder) { fatalError() }

    func setColor(_ color: UIColor) {
        blobs[0].layer.fillColor = color.withAlphaComponent(0.3).cgColor
        blobs[1].layer.fillColor = color.withAlphaComponent(0.15).cgColor
    }

    /// Called every frame while the message plays, with the player's loudness.
    func update(loudness: CGFloat, playing: Bool) {
        if playing != isAnimating {
            isAnimating = playing
            UIView.animate(withDuration: 0.15) { self.alpha = playing ? 1 : 0 }
            if playing { blobs.forEach(drift) }
        }
        guard playing else { level = 0; return }
        level = level * 0.9 + min(1, loudness / 0.3) * 0.1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for blob in blobs {
            let scale = blob.range.min + (blob.range.max - blob.range.min) * level
            blob.layer.transform = CATransform3DMakeScale(scale, scale, 1)
        }
        CATransaction.commit()
    }

    /// The shape moves to a new one, faster the louder it is (0.9 to 4 changes a second), and then to the next.
    private func drift(_ blob: Blob) {
        guard isAnimating else { return }
        let next = Self.shape()
        let animation = CABasicAnimation(keyPath: "path")
        animation.fromValue = blob.layer.presentation()?.path ?? Self.path(blob.points)
        animation.toValue = Self.path(next)
        animation.duration = CFTimeInterval(1 / (0.9 + 3.1 * level))
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        blob.points = next
        blob.layer.path = Self.path(next)
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self, weak blob] in
            guard let self, let blob else { return }
            self.drift(blob)
        }
        blob.layer.add(animation, forKey: "path")
        CATransaction.commit()
    }

    private static func shape() -> [CGPoint] {
        let count = 8
        let step = CGFloat.pi * 2 / CGFloat(count)
        let radius = size / 2
        return (0 ..< count).map { i in
            let reach = CGFloat.random(in: (1 / 1.1) ... 1)
            let angle = step * CGFloat(i) + step * 0.1 * CGFloat.random(in: -1 ... 1)
            return CGPoint(x: radius + cos(angle) * radius * reach, y: radius + sin(angle) * radius * reach)
        }
    }

    /// A closed smooth curve through the points, as BlobView's `smoothCurve`: at each point the curve runs along the
    /// line between its neighbours, and its handles are 0.35 of the way to them (what makes 8 even points a circle).
    private static func path(_ points: [CGPoint]) -> CGPath {
        let count = points.count
        let angle = CGFloat.pi * 2 / CGFloat(count)
        let smoothness = ((4 / 3) * tan(angle / 4)) / sin(angle / 2) / 2
        func tangent(_ i: Int) -> CGPoint {
            let previous = points[(i - 1 + count) % count], next = points[(i + 1) % count]
            let dx = next.x - previous.x, dy = next.y - previous.y
            let length = max(0.0001, hypot(dx, dy))
            return CGPoint(x: dx / length, y: dy / length)
        }
        let path = UIBezierPath()
        path.move(to: points[0])
        for i in 0 ..< count {
            let current = points[i], next = points[(i + 1) % count]
            let reach = smoothness * hypot(next.x - current.x, next.y - current.y)
            let out = tangent(i), into = tangent((i + 1) % count)
            path.addCurve(to: next,
                          controlPoint1: CGPoint(x: current.x + out.x * reach, y: current.y + out.y * reach),
                          controlPoint2: CGPoint(x: next.x - into.x * reach, y: next.y - into.y * reach))
        }
        path.close()
        return path.cgPath
    }
}

/// A voice message inside its bubble: play button, waveform, the time left. Its frame is the file node's
/// (ChatMessageInteractiveFileNode): the button at (3, −3), the waveform at (57, 1) and 18 high up to 3pt from the
/// right edge, the time at (56, 22) in regular 11 (:594-595, :912, :1054, :1305).
public final class VoiceMessageView: UIView {
    public let playButton = VoicePlayButton()
    public let waveformView = VoiceWaveformView()
    public let durationLabel = UILabel()
    /// The pulse around the button while the message plays.
    private let levelView = VoiceLevelBlobView()

    public private(set) var item: VoicePlayer.Item
    /// A concept that draws the scrubbing itself sets where its drag is, in seconds, while it lasts: the waveform and
    /// the time show that instead of the playback.
    public var scrubPreview: TimeInterval? { didSet { update(animated: false) } }

    public static let rowHeight: CGFloat = 38
    public static let durationFont = UIFont.systemFont(ofSize: 11)

    public init(item: VoicePlayer.Item) {
        self.item = item
        super.init(frame: .zero)
        addSubview(levelView)
        addSubview(playButton)
        waveformView.samples = item.voice.waveform
        addSubview(waveformView)
        durationLabel.font = Self.durationFont
        addSubview(durationLabel)

        playButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            VoicePlayer.shared.toggle(self.item)
        }, for: .touchUpInside)
        waveformView.playback = { (VoicePlayer.shared.position, VoicePlayer.shared.duration) }
        waveformView.onSeek = { VoicePlayer.shared.seek(to: $0) }
        VoicePlayer.shared.observe(self) { [weak self] in self?.update(animated: true) }
        update(animated: false)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Whose message it is, as the bar under the header names it.
    public func setTitle(_ title: String) {
        item = VoicePlayer.Item(messageID: item.messageID, voice: item.voice, title: title)
    }

    public func apply(active: UIColor, inactive: UIColor, glyph: UIColor?, duration: UIColor) {
        playButton.apply(fill: active, glyph: glyph)
        waveformView.apply(active: active, inactive: inactive)
        durationLabel.textColor = duration
        levelView.setColor(active)
    }

    public static func timeString(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        return "\(total / 60):" + String(format: "%02d", total % 60)
    }

    /// The label: the message's length, and while it is loaded the time that is left (measured on a recording of
    /// Telegram, 2026-11-27: 0:38 at rest, counting down while it plays; a drag along the waveform does not move it).
    private func update(animated: Bool) {
        let player = VoicePlayer.shared
        let isCurrent = player.isCurrent(item.messageID)
        playButton.setIcon(isCurrent && player.isPlaying ? .pause : .play, animated: animated)
        waveformView.isScrubbingEnabled = isCurrent
        let duration = max(player.duration, 0.01)
        if let scrubPreview {
            waveformView.progress = CGFloat(scrubPreview / duration)
        } else if waveformView.scrubbingPosition == nil {
            waveformView.progress = isCurrent ? CGFloat(player.progress) : 0
        }
        let text = Self.timeString(isCurrent ? player.duration - (scrubPreview ?? player.position) : item.voice.duration)
        if durationLabel.text != text {
            durationLabel.text = text
            setNeedsLayout()
        }
        let playing = isCurrent && player.isPlaying
        levelView.update(loudness: playing ? player.level : 0, playing: playing)
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        playButton.frame = CGRect(x: 3, y: -3, width: 44, height: 44)
        levelView.bounds = CGRect(x: 0, y: 0, width: VoiceLevelBlobView.size, height: VoiceLevelBlobView.size)
        levelView.center = playButton.center
        waveformView.frame = CGRect(x: 57, y: 1, width: max(0, bounds.width - 60), height: 18)
        let size = durationLabel.sizeThatFits(.zero)
        durationLabel.frame = CGRect(x: 56, y: 22, width: ceil(size.width) + 12, height: ceil(size.height))
    }

    /// The play button reaches 3pt above the row.
    public override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: 0, dy: -6).contains(point)
    }
}
