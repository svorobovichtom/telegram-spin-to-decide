import UIKit

/// The bar under the chat's header while a voice message is loaded: play / pause, whose message it is, the rate, close,
/// and a thin line of progress along its bottom.
/// Sources: HeaderPanelContainerComponent.swift:130, :248-268 (a glass panel 16pt from the sides, at least 40 high, a
///          capsule while it holds one panel), MediaPlaybackHeaderPanelComponent/MediaNavigationAccessoryHeaderNode.swift
///          (:18-19 title regular 12, subtitle regular 10; :118-119 title 4 from the top, subtitle 20; :144 37pt row;
///          :243-254 the 12pt cross; :272 the 2pt line; :484-490 frames; :661-687 the rate badge).
public final class VoicePlayerBar: UIView {
    public static let height: CGFloat = 40
    private static let rowHeight: CGFloat = 37

    public let glass = GlassView()
    public let playButton = UIButton(type: .custom)
    private let playIcon = UIImageView()
    public let titleLabel = UILabel()
    public let subtitleLabel = UILabel()
    public let rateButton = UIButton(type: .custom)
    public let closeButton = UIButton(type: .custom)
    /// The line of progress; its width is set from the playback.
    public let progressLine = UIView()
    private let content = UIView()

    private var theme: Theme = .dayClassic
    private var shownRate: Float = 0
    private var shownPlaying: Bool?

    public override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(glass)
        content.clipsToBounds = true
        glass.contentView.addSubview(content)
        playIcon.contentMode = .center
        playButton.addSubview(playIcon)
        titleLabel.font = .systemFont(ofSize: 12)
        subtitleLabel.font = .systemFont(ofSize: 10)
        subtitleLabel.text = "Voice Message" // Localizable.strings: MusicPlayer.VoiceNote
        for label in [titleLabel, subtitleLabel] {
            label.textAlignment = .center
            label.lineBreakMode = .byTruncatingMiddle
        }
        [playButton, titleLabel, subtitleLabel, rateButton, closeButton, progressLine].forEach(content.addSubview)

