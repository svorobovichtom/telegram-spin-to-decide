import UIKit
import TelegramShell

/// The demo, played without touching the screen when launched with `-autoplay` (or, for a recording that should not
/// depend on how long launch takes, with `-autoplay-on-signal`, when the Darwin notification `Self.signal` is posted:
/// `xcrun simctl spawn booted notifyutil -p concept.spin-to-decide.play`): the user sends 🎡, the wheel spins
/// past nearly everyone and stops on Leo, who asked for it. Demo only: the scenario drives the chat through the same
/// calls a tap would make, and draws its fingers itself (a screen recording shows no touches).
@MainActor
final class DemoScenario: ChatFeature {
    private let feature: SpinToDecideFeature
    private var fingers: ScenarioFingers?

    init(feature: SpinToDecideFeature) {
        self.feature = feature
        // The server's roll and the spin's seed, fixed so the recording always plays the same: Leo, after a near miss.
        let leo = DemoDinner.wheel.firstIndex(of: DemoDinner.leo)! + 1
        feature.roll = { leo }
        let seed = (UInt64(1)...).first { seed in
            let path = SpinPath(seed: seed)
            return path.landing > 0.43 && path.turns == 5 && path.duration > 4.3
        }!
        feature.seed = { _ in seed }
    }

    func chatDidLoad(_ chat: ChatViewController) {
        // Someone who spins the wheel in their chats has 🎡 among the recent emoji.
        // Straight to the emoji (Telegram would open an empty field's panel on Stickers).
        chat.inputPanel.opensEmojiPanelOnEmoji = true
        chat.inputPanel.emojiPanel.recent = ["😂", SpinToDecideFeature.emoji, "❤️", "👍", "🔥", "🙏", "😭", "🥲"]
            + ["🤌", "😅", "🥳", "👀", "😎", "🎉", "🤔", "💯"]
        feature.onReveal = { winner, _ in
            guard Self.isAutoplay else { return }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.3))
                chat.insert(DemoMessage(text: "nooo 😭", isOutgoing: false, date: Date(), author: winner.name), animated: true)
                try? await Task.sleep(for: .seconds(1.4))
                chat.insert(DemoMessage(text: "Thanks Leo 🙏", isOutgoing: false, date: Date(), author: DemoDinner.anya.name), animated: true)
            }
        }
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-autoplay-on-signal") {
            Self.onSignal = { [weak self, weak chat] in
                guard let self, let chat else { return }
                self.play(chat, after: 0.6)
            }
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { DemoScenario.onSignal?() } }
            }, Self.signal as CFString, nil, .deliverImmediately)
        } else if arguments.contains("-autoplay") {
            play(chat, after: 1.5)
        }
    }

    static let signal = "concept.spin-to-decide.play"
    private static var onSignal: (() -> Void)?
    private static var isAutoplay: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.contains("-autoplay") || arguments.contains("-autoplay-on-signal")
    }

    private func play(_ chat: ChatViewController, after delay: TimeInterval) {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            // The chat is in its window only once it is on screen.
            guard let window = chat.view.window else { return }
            let fingers = ScenarioFingers(window: window)
            self.fingers = fingers
            let panel = chat.inputPanel
            // The sticker icon in the field opens the emoji panel.
            let sticker = panel.stickerButton
            await fingers.tap(at: sticker.convert(CGPoint(x: sticker.bounds.midX, y: sticker.bounds.midY), to: nil))
            sticker.sendActions(for: .touchUpInside)
            try? await Task.sleep(for: .seconds(1.0))
            // 🎡 in Recently Used.
            if let cell = panel.emojiPanel.frame(of: SpinToDecideFeature.emoji) {
                await fingers.tap(at: panel.emojiPanel.convert(CGPoint(x: cell.midX, y: cell.midY), to: nil))
                panel.emojiPanel.tapEmoji(SpinToDecideFeature.emoji)
            }
            try? await Task.sleep(for: .seconds(0.7))
            let send = panel.sendButton
            await fingers.tap(at: send.convert(CGPoint(x: send.bounds.midX, y: send.bounds.midY), to: nil))
            send.sendActions(for: .touchUpInside)
            // Once it has turned into the wheel, the panel is put away to watch it.
            try? await Task.sleep(for: .seconds(0.9))
            panel.textView.resignFirstResponder()
        }
    }
}
