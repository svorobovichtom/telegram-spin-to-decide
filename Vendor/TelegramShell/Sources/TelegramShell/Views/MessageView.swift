import UIKit

/// A view whose content a capsule can be cut out of (`setCutout`): a bubble's background, and a photo in it.
public class CutoutView: UIView {
    private let cutoutMask = CAShapeLayer()
    private var cutout: CGRect?

    /// Cuts a capsule out of the view (in its coordinates), so that what a concept lays over a bubble's edge stands
    /// off it with the wallpaper showing in between, the way overlapping avatars are cut around each other. nil makes
    /// it whole again. `duration`: the cut grows, moves or closes with a spring of that perceptual duration instead
    /// of at once.
    public func setCutout(_ capsule: CGRect?, duration: TimeInterval? = nil) {
        let old = cutout
        cutout = capsule
        guard let duration, old != capsule else { updateCutoutMask(); return }
        // A cut that appears grows out of its own middle; one that goes closes into it.
        let from = old ?? capsule.map { CGRect(x: $0.midX, y: $0.midY, width: 0.4, height: 0.4) }
        let to = capsule ?? old.map { CGRect(x: $0.midX, y: $0.midY, width: 0.4, height: 0.4) }
        guard let from, let to else { updateCutoutMask(); return }
        let animation = CASpringAnimation(perceptualDuration: duration, bounce: 0)
        animation.keyPath = "path"
        animation.fromValue = cutoutMask.presentation()?.path ?? maskPath(from)
        animation.toValue = maskPath(to)
        animation.duration = animation.settlingDuration
        if capsule == nil {
            // The mask stays until the cut has closed.
            cutoutMask.path = maskPath(to)
            CATransaction.begin()
            CATransaction.setCompletionBlock { [weak self] in
                guard let self, self.cutout == nil else { return }
                self.layer.mask = nil
            }
            cutoutMask.add(animation, forKey: "path")
            CATransaction.commit()
        } else {
            updateCutoutMask()
            cutoutMask.add(animation, forKey: "path")
        }
    }

    private func maskPath(_ capsule: CGRect) -> CGPath {
        let path = UIBezierPath(rect: bounds.insetBy(dx: -20, dy: -20))
        path.append(UIBezierPath(roundedRect: capsule, cornerRadius: capsule.height / 2))
        return path.cgPath
    }

    private func updateCutoutMask() {
        guard let cutout else { layer.mask = nil; return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cutoutMask.fillRule = .evenOdd
        cutoutMask.frame = bounds
        cutoutMask.path = maskPath(cutout)
        CATransaction.commit()
        if layer.mask !== cutoutMask { layer.mask = cutoutMask }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        if cutout != nil, cutoutMask.animation(forKey: "path") == nil { updateCutoutMask() }
    }
}

/// The fill + hairline outline of a bubble, sized to the bubble's frame (tail column included).
/// Fill is a tinted template image, or a screen-space vertical gradient masked by it (Night outgoing).
public final class BubbleBackgroundView: CutoutView {
    public private(set) var incoming: Bool
    public private(set) var position: BubblePosition

    private let fillView = UIImageView()
    private let outlineView = UIImageView()
    private let gradientLayer = CAGradientLayer()
    private let gradientMaskView = UIImageView()

    public init(incoming: Bool, position: BubblePosition) {
        self.incoming = incoming
        self.position = position
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        addSubview(fillView)
        layer.addSublayer(gradientLayer)
        gradientLayer.mask = gradientMaskView.layer
        addSubview(outlineView)
        updateImages()
    }

    required init?(coder: NSCoder) { fatalError() }

    public func update(incoming: Bool, position: BubblePosition) {
        guard incoming != self.incoming || position != self.position else { return }
        self.incoming = incoming
        self.position = position
        updateImages()
    }

    private func updateImages() {
        let form = Graphics.bubbleImage(incoming: incoming, position: position, layer: .form)
        fillView.image = form
        gradientMaskView.image = form
        outlineView.image = Graphics.bubbleImage(incoming: incoming, position: position, layer: .outline)
    }

    public func apply(_ bubble: Theme.Bubble) {
        if bubble.fill.count > 1 {
            fillView.isHidden = true
            gradientLayer.isHidden = false
            gradientLayer.colors = bubble.fill.map(\.cgColor)
        } else {
            fillView.isHidden = false
            fillView.tintColor = bubble.fill.first
            gradientLayer.isHidden = true
        }
        outlineView.tintColor = bubble.stroke
        outlineView.isHidden = bubble.stroke.cgColor.alpha == 0
    }

    /// Screen-space gradient: pass the window's bounds converted to this view's coordinates.
    func setGradientViewport(_ rect: CGRect) {
        guard !gradientLayer.isHidden else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradientLayer.frame = rect
        gradientMaskView.frame = imageFrame.offsetBy(dx: -rect.minX, dy: -rect.minY)
        CATransaction.commit()
    }

    private var imageFrame: CGRect { bounds.insetBy(dx: -Graphics.bubbleImageOutset, dy: -Graphics.bubbleImageOutset) }

    public override func layoutSubviews() {
        super.layoutSubviews()
        fillView.frame = imageFrame
        outlineView.frame = imageFrame
        if gradientLayer.frame == .zero {
            setGradientViewport(bounds)
        } else {
            // A resize keeps the viewport; the mask follows the bubble (and animates with it).
            gradientMaskView.frame = imageFrame.offsetBy(dx: -gradientLayer.frame.minX, dy: -gradientLayer.frame.minY)
        }
    }
}

/// One message row: full chat width, bubble placed left (incoming) or right (outgoing).
public final class MessageView: UIView {
    public private(set) var message: DemoMessage
    public private(set) var position: BubblePosition
    public private(set) var theme: Theme

    /// Bubble frame including the 6pt tail column, in this view's coordinates. The bubble is drawn 1pt inside it
    /// (`Metrics.bubbleFormInset`).
    public private(set) var bubbleFrame: CGRect = .zero
    /// The rounded body as drawn: the frame without the tail column, 1pt in on every side.
    public var bodyFrame: CGRect {
        let body = message.isOutgoing
            ? CGRect(x: bubbleFrame.minX, y: bubbleFrame.minY, width: bubbleFrame.width - Metrics.tailWidth, height: bubbleFrame.height)
            : CGRect(x: bubbleFrame.minX + Metrics.tailWidth, y: bubbleFrame.minY, width: bubbleFrame.width - Metrics.tailWidth, height: bubbleFrame.height)
        return body.insetBy(dx: Metrics.bubbleFormInset, dy: Metrics.bubbleFormInset)
    }
    /// The reaction buttons under the text, by emoji.
    public private(set) var reactionButtons: [String: ReactionButtonView] = [:]
    /// Whether the buttons show who reacted (avatars) rather than how many.
    public private(set) var reactionsShowPeers = false
    /// Set around a layout that follows a change of reactions: new buttons and avatars animate in.
    var animatesReactionChanges = false

