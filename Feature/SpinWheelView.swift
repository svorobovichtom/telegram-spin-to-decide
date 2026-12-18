import UIKit
import TelegramShell

/// How one wheel spins. Everything comes from the message (its id as the seed, the server's value as the winner),
/// so every member's phone plays the same spin, the same near miss and the same stop, as every phone shows the same
/// roll of Telegram's dice.
struct SpinPath: Equatable {
    /// Where the wheel stands before it is spun, in radians.
    var start: CGFloat
    /// The spin itself, after the wind-up.
    var duration: TimeInterval
    /// Full turns before it stops.
    var turns: Int
    /// Where the pointer stops inside the winner's wedge, as a fraction of the wedge from its middle (-0.5...0.5).
    /// Near ±0.45 is a near miss: it stops a hair from the neighbour.
    var landing: CGFloat

    init(seed: UInt64) {
        var random = SplitMix64(seed: seed)
        start = CGFloat(random.unit()) * 2 * .pi
        duration = 4.1 + random.unit() * 0.5
        turns = 4 + Int(random.unit() * 2)
        let nearMiss = random.unit() < 0.5
        let side: CGFloat = random.unit() < 0.5 ? -1 : 1
        landing = nearMiss ? side * CGFloat(0.41 + random.unit() * 0.05) : CGFloat(random.unit() - 0.5) * 0.5
    }

    /// The seed of a message: its id.
    static func seed(_ id: UUID) -> UInt64 {
        withUnsafeBytes(of: id.uuid) { $0.load(as: UInt64.self) }
    }
}

/// A small deterministic generator, so a seed always gives the same path.
struct SplitMix64 {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
}

/// The wheel of a group's members, drawn in the square a dice animation plays in (180pt, `MessageView.diceView`).
/// Each member gets a wedge in the colors of their avatar's gradient, with their avatar on it; a pointer at the top
/// ticks over the pegs between wedges.
///
/// `play` runs the whole thing: the wedges fan out from the hub (only for a message that was just sent), a short
/// wind-up back, the spin with a motion blur, a long slowdown, a rock back as the pointer catches a peg, and the
/// reveal: the others dim, the winner's wedge steps out, their avatar flies to the hub and their name comes up under
/// it. Without `play` the wheel shows how it ended, as a dice that has already rolled shows its value.
@MainActor
final class SpinWheelView: UIView {
    let members: [DemoPeer]
    /// Index into `members`.
    let winner: Int
    let path: SpinPath
    /// A peg went past the pointer (for a haptic tick).
    var onTick: (() -> Void)?
    /// The winner is known: the moment for the haptic and the confetti.
    var onReveal: (() -> Void)?
    /// Whether the wheel is in the middle of its spin.
    private(set) var isPlaying = false

    private enum Phase { case assemble, windup, spin, settle, done }

    /// Holds the wheel (hidden until it fans out).
    private let blurView = UIView()
    /// The motion blur: the wheel smeared along its turn, three amounts of it, drawn once per spin (`prepareBlur`)
    /// and turning with the wheel on top of it. While it spins they cross-fade by speed, so at full speed the wedges
    /// run into rings of colour and come back apart as it slows; no copies to count, as a camera would see it.
    private var blurLayers: [CALayer] = []
    /// The arc, in radians, each blur layer smears the wheel over.
    private static let blurArcs: [CGFloat] = [0.12, 0.35, 0.9]
    /// Everything that turns: wedges, separators, pegs, avatars.
    private let wheelView = UIView()
    private var wedges: [CAGradientLayer] = []
    private var wedgeMasks: [CAShapeLayer] = []
    private var dims: [CAShapeLayer] = []
    private var avatars: [AvatarView] = []
    /// Each avatar's seat on the wheel. It turns with the wheel but against it too, so the faces stay upright as they
    /// go round, as a Ferris wheel's gondolas do (🎡); the avatar inside is free for its own scale and offset.
    private var seats: [UIView] = []
    private let separators = CAShapeLayer()
    /// The rim: a gold ring drawn once into an image (a conic sheen and dark edges, as an emoji draws metal), so it
    /// goes into the blur snapshot as it is.
    private let rim = CALayer()
    /// Marquee bulbs on the rim, between wedges: the pointer ticks over them.
    private let pegs = CAShapeLayer()
    /// Depth: the wedges darken towards the rim, as if the ring stood above them.
    private let innerShade = CAGradientLayer()
    private let hub = CAShapeLayer()
    private let hubShine = CAGradientLayer()
    /// A glossy highlight over the upper part of the wheel that does not turn with it, as on a glass emoji.
    private let gloss = CAGradientLayer()
    private let glossMask = CAShapeLayer()
    private let shadowLayer = CAShapeLayer()
    private let pointer = CAShapeLayer()
    private let bolt = CAShapeLayer()
    private let boltShine = CAShapeLayer()
    private let pointerRidge = CAShapeLayer()
    /// The winner's avatar on its way to the hub, outside the turning wheel.
    private let hero = AvatarView()
    private let heroRing = UIView()
    private let namePill = UIView()
    private let nameLabel = UILabel()
    /// The 🎡 that was sent: it flies out of the input field as Telegram's interactive emoji do, then turns into
    /// the wheel (`play(assemble: true)`).
    private let emojiLabel = UILabel()

