import UIKit

public struct DemoPeer: Hashable, Sendable {
    public var name: String
    /// Image in the asset catalog of the app or of TelegramShell. Nil draws Telegram's colored initials avatar.
    public var avatar: String?
    /// Index into Telegram's 7 avatar gradients when there is no image.
    public var colorIndex: Int
    public var status: String
    /// An emoji as the profile picture, on the gradient (Telegram's emoji avatars). Used when there is no image.
    public var emoji: String?

    public init(name: String, avatar: String? = nil, emoji: String? = nil, colorIndex: Int = 0, status: String = "last seen recently") {
        self.name = name
        self.avatar = avatar
        self.emoji = emoji
        self.colorIndex = colorIndex
        self.status = status
    }

    public var initials: String {
        let parts = name.split(separator: " ").prefix(2)
        return parts.compactMap { $0.first.map(String.init) }.joined().uppercased()
    }
}

/// One reaction on a message: the emoji and everyone who put it.
public struct DemoReaction: Hashable, Sendable {
    public var emoji: String
    public var peers: [DemoPeer]
    /// The user's own reaction.
    public var isChosen: Bool

    public init(_ emoji: String, by peers: [DemoPeer], isChosen: Bool = false) {
        self.emoji = emoji
        self.peers = peers
        self.isChosen = isChosen
    }
}

/// A voice message's audio: a file in the app bundle, with what Telegram sends along with it — the length and a
/// waveform of 100 samples, 0...31 each, whatever the length (ManagedAudioRecorder.swift:675, :760).
public struct DemoVoice: Hashable, Sendable {
    public var file: String
    public var duration: TimeInterval
    public var waveform: [UInt8]

    /// Reads the length and the waveform from the file (see `VoiceAudio`).
    public init(file: String) {
        let info = VoiceAudio.info(for: file)
        self.file = file
        self.duration = info.duration
        self.waveform = info.waveform
    }
}

/// An interactive emoji (Telegram's `TelegramMediaDice`): a lone 🎲, 🎯, 🏀, ⚽, 🎳 or 🎰 sent from the input field
/// goes out as one (ChatControllerNode.swift:5374-5376), and the server rolls its value. It is shown without a bubble,
/// like a sticker.
public struct DemoDice: Hashable, Sendable {
    public var emoji: String
    /// What the server rolled; 0 while it is still rolling.
    public var value: Int

    public init(emoji: String, value: Int) {
        self.emoji = emoji
        self.value = value
    }
}

public struct DemoMessage: Hashable, Sendable, Identifiable {
    public enum Status: Hashable, Sendable { case sending, sent, read }

    public var id: UUID
    public var text: String
    public var isOutgoing: Bool
    public var date: Date
    public var status: Status
    /// Name shown above incoming messages in groups.
    public var author: String?
    /// A photo message: the images' file names in the app bundle ("boat.jpg"); two or more make an album. The text
    /// is not shown with them. A single ".gif" is a GIF: it plays on a loop and carries the "GIF" badge.
    public var photos: [String]
    public var photo: String? { photos.first }
    public var isGIF: Bool { photos.count == 1 && photos[0].lowercased().hasSuffix(".gif") }
    /// A message that is still being typed and already shows in the chat: Telegram's live typing draft
    /// (TelegramCore/Sources/ApiUtils/TypingDraftMessageAttribute.swift; it comes with the typing action
    /// sendMessageTextDraftAction). It is an ordinary message of its author, with their avatar and name, but has no
    /// time yet. `ChatViewController.finishDraft` turns it into the sent message.
    public var isTypingDraft = false
    /// Reactions, shown as buttons under the text.
    public var reactions: [DemoReaction] = []
    /// A voice message. The text is not shown with it.
    public var voice: DemoVoice?
    /// An interactive emoji (see `DemoDice`). The text is not shown with it.
    public var dice: DemoDice?

    public init(_ text: String, outgoing: Bool, at time: String, status: Status = .read, author: String? = nil, day: Int = 0) {
        self.id = UUID()
        self.text = text
        self.isOutgoing = outgoing
        self.date = DemoMessage.date(time, dayOffset: day)
        self.status = status
        self.author = author
        self.photos = []
    }

    public init(id: UUID = UUID(), text: String, isOutgoing: Bool, date: Date, status: Status = .read, author: String? = nil,
                photo: String? = nil, photos: [String] = []) {
        self.id = id
        self.text = text
        self.isOutgoing = isOutgoing
        self.date = date
        self.status = status
        self.author = author
        self.photos = photo.map { [$0] + photos } ?? photos
    }

    /// A voice message: an audio file in the app bundle ("boat-trip.m4a").
    public static func voice(_ file: String, outgoing: Bool, at time: String, status: Status = .read, author: String? = nil, day: Int = 0) -> DemoMessage {
        var message = DemoMessage("", outgoing: outgoing, at: time, status: status, author: author, day: day)
        message.voice = DemoVoice(file: file)
        return message
    }

    /// An interactive emoji with the value the server rolled.
    public static func dice(_ emoji: String, value: Int, outgoing: Bool, date: Date = Date(), status: Status = .read, author: String? = nil) -> DemoMessage {
        var message = DemoMessage(text: "", isOutgoing: outgoing, date: date, status: status, author: author)
        message.dice = DemoDice(emoji: emoji, value: value)
        return message
    }

    /// A typing draft by `author` (see `isTypingDraft`). The text is what they have typed so far, if they share it.
    public static func typingDraft(_ text: String = "", author: String?, date: Date = Date()) -> DemoMessage {
        var message = DemoMessage(text: text, isOutgoing: false, date: date, author: author)
        message.isTypingDraft = true
        return message
    }

    /// "12:41" today (or `dayOffset` days ago).
    static func date(_ time: String, dayOffset: Int) -> Date {
        let parts = time.split(separator: ":").compactMap { Int($0) }
        var components = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        components.hour = parts.first ?? 12
        components.minute = parts.count > 1 ? parts[1] : 0
        let day = Calendar.current.date(from: components) ?? Date()
        return Calendar.current.date(byAdding: .day, value: -dayOffset, to: day) ?? day
    }
}

public struct DemoChat: Hashable, Sendable, Identifiable {
    public var id: UUID
    public var peer: DemoPeer
    public var messages: [DemoMessage]
    public var unreadCount: Int
    public var isPinned: Bool
    public var isMuted: Bool
    /// A group's other members: the people behind `DemoMessage.author`. Empty for a private chat.
    /// With members the chat is laid out as a group: avatars beside incoming messages, author names in the bubbles.
    public var members: [DemoPeer]
    public var isGroup: Bool { !members.isEmpty }

    public init(peer: DemoPeer, messages: [DemoMessage], members: [DemoPeer] = [], unreadCount: Int = 0, isPinned: Bool = false, isMuted: Bool = false) {
        self.id = UUID()
        self.peer = peer
        self.messages = messages
        self.members = members
        self.unreadCount = unreadCount
        self.isPinned = isPinned
        self.isMuted = isMuted
    }

    /// The member who wrote a message (`DemoMessage.author` is the member's name).
    public func member(named name: String?) -> DemoPeer? {
        guard let name else { return nil }
        return members.first { $0.name == name }
    }
}

/// A concept hooks into the chat through this. Install as many as you need; they get the chat once it is laid out.
@MainActor
public protocol ChatFeature: AnyObject {
    func chatDidLoad(_ chat: ChatViewController)
}