    /// Holds background + text + status; move or transform this to move the whole bubble.
    public let bubbleView = UIView()
    public let backgroundView: BubbleBackgroundView
    public let textView = MessageTextView()
    /// A photo message's images (one, or an album's tiles) and the dark pill its time sits on
    /// (ChatMessageInteractiveMediaNode). The tiles share one mask: the album's outer shape.
    public let photoView = UIView()
    /// Holds the photo, the size of the bubble: `setCutout` cuts it as it cuts the bubble's background.
    private let photoHolder = CutoutView()
    private var photoTiles: [UIImageView] = []
    private let photoMask = UIView()
    private let photoMaskShape = CAShapeLayer()
    private let photoMaskTailClip = UIView()
    private let photoMaskTail = UIImageView()
    private let statusPill = UIView()
    /// A GIF's "GIF" in the photo's top left corner (ChatMessageInteractiveMediaNode.swift:3024-3026, :3157-3162).
    private let gifBadge = UIView()
    private let gifLabel = UILabel()
    /// An interactive emoji's content (`DemoMessage.dice`): the 180pt square a dice animation plays in, 10pt inside
    /// the message's 200pt frame (ChatMessageAnimatedStickerItemNode.swift:861, :906, :1150). What plays in it is the
    /// emoji's own: a concept puts its view here (`ChatViewController.makeDiceContent`); until then the emoji is
    /// drawn large.
    public let diceView = UIView()
    private let diceLabel = UILabel()
    /// A voice message's play button, waveform and time (nil for any other message).
    public private(set) var voiceView: VoiceMessageView?
    public let dateLabel = UILabel()
    public let checkView = UIImageView(image: Graphics.checkImage(partial: false))
    public let secondCheckView = UIImageView(image: Graphics.checkImage(partial: true))
    /// In a group: the member who wrote this incoming message. The bubble then leaves room for the avatar beside it.
    public private(set) var sender: DemoPeer?
    /// The author's name, in the first bubble of a member's run (ChatMessageBubbleItemNode: `displayAuthorInfo`).
    public let authorLabel = UILabel()
    /// While the text is coming in character by character: how many are shown, which is what the bubble is sized
    /// for. nil: all of it.
    public private(set) var revealedCount: Int?
    /// The time and the checks. A typing draft has none; they fade in when its text is all there.
    public private(set) var showsStatus = true

    init(message: DemoMessage, position: BubblePosition, theme: Theme, sender: DemoPeer? = nil) {
        self.message = message
        self.position = position
        self.theme = theme
        self.sender = message.isOutgoing ? nil : sender
        self.showsStatus = !message.isTypingDraft
        backgroundView = BubbleBackgroundView(incoming: !message.isOutgoing, position: position)
        super.init(frame: .zero)
        addSubview(bubbleView)
        bubbleView.addSubview(backgroundView)
        bubbleView.addSubview(textView)
        photoView.clipsToBounds = true
        for name in message.photos {
            let tile = UIImageView(image: Graphics.photo(name))
            tile.contentMode = .scaleAspectFill
            tile.clipsToBounds = true
            photoView.addSubview(tile)
            photoTiles.append(tile)
        }
        photoMask.layer.addSublayer(photoMaskShape)
        photoMaskTailClip.clipsToBounds = true
        photoMaskTailClip.addSubview(photoMaskTail)
        photoMask.addSubview(photoMaskTailClip)
        photoView.mask = photoMask
        photoView.isHidden = message.photo == nil
        photoHolder.isUserInteractionEnabled = false
        photoHolder.addSubview(photoView)
        bubbleView.addSubview(photoHolder)
        statusPill.backgroundColor = Metrics.imageStatusFill
        statusPill.isHidden = message.photo == nil
        bubbleView.addSubview(statusPill)
        // The badge as ChatMessageInteractiveMediaBadge draws a GIF that is not playing with sound: an 18pt capsule
        // in the media status fill, "GIF" in regular 11 at x 7 (ChatMessageInteractiveMediaBadge.swift:11, :194-197,
        // :253, :284-287; Message.Animation, Localizable.strings:619).
        gifBadge.backgroundColor = Metrics.imageStatusFill
        gifBadge.isHidden = !message.isGIF
        gifLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        gifLabel.textColor = .white
        gifLabel.text = "GIF"
        gifBadge.addSubview(gifLabel)
        bubbleView.addSubview(gifBadge)
        textView.isHidden = message.photo != nil || message.voice != nil || message.dice != nil
        if let dice = message.dice {
            backgroundView.isHidden = true
            statusPill.isHidden = false
            diceLabel.text = dice.emoji
            diceLabel.font = .systemFont(ofSize: 120)
            diceLabel.textAlignment = .center
            diceLabel.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            diceView.addSubview(diceLabel)
            bubbleView.insertSubview(diceView, aboveSubview: backgroundView)
        }
        if let voice = message.voice {
            let voiceView = VoiceMessageView(item: VoicePlayer.Item(messageID: message.id, voice: voice, title: self.sender?.name ?? ""))
            bubbleView.addSubview(voiceView)
            self.voiceView = voiceView
        }
        dateLabel.font = Metrics.dateFont
        bubbleView.addSubview(dateLabel)
        authorLabel.font = Metrics.authorFont
        authorLabel.text = self.sender?.name
        authorLabel.isHidden = true
        bubbleView.addSubview(authorLabel)
        bubbleView.addSubview(checkView)
        bubbleView.addSubview(secondCheckView)
        apply(theme)
    }

    required init?(coder: NSCoder) { fatalError() }

    private var colors: Theme.Bubble { message.isOutgoing ? theme.outgoing : theme.incoming }

