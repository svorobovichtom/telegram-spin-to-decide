import UIKit

/// A reaction under a message's text: the emoji and either the avatars of those who put it or their number.
/// Source: submodules/Components/ReactionButtonListComponent/Sources/ReactionButtonListComponent.swift —
/// 30pt capsule, 11pt side insets, a 20 × 20 icon at (11, 5), the number in medium 11 at x 36 (:827-832, :866, :574,
/// :755); with avatars the button is 68 / 82 / 94pt wide for one / two / three (:874-880), the avatars are 24pt,
/// 14pt apart, at x 35 (:1316-1321), the first leftmost and on top with a 1.5pt ring cut into the next
/// (AnimatedAvatarSetNode.swift:391, :452).
/// Telegram draws the reaction's own sticker in the icon box; here it is the system emoji.
public final class ReactionButtonView: UIView {
    public static let height: CGFloat = 30
    private static let sideInset: CGFloat = 11
    private static let iconSize: CGFloat = 20
    private static let counterFont = UIFont.systemFont(ofSize: 11, weight: .medium)
    private static let avatarSize: CGFloat = 24
    private static let avatarStep: CGFloat = 14

    public private(set) var reaction: DemoReaction
    public private(set) var showsPeers: Bool
    /// The avatars shown, leftmost first.
    public private(set) var avatars: [(peer: DemoPeer, view: UIView)] = []

    private let emojiLabel = UILabel()
    private let counterLabel = UILabel()

