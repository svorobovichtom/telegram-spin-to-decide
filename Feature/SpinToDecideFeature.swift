import UIKit
import TelegramShell

/// Spin to Decide
///
/// "Who pays?" in a group: send 🎡 on its own and a wheel of the group's members spins in the chat and stops on one,
/// the same one on every phone.
///
/// It is built the way Telegram's dice are (🎲 🎯 🏀 ⚽ 🎳 🎰):
/// - A lone emoji from the server's list goes out as an interactive emoji instead of text
///   (`interactiveEmojis`, ChatControllerNode.swift:5374-5376). 🎡 joins that list.
/// - The server rolls the value (`TelegramMediaDice.value`); here the value is the winner's place on the wheel,
///   1-based like a die's.
/// - The client only animates it: the message is drawn without a bubble in the dice's 180pt square
///   (ChatMessageAnimatedStickerItemNode), the spin is seeded by the message, so every member sees the same spin.
/// - On the winning value Telegram plays its haptic and confetti over the chat (`animateDiceSuccess`,
///   ChatController.swift:4794-4806); the wheel does the same when it stops.
@MainActor
final class SpinToDecideFeature: ChatFeature {
    static let emoji = "🎡"

    /// The people on the wheel, in order: the user and the group's members.
    let members: [DemoPeer]
    /// The server's roll: the winner's 1-based place on the wheel. Default: random.
    var roll: (() -> Int)?
    /// The seed of a message's spin. Default: its id (see `SpinPath.seed`).
    var seed: ((DemoMessage) -> UInt64)?
    /// Called when a wheel stops, with the winner.
    var onReveal: ((DemoPeer, MessageView) -> Void)?

    private weak var chat: ChatViewController?
    private var wheels: [UUID: SpinWheelView] = [:]
    private let tickFeedback = UISelectionFeedbackGenerator()
    private let successFeedback = UINotificationFeedbackGenerator()

    init(members: [DemoPeer]) {
        self.members = members
    }

    func chatDidLoad(_ chat: ChatViewController) {
        self.chat = chat
        chat.interactiveEmojis.insert(Self.emoji)
        let previousRoll = chat.rollDice
        chat.rollDice = { [weak self] emoji in
            guard emoji == Self.emoji, let self else { return previousRoll?(emoji) ?? Int.random(in: 1...6) }
            return self.roll?() ?? Int.random(in: 1...self.members.count)
        }
        chat.makeDiceContent = { [weak self] messageView in
            self?.makeWheel(for: messageView)
        }
        let previousOnSend = chat.onSend
        chat.onSend = { [weak self] messageView in
            previousOnSend?(messageView)
            // A wheel that was just sent spins at once, from nothing.
            self?.wheels[messageView.message.id]?.play(assemble: true)
        }
    }

    /// The wheel for a 🎡 message. One that comes in spins as it appears, as an incoming dice rolls
    /// (ChatMessageAnimatedStickerItemNode.swift:3086-3096).
    private func makeWheel(for messageView: MessageView) -> UIView? {
        guard let dice = messageView.message.dice, dice.emoji == Self.emoji else { return nil }
        let message = messageView.message
        let path = SpinPath(seed: seed?(message) ?? SpinPath.seed(message.id))
        let wheel = SpinWheelView(members: members, winner: dice.value - 1, path: path)
        wheel.onTick = { [weak self] in self?.tickFeedback.selectionChanged() }
        wheel.onReveal = { [weak self, weak wheel, weak messageView] in
            guard let self, let wheel, let messageView else { return }
            self.celebrate()
            self.onReveal?(wheel.members[wheel.winner], messageView)
        }
        wheel.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(wheelTapped(_:))))
        wheels[message.id] = wheel
        tickFeedback.prepare()
        if !message.isOutgoing {
            DispatchQueue.main.async { wheel.play(assemble: false) }
        }
        return wheel
    }

    /// Telegram's dice success: the haptic and the confetti over the chat.
    private func celebrate() {
        successFeedback.notificationOccurred(.success)
        guard let view = chat?.view else { return }
        view.addSubview(ConfettiView(frame: view.bounds))
    }

    /// A tap on the wheel spins it again, as a tap on a dice in Telegram offers to send another
    /// (`displayDiceTooltip`, ChatControllerDisplayDiceTooltip.swift:39). Here only the replay, for now.
    @objc private func wheelTapped(_ recognizer: UITapGestureRecognizer) {
        guard let wheel = recognizer.view as? SpinWheelView, !wheel.isPlaying else { return }
        wheel.play(assemble: false)
    }
}