    func apply(_ theme: Theme) {
        self.theme = theme
        backgroundView.apply(colors)
        let onPhoto = message.photo != nil || message.dice != nil
        if message.dice != nil {
            // A free-standing message's time sits on the service fill, as a date header does
            // (ChatMessageDateAndStatusNode.swift:561-584, `.FreeIncoming` / `.FreeOutgoing`).
            statusPill.backgroundColor = theme.wallpaper.intensity < 0 ? UIColor(rgb: 0x1f1f1f) : theme.serviceDim
        }
        dateLabel.textColor = onPhoto ? .white : colors.secondaryText
        dateLabel.text = Self.timeFormatter.string(from: message.date)
        checkView.tintColor = onPhoto ? .white : colors.checkmark
        secondCheckView.tintColor = onPhoto ? .white : colors.checkmark
        if let sender { authorLabel.textColor = theme.authorColor(sender.colorIndex) }
        voiceView?.apply(active: colors.mediaActive, inactive: colors.mediaInactive, glyph: colors.mediaGlyph, duration: colors.fileDuration)
        updateStatus()
        setNeedsLayout()
    }

    func update(position: BubblePosition) {
        self.position = position
        backgroundView.update(incoming: !message.isOutgoing, position: position)
    }

    public func update(status: DemoMessage.Status) {
        message.status = status
        updateStatus()
    }

    private func updateStatus() {
        checkView.isHidden = !message.isOutgoing || message.status == .sending
        secondCheckView.isHidden = !message.isOutgoing || message.status != .read
        for view in [dateLabel, checkView, secondCheckView] { view.alpha = showsStatus ? 1 : 0 }
    }

    /// Replaces the message this row shows (a typing draft that was sent). The time stays as it was: hidden for a
    /// draft, until `setShowsStatus`. Lay the chat out afterwards.
    /// Takes the emoji's own content in place of the large emoji (see `diceView`).
    /// An interactive emoji just sent from the input field grows out of its glyph there, as Telegram's does
    /// (ChatMessageAnimatedStickerItemNode.animateContentFromTextInputField, ChatMessageAnimatedStickerItemNode.swift:3133):
    /// the animation starts at the glyph's centre at 28/180 of its size and goes to its place, horizontally and in
    /// scale on one curve, vertically on another (ChatMessageTransitionNode.AnimationParameters.bezier, 0.3 s); the
    /// field's text flies along, growing as much, and fades out in 0.15 s; the time comes in after 0.16 s.
    /// `glyphCenter` is in this view's coordinates as it will be at the start; `snapshot` is the field's text, framed
    /// in this view's coordinates likewise.
    public func animateDiceFromInput(glyphCenter: CGPoint, snapshot: UIView?) {
        guard message.dice != nil else { return }
        let duration = Self.sendDuration
        let target = diceView.superview?.convert(diceView.center, to: self) ?? diceView.center
        let offset = CGPoint(x: glyphCenter.x - target.x, y: glyphCenter.y - target.y)
        let sourceScale: CGFloat = 28 / max(1, diceView.bounds.height)
        let horizontal = CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)
        let vertical = CAMediaTimingFunction(controlPoints: 0.19919472913616398, 0.010644531250000006, 0.27920937042459737, 0.91025390625)
        func additive(_ keyPath: String, from: CGFloat, to: CGFloat = 0, curve: CAMediaTimingFunction, on layer: CALayer) {
            let animation = CABasicAnimation(keyPath: keyPath)
            animation.fromValue = from
            animation.toValue = to
            animation.duration = duration
            animation.timingFunction = curve
            animation.isAdditive = true
            animation.fillMode = .backwards
            layer.add(animation, forKey: "fromInput." + keyPath)
        }
        additive("position.x", from: offset.x, curve: horizontal, on: diceView.layer)
        additive("position.y", from: offset.y, curve: vertical, on: diceView.layer)
        let scale = CABasicAnimation(keyPath: "transform.scale")
        scale.fromValue = sourceScale
        scale.toValue = 1
        scale.duration = duration
        scale.timingFunction = horizontal
        diceView.layer.add(scale, forKey: "fromInput.scale")
        if let snapshot {
            // Grows about the glyph, as the emoji does, and goes where it goes.
            let local = CGPoint(x: glyphCenter.x - snapshot.frame.minX, y: glyphCenter.y - snapshot.frame.minY)
            snapshot.layer.anchorPoint = CGPoint(x: local.x / max(1, snapshot.bounds.width), y: local.y / max(1, snapshot.bounds.height))
            snapshot.layer.position = target
            addSubview(snapshot)
            additive("position.x", from: offset.x, curve: horizontal, on: snapshot.layer)
            additive("position.y", from: offset.y, curve: vertical, on: snapshot.layer)
            snapshot.layer.transform = CATransform3DMakeScale(1 / sourceScale, 1 / sourceScale, 1)
            let grow = CABasicAnimation(keyPath: "transform.scale")
            grow.fromValue = 1
            grow.toValue = 1 / sourceScale
            grow.duration = duration
            grow.timingFunction = horizontal
            snapshot.layer.add(grow, forKey: "fromInput.scale")
            UIView.animate(withDuration: 0.15, animations: { snapshot.alpha = 0 }, completion: { _ in snapshot.removeFromSuperview() })
        }
        statusPill.alpha = 0
        UIView.animate(withDuration: 0.2, delay: 0.16, options: []) { self.statusPill.alpha = 1 }
    }

    /// Telegram's send transition (ChatMessageTransitionNode.AnimationParameters.bezier).
    public static let sendDuration: TimeInterval = 0.3

    public func setDiceContent(_ content: UIView) {
        diceLabel.removeFromSuperview()
        content.frame = diceView.bounds
        content.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        diceView.addSubview(content)
    }

    func update(message: DemoMessage) {
        self.message = message
        textView.isHidden = message.photo != nil || message.voice != nil || message.dice != nil
        apply(theme)
    }

    /// Shows the first `count` characters of the text (see `MessageTextView.setRevealedCount`). The bubble takes the
    /// size of what is shown at the chat's next layout.
    func setRevealedCount(_ count: Int?, animated: Bool = true) {
        revealedCount = count
        textView.setRevealedCount(count, animated: animated)
    }

    /// The time fades in over 0.2 s once a draft's text is all there
    /// (ChatMessageTextBubbleContentNode.swift:1066-1068).
    func setShowsStatus(_ shows: Bool, animated: Bool) {
        showsStatus = shows
        let apply = { for view in [self.dateLabel, self.checkView, self.secondCheckView] { view.alpha = shows ? 1 : 0 } }
        if animated { UIView.animate(withDuration: 0.2, delay: 0, options: .curveEaseInOut, animations: apply) } else { apply() }
    }

