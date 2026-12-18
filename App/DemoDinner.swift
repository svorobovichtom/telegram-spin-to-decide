import Foundation
import TelegramShell

/// The demo conversation: ten friends at the end of a dinner, the bill on the table. Demo only; times are relative to
/// now so that messages sent during the demo continue it. Avatars: App/Avatars (see its CREDITS.md), emoji avatars
/// and initials, the mix a real group has.
@MainActor
enum DemoDinner {
    /// The user, as the wheel shows them.
    static let you = DemoPeer(name: "You", emoji: "😎", colorIndex: 5)
    static let yuliya = DemoPeer(name: "Yuliya Miniuk", avatar: "AvatarYuliya", colorIndex: 0)
    static let john = DemoPeer(name: "John Ivanov", colorIndex: 4)
    static let emma = DemoPeer(name: "Emma Larsen", avatar: "emma.jpg", colorIndex: 2)
    static let max = DemoPeer(name: "Max Weber", avatar: "max.jpg", colorIndex: 1)
    static let anya = DemoPeer(name: "Anya Sokolova", avatar: "anya.jpg", colorIndex: 6)
    static let leo = DemoPeer(name: "Leo Marin", emoji: "🦊", colorIndex: 3)
    static let mira = DemoPeer(name: "Mira Costa", avatar: "mira.jpg", colorIndex: 0)
    static let nick = DemoPeer(name: "Nick Petrov", avatar: "nick.jpg", colorIndex: 4)
    static let sara = DemoPeer(name: "Sara Kim", emoji: "🐼", colorIndex: 2)

    static let members = [yuliya, john, emma, max, anya, leo, mira, nick, sara]
    /// Around the wheel, clockwise. Neighbours have different colors.
    static let wheel = [you, emma, max, john, anya, leo, mira, sara, nick, yuliya]
    static let peer = DemoPeer(name: "Friday Dinner", emoji: "🍝", colorIndex: 1, status: "10 members, 9 online")

    private static func at(_ minutesAgo: Double) -> Date { Date().addingTimeInterval(-minutesAgo * 60) }

    private static func incoming(_ text: String, _ member: DemoPeer, _ minutesAgo: Double) -> DemoMessage {
        DemoMessage(text: text, isOutgoing: false, date: at(minutesAgo), author: member.name)
    }

    private static func outgoing(_ text: String, _ minutesAgo: Double) -> DemoMessage {
        DemoMessage(text: text, isOutgoing: true, date: at(minutesAgo), status: .read)
    }

    static let chat = DemoChat(peer: peer, messages: [
        // The afternoon: booking the table, getting there.
        outgoing("Booked Nonna's for 8, table for ten 🍝", 214),
        incoming("Perfect, I'm in", sara, 211),
        incoming("Can we sit outside this time?", mira, 209),
        outgoing("Asked, they said maybe if it doesn't rain ☔️", 205),
        incoming("Running 15 min late, start without me 🏃‍♂️", nick, 132),
        incoming("Order me the tiramisu please", nick, 131),
        incoming("Already did 😌", yuliya, 128),
        incoming("Who brought the birthday candle?", john, 96),
        incoming("Me! It's in my bag 🕯️", anya, 95),
        // The end of the dinner.
        incoming("Best carbonara of my life 🤤", emma, 14),
        incoming("Agreed. Coming back next Friday", john, 12),
        incoming("The bill is here 🧾", max, 9),
        incoming("Who's paying tonight?", max, 8),
        incoming("Not me, I paid last time 🙈", anya, 6),
        incoming("Spin it 🎡", leo, 4),
    ], members: members)
}