    private var angle: CGFloat = 0
    private var pointerAngle: CGFloat = 0
    private var pointerVelocity: CGFloat = 0
    private var link: CADisplayLink?
    private var phase: Phase = .done
    private var phaseStart: CFTimeInterval = 0
    private var lastFrame: CFTimeInterval = 0
    private var spinFrom: CGFloat = 0
    private var spinTo: CGFloat = 0
    private var lastTick: CFTimeInterval = 0
    private var builtSize: CGSize = .zero
    private var isDark = false

    // Geometry for the 180pt square; everything scales with the view.
    private var unit: CGFloat { bounds.width / 180 }
    private var center0: CGPoint { CGPoint(x: bounds.midX, y: bounds.midY) }
    private var wedgeRadius: CGFloat { 80 * unit }
    private var rimRadius: CGFloat { 84 * unit }
    private var rimWidth: CGFloat { 8 * unit }
    private var avatarRadius: CGFloat { 53 * unit }
    private var avatarSize: CGFloat { 30 * unit }
    private var heroSize: CGFloat { 64 * unit }
    private var step: CGFloat { 2 * .pi / CGFloat(members.count) }

    init(members: [DemoPeer], winner: Int, path: SpinPath) {
        self.members = members
        self.winner = min(max(0, winner), members.count - 1)
        self.path = path
        super.init(frame: CGRect(x: 0, y: 0, width: 180, height: 180))
        isUserInteractionEnabled = true
        layer.addSublayer(shadowLayer)
        addSubview(blurView)
        blurView.addSubview(wheelView)
        for member in members {
            let wedge = CAGradientLayer()
            wedge.type = .radial
            wedge.startPoint = CGPoint(x: 0.5, y: 0.5)
            wedge.endPoint = CGPoint(x: 1, y: 1)
            let colors = AvatarView.gradientColors[abs(member.colorIndex) % AvatarView.gradientColors.count]
            // Lighter at the hub, the avatar's deeper color at the rim.
            wedge.colors = [colors[1].cgColor, colors[0].cgColor]
            let mask = CAShapeLayer()
            wedge.mask = mask
            wheelView.layer.addSublayer(wedge)
            wedges.append(wedge)
            wedgeMasks.append(mask)
            let dim = CAShapeLayer()
            dim.opacity = 0
            wheelView.layer.addSublayer(dim)
            dims.append(dim)
        }
        innerShade.type = .radial
        innerShade.startPoint = CGPoint(x: 0.5, y: 0.5)
        innerShade.endPoint = CGPoint(x: 1, y: 1)
        wheelView.layer.addSublayer(innerShade)
        wheelView.layer.addSublayer(separators)
        wheelView.layer.addSublayer(rim)
        wheelView.layer.addSublayer(pegs)
        for member in members {
            let avatar = AvatarView(peer: member)
            avatar.layer.borderColor = UIColor.white.withAlphaComponent(0.9).cgColor
            let seat = UIView()
            seat.addSubview(avatar)
            wheelView.addSubview(seat)
            seats.append(seat)
            avatars.append(avatar)
        }
        for _ in Self.blurArcs {
            let blur = CALayer()
            blur.opacity = 0
            wheelView.layer.addSublayer(blur)
            blurLayers.append(blur)
        }
        gloss.mask = glossMask
        layer.addSublayer(gloss)
        layer.addSublayer(hub)
        hubShine.type = .radial
        hub.addSublayer(hubShine)
        heroRing.backgroundColor = .white
        heroRing.isHidden = true
        addSubview(heroRing)
        hero.peer = members[self.winner]
        hero.isHidden = true
        addSubview(hero)
        namePill.backgroundColor = UIColor(white: 0, alpha: 0.45)
        namePill.alpha = 0
        nameLabel.textColor = .white
        nameLabel.textAlignment = .center
        nameLabel.text = Self.firstName(members[self.winner])
        namePill.addSubview(nameLabel)
        addSubview(namePill)
        emojiLabel.text = "🎡"
        emojiLabel.textAlignment = .center
        emojiLabel.isHidden = true
        addSubview(emojiLabel)
        layer.addSublayer(pointer)
        pointer.addSublayer(pointerRidge)
        pointer.addSublayer(bolt)
        pointer.addSublayer(boltShine)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _: UITraitCollection) in self.applyColors() }
    }

    required init?(coder: NSCoder) { fatalError() }

    private static func firstName(_ peer: DemoPeer) -> String {
        String(peer.name.split(separator: " ").first ?? Substring(peer.name))
    }

    // MARK: Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != builtSize, bounds.width > 0 else { return }
        builtSize = bounds.size
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let c = center0
        blurView.frame = bounds
        wheelView.bounds = bounds
        for blur in blurLayers { blur.frame = bounds }
        wheelView.center = c
        let separatorPath = UIBezierPath()
        let pegPath = UIBezierPath()
        for i in 0 ..< members.count {
            let a0 = CGFloat(i) * step, a1 = a0 + step
            let wedgePath = UIBezierPath()
            wedgePath.move(to: c)
            wedgePath.addArc(withCenter: c, radius: wedgeRadius + 1, startAngle: a0, endAngle: a1, clockwise: true)
            wedgePath.close()
            wedges[i].frame = bounds
            wedgeMasks[i].path = wedgePath.cgPath
            dims[i].frame = bounds
            dims[i].path = wedgePath.cgPath
            separatorPath.move(to: c)
            separatorPath.addLine(to: point(a0, wedgeRadius))
            let peg = point(a0, rimRadius)
            pegPath.append(UIBezierPath(arcCenter: peg, radius: 2.4 * unit, startAngle: 0, endAngle: 2 * .pi, clockwise: true))
            let mid = a0 + step / 2
            let avatar = avatars[i]
            seats[i].bounds = CGRect(x: 0, y: 0, width: avatarSize, height: avatarSize)
            seats[i].center = point(mid, avatarRadius)
            avatar.bounds = seats[i].bounds
            avatar.center = CGPoint(x: avatarSize / 2, y: avatarSize / 2)
            avatar.layer.borderWidth = 2 * unit
            avatar.layoutIfNeeded()
        }
        separators.path = separatorPath.cgPath
        separators.lineWidth = 1.5 * unit
        separators.fillColor = nil
        rim.frame = bounds
        rim.contents = rimImage().cgImage
        rim.contentsScale = traitCollection.displayScale
        pegs.path = pegPath.cgPath
        pegs.shadowPath = pegPath.cgPath
        pegs.shadowOffset = .zero
        pegs.shadowRadius = 2 * unit
        pegs.shadowOpacity = 0.9
        let shadeSide = wedgeRadius * 2
        innerShade.frame = CGRect(x: c.x - wedgeRadius, y: c.y - wedgeRadius, width: shadeSide, height: shadeSide)
        innerShade.locations = [0, 0.78, 1]
        // A radial gradient fills its whole square with the last colour: round it off.
        innerShade.cornerRadius = wedgeRadius
        innerShade.masksToBounds = true
        // The gloss: white fading down over an ellipse that covers the upper part of the disc.
        let glossRadius = rimRadius + rimWidth / 2
        gloss.frame = CGRect(x: c.x - glossRadius, y: c.y - glossRadius, width: glossRadius * 2, height: glossRadius * 2)
        gloss.startPoint = CGPoint(x: 0.3, y: 0)
        gloss.endPoint = CGPoint(x: 0.5, y: 0.62)
        glossMask.path = UIBezierPath(ovalIn: CGRect(x: glossRadius * 0.16, y: glossRadius * 0.06,
                                                     width: glossRadius * 1.68, height: glossRadius * 1.1)).cgPath
        shadowLayer.path = UIBezierPath(arcCenter: c, radius: rimRadius + rimWidth / 2, startAngle: 0, endAngle: 2 * .pi, clockwise: true).cgPath
        shadowLayer.shadowPath = shadowLayer.path
        shadowLayer.shadowOpacity = 0.28
        shadowLayer.shadowRadius = 8 * unit
        shadowLayer.shadowOffset = CGSize(width: 0, height: 3 * unit)
        // The hub: a gold dome, lit from the upper left.
        let hubRadius = 12 * unit
        hub.path = UIBezierPath(arcCenter: c, radius: hubRadius, startAngle: 0, endAngle: 2 * .pi, clockwise: true).cgPath
        hub.lineWidth = 1 * unit
        hubShine.frame = CGRect(x: c.x - hubRadius, y: c.y - hubRadius, width: hubRadius * 2, height: hubRadius * 2)
        hubShine.cornerRadius = hubRadius
        hubShine.masksToBounds = true
        hubShine.startPoint = CGPoint(x: 0.36, y: 0.3)
        hubShine.endPoint = CGPoint(x: 0.95, y: 0.95)
        hub.shadowOpacity = 0.25
        hub.shadowRadius = 3 * unit
        hub.shadowOffset = CGSize(width: 0, height: 1 * unit)
        // The pointer: a wheel of fortune's flapper, a short ▼ with a flat top and a rounded tip, hung on a bolt above
        // the rim; its tip reaches over the wedges, where the pegs catch it.
        let w = 20 * unit, length = 25 * unit, r = 3 * unit, tipR = 2.5 * unit
        let flapper = UIBezierPath()
        flapper.move(to: CGPoint(x: r, y: 0))
        flapper.addLine(to: CGPoint(x: w - r, y: 0))
        flapper.addQuadCurve(to: CGPoint(x: w - 0.4 * unit, y: r * 1.1), controlPoint: CGPoint(x: w, y: 0))
        flapper.addLine(to: CGPoint(x: w / 2 + tipR * 0.9, y: length - tipR * 1.2))
        flapper.addQuadCurve(to: CGPoint(x: w / 2 - tipR * 0.9, y: length - tipR * 1.2), controlPoint: CGPoint(x: w / 2, y: length + tipR * 0.6))
        flapper.addLine(to: CGPoint(x: 0.4 * unit, y: r * 1.1))
        flapper.addQuadCurve(to: CGPoint(x: r, y: 0), controlPoint: CGPoint(x: 0, y: 0))
        flapper.close()
        let boltCenter = CGPoint(x: w / 2, y: 6.5 * unit)
        pointer.bounds = CGRect(x: 0, y: 0, width: w, height: length)
        pointer.path = flapper.cgPath
        pointer.anchorPoint = CGPoint(x: 0.5, y: boltCenter.y / length)
        pointer.position = CGPoint(x: c.x, y: c.y - rimRadius - rimWidth / 2 - 6 * unit + boltCenter.y)
        pointer.lineWidth = 1.2 * unit
        pointer.lineJoin = .round
        pointer.shadowOpacity = 0.3
        pointer.shadowRadius = 2.5 * unit
        pointer.shadowOffset = CGSize(width: 0, height: 1.5 * unit)
        bolt.path = UIBezierPath(arcCenter: boltCenter, radius: 3 * unit, startAngle: 0, endAngle: 2 * .pi, clockwise: true).cgPath
        boltShine.path = UIBezierPath(arcCenter: CGPoint(x: boltCenter.x - 0.8 * unit, y: boltCenter.y - 0.8 * unit),
                                      radius: 1 * unit, startAngle: 0, endAngle: 2 * .pi, clockwise: true).cgPath
        // A faint edge down the middle, so it reads as a folded blade and not a flat sticker.
        let ridge = UIBezierPath()
        ridge.move(to: CGPoint(x: w / 2, y: boltCenter.y + 4 * unit))
        ridge.addLine(to: CGPoint(x: w / 2, y: length - 4 * unit))
        pointerRidge.path = ridge.cgPath
        pointerRidge.lineWidth = 1 * unit
        pointerRidge.lineCap = .round
        nameLabel.font = .systemFont(ofSize: 13 * unit, weight: .semibold)
        // As big as the wheel it becomes: the glyph is about as wide as its point size.
        emojiLabel.font = .systemFont(ofSize: 150 * unit)
        emojiLabel.bounds = bounds.insetBy(dx: -20 * unit, dy: -20 * unit)
        emojiLabel.center = c
        CATransaction.commit()
        applyColors()
        if !isPlaying { showResult() }
    }

    /// The gold ring: a conic gradient of light and dark bands, as polished metal catches the light, with a dark
    /// line on both edges.
    private func rimImage() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = traitCollection.displayScale
        let c = center0
        let outer = rimRadius + rimWidth / 2, inner = rimRadius - rimWidth / 2
        return UIGraphicsImageRenderer(size: bounds.size, format: format).image { context in
            let cg = context.cgContext
            let ring = UIBezierPath(arcCenter: c, radius: outer, startAngle: 0, endAngle: 2 * .pi, clockwise: true)
            ring.append(UIBezierPath(arcCenter: c, radius: inner, startAngle: 0, endAngle: 2 * .pi, clockwise: false))
            cg.saveGState()
            ring.addClip()
            let stops: [(CGFloat, UInt32)] = [(0, 0xF6C24A), (0.1, 0xFFF0B0), (0.22, 0xE39E1F), (0.38, 0xFFD668), (0.5, 0xFFF3C4),
                                               (0.62, 0xDB931A), (0.78, 0xFFDB75), (0.9, 0xFFF0B0), (1, 0xF6C24A)]
            // A conic gradient, one degree at a time.
            func color(at t: CGFloat) -> UIColor {
                let upper = stops.firstIndex { $0.0 >= t } ?? stops.count - 1
                let lower = max(0, upper - 1)
                let (t0, c0) = stops[lower], (t1, c1) = stops[upper]
                let f = t1 > t0 ? (t - t0) / (t1 - t0) : 0
                func channel(_ c: UInt32, _ shift: UInt32) -> CGFloat { CGFloat((c >> shift) & 0xFF) / 255 }
                return UIColor(red: channel(c0, 16) + (channel(c1, 16) - channel(c0, 16)) * f,
                               green: channel(c0, 8) + (channel(c1, 8) - channel(c0, 8)) * f,
                               blue: channel(c0, 0) + (channel(c1, 0) - channel(c0, 0)) * f, alpha: 1)
            }
            let slices = 360
            for i in 0 ..< slices {
                let a0 = CGFloat(i) / CGFloat(slices) * 2 * .pi, a1 = CGFloat(i + 1) / CGFloat(slices) * 2 * .pi + 0.01
                let slice = UIBezierPath()
                slice.move(to: c)
                slice.addArc(withCenter: c, radius: outer + 1, startAngle: a0, endAngle: a1, clockwise: true)
                slice.close()
                color(at: CGFloat(i) / CGFloat(slices)).setFill()
                slice.fill()
            }
            cg.restoreGState()
            UIColor(rgb: 0xA8670C).setStroke()
            let edge = UIBezierPath(arcCenter: c, radius: outer - 0.5 * unit, startAngle: 0, endAngle: 2 * .pi, clockwise: true)
            edge.lineWidth = 1 * unit
            edge.stroke()
            let innerEdge = UIBezierPath(arcCenter: c, radius: inner + 0.4 * unit, startAngle: 0, endAngle: 2 * .pi, clockwise: true)
            innerEdge.lineWidth = 0.8 * unit
            innerEdge.stroke()
        }
    }

    private func point(_ angle: CGFloat, _ radius: CGFloat) -> CGPoint {
        CGPoint(x: center0.x + cos(angle) * radius, y: center0.y + sin(angle) * radius)
    }

    private func applyColors() {
        isDark = traitCollection.userInterfaceStyle == .dark
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Gold and cream in both themes, as an emoji keeps its colours on any background.
        separators.strokeColor = UIColor(rgb: 0xFFF4DA).withAlphaComponent(0.9).cgColor
        pegs.fillColor = UIColor(rgb: 0xFFF8E1).cgColor
        pegs.shadowColor = UIColor(rgb: 0xFFC83D).cgColor
        innerShade.colors = [UIColor.clear.cgColor, UIColor.clear.cgColor, UIColor(white: 0, alpha: 0.3).cgColor]
        gloss.colors = [UIColor(white: 1, alpha: 0.34).cgColor, UIColor(white: 1, alpha: 0).cgColor]
        hub.fillColor = UIColor(rgb: 0xE9A11E).cgColor
        hub.strokeColor = UIColor(rgb: 0xA8670C).cgColor
        hubShine.colors = [UIColor(rgb: 0xFFF1B8).cgColor, UIColor(rgb: 0xF4B83A).cgColor, UIColor(rgb: 0xD98E12).cgColor]
        hubShine.locations = [0, 0.45, 1]
        // Only its shadow shows (from `shadowPath`): a filled disc would stand behind the wedges as they fan out.
        shadowLayer.fillColor = UIColor.clear.cgColor
        // The flapper: a warm red, the colour these pointers have on every fairground wheel, with a steel bolt.
        let red = UIColor(rgb: 0xE5483C)
        pointer.fillColor = red.cgColor
        pointer.strokeColor = UIColor(rgb: 0x9E2418).cgColor
        pointerRidge.strokeColor = UIColor(white: 1, alpha: 0.22).cgColor
        bolt.fillColor = (isDark ? UIColor(white: 0.85, alpha: 1) : UIColor(white: 0.93, alpha: 1)).cgColor
        bolt.strokeColor = UIColor(white: 0, alpha: 0.2).cgColor
        bolt.lineWidth = 0.5
        boltShine.fillColor = UIColor.white.cgColor
        // The losers fade into the background: darker on a dark chat, washed out on a light one.
        for dim in dims { dim.fillColor = (isDark ? UIColor.black : UIColor.white).cgColor }
        CATransaction.commit()
    }

    // MARK: States

    /// The angle at which the pointer rests on the winner's wedge, `landing` off its middle.
    private var restingAngle: CGFloat {
        -.pi / 2 - (CGFloat(winner) + 0.5 + path.landing) * step
    }

    /// How it ended: at rest on the winner, the others dimmed, the winner's avatar on the hub with the name.
    func showResult() {
        link?.invalidate()
        link = nil
        isPlaying = false
        isStarting = false
        phase = .done
        setAssembled(true)
        emojiLabel.isHidden = true
        setAngle(restingAngle)
        setPointer(0)
        setBlur(arc: 0)
        reveal(animated: false)
    }

    /// Spins the wheel. `assemble`: the wedges fan out first, for a message that was just sent.
    func play(assemble: Bool) {
        layoutIfNeeded()
        resetReveal()
        isPlaying = true
        setAngle(path.start)
        pegIndex = Int(floor((angle + .pi / 2) / step))
        setPointer(0)
        pointerVelocity = 0
        // The timeline starts on the display link's first frame, not now: the message that holds the wheel is still
        // being laid out and put on screen, and a busy main thread here would otherwise eat the start of it.
        // Until then the wheel is hidden (it is about to fan out of nothing anyway).
        prepareBlur()
        phase = assemble ? .assemble : .windup
        isStarting = true
        setAssembled(!assemble)
        isAssemblyStarted = false
        emojiLabel.layer.removeAllAnimations()
        emojiLabel.isHidden = !assemble
        emojiLabel.alpha = 1
        emojiLabel.transform = .identity
        spinFrom = path.start
        link?.invalidate()
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// Whether the start of a spin is still waiting for its first frame.
    private var isStarting = false
    /// Whether the wedges have begun to fan out of the emoji.
    private var isAssemblyStarted = false
    /// How long the emoji flies before it turns into the wheel: Telegram's send transition.
    private static let emojiFlight: TimeInterval = MessageView.sendDuration

    /// Shows or hides the whole wheel at once, without animation: hidden until it fans out.
    private func setAssembled(_ visible: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        blurView.isHidden = !visible
        for layer in [pointer, hub, shadowLayer, gloss] as [CALayer] { layer.isHidden = !visible }
        CATransaction.commit()
    }

    private func resetReveal() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, dim) in dims.enumerated() {
            dim.removeAllAnimations()
            dim.opacity = 0
            wedges[i].removeAnimation(forKey: "winner")
            wedges[i].transform = CATransform3DIdentity
            dim.transform = CATransform3DIdentity
            avatars[i].alpha = 1
            avatars[i].isHidden = false
            avatars[i].transform = .identity
        }
        CATransaction.commit()
        hero.layer.removeAllAnimations()
        heroRing.layer.removeAllAnimations()
        hero.isHidden = true
        heroRing.isHidden = true
        hub.opacity = 1
        namePill.layer.removeAllAnimations()
        namePill.alpha = 0
    }

    /// The wedges grow out of the hub one after another, the avatars pop on, the rim and the pointer come in.
    private func animateAssembly() {
        let begin = CACurrentMediaTime()
        for (i, wedge) in wedges.enumerated() {
            for layer in [wedge, dims[i]] as [CALayer] {
                let grow = CASpringAnimation(perceptualDuration: 0.45, bounce: 0.25)
                grow.keyPath = "transform.scale"
                grow.fromValue = 0.05
                grow.toValue = 1
                grow.duration = grow.settlingDuration
                grow.beginTime = begin + Double(i) * 0.03
                grow.fillMode = .backwards
                layer.add(grow, forKey: "assemble")
            }
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0
            fade.toValue = 1
            fade.duration = 0.15
            fade.beginTime = begin + Double(i) * 0.03
            fade.fillMode = .backwards
            wedge.add(fade, forKey: "assembleFade")
            let avatar = avatars[i]
            avatar.transform = CGAffineTransform(scaleX: 0.01, y: 0.01)
            UIView.animate(springDuration: 0.4, bounce: 0.35, initialSpringVelocity: 0, delay: 0.12 + Double(i) * 0.03, options: [.allowUserInteraction]) {
                avatar.transform = .identity
            }
        }
        for layer in [rim, pegs, separators, innerShade, hub, shadowLayer, gloss] as [CALayer] {
            let grow = CASpringAnimation(perceptualDuration: 0.5, bounce: 0.2)
            grow.keyPath = "transform.scale"
            grow.fromValue = 0.4
            grow.toValue = 1
            grow.duration = grow.settlingDuration
            layer.add(grow, forKey: "assemble")
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0
            fade.toValue = 1
            fade.duration = 0.2
            layer.add(fade, forKey: "assembleFade")
        }
        let drop = CASpringAnimation(perceptualDuration: 0.45, bounce: 0.4)
        drop.keyPath = "transform.translation.y"
        drop.fromValue = -14 * unit
        drop.toValue = 0
        drop.duration = drop.settlingDuration
        drop.beginTime = begin + 0.25
        drop.fillMode = .backwards
        drop.isAdditive = true
        pointer.add(drop, forKey: "assemble")
        let pointerFade = CABasicAnimation(keyPath: "opacity")
        pointerFade.fromValue = 0
        pointerFade.toValue = 1
        pointerFade.duration = 0.15
        pointerFade.beginTime = begin + 0.25
        pointerFade.fillMode = .backwards
        pointer.add(pointerFade, forKey: "assembleFade")
    }

    // MARK: The spin

    private static let assembleDuration: TimeInterval = 0.62
    private static let windupDuration: TimeInterval = 0.42
    private static let windupAngle: CGFloat = 0.34
    /// How long the throw takes to reach full speed after the wind-up.
    private static let throwDuration: TimeInterval = 0.16

    /// With Reduce Motion: no motion blur and a shorter spin (same landing, so still the same result everywhere).
    private var reduceMotion: Bool { UIAccessibility.isReduceMotionEnabled }
    private var spinDuration: TimeInterval { path.duration * (reduceMotion ? 0.6 : 1) }

    /// The spin as a speed over time: up to full speed in `throwDuration` (a hand throwing it, not a jump), then a
    /// cubic fall to zero, a long crawl at the end. `spinProgress` is its running total, 0...1, sampled once.
    private lazy var spinProgress: [CGFloat] = {
        let n = 1200
        let total = spinDuration
        var sum: CGFloat = 0
        var cumulative = [CGFloat](repeating: 0, count: n + 1)
        var previous = speed(at: 0, total: total)
        for i in 1 ... n {
            let v = speed(at: total * Double(i) / Double(n), total: total)
            sum += (previous + v) / 2
            previous = v
            cumulative[i] = sum
        }
        return cumulative.map { $0 / sum }
    }()

    private func speed(at t: TimeInterval, total: TimeInterval) -> CGFloat {
        let ramp = CGFloat(min(1, t / Self.throwDuration))
        let rise = ramp * ramp * (3 - 2 * ramp)
        return rise * pow(CGFloat(1 - t / total), 3)
    }

    /// Progress (0...1) and its rate (per second) at `t` into the spin.
    private func spin(at t: TimeInterval) -> (CGFloat, CGFloat) {
        let n = spinProgress.count - 1
        let x = CGFloat(min(1, max(0, t / spinDuration))) * CGFloat(n)
        let i = min(n - 1, Int(x))
        let f = x - CGFloat(i)
        let p = spinProgress[i] + (spinProgress[i + 1] - spinProgress[i]) * f
        let rate = (spinProgress[i + 1] - spinProgress[i]) * CGFloat(n) / CGFloat(spinDuration)
        return (p, rate)
    }
    private static let settleDuration: TimeInterval = 0.42
    private static let settleAngle: CGFloat = 0.035

    @objc private func tick(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        if isStarting {
            isStarting = false
            phaseStart = now
            lastFrame = now
            if phase == .assemble {
                // In flight the wheel on the emoji already turns, a hint of what it is about to do.
                UIView.animate(withDuration: Self.emojiFlight, delay: 0, options: [.curveEaseIn]) {
                    self.emojiLabel.transform = CGAffineTransform(rotationAngle: 0.5)
                }
            }
            return
        }
        let dt = min(1.0 / 30, max(0, now - lastFrame))
        lastFrame = now
        let t = now - phaseStart
        var velocity: CGFloat = 0
        switch phase {
        case .assemble:
            if !isAssemblyStarted, t >= Self.emojiFlight {
                isAssemblyStarted = true
                setAssembled(true)
                animateAssembly()
                // The emoji opens up into it: it swells, keeps turning and is gone as the wedges come out.
                UIView.animate(withDuration: 0.26, delay: 0, options: [.curveEaseOut]) {
                    self.emojiLabel.transform = CGAffineTransform(rotationAngle: 1.1).scaledBy(x: 1.18, y: 1.18)
                    self.emojiLabel.alpha = 0
                } completion: { _ in
                    self.emojiLabel.isHidden = true
                }
            }
            if t >= Self.emojiFlight + Self.assembleDuration { enter(.windup, at: now) }
        case .windup:
            let u = CGFloat(min(1, t / Self.windupDuration))
            setAngle(spinFrom - Self.windupAngle * easeInOut(u))
            velocity = -Self.windupAngle * easeInOutSlope(u) / Self.windupDuration
            if u >= 1 {
                enter(.spin, at: now)
                spinFrom = angle
                // At least `turns` full turns, ending on the resting angle.
                let rest = restingAngle
                let minimum = spinFrom + CGFloat(path.turns) * 2 * .pi
                spinTo = rest + ceil((minimum - rest) / (2 * .pi)) * 2 * .pi
            }
        case .spin:
            let (progress, rate) = spin(at: t)
            setAngle(spinFrom + (spinTo - spinFrom) * progress)
            velocity = (spinTo - spinFrom) * rate
            if t >= spinDuration {
                setAngle(spinTo)
                enter(.settle, at: now)
            }
        case .settle:
            // The pointer catches the last peg and the wheel rocks back a little.
            let u = CGFloat(min(1, t / Self.settleDuration))
            setAngle(spinTo - Self.settleAngle * sin(.pi * u) * (1 - 0.3 * u))
            if u >= 1 {
                setAngle(spinTo)
                enter(.done, at: now)
                isPlaying = false
                reveal(animated: true)
                onReveal?()
            }
        case .done:
            break
        }
        // Motion blur: copies trailing behind over about a frame and a half of travel.
        // Motion blur over the travel of one 60 Hz frame.
        setBlur(arc: reduceMotion ? 0 : abs(velocity) / 60)
        stepPointer(dt: dt, velocity: velocity, now: now)
        if phase == .done, abs(pointerAngle) < 0.002, abs(pointerVelocity) < 0.02 {
            setPointer(0)
            link.invalidate()
            self.link = nil
        }
    }

    private func enter(_ phase: Phase, at now: CFTimeInterval) {
        self.phase = phase
        phaseStart = now
    }

    private func easeInOut(_ u: CGFloat) -> CGFloat { u < 0.5 ? 2 * u * u : 1 - pow(-2 * u + 2, 2) / 2 }
    private func easeInOutSlope(_ u: CGFloat) -> CGFloat { u < 0.5 ? 4 * u : 2 * (-2 * u + 2) }

    private var pegIndex = 0

    private func setAngle(_ value: CGFloat) {
        angle = value
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        wheelView.transform = CGAffineTransform(rotationAngle: value)
        let upright = CGAffineTransform(rotationAngle: -value)
        for seat in seats { seat.transform = upright }
        CATransaction.commit()
    }

    /// The pointer as a damped spring that the pegs kick: a kick against the wheel's travel, harder the faster the
    /// wheel goes, and a tick for the haptic. Sub-steps keep it stable at any frame rate.
    private func stepPointer(dt: CFTimeInterval, velocity: CGFloat, now: CFTimeInterval) {
        let index = Int(floor((angle + .pi / 2) / step))
        let crossed = index - pegIndex
        pegIndex = index
        if crossed != 0, phase != .done || isPlaying {
            let kick = min(abs(velocity) * 0.35 + 2.5, 9)
            pointerVelocity -= CGFloat(crossed.signum()) * kick
            if now - lastTick > 0.035 {
                lastTick = now
                onTick?()
            }
        }
        let steps = 4
        let h = CGFloat(dt) / CGFloat(steps)
        for _ in 0 ..< steps {
            let acceleration = -220 * pointerAngle - 16 * pointerVelocity
            pointerVelocity += acceleration * h
            pointerAngle = min(0.6, max(-0.6, pointerAngle + pointerVelocity * h))
        }
        setPointer(pointerAngle)
    }

    private func setPointer(_ value: CGFloat) {
        pointerAngle = value
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pointer.setAffineTransform(CGAffineTransform(rotationAngle: value))
        CATransaction.commit()
    }

    // MARK: Motion blur

    private var blurGeneration = 0

    /// Draws the blur layers for this spin: one picture of the wheel as it is, then, off the main thread, that
    /// picture averaged over many small turns across each arc. Until they are ready the wheel spins unblurred.
    private func prepareBlur() {
        guard !reduceMotion, bounds.width > 0 else { return }
        blurGeneration += 1
        let generation = blurGeneration
        for blur in blurLayers { blur.contents = nil }
        // The seats drawn turned with the wheel, as everything on it is: at speed nobody can read a face anyway.
        let seatTransforms = seats.map(\.transform)
        for seat in seats { seat.transform = .identity }
        let format = UIGraphicsImageRendererFormat()
        format.scale = traitCollection.displayScale
        let size = wheelView.bounds.size
        let picture = UIGraphicsImageRenderer(size: size, format: format).image { context in
            wheelView.layer.render(in: context.cgContext)
        }
        for (seat, transform) in zip(seats, seatTransforms) { seat.transform = transform }
        let arcs = Self.blurArcs
        let scale = format.scale
        Task.detached(priority: .userInitiated) {
            let images = arcs.map { Self.smear(picture, over: $0, scale: scale) }
            await MainActor.run { [weak self] in
                guard let self, self.blurGeneration == generation else { return }
                for (layer, image) in zip(self.blurLayers, images) { layer.contents = image.cgImage }
            }
        }
    }

    /// `picture` turned through `arc` about its centre in small steps and averaged: each step drawn over the
    /// running result at 1/(n + 1), so every step weighs the same in the end.
    nonisolated private static func smear(_ picture: UIImage, over arc: CGFloat, scale: CGFloat) -> UIImage {
        let size = picture.size
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        let steps = max(8, min(64, Int(arc / 0.012)))
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            for n in 0 ..< steps {
                let turn = arc * (CGFloat(n) / CGFloat(steps - 1) - 0.5)
                cg.saveGState()
                cg.translateBy(x: size.width / 2, y: size.height / 2)
                cg.rotate(by: turn)
                cg.translateBy(x: -size.width / 2, y: -size.height / 2)
                picture.draw(in: CGRect(origin: .zero, size: size), blendMode: .normal, alpha: 1 / CGFloat(n + 1))
                cg.restoreGState()
            }
        }
    }

    /// Shows the blur for a turn of `arc` per frame: the two drawn amounts around it, cross-faded. Each layer is
    /// opaque over the whole wheel, so one at `t` over the one below gives their mix.
    private func setBlur(arc: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        var below: CGFloat = 0
        for (i, layer) in blurLayers.enumerated() {
            let top = Self.blurArcs[i]
            let t = min(1, max(0, (arc - below) / (top - below)))
            layer.opacity = layer.contents == nil ? 0 : Float(t)
            below = top
        }
        CATransaction.commit()
    }

    // MARK: Reveal

    private func reveal(animated: Bool) {
        pegIndex = Int(floor((angle + .pi / 2) / step))
        let mid = CGFloat(winner) * step + step / 2
        // Outward along the winner's middle, in the wheel's own coordinates.
        let push = CATransform3DMakeTranslation(cos(mid) * 7 * unit, sin(mid) * 7 * unit, 0)
        let avatar = avatars[winner]
        let start = wheelView.convert(seats[winner].center, to: self)
        let heroFrame = CGRect(x: center0.x - heroSize / 2, y: center0.y - heroSize / 2 - 7 * unit, width: heroSize, height: heroSize)
        let pillHeight = 20 * unit
        let text = nameLabel.intrinsicContentSize
        let pillFrame = CGRect(x: center0.x - (text.width + 16 * unit) / 2, y: heroFrame.maxY + 3 * unit,
                               width: text.width + 16 * unit, height: pillHeight)
        namePill.frame = pillFrame
        namePill.layer.cornerRadius = pillHeight / 2
        nameLabel.frame = namePill.bounds
        hero.isHidden = false
        heroRing.isHidden = false
        avatar.isHidden = true
        let apply = {
            for (i, dim) in self.dims.enumerated() where i != self.winner {
                dim.opacity = self.isDark ? 0.5 : 0.55
                self.avatars[i].alpha = 0.6
                // The others step back to the rim and shrink a little, to leave the hub to the winner. Seats are
                // upright on screen, so "out" is the wedge's middle turned by the wheel.
                let out = CGFloat(i) * self.step + self.step / 2 + self.angle
                self.avatars[i].transform = CGAffineTransform(translationX: cos(out) * 6 * self.unit, y: sin(out) * 6 * self.unit)
                    .scaledBy(x: 0.8, y: 0.8)
            }
        }
        if !animated {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            apply()
            wedges[winner].transform = push
            dims[winner].transform = push
            CATransaction.commit()
            setHero(frame: heroFrame)
            hub.opacity = 0
            namePill.alpha = 1
            namePill.transform = .identity
            return
        }
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.35)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        UIView.animate(springDuration: 0.5, bounce: 0.2) { apply() }
        hub.opacity = 0
        CATransaction.commit()
        // The winner's wedge springs out from the wheel.
        for layer in [wedges[winner], dims[winner]] as [CALayer] {
            let out = CASpringAnimation(perceptualDuration: 0.5, bounce: 0.45)
            out.keyPath = "transform"
            out.fromValue = CATransform3DIdentity
            out.toValue = push
            out.duration = out.settlingDuration
            layer.transform = push
            layer.add(out, forKey: "winner")
        }
        setHero(frame: CGRect(x: start.x - avatarSize / 2, y: start.y - avatarSize / 2, width: avatarSize, height: avatarSize))
        UIView.animate(springDuration: 0.6, bounce: 0.32) {
            self.setHero(frame: heroFrame)
        }
        namePill.alpha = 0
        namePill.transform = CGAffineTransform(translationX: 0, y: -6 * unit).scaledBy(x: 0.6, y: 0.6)
        UIView.animate(springDuration: 0.45, bounce: 0.3, initialSpringVelocity: 0, delay: 0.25, options: []) {
            self.namePill.alpha = 1
            self.namePill.transform = .identity
        }
    }

    private func setHero(frame: CGRect) {
        hero.frame = frame
        hero.layoutIfNeeded()
        let ring = 3 * unit * frame.width / heroSize
        heroRing.frame = frame.insetBy(dx: -ring, dy: -ring)
        heroRing.layer.cornerRadius = heroRing.bounds.width / 2
    }
}