        playButton.addAction(UIAction { _ in
            let player = VoicePlayer.shared
            player.isPlaying ? player.pause() : player.resume()
        }, for: .touchUpInside)
        rateButton.addAction(UIAction { _ in VoicePlayer.shared.stepRate() }, for: .touchUpInside)
        closeButton.addAction(UIAction { _ in VoicePlayer.shared.stop() }, for: .touchUpInside)
        VoicePlayer.shared.observe(self) { [weak self] in self?.update() }
        update()
    }

    required init?(coder: NSCoder) { fatalError() }

    public func apply(_ theme: Theme) {
        self.theme = theme
        glass.tint = theme.glassTint
        titleLabel.textColor = theme.controlColor
        subtitleLabel.textColor = theme.secondaryControlColor
        progressLine.backgroundColor = theme.controlColor
        closeButton.setImage(Self.closeImage(theme.controlColor), for: .normal)
        shownRate = 0
        shownPlaying = nil
        update()
    }

    private func update() {
        let player = VoicePlayer.shared
        if let item = player.item { titleLabel.text = item.title }
        if shownPlaying != player.isPlaying {
            shownPlaying = player.isPlaying
            playIcon.image = Self.playPauseImage(playing: player.isPlaying, color: theme.controlColor)
        }
        if shownRate != player.rate {
            shownRate = player.rate
            rateButton.setImage(Self.rateImage(player.rate, color: theme.secondaryControlColor), for: .normal)
        }
        progressLine.frame = CGRect(x: 0, y: Self.rowHeight - 2, width: content.bounds.width * CGFloat(player.progress), height: 2)
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        glass.frame = bounds
        content.frame = bounds
        content.layer.cornerRadius = bounds.height / 2
        let width = bounds.width
        // The node's frames (:484-490) put the icon's centre 24pt in and the rate's 56pt from the right; on a
        // recording of Telegram (2026-11-27) they are 20 and 58pt from the glass panel's edges, the cross 23.
        playButton.frame = CGRect(x: 0, y: 0, width: 40, height: Self.rowHeight)
        playIcon.frame = CGRect(x: 6, y: 4 + Metrics.pixel, width: 28, height: 28)
        closeButton.frame = CGRect(x: width - 45, y: 0, width: 44, height: Self.rowHeight)
        // Level with the cross, as on the recording (the node's own frame is 4pt higher, :486).
        rateButton.frame = CGRect(x: width - 58 - 15, y: 0, width: 30, height: Self.rowHeight)
        // The title leaves 12 + 52pt for the buttons.
        let textWidth = width - 2 * 64
        let titleHeight = ceil(titleLabel.font.lineHeight), subtitleHeight = ceil(subtitleLabel.font.lineHeight)
        titleLabel.frame = CGRect(x: 64, y: 4, width: textWidth, height: titleHeight)
        subtitleLabel.frame = CGRect(x: 64, y: 20, width: textWidth, height: subtitleHeight)
        update()
    }

    /// 12 × 12, 1.33pt round strokes.
    private static func closeImage(_ color: UIColor) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 12, height: 12)).image { context in
            let c = context.cgContext
            c.setStrokeColor(color.cgColor)
            c.setLineWidth(1.33)
            c.setLineCap(.round)
            c.move(to: CGPoint(x: 1, y: 1)); c.addLine(to: CGPoint(x: 11, y: 11)); c.strokePath()
            c.move(to: CGPoint(x: 11, y: 1)); c.addLine(to: CGPoint(x: 1, y: 11)); c.strokePath()
        }
    }

    /// Telegram plays a Lottie here (PlayPauseIconNode, "anim_playpause", 28 × 28); this draws its two end states.
    /// The pause on a recording of Telegram (2026-11-27): two bars 3.3pt wide and 12 high, 3.3 apart.
    private static func playPauseImage(playing: Bool, color: UIColor) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 28, height: 28)).image { _ in
            color.setFill()
            color.setStroke()
            if playing {
                UIBezierPath(roundedRect: CGRect(x: 9, y: 8, width: 10.0 / 3, height: 12), cornerRadius: 0.8).fill()
                UIBezierPath(roundedRect: CGRect(x: 9 + 20.0 / 3, y: 8, width: 10.0 / 3, height: 12), cornerRadius: 0.8).fill()
            } else {
                let triangle = UIBezierPath()
                triangle.move(to: CGPoint(x: 10, y: 8.5))
                triangle.addLine(to: CGPoint(x: 19.5, y: 14))
                triangle.addLine(to: CGPoint(x: 10, y: 19.5))
                triangle.close()
                triangle.lineJoinStyle = .round
                triangle.lineWidth = 1.5
                triangle.fill()
                triangle.stroke()
            }
        }
    }

    /// The rate in its rounded frame: the Playspeed30 image with "1X" / "1.5X" / "2X" in rounded semibold 11 over it,
    /// 1pt right of centre, less 0.3 (optionsRateImage).
    private static func rateImage(_ rate: Float, color: UIColor) -> UIImage {
        let text = (rate == rate.rounded() ? "\(Int(rate))X" : "\(rate)X")
        return UIGraphicsImageRenderer(size: CGSize(width: 30, height: 30)).image { _ in
            if let frame = Graphics.asset("TGPlaySpeed")?.withTintColor(color, renderingMode: .alwaysOriginal) {
                frame.draw(at: .zero)
            }
            let base = UIFont.systemFont(ofSize: 11, weight: .semibold)
            let font = base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: 11) } ?? base
            var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
            var offset: CGFloat = 1 - 0.3
            if text.count >= 3 {
                attributes[.kern] = -0.5
            }
            let string = NSAttributedString(string: text, attributes: attributes)
            let size = string.size()
            if text.count >= 3 { offset = 1 - 0.3 }
            string.draw(at: CGPoint(x: floor((30 - size.width) / 2) + offset, y: floor((30 - size.height) / 2)))
        }
    }
}