    public init(reaction: DemoReaction, showsPeers: Bool) {
        self.reaction = reaction
        self.showsPeers = showsPeers
        super.init(frame: CGRect(origin: .zero, size: Self.size(for: reaction, showsPeers: showsPeers)))
        isUserInteractionEnabled = false
        layer.cornerRadius = Self.height / 2
        emojiLabel.font = .systemFont(ofSize: 17)
        emojiLabel.textAlignment = .center
        emojiLabel.frame = CGRect(x: Self.sideInset - 2, y: 4, width: Self.iconSize + 4, height: Self.iconSize + 2)
        addSubview(emojiLabel)
        counterLabel.font = Self.counterFont
        addSubview(counterLabel)
        rebuild(animated: false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The widest digit, as the number's last character is measured (ReactionButtonListComponent.swift:719-727).
    private static let maxDigitWidth: CGFloat = (0 ... 9).map {
        ceil(("\($0)" as NSString).size(withAttributes: [.font: counterFont]).width)
    }.max() ?? 7

    public static func size(for reaction: DemoReaction, showsPeers: Bool) -> CGSize {
        let base = iconSize + 2 * sideInset
        let count = reaction.peers.count
        if showsPeers, count > 0 {
            return CGSize(width: base + 4 + avatarSize + CGFloat(count - 1) * 12 - (count == 1 ? 2 : 0), height: height)
        }
        let text = "\(count)"
        let leading = ceil((String(text.dropLast()) as NSString).size(withAttributes: [.font: counterFont]).width)
        return CGSize(width: base + 2 + leading + maxDigitWidth, height: height)
    }

    func apply(fill: UIColor, foreground: UIColor) {
        backgroundColor = fill
        counterLabel.textColor = foreground
    }

    /// Shows another state of the same reaction. `animated`: an avatar that is new comes in as
    /// AnimatedAvatarSetNode adds one (fades in over 0.2 s, springs up from a tenth of its size over 0.5 s,
    /// :447-449); one that left goes in 0.2 s (:467-470).
    func update(reaction: DemoReaction, showsPeers: Bool, animated: Bool) {
        self.reaction = reaction
        self.showsPeers = showsPeers
        rebuild(animated: animated)
    }

    /// The reaction's 20pt icon, in this view's coordinates.
    public var iconFrame: CGRect {
        CGRect(x: Self.sideInset, y: (Self.height - Self.iconSize) / 2, width: Self.iconSize, height: Self.iconSize)
    }

    public func avatarView(for peer: DemoPeer) -> UIView? {
        avatars.first { $0.peer == peer }?.view
    }

    private func rebuild(animated: Bool) {
        emojiLabel.text = reaction.emoji
        counterLabel.isHidden = showsPeers
        counterLabel.text = "\(reaction.peers.count)"
        let counterSize = counterLabel.intrinsicContentSize
        counterLabel.frame = CGRect(x: 36, y: floor((Self.height - counterSize.height) / 2 * 3) / 3,
                                    width: ceil(counterSize.width) + 2, height: counterSize.height)

        let peers = showsPeers ? reaction.peers : []
        var kept: [(peer: DemoPeer, view: UIView)] = []
        for old in avatars where !peers.contains(old.peer) {
            guard animated else { old.view.removeFromSuperview(); continue }
            UIView.animate(withDuration: 0.2, animations: {
                old.view.alpha = 0
                old.view.transform = CGAffineTransform(scaleX: 0.1, y: 0.1)
            }, completion: { _ in old.view.removeFromSuperview() })
        }
        for (index, peer) in peers.enumerated() {
            let frame = CGRect(x: 35 + CGFloat(index) * Self.avatarStep, y: (Self.height - Self.avatarSize) / 2,
                               width: Self.avatarSize, height: Self.avatarSize)
            if let existing = avatars.first(where: { $0.peer == peer }) {
                (existing.view as? SetAvatarView)?.setCut(index > 0, animated: animated)
                if animated {
                    UIView.animate(withDuration: 0.2, delay: 0, options: .curveEaseInOut) { existing.view.center = CGPoint(x: frame.midX, y: frame.midY) }
                } else {
                    existing.view.center = CGPoint(x: frame.midX, y: frame.midY)
                }
                kept.append(existing)
            } else {
                let view = SetAvatarView(peer: peer, size: Self.avatarSize, step: Self.avatarStep)
                UIView.performWithoutAnimation {
                    view.center = CGPoint(x: frame.midX, y: frame.midY)
                    view.setCut(index > 0, animated: false)
                    addSubview(view)
                }
                if animated {
                    UIView.performWithoutAnimation {
                        view.alpha = 0
                        view.transform = CGAffineTransform(scaleX: 0.1, y: 0.1)
                    }
                    UIView.animate(withDuration: 0.2) { view.alpha = 1 }
                    UIView.animate(springDuration: 0.5, bounce: 0.3) { view.transform = .identity }
                }
                kept.append((peer, view))
            }
        }
        avatars = kept
        // The first avatar lies over the next.
        for item in kept.reversed() { bringSubviewToFront(item.view) }
    }
}

/// One avatar of a set of overlapping ones: whole if it is the first, otherwise with a ring cut out where the avatar
/// before it lies over it (AnimatedAvatarSetNode.swift:389-391: the hole is the previous avatar grown by 1.5pt).
public final class SetAvatarView: UIView {
    private let avatar: AvatarView
    private let cutout = CAShapeLayer()
    private let step: CGFloat
    public private(set) var isCut = false

    public init(peer: DemoPeer, size: CGFloat, step: CGFloat) {
        avatar = AvatarView(peer: peer)
        self.step = step
        super.init(frame: CGRect(x: 0, y: 0, width: size, height: size))
        isUserInteractionEnabled = false
        avatar.frame = bounds
        addSubview(avatar)
        cutout.fillRule = .evenOdd
        cutout.path = path(cut: false)
        layer.mask = cutout
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func path(cut: Bool) -> CGPath {
        let path = UIBezierPath(rect: bounds.insetBy(dx: -4, dy: -4))
        let radius = cut ? bounds.width / 2 + 1.5 : 0.01
        path.append(UIBezierPath(ovalIn: CGRect(x: bounds.midX - step - radius, y: bounds.midY - radius, width: radius * 2, height: radius * 2)))
        return path.cgPath
    }

    public func setCut(_ cut: Bool, animated: Bool) {
        guard cut != isCut else { return }
        isCut = cut
        let new = path(cut: cut)
        if animated {
            let animation = CABasicAnimation(keyPath: "path")
            animation.fromValue = cutout.presentation()?.path ?? cutout.path
            animation.toValue = new
            animation.duration = 0.2
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            cutout.add(animation, forKey: "path")
        }
        cutout.path = new
    }
}
