import Foundation

/// How fast streamed text appears, character by character: the pace follows the pace the text arrives at, and once
/// the text is final the rest comes out within 0.3 s.
/// A port of Telegram-iOS submodules/TelegramUI/Components/StreamingTextReveal/Sources/TextRevealController.swift
/// (same constants), which drives the text of a live typing draft in ChatMessageTextBubbleContentNode.
public final class TextRevealController {
    private static let velocityTau: Double = 0.12
    private static let gapEwmaAlpha: Double = 0.4
    private static let initialGap: Double = 0.5
    private static let stallFloor: Double = 0.10
    private static let finalizeTime: Double = 0.3
    private static let frameDtCap: Double = 0.05
    private static let initialInputRate: Double = 40.0

    public private(set) var revealedCount: Double
    private var velocity: Double = 0.0
    private var avgInterArrival: Double = TextRevealController.initialGap
    private var lastSampleTime: Double?
    private var lastSampleLength: Int?
    private var predictedNextArrivalTime: Double?
    private var chunkCount: Int = 0
    public private(set) var latestLength: Int
    public private(set) var isFinalizing: Bool = false
    private var lastFrameTime: Double?

    public init(initialRevealedCount: Int, initialLength: Int) {
        self.revealedCount = Double(initialRevealedCount)
        self.latestLength = initialLength
    }

    /// The draft's text got longer (or shorter).
    public func observeUpdate(latestLength: Int, at now: Double) {
        if let lastLen = lastSampleLength {
            if latestLength > lastLen {
                if let lastTime = lastSampleTime {
                    let interArrival = max(now - lastTime, 0.001)
                    avgInterArrival = Self.gapEwmaAlpha * interArrival + (1.0 - Self.gapEwmaAlpha) * avgInterArrival
                }
                lastSampleTime = now
                lastSampleLength = latestLength
                predictedNextArrivalTime = now + avgInterArrival
                chunkCount += 1
            } else if latestLength < lastLen {
                lastSampleLength = latestLength
            }
        } else {
            lastSampleTime = now
            lastSampleLength = latestLength
            predictedNextArrivalTime = now + avgInterArrival
            chunkCount += 1
        }
        self.latestLength = latestLength
        if revealedCount > Double(latestLength) { revealedCount = Double(latestLength) }
    }

    /// The message was sent: this is its whole text.
    public func finalize(finalLength: Int) {
        latestLength = finalLength
        isFinalizing = true
        if revealedCount > Double(finalLength) { revealedCount = Double(finalLength) }
    }

    public func tick(now: Double) -> (revealedCount: Int, isComplete: Bool) {
        let dt = min(now - (lastFrameTime ?? now), Self.frameDtCap)
        let lag = max(0.0, Double(latestLength) - revealedCount)
        let targetVelocity: Double
        if isFinalizing {
            targetVelocity = max(velocity, lag / Self.finalizeTime)
        } else if chunkCount < 2 {
            targetVelocity = lag > 0.0 ? Self.initialInputRate : 0.0
        } else if let predictedNextArrivalTime {
            targetVelocity = lag / max(Self.stallFloor, predictedNextArrivalTime - now)
        } else {
            targetVelocity = lag > 0.0 ? Self.initialInputRate : 0.0
        }
        velocity += (targetVelocity - velocity) * min(1.0, dt / Self.velocityTau)
        revealedCount = min(Double(latestLength), revealedCount + velocity * dt)
        lastFrameTime = now
        return (Int(revealedCount), isFinalizing && revealedCount >= Double(latestLength))
    }
}
