import AVFoundation
import UIKit

/// Plays one voice message at a time, like Telegram's shared media player: the bubble, the bar under the header and a
/// concept all follow the same playback (MediaManager's playlist; the bar is MediaNavigationAccessoryHeaderNode).
@MainActor
public final class VoicePlayer: NSObject, AVAudioPlayerDelegate {
    public static let shared = VoicePlayer()

    public struct Item: Equatable {
        public let messageID: UUID
        public let voice: DemoVoice
        /// Whose message it is, for the bar under the header.
        public let title: String

        public init(messageID: UUID, voice: DemoVoice, title: String) {
            self.messageID = messageID
            self.voice = voice
            self.title = title
        }
    }

    /// The message that is loaded: playing or paused. nil: nothing, and the bar is gone.
    public private(set) var item: Item?
    public private(set) var isPlaying = false
    /// 1, 1.5 or 2 (AudioPlaybackRate; the bar's button steps through them).
    public private(set) var rate: Float = 1

    private var player: AVAudioPlayer?
    private var link: CADisplayLink?
    private var observers: [(owner: WeakOwner, block: @MainActor () -> Void)] = []

    private final class WeakOwner { weak var value: AnyObject?; init(_ value: AnyObject) { self.value = value } }

    public var duration: TimeInterval { player?.duration ?? item?.voice.duration ?? 0 }
    public var position: TimeInterval { player?.currentTime ?? 0 }
    /// 0...1.
    public var progress: Double { duration > 0 ? min(1, max(0, position / duration)) : 0 }

    /// How loud the playback is right now, as an amplitude in 0...1: drives the pulse around the bubble's pause
    /// button (Telegram feeds its blob the player's audio level, full scale at 0.3).
    public var level: CGFloat {
        guard isPlaying, let player else { return 0 }
        player.updateMeters()
        return CGFloat(min(1, pow(10, Double(player.averagePower(forChannel: 0)) / 20)))
    }

    /// `block` runs on every change of state, and on every frame while a message plays. It goes away with `owner`.
    public func observe(_ owner: AnyObject, _ block: @escaping @MainActor () -> Void) {
        observers.append((WeakOwner(owner), block))
    }

    public func isCurrent(_ messageID: UUID) -> Bool { item?.messageID == messageID }

    /// The play button of a message: starts it, or pauses and resumes it if it is the loaded one.
    public func toggle(_ item: Item) {
        if self.item?.messageID == item.messageID {
            isPlaying ? pause() : resume()
        } else {
            play(item)
        }
    }

    public func play(_ item: Item, from position: TimeInterval = 0) {
        guard let url = VoiceAudio.url(for: item.voice.file), let player = try? AVAudioPlayer(contentsOf: url) else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)
        self.player?.stop()
        player.delegate = self
        player.enableRate = true
        player.rate = rate
        player.isMeteringEnabled = true
        player.currentTime = position
        player.prepareToPlay()
        self.player = player
        self.item = item
        resume()
    }

    public func resume() {
        guard let player, item != nil else { return }
        player.play()
        isPlaying = true
        startLink()
        notify()
    }

    public func pause() {
        guard isPlaying else { return }
        player?.pause()
        isPlaying = false
        stopLink()
        notify()
    }

    /// The bar's close button, and the end of the recording: nothing is loaded any more.
    public func stop() {
        player?.stop()
        player = nil
        item = nil
        isPlaying = false
        stopLink()
        notify()
    }

    public func seek(to position: TimeInterval) {
        guard let player else { return }
        player.currentTime = max(0, min(player.duration - 0.05, position))
        notify()
    }

    public func setRate(_ rate: Float) {
        self.rate = rate
        player?.rate = rate
        notify()
    }

    /// The bar's rate button: 1 → 1.5 → 2 → 1 (MediaNavigationAccessoryHeaderNode.rateButtonPressed).
    public func stepRate() {
        setRate(rate < 1.25 ? 1.5 : rate < 1.75 ? 2 : 1)
    }

    private func startLink() {
        guard link == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private func stopLink() {
        link?.invalidate()
        link = nil
    }

    @objc private func tick() { notify() }

    private func notify() {
        observers.removeAll { $0.owner.value == nil }
        for observer in observers { observer.block() }
    }

    public nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.stop() }
    }
}
