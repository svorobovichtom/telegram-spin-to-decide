import UIKit
import Lottie

/// The burst Telegram plays over a reaction's icon when the reaction appears on a message you are looking at
/// (`StandaloneReactionAnimation.animateReactionSelection`, ReactionSelectionNode/Sources/ReactionContextNode.swift:
/// 3419-3700).
///
/// This is the path of a reaction with no effect file of its own (a custom emoji), made of the "generic" effects
/// that ship inside Telegram (submodules/TelegramUI/Resources/Animations, copied to Resources/Animations here):
/// - confetti, `generic_reaction_small_effect.json`, in a square three times the icon (:3515, :3581-3604);
/// - copies of the reaction flying out, `generic_reaction_inline_pattern.json`, in a square 20pt wider on every
///   side, mirrored on an incoming message (:3610-3656);
/// - in a group where it is known who reacted, their avatars flying out with it, `effectavatar.json`, over the
///   confetti (:3663-3697).
///
/// The standard reactions (the thumbs up, the fire…) have their own effect and an animated icon. Telegram downloads
/// those from the server (messages.getAvailableReactions); they are not in its sources, so here every reaction takes
/// the generic path and its icon is the system emoji.
@MainActor
public enum ReactionEffect {
    private static var cache: [String: Lottie.Animation] = [:]

    private static func animation(_ name: String) -> Lottie.Animation? {
        if let cached = cache[name] { return cached }
        guard let url = Bundle.module.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let animation = try? Lottie.Animation.from(data: data) else { return nil }
        cache[name] = animation
        return animation
    }

    private static func view(_ name: String) -> AnimationView? {
        guard let animation = animation(name) else { return nil }
        let view = AnimationView(animation: animation, configuration: LottieConfiguration(renderingEngine: .mainThread, decodingStrategy: .codable))
        view.animationSpeed = 1
        view.backgroundColor = nil
        view.isOpaque = false
        view.isUserInteractionEnabled = false
        return view
    }

    private static func image(of emoji: String) -> CGImage? {
        let side: CGFloat = 96
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
            let text = emoji as NSString
            let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: side * 0.8)]
            let size = text.size(withAttributes: attributes)
            text.draw(at: CGPoint(x: (side - size.width) / 2, y: (side - size.height) / 2), withAttributes: attributes)
        }.cgImage
    }

    /// Plays the effect over `icon` (the reaction's 20pt icon, in `container`'s coordinates). `peers`: who has just
    /// reacted, when their avatars are shown.
    public static func play(emoji: String, peers: [DemoPeer], around icon: CGRect, in container: UIView) {
        // A reaction usually arrives inside the animation that makes room for its button. The effect must not take
        // part in it: its views would fly in from the container's corner instead of appearing over the icon.
        UIView.performWithoutAnimation {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            place(emoji: emoji, peers: peers, around: icon, in: container)
            CATransaction.commit()
        }
    }

    private static func place(emoji: String, peers: [DemoPeer], around icon: CGRect, in container: UIView) {
        let effectFrame = icon.insetBy(dx: -icon.width, dy: -icon.height)
        let incoming = icon.midX < container.bounds.width / 2
        let picture = image(of: emoji)

        if let confetti = view("generic_reaction_small_effect") {
            confetti.frame = effectFrame
            container.addSubview(confetti)
            confetti.play { [weak confetti] _ in confetti?.removeFromSuperview() }

            if !peers.isEmpty, let avatars = view("effectavatar") {
                // Up to three avatars, each on one of the effect's three paths, in a random order (:3672).
                for (index, slot) in [1, 2, 3].shuffled().enumerated() where index < peers.count {
                    let holder = UIView(frame: CGRect(x: -100, y: -100, width: 200, height: 200))
                    let avatar = AvatarView(peer: peers[index])
                    avatar.bounds = CGRect(x: 0, y: 0, width: 40, height: 40)
                    avatar.center = CGPoint(x: 100, y: 100)
                    avatar.transform = CGAffineTransform(scaleX: 5, y: 5)
                    holder.addSubview(avatar)
                    let subview = AnimationSubview()
                    subview.addSubview(holder)
                    avatars.addSubview(subview, forLayerAt: AnimationKeypath(keypath: "Avatar \(slot).Ellipse 1"))
                }
                for slot in 1 ... 3 {
                    avatars.setValueProvider(ColorValueProvider(UIColor.clear.lottieColorValue),
                                             keypath: AnimationKeypath(keypath: "Avatar \(slot).Ellipse 1.Fill 1.Color"))
                }
                avatars.frame = confetti.bounds
                confetti.addSubview(avatars)
                avatars.play()
            }
        }

        if let pattern = view("generic_reaction_inline_pattern") {
            if incoming { pattern.layer.transform = CATransform3DMakeScale(-1, 1, 1) }
            pattern.frame = effectFrame.insetBy(dx: -20, dy: -20)
            container.addSubview(pattern)
            pattern.layoutIfNeeded()
            pattern.forceDisplayUpdate()
            for slot in 1 ... 7 {
                for layer in pattern.allLayers(forKeypath: AnimationKeypath(keypath: "placeholder_\(slot)")) {
                    layer.sublayers?.forEach { $0.isHidden = true }
                    let copy = CALayer()
                    copy.contents = picture
                    copy.frame = CGRect(x: 0, y: 0, width: 500, height: 500)
                    layer.addSublayer(copy)
                }
            }
            pattern.play { [weak pattern] _ in pattern?.removeFromSuperview() }
        }
    }
}