    static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        return f
    }()

    // MARK: Layout (ChatMessageTextBubbleContentNode + ChatMessageDateAndStatusNode)

    struct Layout {
        var height: CGFloat
        var bubble: CGRect
        var text: CGRect
        var date: CGRect
        var check: CGRect
        var secondCheck: CGRect
        var textMaxWidth: CGFloat
        var photo: CGRect = .zero
        /// An album's tiles, in the coordinates of `photo`.
        var tiles: [CGRect] = []
        var statusPill: CGRect = .zero
        /// How far the photo sits inside the bubble.
        var photoInset: CGFloat = Metrics.imageInset
        /// The author's name; empty when the bubble doesn't show it.
        var author: CGRect = .zero
        /// The reaction buttons, in the order of `MessageView.sortedReactions`, in the bubble's coordinates.
        var reactions: [CGRect] = []
        var reactionsShowPeers = false
        /// A voice message's row (the file node's frame), in the bubble's coordinates.
        var voice: CGRect = .zero
    }

    /// Reactions as Telegram orders them: most used first (ReactionButtonListComponent.swift:1628-1652).
    static func sortedReactions(_ message: DemoMessage) -> [DemoReaction] {
        message.reactions.filter { !$0.peers.isEmpty }.enumerated().sorted { a, b in
            a.element.peers.count != b.element.peers.count ? a.element.peers.count > b.element.peers.count : a.offset < b.offset
        }.map(\.element)
    }

    /// A photo message: the image fitted into 300 × 380 (at least 170 × 74), 2pt inside the bubble (1pt over a
    /// single-color wallpaper, where only the bubble's stroke has to stay clear), the time on a dark pill 6pt from
    /// the image's bottom right corner.
    private static func photoLayout(message: DemoMessage, images: [UIImage], width: CGFloat, safeInsets: UIEdgeInsets, inset: CGFloat,
                                    leading: CGFloat) -> Layout {
        let maxWidth = min(Metrics.imageMaxSize.width, Metrics.maxBubbleWidth(for: width) - Metrics.tailWidth - 2 * inset - leading)
        let size: CGSize
        var tiles: [CGRect]
        if images.count == 2 {
            // fittedToWidthOrSmaller (Display/UIKitUtils.swift)
            let available = Metrics.maxBubbleWidth(for: width) - Metrics.tailWidth - 2 * inset - leading
            let fit = min(1, available / Metrics.imageMaxSize.width)
            let maxSize = CGSize(width: floor(Metrics.imageMaxSize.width * fit), height: floor(Metrics.imageMaxSize.height * fit))
            (tiles, size) = mosaic(maxSize: maxSize, sizes: images.map(\.size))
        } else {
            let image = images[0]
            let scale = min(maxWidth / image.size.width, Metrics.imageMaxSize.height / image.size.height)
            size = CGSize(width: max(Metrics.imageMinSize.width, floor(image.size.width * scale)),
                          height: max(Metrics.imageMinSize.height, floor(image.size.height * scale)))
            tiles = [CGRect(origin: .zero, size: size)]
        }
        let bodyWidth = size.width + 2 * inset
        let bodyHeight = size.height + 2 * inset
        let bubbleWidth = bodyWidth + Metrics.tailWidth
        let bubbleX = message.isOutgoing
            ? width - safeInsets.right - Metrics.bubbleEdgeInset - bubbleWidth
            : safeInsets.left + Metrics.bubbleEdgeInset + leading
        let bodyX = message.isOutgoing ? 0 : Metrics.tailWidth
        let photo = CGRect(x: bodyX + inset, y: inset, width: size.width, height: size.height)

        let dateSize = (timeFormatter.string(from: message.date) as NSString).size(withAttributes: [.font: Metrics.dateFont])
        let dateWidth = ceil(dateSize.width), dateHeight = ceil(dateSize.height)
        let padding = Metrics.imageStatusPadding
        let pillWidth = padding.left + dateWidth + (message.isOutgoing ? 5 + Metrics.statusWidth : 0) + padding.right
        let pill = CGRect(x: photo.maxX - Metrics.imageStatusInset - pillWidth, y: photo.maxY - Metrics.imageStatusInset - dateHeight - padding.top - padding.bottom,
                          width: pillWidth, height: dateHeight + padding.top + padding.bottom)
        let date = CGRect(x: pill.minX + padding.left, y: pill.minY + padding.top, width: dateWidth, height: dateHeight)
        let checkSize = CGSize(width: Metrics.checkWidth, height: floor(Metrics.checkWidth * 9 / 11))
        let checkY = date.minY + 3 - Metrics.pixel
        let readCheckX = date.maxX + 5 + Metrics.statusWidth - Metrics.checkWidth
        return Layout(
            height: bodyHeight,
            bubble: CGRect(x: bubbleX, y: 0, width: bubbleWidth, height: bodyHeight),
            text: .zero,
            date: date,
            check: CGRect(origin: CGPoint(x: readCheckX - Metrics.checkOffset, y: checkY), size: checkSize),
            secondCheck: CGRect(origin: CGPoint(x: readCheckX, y: checkY), size: checkSize),
            textMaxWidth: 0,
            photo: photo,
            tiles: tiles,
            statusPill: pill,
            photoInset: inset
        )
    }

    /// A voice message. The row is 38pt high and as wide as the message is long: 120pt for 2 s and under, up to the
    /// widest a file can be less 36pt for 30 s and over (ChatMessageInteractiveFileNode.swift:871-874, :1002-1010).
    /// It sits 15pt from the bubble's top and bottom, 9 from its left and 12 from its right
    /// (ChatMessageItemCommon.swift:142). The time takes a line of its own that starts 39pt down the row, level with
    /// the button's left edge and as wide as the row, the time at its right end; that line adds its height less 10pt
    /// to the row (:1079-1088, :1139-1145, :1289).
    private static func voiceLayout(message: DemoMessage, voice: DemoVoice, width: CGFloat, safeInsets: UIEdgeInsets, leading: CGFloat) -> Layout {
        let insets = UIEdgeInsets(top: 15, left: 9, bottom: 15, right: 12)
        let contentMax = Metrics.maxBubbleWidth(for: width) - Metrics.bubbleEdgeInset * 3 - Metrics.tailWidth - leading
        let maxVoiceWidth = contentMax - insets.left - insets.right - 36
        let length = CGFloat(max(2, min(30, voice.duration)))
        var rowWidth = floor(120 + (maxVoiceWidth - 120) * (length - 2) / 28)
        let durationWidth = ceil((VoiceMessageView.timeString(voice.duration) as NSString).size(withAttributes: [.font: VoiceMessageView.durationFont]).width)
        rowWidth = max(rowWidth, durationWidth + 56)

        let dateSize = (timeFormatter.string(from: message.date) as NSString).size(withAttributes: [.font: Metrics.dateFont])
        let dateWidth = ceil(dateSize.width), dateHeight = ceil(dateSize.height)
        let statusWidth = dateWidth + (message.isOutgoing ? 5 + Metrics.statusWidth : 0)
        // A time line wider than the row pushes itself 6pt further down.
        let addition: CGFloat = statusWidth > rowWidth ? 6 : 0
        rowWidth = max(rowWidth, statusWidth)

        let bodyWidth = rowWidth + insets.left + insets.right
        let bodyHeight = insets.top + VoiceMessageView.rowHeight + dateHeight - 10 + addition + insets.bottom
        let bubbleWidth = bodyWidth + Metrics.tailWidth
        let bubbleX = message.isOutgoing
            ? width - safeInsets.right - Metrics.bubbleEdgeInset - bubbleWidth
            : safeInsets.left + Metrics.bubbleEdgeInset + leading
        let bodyX = message.isOutgoing ? 0 : Metrics.tailWidth
        let row = CGRect(x: bodyX + insets.left, y: insets.top, width: rowWidth, height: VoiceMessageView.rowHeight)

        let statusRight = row.minX + 3 + rowWidth
        let dateY = row.minY + 39 + addition
        let checkSlotX = statusRight - Metrics.statusWidth
        let dateX = message.isOutgoing ? checkSlotX - 5 - dateWidth : statusRight - dateWidth
        let checkSize = CGSize(width: Metrics.checkWidth, height: floor(Metrics.checkWidth * 9 / 11))
        let checkY = dateY + 3 - Metrics.pixel
        let readCheckX = checkSlotX + Metrics.statusWidth - Metrics.checkWidth
        return Layout(
            height: bodyHeight,
            bubble: CGRect(x: bubbleX, y: 0, width: bubbleWidth, height: bodyHeight),
            text: .zero,
            date: CGRect(x: dateX, y: dateY, width: dateWidth, height: dateHeight),
            check: CGRect(origin: CGPoint(x: readCheckX - Metrics.checkOffset, y: checkY), size: checkSize),
            secondCheck: CGRect(origin: CGPoint(x: readCheckX, y: checkY), size: checkSize),
            textMaxWidth: 0,
            voice: row
        )
    }

    /// An interactive emoji: no bubble, a 180pt square 10pt inside a 200pt frame, 6pt in from the bubble's edge inset
    /// (`contentInsets.left`), the time on a pill 4pt in from the frame's bottom right corner
    /// (ChatMessageAnimatedStickerItemNode.swift:861, :906, :1150-1151, :1861; ChatMessageItemCommon.swift:138).
    /// `photo` is the square.
    private static func diceLayout(message: DemoMessage, width: CGFloat, safeInsets: UIEdgeInsets, leading: CGFloat) -> Layout {
        let side: CGFloat = 200, inset: CGFloat = 10, contentLeft: CGFloat = 6
        let x = message.isOutgoing
            ? width - safeInsets.right - Metrics.bubbleEdgeInset - contentLeft - side
            : safeInsets.left + Metrics.bubbleEdgeInset + leading + contentLeft
        let frame = CGRect(x: 0, y: 0, width: side, height: side)
        let dateSize = (timeFormatter.string(from: message.date) as NSString).size(withAttributes: [.font: Metrics.dateFont])
        let dateWidth = ceil(dateSize.width), dateHeight = ceil(dateSize.height)
        let padding = Metrics.imageStatusPadding
        let pillWidth = padding.left + dateWidth + (message.isOutgoing ? 5 + Metrics.statusWidth : 0) + padding.right
        let pillHeight = dateHeight + padding.top + padding.bottom
        let pill = CGRect(x: frame.maxX - 4 - pillWidth, y: frame.maxY - 4 - pillHeight, width: pillWidth, height: pillHeight)
        let date = CGRect(x: pill.minX + padding.left, y: pill.minY + padding.top, width: dateWidth, height: dateHeight)
        let checkSize = CGSize(width: Metrics.checkWidth, height: floor(Metrics.checkWidth * 9 / 11))
        let checkY = date.minY + 3 - Metrics.pixel
        let readCheckX = date.maxX + 5 + Metrics.statusWidth - Metrics.checkWidth
        return Layout(
            height: side,
            bubble: CGRect(x: x, y: 0, width: side, height: side),
            text: .zero,
            date: date,
            check: CGRect(origin: CGPoint(x: readCheckX - Metrics.checkOffset, y: checkY), size: checkSize),
            secondCheck: CGRect(origin: CGPoint(x: readCheckX, y: checkY), size: checkSize),
            textMaxWidth: 0,
            photo: frame.insetBy(dx: inset, dy: inset),
            statusPill: pill
        )
    }

    /// `sender`: the member who wrote an incoming group message (the bubble moves right of the avatar column);
    /// `showsAuthor`: the bubble starts the member's run and carries the name.
    /// `revealedCount`: the text is still coming in and only that many characters count for the bubble's size.
    static func layout(message: DemoMessage, width: CGFloat, safeInsets: UIEdgeInsets, plainWallpaper: Bool = false,
                       sender: DemoPeer? = nil, showsAuthor: Bool = false, revealedCount: Int? = nil) -> Layout {
        let leading: CGFloat = sender != nil && !message.isOutgoing ? Metrics.groupBubbleInset : 0
        if message.dice != nil {
            return diceLayout(message: message, width: width, safeInsets: safeInsets, leading: leading)
        }
        if let voice = message.voice {
            return voiceLayout(message: message, voice: voice, width: width, safeInsets: safeInsets, leading: leading)
        }
        let images = message.photos.prefix(2).compactMap(Graphics.photo)
        if !images.isEmpty {
            return photoLayout(message: message, images: images, width: width, safeInsets: safeInsets,
                               inset: plainWallpaper ? 1 : Metrics.imageInset, leading: leading)
        }
        let insets = Metrics.textInsets
        let maxBubble = Metrics.maxBubbleWidth(for: width)
        let maxText = floor(maxBubble - Metrics.bubbleEdgeInset * 3 - Metrics.tailWidth - insets.left - insets.right - leading)
        let fullText = MessageTextView.measure(MessageTextView.attributedString(message.text, color: .black), maxWidth: maxText)
        // The bubble is sized for the characters that are shown (ChatMessageTextBubbleContentNode.swift:664-671,
        // `layoutForCharacterCount`); with none, or for an empty draft, it keeps a line's height.
        var text = (size: fullText.size, lastLineWidth: fullText.lastLineWidth)
        if let revealedCount, revealedCount < (message.text as NSString).length {
            text = MessageTextView.size(of: fullText, characterCount: revealedCount)
        }
        text.size.height = max(text.size.height, MessageTextView.lineHeight)

        let dateText = timeFormatter.string(from: message.date) as NSString
        let dateSize = dateText.size(withAttributes: [.font: Metrics.dateFont])
        let dateWidth = ceil(dateSize.width)
        let dateHeight = ceil(dateSize.height)
        // Status: 5pt gap, date, and for outgoing the 13pt check slot after a 5pt gap.
        let statusWidth = 5 + dateWidth + (message.isOutgoing ? 5 + Metrics.statusWidth : 0)

        var contentWidth = text.size.width
        var contentHeight = text.size.height
        // Reactions are laid out with the time, under the text (ChatMessageDateAndStatusNode.swift:184-208,
        // :1002-1062): rows of buttons from 1pt left of the text, 3pt below it; the time shares the last row,
        // bottom-aligned, if it fits beside it, otherwise it gets a line of its own.
        let reactions = message.isTypingDraft ? [] : sortedReactions(message)
        let showsPeers = reactions.reduce(0) { $0 + $1.peers.count } <= Metrics.reactionPeersLimit
        var reactionFrames: [CGRect] = []
        var reactionDateOffset: CGFloat?
        if !reactions.isEmpty {
            var x = -Metrics.reactionLeadingBleed, y: CGFloat = 0, packWidth: CGFloat = 0
            for reaction in reactions {
                let size = ReactionButtonView.size(for: reaction, showsPeers: showsPeers)
                if x + size.width > maxText, x > 0 {
                    x = -Metrics.reactionLeadingBleed
                    y += ReactionButtonView.height + Metrics.reactionSpacing
                }
                reactionFrames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
                packWidth = max(packWidth, x + size.width)
                x += size.width + Metrics.reactionSpacing
            }
            let lastRowWidth = x - Metrics.reactionSpacing
            let packHeight = y + ReactionButtonView.height
            let fits = lastRowWidth + statusWidth <= maxText
            contentWidth = max(contentWidth, fits ? max(lastRowWidth + statusWidth, packWidth) : max(statusWidth, packWidth))
            contentHeight += Metrics.reactionTopInset + packHeight + 1 + (fits ? 0 : dateHeight)
            reactionDateOffset = Metrics.reactionTopInset + packHeight + (fits ? -dateHeight : 3)
        } else if message.isTypingDraft {
            // A draft has no time and leaves no room for one (ChatMessageTextBubbleContentNode.swift:740, :752).
        } else if text.lastLineWidth + statusWidth <= maxText {
            contentWidth = max(contentWidth, text.lastLineWidth + statusWidth)
        } else {
            contentWidth = max(contentWidth, statusWidth)
            contentHeight += dateHeight
        }

        // The author's name heads the bubble: 7 below its top, and the text starts 5 above the name's bottom plus
        // its own top inset (ChatMessageBubbleItemNode.swift:3045-3046, :3249, :3388-3389).
        var headerHeight: CGFloat = 0
        var authorSize = CGSize.zero
        if showsAuthor, let sender, !message.isOutgoing {
            let nameWidth = ceil((sender.name as NSString).size(withAttributes: [.font: Metrics.authorFont]).width)
            authorSize = CGSize(width: min(maxText, nameWidth), height: ceil(Metrics.authorFont.lineHeight))
            headerHeight = Metrics.authorTop + authorSize.height - Metrics.authorBottomOverlap
            contentWidth = max(contentWidth, authorSize.width)
        }

        let bodyWidth = max(Metrics.minBubbleSize.width, contentWidth + insets.left + insets.right)
        let bodyHeight = max(Metrics.minBubbleSize.height, headerHeight + contentHeight + insets.top + insets.bottom)
        let bubbleWidth = bodyWidth + Metrics.tailWidth

        let bubbleX = message.isOutgoing
            ? width - safeInsets.right - Metrics.bubbleEdgeInset - bubbleWidth
            : safeInsets.left + Metrics.bubbleEdgeInset + leading
        let bubble = CGRect(x: bubbleX, y: 0, width: bubbleWidth, height: bodyHeight)
        let bodyX = message.isOutgoing ? 0 : Metrics.tailWidth

        // The text view always holds the whole text; what is not revealed yet is masked.
        let textFrame = CGRect(x: bodyX + insets.left, y: headerHeight + insets.top, width: fullText.size.width,
                               height: max(fullText.size.height, MessageTextView.lineHeight))
        let authorFrame = authorSize == .zero ? CGRect.zero
            : CGRect(x: bodyX + insets.left, y: Metrics.authorTop, width: authorSize.width, height: authorSize.height)
        // Status sits at the bottom-right of the body.
        let statusRight = bodyX + bodyWidth - insets.right + (message.isOutgoing ? 2 : 0)
        // With reactions the time's place comes from their rows (ChatMessageDateAndStatusNode.swift:1222).
        let statusTop = textFrame.minY + text.size.height
        let dateY = reactionDateOffset.map { statusTop + 1 - Metrics.pixel + $0 } ?? bodyHeight - insets.bottom - dateHeight + 1
        let reactionOrigin = CGPoint(x: textFrame.minX, y: statusTop + Metrics.reactionTopInset)
        let checkSlotX = statusRight - Metrics.statusWidth
        let dateX = message.isOutgoing ? checkSlotX - 5 - dateWidth : statusRight - dateWidth
        let checkSize = CGSize(width: Metrics.checkWidth, height: floor(Metrics.checkWidth * 9 / 11))
        let checkY = dateY + 3 - Metrics.pixel
        let readCheckX = checkSlotX + Metrics.statusWidth - Metrics.checkWidth
        return Layout(
            height: bodyHeight,
            bubble: bubble,
            text: textFrame,
            date: CGRect(x: dateX, y: dateY, width: dateWidth, height: dateHeight),
            check: CGRect(origin: CGPoint(x: readCheckX - Metrics.checkOffset, y: checkY), size: checkSize),
            secondCheck: CGRect(origin: CGPoint(x: readCheckX, y: checkY), size: checkSize),
            textMaxWidth: maxText,
            author: authorFrame,
            reactions: reactionFrames.map { $0.offsetBy(dx: reactionOrigin.x, dy: reactionOrigin.y) },
            reactionsShowPeers: showsPeers
        )
    }

    func apply(_ layout: Layout, width: CGFloat) {
        bubbleFrame = layout.bubble
        bubbleView.frame = layout.bubble
        backgroundView.frame = bubbleView.bounds
        photoHolder.frame = bubbleView.bounds
        // Now, not at the next layout pass: inside an animation block the bubble's image has to resize with it.
        backgroundView.layoutIfNeeded()
        authorLabel.frame = layout.author
        authorLabel.isHidden = layout.author.isEmpty
        applyReactions(layout)
        if message.dice != nil {
            diceView.frame = layout.photo
            diceLabel.frame = diceView.bounds
            statusPill.frame = layout.statusPill
            statusPill.layer.cornerRadius = layout.statusPill.height / 2
        } else if let voiceView {
            voiceView.frame = layout.voice
        } else if message.photo == nil {
            textView.setText(MessageTextView.attributedString(message.text, color: colors.text), maxWidth: layout.textMaxWidth)
            textView.frame = layout.text
        } else {
            layoutPhoto(layout.photo, tiles: layout.tiles, inset: layout.photoInset)
            statusPill.frame = layout.statusPill
            statusPill.layer.cornerRadius = layout.statusPill.height / 2
            if message.isGIF {
                let text = gifLabel.intrinsicContentSize
                // 6pt in from the photo's corner, 10pt next to an incoming tail (:3157-3162).
                let inset: CGFloat = !message.isOutgoing && (position == .single || position == .last) ? 10 : 6
                gifBadge.frame = CGRect(x: layout.photo.minX + inset, y: layout.photo.minY + 6, width: ceil(text.width) + 14, height: 18)
                gifBadge.layer.cornerRadius = 9
                gifLabel.frame = CGRect(x: 7, y: 2 + Metrics.pixel, width: ceil(text.width), height: ceil(text.height))
            }
        }
        dateLabel.frame = layout.date
        // A single sent check takes the read position; read shows both, offset by checkOffset.
        if message.status == .read {
            checkView.frame = layout.check
            secondCheckView.frame = layout.secondCheck
        } else {
            checkView.frame = layout.secondCheck
        }
    }

    /// The reaction buttons for the laid-out reactions. A new button springs up from nothing over 0.4 s and fades
    /// in over 0.2 s; one whose reaction is gone shrinks away in 0.2 s (ChatMessageDateAndStatusNode.swift:1092-1095,
    /// :1122-1126). Existing ones move and resize with whatever animates the layout.
    private func applyReactions(_ layout: Layout) {
        let reactions = message.isTypingDraft ? [] : Self.sortedReactions(message)
        let animated = animatesReactionChanges
        reactionsShowPeers = layout.reactionsShowPeers
        var buttons: [String: ReactionButtonView] = [:]
        // Reactions that have just been put: Telegram plays its burst over each (`ReactionEffect`).
        var fresh: [(emoji: String, peers: [DemoPeer], icon: CGRect)] = []
        for (reaction, frame) in zip(reactions, layout.reactions) {
            let fill = reaction.isChosen ? colors.chosenReactionFill : colors.reactionFill
            let foreground = reaction.isChosen ? colors.chosenReactionText : colors.reactionText
            let iconInBubble = CGRect(x: frame.minX + 11, y: frame.minY + 5, width: 20, height: 20)
            let before = Set(reactionButtons[reaction.emoji]?.reaction.peers ?? [])
            let added = reaction.peers.filter { !before.contains($0) }
            if animated, !added.isEmpty {
                fresh.append((reaction.emoji, layout.reactionsShowPeers ? added : [], iconInBubble))
            }
            if let button = reactionButtons[reaction.emoji] {
                button.update(reaction: reaction, showsPeers: layout.reactionsShowPeers, animated: animated)
                button.apply(fill: fill, foreground: foreground)
                button.bounds.size = frame.size
                button.center = CGPoint(x: frame.midX, y: frame.midY)
                buttons[reaction.emoji] = button
            } else {
                let button = ReactionButtonView(reaction: reaction, showsPeers: layout.reactionsShowPeers)
                button.apply(fill: fill, foreground: foreground)
                UIView.performWithoutAnimation {
                    button.bounds.size = frame.size
                    button.center = CGPoint(x: frame.midX, y: frame.midY)
                    bubbleView.addSubview(button)
                }
                if animated {
                    // The start is set outside whatever animation this layout runs in: inside it, "0.01" would
                    // itself be animated to, as a hundredfold blow-up relative to the final size.
                    UIView.performWithoutAnimation {
                        button.alpha = 0
                        button.transform = CGAffineTransform(scaleX: 0.01, y: 0.01)
                    }
                    UIView.animate(withDuration: 0.2) { button.alpha = 1 }
                    Motion.spring(0.4) { button.transform = .identity }
                }
                buttons[reaction.emoji] = button
            }
        }
        for (emoji, button) in reactionButtons where buttons[emoji] == nil {
            guard animated else { button.removeFromSuperview(); continue }
            UIView.animate(withDuration: 0.2, animations: {
                button.alpha = 0
                button.transform = CGAffineTransform(scaleX: 0.01, y: 0.01)
            }, completion: { _ in button.removeFromSuperview() })
        }
        reactionButtons = buttons
        if let container = superview {
            for item in fresh {
                // The bubble is already where it will be; the icon's place in it too.
                let origin = CGPoint(x: center.x - bounds.width / 2 + bubbleFrame.minX, y: center.y - bounds.height / 2 + bubbleFrame.minY)
                ReactionEffect.play(emoji: item.emoji, peers: item.peers, around: item.icon.offsetBy(dx: origin.x, dy: origin.y), in: container)
            }
        }
    }

    /// The members whose avatars the reaction buttons show.
    public var reactionPeersShown: [DemoPeer] {
        reactionsShowPeers ? reactionButtons.values.flatMap { $0.reaction.peers } : []
    }

    /// Moves the bubble (background included) without laying its content out again: for growing or shrinking it in
    /// an animation.
    public func setBubbleFrame(_ frame: CGRect) {
        bubbleFrame = frame
        bubbleView.frame = frame
        backgroundView.frame = bubbleView.bounds
        photoHolder.frame = bubbleView.bounds
        backgroundView.layoutIfNeeded()
    }

    /// Cuts a capsule (in `bubbleView`'s coordinates) out of the bubble, its photo included; see
    /// `CutoutView.setCutout`.
    public func setCutout(_ capsule: CGRect?, duration: TimeInterval? = nil) {
        backgroundView.setCutout(capsule, duration: duration)
        if message.photo != nil { photoHolder.setCutout(capsule, duration: duration) }
    }

    /// Two photos side by side or stacked, 1pt apart: the two-item cases of chatMessageBubbleMosaicLayout
    /// (MosaicLayout/Sources/ChatMessageBubbleMosaicLayout.swift).
    static func mosaic(maxSize: CGSize, sizes: [CGSize], spacing: CGFloat = 1) -> ([CGRect], CGSize) {
        let ratios = sizes.map { $0.height == 0 ? 1 : $0.width / $0.height }
        let proportions = ratios.map { $0 > 1.2 ? "w" : $0 < 0.8 ? "n" : "q" }.joined()
        let average = (1 + ratios.reduce(0, +)) / CGFloat(ratios.count)
        let maxRatio = maxSize.width / maxSize.height
        let frames: [CGRect]
        if proportions == "ww" && average > 1.4 * maxRatio && ratios[1] - ratios[0] < 0.2 {
            let width = maxSize.width
            let height = floor(min(width / ratios[0], min(width / ratios[1], (maxSize.height - spacing) / 2)))
            frames = [CGRect(x: 0, y: 0, width: width, height: height), CGRect(x: 0, y: height + spacing, width: width, height: height)]
        } else if proportions == "ww" || proportions == "qq" {
            let width = (maxSize.width - spacing) / 2
            let height = floor(min(width / ratios[0], min(width / ratios[1], maxSize.height)))
            frames = [CGRect(x: 0, y: 0, width: width, height: height), CGRect(x: width + spacing, y: 0, width: width, height: height)]
        } else {
            let available = maxSize.width - spacing
            let second = floor(min(0.5 * available, (available / ratios[0] / (1 / ratios[0] + 1 / ratios[1])).rounded()))
            let first = maxSize.width - second - spacing
            let height = floor(min(maxSize.height, min(first / ratios[0], second / ratios[1]).rounded()))
            frames = [CGRect(x: 0, y: 0, width: first, height: height), CGRect(x: first + spacing, y: 0, width: second, height: height)]
        }
        let union = frames.reduce(CGRect.null) { $0.union($1) }
        return (frames, union.size)
    }

    /// The photo's shape (ChatMessageBubbleContentCalclulateImageCorners.swift, mediaBubbleCornerImage): 15pt corners,
    /// 7pt where the bubble is merged with its neighbour, and next to the tail the photo follows the bubble's own
    /// outline, 2pt inside it, into the tail.
    private func layoutPhoto(_ image: CGRect, tiles: [CGRect], inset: CGFloat) {
        let incoming = !message.isOutgoing
        let hasTail = position == .single || position == .last
        // With a tail the photo also covers the tail column.
        var frame = image
        if hasTail {
            frame.size.width += Metrics.tailWidth
            if incoming { frame.origin.x -= Metrics.tailWidth }
        }
        photoView.frame = frame
        photoMask.frame = photoView.bounds
        let body = image.offsetBy(dx: -frame.minX, dy: -frame.minY)
        // Tiles on the album's outer edge reach past it (into the tail column); the mask cuts them to shape. The 1pt
        // gaps between tiles show the bubble.
        for (tile, rect) in zip(photoTiles, tiles) {
            var r = rect.offsetBy(dx: body.minX, dy: body.minY)
            if rect.minX <= 0 { r.size.width += r.minX; r.origin.x = 0 }
            if rect.maxX >= image.width { r.size.width = frame.width - r.minX }
            tile.frame = r
        }

        let normal = Metrics.imageCornerRadius, merged: CGFloat = 7
        let top = position == .single || position == .first ? normal : merged
        let bottom = position == .first || position == .middle ? merged : normal
        // The sender's side merges; the far side keeps full corners.
        let radii = incoming ? (tl: top, tr: normal, br: normal, bl: bottom) : (tl: normal, tr: top, br: bottom, bl: normal)
        let path = UIBezierPath()
        path.move(to: CGPoint(x: body.minX + radii.tl, y: body.minY))
        path.addLine(to: CGPoint(x: body.maxX - radii.tr, y: body.minY))
        path.addArc(withCenter: CGPoint(x: body.maxX - radii.tr, y: body.minY + radii.tr), radius: radii.tr, startAngle: -.pi / 2, endAngle: 0, clockwise: true)
        path.addLine(to: CGPoint(x: body.maxX, y: body.maxY - radii.br))
        path.addArc(withCenter: CGPoint(x: body.maxX - radii.br, y: body.maxY - radii.br), radius: radii.br, startAngle: 0, endAngle: .pi / 2, clockwise: true)
        path.addLine(to: CGPoint(x: body.minX + radii.bl, y: body.maxY))
        path.addArc(withCenter: CGPoint(x: body.minX + radii.bl, y: body.maxY - radii.bl), radius: radii.bl, startAngle: .pi / 2, endAngle: .pi, clockwise: true)
        path.addLine(to: CGPoint(x: body.minX, y: body.minY + radii.tl))
        path.addArc(withCenter: CGPoint(x: body.minX + radii.tl, y: body.minY + radii.tl), radius: radii.tl, startAngle: .pi, endAngle: -.pi / 2, clockwise: true)
        path.close()
        photoMaskShape.path = path.cgPath

        // The tail corner: the bubble's own form, 2pt smaller, shown only around that corner.
        photoMaskTailClip.isHidden = !hasTail
        guard hasTail else { return }
        let corner: CGFloat = 20
        photoMaskTailClip.frame = CGRect(x: incoming ? 0 : photoView.bounds.width - corner - Metrics.tailWidth, y: photoView.bounds.height - corner,
                                         width: corner + Metrics.tailWidth, height: corner)
        photoMaskTail.image = Graphics.bubbleImage(incoming: incoming, position: position, layer: .form)
        // The bubble image has a 2pt margin around the form: at the bubble's own bounds the form sits 2pt inside it.
        let margin = Graphics.bubbleImageMargin - inset
        let bubble = bubbleView.bounds.insetBy(dx: -margin, dy: -margin).offsetBy(dx: -frame.minX, dy: -frame.minY)
        photoMaskTail.frame = bubble.offsetBy(dx: -photoMaskTailClip.frame.minX, dy: -photoMaskTailClip.frame.minY)
    }

    /// Keeps a screen-space gradient fill (Night outgoing) fixed to the screen while scrolling.
    func updateScreenGradient() {
        guard let window else { return }
        backgroundView.setGradientViewport(backgroundView.convert(window.bounds, from: window))
    }
}
