import UIKit

/// Telegram's "typing" dots: three dots that swell one after another, right to left.
/// Source: submodules/ChatTitleActivityNode/Sources/ChatTypingActivityContentNode.swift — a 24 × 16 box, dot centres
/// at x 6, 11.5, 17 and y 9 (:63-65), diameter 3 → 4.5 → 3 over the first 0.8 of a 0.7 s loop and resting for the
/// last 0.2 (:11-25, :38-40), the dots 0.4, 0.2 and 0 of a loop ahead (:70, :80, :89), alpha 0.75 + 0.25 × the extra
/// diameter, so it reaches 1 two thirds of the way up (:67-75).
/// `scale` enlarges the whole thing for a concept that shows the dots somewhere bigger than the title.
public final class TypingDotsView: UIView {
    public static let boxSize = CGSize(width: 24, height: 16)

    public let scale: CGFloat
    public var color: UIColor = .white { didSet { dots.forEach { $0.backgroundColor = color.cgColor } } }

    private let dots = (0 ..< 3).map { _ in CALayer() }
    private static let phases: [Double] = [0.4, 0.2, 0]
    private static let period: CFTimeInterval = 0.7
    private static let maxDiameter: CGFloat = 4.5
    private static let minDiameter: CGFloat = 3

    public init(scale: CGFloat = 1) {
        self.scale = scale
        super.init(frame: CGRect(origin: .zero, size: CGSize(width: Self.boxSize.width * scale, height: Self.boxSize.height * scale)))
        isUserInteractionEnabled = false
        for (index, dot) in dots.enumerated() {
            let diameter = Self.maxDiameter * scale
            dot.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
            dot.cornerRadius = diameter / 2
            dot.position = CGPoint(x: (6 + CGFloat(index) * 5.5) * scale, y: 9 * scale)
            dot.backgroundColor = color.cgColor
            layer.addSublayer(dot)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    public override var intrinsicContentSize: CGSize { bounds.size }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        // Core Animation drops animations of a layer that leaves the window.
        if window != nil { start() }
    }

    private func start() {
        let rest = Self.minDiameter / Self.maxDiameter
        for (dot, phase) in zip(dots, Self.phases) {
            let size = CAKeyframeAnimation(keyPath: "transform.scale")
            size.values = [rest, 1, rest, rest]
            size.keyTimes = [0, 0.4, 0.8, 1]
            let alpha = CAKeyframeAnimation(keyPath: "opacity")
            alpha.values = [0.75, 1, 1, 1, 0.75, 0.75]
            alpha.keyTimes = [0, NSNumber(value: 0.4 * 2 / 3), 0.4, NSNumber(value: 0.4 + 0.4 / 3), 0.8, 1]
            let group = CAAnimationGroup()
            group.animations = [size, alpha]
            group.duration = Self.period
            group.timeOffset = phase * Self.period
            group.repeatCount = .infinity
            group.isRemovedOnCompletion = false
            dot.transform = CATransform3DMakeScale(rest, rest, 1)
            dot.opacity = 0.75
            dot.add(group, forKey: "typing")
        }
    }
}
