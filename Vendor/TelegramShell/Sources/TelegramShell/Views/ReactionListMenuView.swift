import UIKit

/// The list of people a message's menu item "2/8 Reacted" opens: who reacted, with what, and who only read it.
/// Source: submodules/Components/ReactionListContextMenuContent/Sources/ReactionListContextMenuContent.swift —
/// rows of 56pt with 5pt above the first and below the last (:979-980, :1124); a 30pt avatar at x 20 (:556-558, :679);
/// the name in regular 17 at x 60 (:686-688, :735); under it, 2pt lower, the time in regular 15 at x 78 with a
/// 16pt-wide icon at x 60: the double check for a read, a heart for a reaction (:719-747); the reaction itself in a
/// 22pt box 37pt from the right edge (:763-771); no separators; reactors first, then those who only read (:785-794).
/// The panel is 280pt wide (:1402), glass with a radius of min(30, height / 2)
/// (ContextControllerActionsStackNode.swift:1580). Its "Back" row and reaction tabs belong to the menu it is pushed
/// from and are not part of this view.
/// Telegram draws the reaction's own sticker; here it is the system emoji.
public final class ReactionListMenuView: UIView {
    public struct Item {
        public var peer: DemoPeer
        /// The reaction they gave, if any.
        public var emoji: String?
        /// When they reacted, or read the message.
        public var date: Date

        public init(peer: DemoPeer, emoji: String? = nil, date: Date) {
            self.peer = peer
            self.emoji = emoji
            self.date = date
        }
    }

    public static let width: CGFloat = 280
    public static let rowHeight: CGFloat = 56
    private static let verticalPadding: CGFloat = 5
    private static let avatarSize: CGFloat = 30

    public let items: [Item]
    private let glass = GlassView()
    private let scrollView = UIScrollView()
    private var avatarViews: [AvatarView] = []

    /// The height the list wants: all its rows, or as many as fit.
    public static func height(for count: Int, maxHeight: CGFloat) -> CGFloat {
        min(maxHeight, verticalPadding * 2 + rowHeight * CGFloat(count))
    }

    public init(items: [Item], theme: Theme) {
        self.items = items
        super.init(frame: .zero)
        glass.tint = theme.glassTint
        addSubview(glass)
        scrollView.showsVerticalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never
        glass.contentView.addSubview(scrollView)

        // contextMenu.primaryColor / secondaryColor: black and black @0.5 in Day, white and white @0.5 in Night
        // (DefaultDayPresentationTheme.swift:1050-1051, DefaultDarkPresentationTheme.swift:773-774).
        let primary: UIColor = theme.isDark ? .white : .black
        let secondary = primary.withAlphaComponent(0.5)
        let nameFont = UIFont.systemFont(ofSize: 17)
        let timeFont = UIFont.systemFont(ofSize: 15)
        for (index, item) in items.enumerated() {
            let row = UIView(frame: CGRect(x: 0, y: Self.verticalPadding + CGFloat(index) * Self.rowHeight,
                                           width: Self.width, height: Self.rowHeight))
            let avatar = AvatarView(peer: item.peer)
            avatar.frame = CGRect(x: 20, y: (Self.rowHeight - Self.avatarSize) / 2, width: Self.avatarSize, height: Self.avatarSize)
            row.addSubview(avatar)
            avatarViews.append(avatar)

            let name = UILabel()
            name.font = nameFont
            name.textColor = primary
            name.text = item.peer.name
            let time = UILabel()
            time.font = timeFont
            time.textColor = secondary
            time.text = Self.timeText(item.date)
            let nameHeight = ceil(nameFont.lineHeight), timeHeight = ceil(timeFont.lineHeight)
            // The name and the time, 2pt apart, centred as a block.
            let top = floor((Self.rowHeight - nameHeight - 2 - timeHeight) / 2)
            let nameRight = Self.width - 16 - (item.emoji == nil ? 0 : 32)
            name.frame = CGRect(x: 60, y: top, width: nameRight - 60, height: nameHeight)
            time.frame = CGRect(x: 78, y: name.frame.maxY + 2, width: nameRight - 78, height: timeHeight)
            row.addSubview(name)
            row.addSubview(time)

            let icon = UIImageView(image: Graphics.asset(item.emoji == nil ? "TGMenuReadIcon" : "TGMenuReactionIcon"))
            icon.tintColor = secondary
            icon.contentMode = .topLeft
            let iconSize = item.emoji == nil ? CGSize(width: 16, height: 12) : CGSize(width: 16, height: 16)
            // 4pt below the time line's top, less a pixel; the heart 2pt and a pixel higher (:741-747).
            let iconY = time.frame.minY + 4 - Metrics.pixel - (item.emoji == nil ? 0 : 2 + Metrics.pixel)
            icon.frame = CGRect(origin: CGPoint(x: 60, y: iconY), size: iconSize)
            row.addSubview(icon)

            if let emoji = item.emoji {
                let reaction = UILabel()
                reaction.text = emoji
                reaction.font = .systemFont(ofSize: 19)
                reaction.textAlignment = .center
                reaction.frame = CGRect(x: Self.width - 37 - 2, y: (Self.rowHeight - 26) / 2, width: 26, height: 26)
                row.addSubview(reaction)
            }
            scrollView.addSubview(row)
        }
        scrollView.contentSize = CGSize(width: Self.width, height: Self.verticalPadding * 2 + Self.rowHeight * CGFloat(items.count))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// "today at 14:05" (Chat.MessageSeenTimestamp.TodayAt / YesterdayAt, Localizable.strings:9092-9094).
    static func timeText(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "today at \(timeFormatter.string(from: date))" }
        if calendar.isDateInYesterday(date) { return "yesterday at \(timeFormatter.string(from: date))" }
        return "\(dayFormatter.string(from: date)) at \(timeFormatter.string(from: date))"
    }

    // Made once: a formatter is slow to make, and the list is built as the finger lifts.
    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateFormat = "MMM d"
        return formatter
    }()

    public override func layoutSubviews() {
        super.layoutSubviews()
        glass.frame = bounds
        glass.cornerRadius = min(30, bounds.height / 2)
        scrollView.frame = bounds
    }

    /// The avatar of a row, for a concept that brings avatars in from elsewhere.
    public func avatarView(at index: Int) -> UIView? {
        avatarViews.indices.contains(index) ? avatarViews[index] : nil
    }

    /// Where a row's avatar is in this view's coordinates, whatever transform the view has, or nil if the row is
    /// scrolled out of sight.
    public func avatarFrame(at index: Int) -> CGRect? {
        guard items.indices.contains(index) else { return nil }
        let y = Self.verticalPadding + CGFloat(index) * Self.rowHeight + (Self.rowHeight - Self.avatarSize) / 2 - scrollView.contentOffset.y
        let frame = CGRect(x: 20, y: y, width: Self.avatarSize, height: Self.avatarSize)
        return bounds.contains(frame) ? frame : nil
    }
}
