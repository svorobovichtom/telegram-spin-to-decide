import UIKit

/// Telegram's confetti: what plays over the chat when a dice lands on a winning value
/// (`animateDiceSuccess(haptic:confetti:)` → `playConfettiAnimation`, ChatController.swift:4794-4806).
/// Transcribed from submodules/ConfettiEffect/Sources/ConfettiView.swift: 70 particles falling from above the top
/// edge, 40 shot in from each side 9/10 down the screen, in four colors, dots and 2×6 dashes, gravity with a slowdown
/// at the top of the arc. Add it over the screen; it removes itself when the last particle has fallen.
public final class ConfettiView: UIView {
    private struct Vector2 { var x: Float; var y: Float }

    private final class ParticleLayer: CALayer {
        let mass: Float
        var velocity: Vector2
        var angularVelocity: Float
        var rotationAngle: Float = 0
        var type: Int

        init(image: CGImage, size: CGSize, position: CGPoint, mass: Float, velocity: Vector2, angularVelocity: Float, type: Int) {
            self.mass = mass
            self.velocity = velocity
            self.angularVelocity = angularVelocity
            self.type = type
            super.init()
            contents = image
            bounds = CGRect(origin: .zero, size: size)
            self.position = position
        }

        override init(layer: Any) {
            let other = layer as! ParticleLayer
            mass = other.mass; velocity = other.velocity; angularVelocity = other.angularVelocity; type = other.type
            super.init(layer: layer)
        }

        required init?(coder: NSCoder) { fatalError() }
        override func action(forKey event: String) -> CAAction? { NSNull() }
    }

    private var particles: [ParticleLayer] = []
    private var displayLink: CADisplayLink?
    private var localTime: Float = 0
    private var previousTimestamp = CACurrentMediaTime()
    private var slowdownStartTimestamps: [Float?] = [nil, nil, nil]

    public override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        let colors: [UIColor] = ([0x56CE6B, 0xCD89D0, 0x1E9AFF, 0xFF8724] as [UInt32]).map { UIColor(rgb: $0) }
        var images: [(CGImage, CGSize)] = []
        for imageType in 0 ..< 2 {
            for color in colors {
                let size = imageType == 0 ? CGSize(width: 8, height: 8) : CGSize(width: 2, height: 6)
                let image = UIGraphicsImageRenderer(size: size).image { context in
                    color.setFill()
                    if imageType == 0 {
                        context.cgContext.fillEllipse(in: CGRect(origin: .zero, size: size))
                    } else {
                        context.cgContext.fillEllipse(in: CGRect(x: 0, y: 0, width: size.width, height: size.width))
                        context.cgContext.fillEllipse(in: CGRect(x: 0, y: size.height - size.width, width: size.width, height: size.width))
                        context.cgContext.fill(CGRect(x: 0, y: size.width / 2, width: size.width, height: size.height - size.width))
                    }
                }
                images.append((image.cgImage!, size))
            }
        }
        let imageCount = images.count
        let sizeVariation = Float(0.8) ..< Float(1.6)
        let angularVelocityRange = Float(1) ..< Float(6)
        for i in 0 ..< 70 {
            let (image, size) = images[i % imageCount]
            let scale = CGFloat(Float.random(in: sizeVariation))
            let particle = ParticleLayer(image: image, size: CGSize(width: size.width * scale, height: size.height * scale),
                                        position: CGPoint(x: CGFloat.random(in: 0 ..< max(1, frame.width)), y: CGFloat.random(in: -frame.height ..< 0)),
                                        mass: Float.random(in: 40 ..< 50), velocity: Vector2(x: 0, y: Float.random(in: 3 ..< 5)),
                                        angularVelocity: Float.random(in: angularVelocityRange), type: 0)
            particles.append(particle)
            layer.addSublayer(particle)
        }
        let sideOriginYBase = Float(frame.height * 9 / 10)
        let velocityScaling: Float = 2400 * Float(frame.height) / 896
        let velocityBase = Float.pi / 2 + atanf(sideOriginYBase / Float(frame.width * 0.8))
        let amplitude: CGFloat = 230
        for side in 0 ..< 2 {
            let sign: Float = side == 0 ? 1 : -1
            let baseX: CGFloat = side == 0 ? -amplitude / 2 : frame.width + amplitude / 2
            for i in 0 ..< 40 {
                let angle = Float.random(in: 0 ..< .pi * 2)
                let radius = Float.random(in: 0 ..< Float(amplitude / 2))
                let velocity = Float.random(in: 1.1 ..< 1.3) * velocityScaling
                let velocityAngle = Float.random(in: (velocityBase - 0.09) ..< (velocityBase + 0.09))
                let (image, size) = images[i % imageCount]
                let scale = CGFloat(Float.random(in: sizeVariation))
                let particle = ParticleLayer(image: image, size: CGSize(width: size.width * scale, height: size.height * scale),
                                            position: CGPoint(x: baseX + CGFloat(cosf(angle) * radius), y: CGFloat(sideOriginYBase + sinf(angle) * radius)),
                                            mass: Float.random(in: 110 ..< 120),
                                            velocity: Vector2(x: sign * velocity * sinf(velocityAngle), y: velocity * cosf(velocityAngle)),
                                            angularVelocity: Float.random(in: angularVelocityRange), type: [0, 1, 2][i % 3])
                particles.append(particle)
                layer.addSublayer(particle)
            }
        }
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func tick() {
        let now = CACurrentMediaTime()
        step(dt: Float(now - previousTimestamp))
        previousTimestamp = now
    }

    private func step(dt: Float) {
        slowdownStartTimestamps[0] = 0.33
        var aboveGround = false
        let maxY = bounds.height + 30
        let typeDelays: [Float] = [0, 0.01, 0.08]
        var dts: [Float] = []
        for i in 0 ..< 3 {
            let time = localTime - typeDelays[i]
            if time < 0 {
                dts.append(0)
            } else if let start = slowdownStartTimestamps[i], time >= start, time <= start + 0.7 {
                let t = time - start
                let raw: Float = t < 0.05 ? t / 0.05 : (t >= 0.5 ? 1 - (t - 0.5) / 0.2 : 1)
                let transition = raw * raw
                dts.append(dt * (0.8 * transition + (1 - transition)))
            } else {
                dts.append(dt)
            }
        }
        localTime += dt
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let turbulence = (0 ..< 20).map { _ in Float.random(in: -16 ..< 16) * 60 }
        var positive = [false, false, false]
        for (index, particle) in particles.enumerated() {
            let localDt = dts[particle.type]
            if localDt == 0 { continue }
            var position = particle.position
            position.x += CGFloat(particle.velocity.x * localDt)
            position.y += CGFloat(particle.velocity.y * localDt)
            particle.position = position
            particle.rotationAngle += particle.angularVelocity * localDt
            particle.transform = CATransform3DMakeRotation(CGFloat(particle.rotationAngle), 0, 0, 1)
            var velocity = particle.velocity
            velocity.y += 9.8 * particle.mass * localDt
            if velocity.y < 0 {
                velocity.x *= 0.93
                velocity.y *= 0.93
            } else {
                velocity.x += turbulence[index % turbulence.count] * localDt
                positive[particle.type] = true
            }
            particle.velocity = velocity
            if position.y < maxY { aboveGround = true }
        }
        for i in 0 ..< 3 where positive[i] && slowdownStartTimestamps[i] == nil {
            slowdownStartTimestamps[i] = max(0, localTime - typeDelays[i])
        }
        CATransaction.commit()
        if !aboveGround {
            displayLink?.invalidate()
            displayLink = nil
            removeFromSuperview()
        }
    }
}
