import UIKit

/// Telegram's chat screen in plain UIKit. Messages are plain views in a scroll view (no cell reuse),
/// so a concept can grab, snapshot, move or animate any bubble directly.
public final class ChatViewController: UIViewController, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    public private(set) var chat: DemoChat
    public private(set) var theme: Theme = .dayClassic

    public let wallpaperView: WallpaperView
    public let scrollView = UIScrollView()
    /// Messages live here; it is the scroll view's content.
    public let contentView = UIView()
    /// Telegram's edge effect: the wallpaper over the content under the header and under the input panel.
    public let topEdgeView: WallpaperEdgeView
    public let bottomEdgeView: WallpaperEdgeView

    /// The shape of a wallpaper edge effect: where it is, how long its fade is, how much it covers.
    public struct EdgeShape {
        public var frame: CGRect
        public var fade: CGFloat
        public var alpha: CGFloat

        public init(frame: CGRect, fade: CGFloat, alpha: CGFloat) {
            self.frame = frame
            self.fade = fade
            self.alpha = alpha
        }
    }
    /// A feature that changes what sits at the screen's edges (hides the input panel, floats something under the
    /// header) can reshape the edge effects. Applied at once and on every layout; nil restores the chat's own.
    public var topEdgeOverride: EdgeShape? {
        didSet { if let shape = topEdgeOverride { topEdgeView.update(frame: shape.frame, screen: view.bounds, edgeSize: shape.fade, alpha: shape.alpha) } else { view.setNeedsLayout() } }
    }
    public var bottomEdgeOverride: EdgeShape? {
        didSet { if let shape = bottomEdgeOverride { bottomEdgeView.update(frame: shape.frame, screen: view.bounds, edgeSize: shape.fade, alpha: shape.alpha) } else { view.setNeedsLayout() } }
    }
    public let headerView: ChatHeaderView
    /// The player bar under the header: there while a voice message of this chat is loaded (see `VoicePlayerBar`).
    public let voiceBar = VoicePlayerBar()
    public private(set) var voiceBarShown = false
    public let inputPanel = InputPanelView()
    /// The round "scroll to the latest messages" button over the input panel's right edge
    /// (ChatHistoryNavigationButtonNode.swift, ChatHistoryNavigationButtons.swift).
    public let downButton = GlassButton(icon: ChatViewController.downChevron)
    /// A feature that hides the chat (zooms out of it) turns the button off here.
    public var downButtonSuppressed = false { didSet { updateDownButton(animated: true) } }
    private var downButtonShown = false
    /// Above everything (header and input included). Put overlays of a concept here.
    public let overlayView = PassthroughView()

    /// Holding Send: Telegram's ContextGesture fires 0.12 + 0.2 s after touch-down (Display/Source/ContextGesture.swift:77,
    /// :153-176) and opens the send options (SendMenuView). A concept can add its own target to follow the finger.
    public let sendMenuGesture = UILongPressGestureRecognizer()
    public private(set) var sendMenu: SendMenuView?
    private var sendMenuWindow: UIWindow?
    /// Scheduling a message (from the send options or a concept). nil: the field clears and the scheduled-messages
    /// clock appears (Telegram then also opens the scheduled messages, which this shell doesn't have).
    public var onScheduleMessage: ((String, Date) -> Void)?

    public private(set) var messageViews: [MessageView] = []
    public private(set) var dateHeaderViews: [DateHeaderView] = []

    /// A group's avatars: one beside each run of a member's messages, level with the run's last bubble. It stays on
    /// screen while the run scrolls by (ChatMessageAvatarHeader in ChatMessageDateHeader.swift: a list header that
    /// sticks to the bottom, :1056-1057; ListView.swift:4070-4079).
    public struct RunAvatar {
        public let view: AvatarView
        public let peer: DemoPeer
        public let first: MessageView
        public let last: MessageView
    }
    public private(set) var runAvatars: [RunAvatar] = []
    /// Avatar views by the id of their run's first message, so a run that grows keeps its view.
    private var runAvatarViews: [UUID: AvatarView] = [:]

    /// Room kept free below the last message, for something a concept draws there itself.
    public var trailingContentHeight: CGFloat = 0
    /// Room kept free right under a message's bubble (before the usual gap to the next one), by message id: for
    /// something a concept hangs under a bubble. Call `relayout()` after changing it.
    public var accessoryHeights: [UUID: CGFloat] = [:]
    /// Called after every layout of the messages: their frames may have moved.
    public var onLayoutMessages: (() -> Void)?
    /// Called with the bubble of every message the user sends.
    public var onSend: ((MessageView) -> Void)?
    /// How long after sending the checks turn to "read". nil: never by themselves (a concept that decides who read
    /// what turns them itself with `MessageView.update(status:)`).
    public var outgoingReadDelay: TimeInterval? = 1.2

    /// The emoji that go out as an interactive emoji when sent alone (`DemoDice`): the server's list, which Telegram
    /// reads from its config (`interactiveEmojis`, ChatControllerNode.swift:5374). A concept can add its own.
    public var interactiveEmojis: Set<String> = ["🎲", "🎯", "🏀", "⚽", "🎳", "🎰"]
    /// The server's roll for an interactive emoji that was sent. Default: 1...6 (1...64 for 🎰).
    public var rollDice: ((String) -> Int)?
    /// The content of an interactive emoji's message (see `MessageView.diceView`); nil keeps the large emoji.
    /// Called for every message view made after the features are installed.
    public var makeDiceContent: ((MessageView) -> UIView?)?

    private let features: [ChatFeature]
    private var didInstallFeatures = false
    private let keyboardTracker = UIView()

    public init(chat: DemoChat, features: [ChatFeature] = []) {
        self.chat = chat
        self.features = features
        wallpaperView = WallpaperView(theme: Theme.dayClassic.wallpaper)
        headerView = ChatHeaderView(peer: chat.peer)
        topEdgeView = WallpaperEdgeView(edge: .top, theme: Theme.dayClassic.wallpaper)
        bottomEdgeView = WallpaperEdgeView(edge: .bottom, theme: Theme.dayClassic.wallpaper)
        super.init(nibName: nil, bundle: nil)
        hidesBottomBarWhenPushed = true
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: Lifecycle

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        view.addSubview(wallpaperView)
        scrollView.delegate = self
        scrollView.alwaysBounceVertical = true
        scrollView.keyboardDismissMode = .interactive
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.showsVerticalScrollIndicator = true
        scrollView.addSubview(contentView)
        view.addSubview(scrollView)
        view.addSubview(topEdgeView)
        view.addSubview(bottomEdgeView)
        view.addSubview(headerView)
        voiceBar.alpha = 0
        voiceBar.isHidden = true
        view.addSubview(voiceBar)
        VoicePlayer.shared.observe(self) { [weak self] in self?.updateVoiceBar(animated: true) }
        view.addSubview(inputPanel)
        view.addSubview(downButton)
        view.addSubview(overlayView)
        downButton.alpha = 0
        downButton.isHidden = true
        downButton.addAction(UIAction { [weak self] _ in self?.scrollToBottom(animated: true) }, for: .touchUpInside)

        // A zero-size view pinned to the keyboard guide: makes UIKit run layout inside the keyboard animation.
        keyboardTracker.isHidden = true
        keyboardTracker.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(keyboardTracker)
        NSLayoutConstraint.activate([
            keyboardTracker.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
            keyboardTracker.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            keyboardTracker.widthAnchor.constraint(equalToConstant: 1),
            keyboardTracker.heightAnchor.constraint(equalToConstant: 1),
        ])

        headerView.onBack = { [weak self] in self?.navigationController?.popViewController(animated: true) }
        inputPanel.onSend = { [weak self] text in self?.send(text: text) }
        sendMenuGesture.minimumPressDuration = 0.32
        sendMenuGesture.addTarget(self, action: #selector(handleSendMenuGesture(_:)))
        inputPanel.sendButton.addGestureRecognizer(sendMenuGesture)
        inputPanel.onHeightChange = { [weak self] in
            UIView.animate(springDuration: 0.3, bounce: 0) { self?.view.setNeedsLayout(); self?.view.layoutIfNeeded() }
        }

        for message in chat.messages { messageViews.append(makeMessageView(message)) }
        applyTheme()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _: UITraitCollection) in
            self.applyTheme()
        }
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        navigationController?.interactivePopGestureRecognizer?.delegate = self
    }

    public override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if navigationController?.viewControllers.contains(self) != true {
            navigationController?.setNavigationBarHidden(false, animated: animated)
        }
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        (navigationController?.viewControllers.count ?? 0) > 1
    }

    private var lastLayoutWidth: CGFloat = 0

    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let bounds = view.bounds
        wallpaperView.frame = bounds
        overlayView.frame = bounds
        scrollView.frame = bounds

        let headerHeight = view.safeAreaInsets.top + ChatHeaderView.barHeight
        headerView.frame = CGRect(x: 0, y: 0, width: bounds.width, height: headerHeight)
        // HeaderPanelContainerComponent: 16pt from the sides. 12pt below the title capsule (measured on a recording
        // of Telegram, 2026-11-27: capsule bottom at 107.3pt, panel top at 119.3pt), which is 6pt below this bar.
        let voiceBarFrame = CGRect(x: view.safeAreaInsets.left + 16, y: headerHeight + 6,
                                   width: bounds.width - view.safeAreaInsets.left - view.safeAreaInsets.right - 32, height: VoicePlayerBar.height)
        voiceBar.bounds = CGRect(origin: .zero, size: voiceBarFrame.size)
        voiceBar.center = CGPoint(x: voiceBarFrame.midX, y: voiceBarFrame.midY)

        // Before the keyboard layout guide has resolved (the first passes at launch) the tracker sits at the top:
        // that is not a keyboard. Without this the input panel starts above the screen and the bottom edge effect,
        // which hangs off it, covers the whole chat for a few frames.
        let keyboardTop = keyboardTracker.frame.maxY > bounds.height / 4 ? keyboardTracker.frame.maxY : bounds.height
        let restingBottom = bounds.height - view.safeAreaInsets.bottom
        let panelBottom = min(restingBottom, keyboardTop) - Metrics.inputBottomGap
        let panelHeight = inputPanel.panelHeight
        inputPanel.frame = CGRect(x: 0, y: panelBottom - panelHeight, width: bounds.width, height: panelHeight)

        // ChatControllerNode: top down to the list's top inset + 34 (at least 100 tall), 80pt fade;
        // bottom from 20 above the input panel to the screen bottom (at least 100 tall), 60pt fade.
        // ChatControllerNode: 40pt, 8 from the right edge, 20 above the input panels.
        let downSize: CGFloat = 40
        downButton.bounds = CGRect(x: 0, y: 0, width: downSize, height: downSize)
        downButton.center = CGPoint(x: bounds.width - view.safeAreaInsets.right - 8 - downSize / 2,
                                    y: inputPanel.frame.minY - 20 - downSize / 2)

        let topExtent = headerHeight + 34
        let topHeight = max(100, topExtent)
        // edgeEffectAlpha: 0.85 over a single-color wallpaper, 0.75 otherwise.
        let edgeAlpha: CGFloat = theme.wallpaper.plainColor != nil ? 0.85 : 0.75
        let top = topEdgeOverride ?? EdgeShape(frame: CGRect(x: 0, y: topExtent - topHeight, width: bounds.width, height: topHeight),
                                               fade: 80, alpha: edgeAlpha)
        topEdgeView.update(frame: top.frame, screen: bounds, edgeSize: top.fade, alpha: top.alpha)
        let bottomTop = inputPanel.frame.minY - 20
        let bottom = bottomEdgeOverride ?? EdgeShape(frame: CGRect(x: 0, y: bottomTop, width: bounds.width, height: max(100, bounds.height - bottomTop)),
                                                     fade: 60, alpha: edgeAlpha)
        bottomEdgeView.update(frame: bottom.frame, screen: bounds, edgeSize: bottom.fade, alpha: bottom.alpha)

        let wasAtBottom = isAtBottom
        if lastLayoutWidth != bounds.width {
            lastLayoutWidth = bounds.width
            layoutMessages()
            updateInsets()
            scrollToBottom(animated: false)
        } else {
            updateInsets()
            if wasAtBottom { scrollToBottom(animated: false) }
        }
        updateScrollDependentViews()

        if !didInstallFeatures {
            didInstallFeatures = true
            features.forEach { $0.chatDidLoad(self) }
        }
    }

    // MARK: Theme

    private func applyTheme() {
        theme = Theme.current(for: traitCollection)
        wallpaperView.setTheme(theme.wallpaper)
        wallpaperView.layoutIfNeeded()
        for edge in [topEdgeView, bottomEdgeView] {
            edge.wallpaper.setTheme(theme.wallpaper)
            edge.wallpaper.layoutIfNeeded()
        }
        headerView.apply(theme)
        voiceBar.apply(theme)
        inputPanel.apply(theme)
        downButton.glass.tint = theme.glassTint
        downButton.iconView.tintColor = theme.controlColor
        messageViews.forEach { $0.apply(theme) }
        // Text is drawn with its color baked in: relayout re-renders it and rebuilds the date pills.
        layoutMessages()
        updateScrollDependentViews()
        view.setNeedsLayout()
    }

    // MARK: Layout

    /// The member behind an incoming group message; nil in a private chat and for the user's own messages.
    public func sender(of message: DemoMessage) -> DemoPeer? {
        guard chat.isGroup, !message.isOutgoing, let author = message.author else { return nil }
        return chat.member(named: author) ?? DemoPeer(name: author)
    }

    private func makeMessageView(_ message: DemoMessage) -> MessageView {
        let messageView = MessageView(message: message, position: .single, theme: theme, sender: sender(of: message))
        if message.dice != nil, let content = makeDiceContent?(messageView) {
            messageView.setDiceContent(content)
        }
        if let voiceView = messageView.voiceView {
            voiceView.setTitle(message.isOutgoing ? "You" : sender(of: message)?.name ?? chat.peer.name)
            // A drag along the waveform is the waveform's, not the list's (Telegram:
            // `disablesInteractiveTransitionGestureRecognizer`, AudioWaveformComponent.swift:223).
            scrollView.panGestureRecognizer.require(toFail: voiceView.waveformView.panRecognizer)
        }
        return messageView
    }

    private func messageLayout(for messageView: MessageView, width: CGFloat) -> MessageView.Layout {
        let starts = messageView.position == .single || messageView.position == .first
        return MessageView.layout(message: messageView.message, width: width, safeInsets: view.safeAreaInsets,
                                  plainWallpaper: theme.wallpaper.plainColor != nil,
                                  sender: messageView.sender, showsAuthor: starts && messageView.sender != nil,
                                  revealedCount: messageView.revealedCount)
    }

    private func sameGroup(_ a: DemoMessage, _ b: DemoMessage) -> Bool {
        a.isOutgoing == b.isOutgoing && a.author == b.author
            && Calendar.current.isDate(a.date, inSameDayAs: b.date)
            && abs(a.date.timeIntervalSince(b.date)) < 10 * 60
    }

    private func position(at i: Int, in messages: [DemoMessage]) -> BubblePosition {
        let prev = i > 0 && sameGroup(messages[i - 1], messages[i])
        let next = i < messages.count - 1 && sameGroup(messages[i], messages[i + 1])
        switch (prev, next) {
        case (false, false): return .single
        case (false, true): return .first
        case (true, true): return .middle
        case (true, false): return .last
        }
    }

    public static func dateTitle(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "Today" }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = "MMMM d"
        return f.string(from: date)
    }

    /// Lays out all bubbles and date headers top to bottom. Call after changing messages yourself.
    public func layoutMessages() {
        let width = view.bounds.width
        guard width > 0 else { return }
        dateHeaderViews.forEach { $0.removeFromSuperview() }
        dateHeaderViews = []

        var y: CGFloat = 0
        var previous: DemoMessage?
        let messages = messageViews.map(\.message)
        for (i, messageView) in messageViews.enumerated() {
            let message = messageView.message
            if previous == nil || !Calendar.current.isDate(previous!.date, inSameDayAs: message.date) {
                let header = DateHeaderView(text: Self.dateTitle(message.date))
                // The pills are made anew on every layout: inside an animation block they must not fly in.
                UIView.performWithoutAnimation {
                    header.apply(theme, wallpaper: wallpaperView)
                    header.frame = CGRect(x: 0, y: y, width: width, height: Metrics.dateHeaderHeight)
                    contentView.insertSubview(header, at: 0)
                    header.layoutIfNeeded()
                }
                dateHeaderViews.append(header)
                y += Metrics.dateHeaderHeight
            } else if let previous {
                y += sameGroup(previous, message) ? Metrics.mergedSpacing : Metrics.groupSpacing
            }
            messageView.update(position: position(at: i, in: messages))
            if messageView.superview == nil { contentView.addSubview(messageView) }
            let layout = messageLayout(for: messageView, width: width)
            messageView.bounds = CGRect(x: 0, y: 0, width: width, height: layout.height)
            messageView.center = CGPoint(x: width / 2, y: y + layout.height / 2)
            messageView.apply(layout, width: width)
            y += layout.height + (accessoryHeights[message.id] ?? 0)
            previous = message
        }
        y += trailingContentHeight
        y += Metrics.groupSpacing
        // Never inside an animation: a shorter content makes the scroll view pull its offset back at once, and in
        // an animation block that becomes an animation of its own on top of `slideContent`'s.
        UIView.performWithoutAnimation {
            contentView.frame = CGRect(x: 0, y: 0, width: width, height: y)
            scrollView.contentSize = CGSize(width: width, height: y)
        }
        rebuildRunAvatars()
        // Frames moved: which views are near the screen has to be worked out again (a relayout that doesn't end
        // in a scroll, like a theme change at launch, would otherwise leave everything hidden).
        updateScrollDependentViews()
        onLayoutMessages?()
    }

    /// Where the content ends below the last message, before `trailingContentHeight`: the top of a concept's own row.
    public var messagesEndY: CGFloat {
        guard let last = messageViews.last else { return 0 }
        return last.center.y + last.bounds.height / 2
    }

    /// How a change of layout is animated.
    public enum LayoutTransition {
        /// As `UIView.animate(springDuration:bounce:)`.
        case spring(duration: TimeInterval, bounce: CGFloat = 0)
        /// Telegram's `.animated(duration:, curve: .easeInOut)`.
        case easeInOut(duration: TimeInterval)

        @MainActor
        fileprivate func animate(_ animations: @escaping () -> Void, completion: ((Bool) -> Void)? = nil) {
            switch self {
            case let .spring(duration, bounce):
                UIView.animate(springDuration: duration, bounce: bounce, animations: animations, completion: completion)
            case let .easeInOut(duration):
                UIView.animate(withDuration: duration, delay: 0, options: .curveEaseInOut, animations: animations, completion: completion)
            }
        }

        /// The same motion for a layer's property, from `-delta` to 0 on top of its value.
        @MainActor
        fileprivate func additive(keyPath: String, delta: CGFloat) -> CAAnimation {
            let animation: CABasicAnimation
            switch self {
            case let .spring(duration, bounce):
                let spring = CASpringAnimation(perceptualDuration: duration, bounce: bounce)
                spring.duration = spring.settlingDuration
                animation = spring
            case let .easeInOut(duration):
                animation = CABasicAnimation()
                animation.duration = duration
                animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            }
            animation.keyPath = keyPath
            animation.fromValue = -delta
            animation.toValue = 0
            animation.isAdditive = true
            return animation
        }
    }

    /// Lays the messages out again and keeps the chat at the bottom if it was there. With a transition the bubbles
    /// move to their new places and the chat slides.
    public func relayout(_ transition: LayoutTransition? = nil) {
        let wasAtBottom = isAtBottom
        guard let transition else {
            layoutMessages()
            updateInsets()
            if wasAtBottom { scrollToBottom(animated: false) }
            return
        }
        let before = contentSnapshot()
        transition.animate {
            self.layoutMessages()
            self.settleScroll(atBottom: wasAtBottom)
            self.slideContent(from: before, transition: transition)
        }
    }

    /// The scroll position that shows the latest messages.
    private var bottomOffset: CGFloat {
        max(-scrollView.contentInset.top, scrollView.contentSize.height - scrollView.bounds.height + scrollView.contentInset.bottom)
    }

    /// Where the content and the avatars beside it are, before a change that `slideContent` then animates.
    private typealias ContentSnapshot = (offset: CGFloat, avatars: [(view: AvatarView, center: CGPoint)])

    private func contentSnapshot() -> ContentSnapshot {
        (scrollView.contentOffset.y, runAvatars.map { ($0.view, $0.view.center) })
    }

    /// After a layout: the insets for the new content and, if the chat was at the bottom, the scroll position that
    /// keeps it there. Applied at once; `slideContent` animates the difference.
    private func settleScroll(atBottom: Bool) {
        UIView.performWithoutAnimation {
            updateInsets()
            if atBottom, scrollView.contentOffset.y != bottomOffset { scrollView.contentOffset.y = bottomOffset }
        }
    }

    /// Slides the content from where it was at `before` to where it is now; call it inside the transition's own
    /// animation block, after the layout and `settleScroll`.
    ///
    /// The slide is an explicit animation of the scroll view's bounds, because the position does not always change
    /// through the offset: while the messages don't fill the screen they are held at the bottom by a top inset,
    /// and a new inset moves the content at once, outside any animation block.
    private func slideContent(from before: ContentSnapshot, transition: LayoutTransition) {
        // Avatars were just placed for the new scroll position. They go there from where they were, with the same
        // motion, so those that stick to the bottom of the screen stay put while the content slides.
        for (view, old) in before.avatars where view.superview != nil && view.center != old {
            let new = view.center
            UIView.performWithoutAnimation {
                view.layer.removeAnimation(forKey: "position")
                view.center = old
            }
            view.center = new
        }
        let delta = scrollView.contentOffset.y - before.offset
        guard abs(delta) > 0.01 else { return }
        scrollView.layer.add(transition.additive(keyPath: "bounds.origin.y", delta: delta), forKey: nil)
    }

    private func rebuildRunAvatars() {
        var runs: [RunAvatar] = []
        var views: [UUID: AvatarView] = [:]
        var first: MessageView?
        var hasNew = false
        for messageView in messageViews {
            guard let peer = messageView.sender else { first = nil; continue }
            if messageView.position == .single || messageView.position == .first { first = messageView }
            guard messageView.position == .single || messageView.position == .last, let start = first else { continue }
            let avatar = runAvatarViews[start.message.id] ?? AvatarView(peer: peer)
            if avatar.superview == nil {
                hasNew = true
                UIView.performWithoutAnimation {
                    avatar.bounds = CGRect(x: 0, y: 0, width: Metrics.groupAvatarSize, height: Metrics.groupAvatarSize)
                    contentView.addSubview(avatar)
                    avatar.layoutIfNeeded()
                }
            }
            views[start.message.id] = avatar
            runs.append(RunAvatar(view: avatar, peer: peer, first: start, last: messageView))
            first = nil
        }
        for (id, view) in runAvatarViews where views[id] == nil { view.removeFromSuperview() }
        runAvatarViews = views
        runAvatars = runs
        // A new avatar starts in its place: inside an animation block it must not fly in from the corner.
        if hasNew { UIView.performWithoutAnimation { placeRunAvatars() } }
    }

    /// The avatar of the run a message belongs to.
    public func runAvatar(for messageView: MessageView) -> RunAvatar? {
        guard let index = messageViews.firstIndex(where: { $0 === messageView }) else { return nil }
        return runAvatars.first { run in
            guard let a = messageViews.firstIndex(where: { $0 === run.first }),
                  let b = messageViews.firstIndex(where: { $0 === run.last }) else { return false }
            return (a ... b).contains(index)
        }
    }

    /// Where a run's avatar sits when nothing makes it stick: its bottom a pixel below the last bubble's.
    /// A bubble is drawn 1pt inside its frame and a run's outer rows add the unmerged spacing (2 + pixel) to the
    /// frame; the header is the last 34pt of the run and the avatar sits 3pt above its bottom
    /// (ChatMessageDateHeader.swift:1373).
    private func placeRunAvatars() {
        guard !runAvatars.isEmpty else { return }
        let size = Metrics.groupAvatarSize
        let rowInset = 2 + Metrics.pixel
        let visibleBottom = scrollView.contentOffset.y + scrollView.bounds.height - scrollView.contentInset.bottom
        let x = view.safeAreaInsets.left + Metrics.groupAvatarInset
        for run in runAvatars {
            let top = run.first.center.y - run.first.bounds.height / 2 - rowInset
            let bottom = run.last.center.y + run.last.bounds.height / 2 + rowInset
            let headerBottom = max(min(bottom, visibleBottom), top + size)
            run.view.center = CGPoint(x: x + size / 2, y: headerBottom - 3 - size / 2)
        }
    }

    /// The bar comes in when a voice message of this chat is loaded and goes when the player is closed or the message
    /// ends. The list makes room for it (ChatControllerNode.swift:2866-2877: the panel's height + 2).
    private func updateVoiceBar(animated: Bool) {
        let show = VoicePlayer.shared.item.map { item in chat.messages.contains { $0.id == item.messageID } } ?? false
        guard show != voiceBarShown else { return }
        voiceBarShown = show
        let wasAtBottom = isAtBottom
        if show {
            voiceBar.isHidden = false
            voiceBar.transform = CGAffineTransform(translationX: 0, y: -10)
        }
        let apply = {
            self.voiceBar.alpha = show ? 1 : 0
            self.voiceBar.transform = show ? .identity : CGAffineTransform(translationX: 0, y: -10)
            self.updateInsets()
            if wasAtBottom { self.scrollToBottom(animated: false) }
        }
        guard animated else { apply(); voiceBar.isHidden = !show; return }
        UIView.animate(springDuration: 0.3, bounce: 0, animations: apply) { _ in
            if !self.voiceBarShown { self.voiceBar.isHidden = true }
        }
    }

    private func updateInsets() {
        let top = headerView.frame.maxY + 4 + (voiceBarShown ? 6 + VoicePlayerBar.height + 2 : 0)
        let bottom = view.bounds.height - inputPanel.frame.minY + 6
        let visible = view.bounds.height - top - bottom
        // Short chats stick to the bottom, like Telegram's inverted list.
        let extra = max(0, visible - scrollView.contentSize.height)
        scrollView.contentInset = UIEdgeInsets(top: top + extra, left: 0, bottom: bottom, right: 0)
        scrollView.verticalScrollIndicatorInsets = UIEdgeInsets(top: top, left: 0, bottom: bottom, right: 0)
    }

    public var isAtBottom: Bool {
        let maxOffset = scrollView.contentSize.height - scrollView.bounds.height + scrollView.contentInset.bottom
        return scrollView.contentOffset.y >= maxOffset - 2
    }

    public func scrollToBottom(animated: Bool) {
        let offset = max(-scrollView.contentInset.top, scrollView.contentSize.height - scrollView.bounds.height + scrollView.contentInset.bottom)
        if animated {
            // From further than a screen away the latest messages come in from just below the current screen, not
            // past everything in between (Telegram-iOS/submodules/Display/Source/ListView.swift, scrollToItem with
            // directionHint .Down: offset = updatedUpperBound - previousLowerBound).
            let travel = scrollView.bounds.height
            if offset - scrollView.contentOffset.y > travel { scrollView.contentOffset.y = offset - travel }
            // The scroll view's own animation: it reports every frame, so the messages on the way get shown.
            scrollView.setContentOffset(CGPoint(x: 0, y: offset), animated: true)
        } else if scrollView.contentOffset.y != offset {
            // Setting the same offset again would stop an animation that is taking the chat there.
            scrollView.contentOffset.y = offset
        }
    }

    public func scrollViewDidScroll(_ scrollView: UIScrollView) {
        updateScrollDependentViews()
        updateDownButton(animated: true)
    }

    /// Shown once the latest messages are scrolled more than a few lines away; fades and scales in with a spring.
    private func updateDownButton(animated: Bool) {
        let maxOffset = scrollView.contentSize.height - scrollView.bounds.height + scrollView.contentInset.bottom
        let show = !downButtonSuppressed && scrollView.contentOffset.y < maxOffset - 80
        guard show != downButtonShown else { return }
        downButtonShown = show
        if show { downButton.isHidden = false }
        let apply = {
            self.downButton.alpha = show ? 1 : 0
            self.downButton.transform = show ? .identity : CGAffineTransform(scaleX: 0.2, y: 0.2)
        }
        if animated {
            UIView.animate(springDuration: 0.3, bounce: 0, animations: apply) { _ in
                if !self.downButtonShown { self.downButton.isHidden = true }
            }
        } else {
            apply()
            downButton.isHidden = !show
        }
    }

    /// PresentationResourcesChat.chatHistoryNavigationButtonImage: a 1.5pt chevron in 38 × 38.
    static let downChevron: UIImage = UIGraphicsImageRenderer(size: CGSize(width: 38, height: 38)).image { context in
        let c = context.cgContext
        c.setStrokeColor(UIColor.white.cgColor)
        c.setLineWidth(1.5)
        // Drawn there in a bottom-left origin context, at y 22 → 13 → 22.
        c.move(to: CGPoint(x: 9.5, y: 16))
        c.addLine(to: CGPoint(x: 18.5, y: 25))
        c.addLine(to: CGPoint(x: 27.5, y: 16))
        c.strokePath()
    }.withRenderingMode(.alwaysTemplate)

    private func updateScrollDependentViews() {
        // Views more than a screen away stay hidden, so Core Animation doesn't draw them (Telegram's list keeps only
        // visible nodes; with hundreds of messages drawing everything makes the first frame take seconds).
        // Frames stay valid, so features can still measure them.
        let height = max(scrollView.bounds.height, 1)
        let alive = CGRect(x: 0, y: scrollView.contentOffset.y - height, width: view.bounds.width, height: height * 3)
        for messageView in messageViews where messageView.transform.isIdentity {
            messageView.isHidden = !messageView.frame.intersects(alive)
        }
        for header in dateHeaderViews { header.isHidden = !header.frame.intersects(alive) }
        placeRunAvatars()
        for run in runAvatars where run.view.transform.isIdentity { run.view.isHidden = !run.view.frame.intersects(alive) }
        dateHeaderViews.forEach { $0.updatePortal(wallpaper: wallpaperView) }
        if theme.outgoing.fill.count > 1 {
            messageViews.lazy.filter(\.message.isOutgoing).forEach { $0.updateScreenGradient() }
        }
    }

    // MARK: Messages API

    public func messageView(for id: UUID) -> MessageView? {
        messageViews.first { $0.message.id == id }
    }

    /// A bubble laid out exactly as this chat would show it, but not in the chat: for a concept that animates a
    /// message somewhere else (a scheduled message that flies away instead of landing in the list).
    /// Its frame is chat-width and positioned at the origin; `bubbleFrame` is where the bubble sits inside it.
    public func detachedMessageView(for message: DemoMessage) -> MessageView {
        let width = view.bounds.width
        let messageView = makeMessageView(message)
        let layout = messageLayout(for: messageView, width: width)
        messageView.frame = CGRect(x: 0, y: 0, width: width, height: layout.height)
        messageView.apply(layout, width: width)
        return messageView
    }

    /// Adds a message at the bottom. `animated`: the chat scrolls up and the bubble slides in from the input field.
    @discardableResult
    public func insert(_ message: DemoMessage, animated: Bool) -> MessageView {
        insert(message, animated: animated, fromInput: nil)
    }

    private func insert(_ message: DemoMessage, animated: Bool, fromInput source: (glyph: CGPoint, snapshot: UIView?)?) -> MessageView {
        // Typing drafts (someone is still writing them) stay last: a sent message goes in above them.
        var index = chat.messages.count
        if !message.isTypingDraft {
            while index > 0, chat.messages[index - 1].isTypingDraft { index -= 1 }
        }
        chat.messages.insert(message, at: index)
        let messageView = makeMessageView(message)
        messageViews.insert(messageView, at: index)
        if !animated {
            layoutMessages(); updateInsets(); scrollToBottom(animated: false)
            return messageView
        }
        // The chat is laid out with the message and scrolled to it at once; `slideContent` then brings everything
        // there from where it was (a message joining a run moves the run's avatar down, for one).
        let before = contentSnapshot()
        layoutMessages()
        settleScroll(atBottom: true)
        // A new run's avatar comes in with its bubble.
        let newAvatar = runAvatar(for: messageView).flatMap { run in run.first === messageView ? run.view : nil }
        let field = view.convert(inputPanel.fieldView.frame, from: inputPanel)
        let target = view.convert(messageView.bubbleFrame, from: messageView)
        // `target` is where the bubble ends up; the slide starts the content `delta` lower. The slide and the
        // transform animate together, so at t = 0 the bubble's bottom sits on the field's bottom (behind its glass),
        // as if the typed text became the bubble. Incoming: rises a little from below while fading in.
        let delta = scrollView.contentOffset.y - before.offset
        if let source, message.dice != nil {
            // An interactive emoji doesn't slide up as a bubble: it grows out of its glyph in the field. The content
            // starts `delta` lower (the slide below), so the glyph is that much higher in the message's terms.
            func local(_ point: CGPoint) -> CGPoint {
                let p = messageView.convert(point, from: view)
                return CGPoint(x: p.x, y: p.y - delta)
            }
            source.snapshot.map { $0.frame = CGRect(origin: local($0.frame.origin), size: $0.frame.size) }
            messageView.animateDiceFromInput(glyphCenter: local(source.glyph), snapshot: source.snapshot)
            newAvatar?.alpha = 0
            UIView.animate(springDuration: 0.42, bounce: 0.08) {
                self.slideContent(from: before, transition: .spring(duration: 0.42, bounce: 0.08))
                newAvatar?.alpha = 1
            }
            return messageView
        }
        let startY = message.isOutgoing ? field.maxY - target.maxY - delta : 20
        messageView.transform = CGAffineTransform(translationX: 0, y: startY)
        messageView.alpha = message.isOutgoing ? 1 : 0
        newAvatar?.transform = messageView.transform
        newAvatar?.alpha = 0
        UIView.animate(springDuration: 0.42, bounce: 0.08) {
            self.slideContent(from: before, transition: .spring(duration: 0.42, bounce: 0.08))
            messageView.transform = .identity
            messageView.alpha = 1
            newAvatar?.transform = .identity
            newAvatar?.alpha = 1
        }
        return messageView
    }

    /// A typing draft was sent: `message` takes its place in the same bubble, as Telegram does with a live typing
    /// draft. The text that was not shown yet comes in character by character (within 0.3 s, `TextRevealController`),
    /// the bubble follows it with 0.15 s ease-in-out steps, and when it is all there the time fades in over 0.2 s
    /// (ChatMessageTextBubbleContentNode.swift:996-1076).
    @discardableResult
    public func finishDraft(_ id: UUID, with message: DemoMessage) -> MessageView? {
        guard let messageView = messageView(for: id), let index = chat.messages.firstIndex(where: { $0.id == id }) else { return nil }
        let shown = (messageView.message.text as NSString).length
        let length = (message.text as NSString).length
        // It stays the same item of the chat (as a draft and its message do in Telegram's list): same id, so
        // everything attached to the bubble, its run's avatar included, stays.
        var message = message
        message.id = id
        chat.messages[index] = message
        messageView.update(message: message)
        messageView.textView.setText(MessageTextView.attributedString(message.text, color: (message.isOutgoing ? theme.outgoing : theme.incoming).text),
                                     maxWidth: messageLayout(for: messageView, width: view.bounds.width).textMaxWidth)
        messageView.setRevealedCount(min(shown, length), animated: false)
        // The bubble now leaves room for the time, which is still hidden.
        relayout(.easeInOut(duration: 0.15))
        let controller = TextRevealController(initialRevealedCount: min(shown, length), initialLength: length)
        controller.finalize(finalLength: length)
        reveals[message.id] = controller
        if revealLink == nil {
            let link = CADisplayLink(target: self, selector: #selector(revealTick))
            link.add(to: .main, forMode: .common)
            revealLink = link
        }
        return messageView
    }

    /// Sets a message's reactions. `animated`: the bubble makes room with the chat's 0.4 s spring, and new buttons
    /// and avatars come in as Telegram's do (see `MessageView.applyReactions`, `ReactionButtonView`).
    public func setReactions(_ reactions: [DemoReaction], for id: UUID, animated: Bool) {
        guard let messageView = messageView(for: id), let index = chat.messages.firstIndex(where: { $0.id == id }) else { return }
        chat.messages[index].reactions = reactions
        messageView.update(message: chat.messages[index])
        messageView.animatesReactionChanges = animated
        relayout(animated ? .spring(duration: 0.4) : nil)
        messageView.animatesReactionChanges = false
    }

    private var reveals: [UUID: TextRevealController] = [:]
    private var revealLink: CADisplayLink?

    @objc private func revealTick() {
        let now = CACurrentMediaTime()
        for (id, controller) in reveals {
            guard let messageView = messageView(for: id) else { reveals[id] = nil; continue }
            let (count, isComplete) = controller.tick(now: now)
            if isComplete {
                reveals[id] = nil
                messageView.setRevealedCount(nil)
                messageView.setShowsStatus(true, animated: true)
                relayout(.easeInOut(duration: 0.15))
            } else if count != messageView.revealedCount {
                let width = view.bounds.width
                let size = messageLayout(for: messageView, width: width).bubble.size
                messageView.setRevealedCount(count)
                // Only a change of size is worth a layout (a new character within the bubble's width is not).
                if messageLayout(for: messageView, width: width).bubble.size != size { relayout(.easeInOut(duration: 0.15)) }
            }
        }
        if reveals.isEmpty {
            revealLink?.invalidate()
            revealLink = nil
        }
    }

    public func remove(_ id: UUID, animated: Bool) {
        guard let index = messageViews.firstIndex(where: { $0.message.id == id }) else { return }
        let messageView = messageViews.remove(at: index)
        chat.messages.removeAll { $0.id == id }
        let apply = { self.layoutMessages(); self.updateInsets() }
        if animated {
            let wasAtBottom = isAtBottom
            let before = contentSnapshot()
            UIView.animate(springDuration: 0.35, bounce: 0) {
                messageView.alpha = 0
                self.layoutMessages()
                self.settleScroll(atBottom: wasAtBottom)
                self.slideContent(from: before, transition: .spring(duration: 0.35))
            } completion: { _ in messageView.removeFromSuperview() }
        } else {
            messageView.removeFromSuperview()
            apply()
        }
    }

    /// What Send does by default: an outgoing message, the wallpaper turns one phase, checks go read after a moment.
    public func send(text: String) {
        let emoji = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if interactiveEmojis.contains(emoji) {
            let value = rollDice?(emoji) ?? Int.random(in: 1...(emoji == "🎰" ? 64 : 6))
            // The emoji leaves from where it is in the field (see `MessageView.animateDiceFromInput`).
            let source = inputEmojiSource()
            send(DemoMessage.dice(emoji, value: value, outgoing: true, status: .sent), fromInput: source)
            return
        }
        send(DemoMessage(text: text, isOutgoing: true, date: Date(), status: .sent))
    }

    /// Sends a photo or a GIF from the app bundle by file name (see `DemoMessage.photos`), as picking one in the
    /// attachment menu or the GIF panel does.
    @discardableResult
    public func send(photo name: String) -> MessageView {
        send(DemoMessage(text: "", isOutgoing: true, date: Date(), status: .sent, photo: name))
    }

    /// Where the field's text is, for an emoji that leaves it: the centre of its first glyph and a snapshot of the
    /// text, both in this view's coordinates. Telegram takes the same from its input (ChatMessageTransitionNode.Source.textInput).
    private func inputEmojiSource() -> (glyph: CGPoint, snapshot: UIView?)? {
        let textView = inputPanel.textView
        guard let start = textView.position(from: textView.beginningOfDocument, offset: 0),
              let end = textView.position(from: start, offset: (textView.text as NSString).length),
              let range = textView.textRange(from: start, to: end) else { return nil }
        let rect = textView.firstRect(for: range)
        guard !rect.isNull, !rect.isInfinite else { return nil }
        let glyph = textView.convert(CGPoint(x: rect.midX, y: rect.midY), to: view)
        let snapshot = textView.snapshotView(afterScreenUpdates: false)
        snapshot?.frame = textView.convert(textView.bounds, to: view)
        return (glyph, snapshot)
    }

    @discardableResult
    private func send(_ message: DemoMessage, fromInput source: (glyph: CGPoint, snapshot: UIView?)? = nil) -> MessageView {
        let messageView = insert(message, animated: true, fromInput: source)
        wallpaperView.animatePhase()
        topEdgeView.wallpaper.animatePhase()
        bottomEdgeView.wallpaper.animatePhase()
        onSend?(messageView)
        guard let outgoingReadDelay else { return messageView }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(outgoingReadDelay))
            messageView.update(status: .read)
            self.layoutMessages()
        }
        return messageView
    }

    // MARK: Send options

    @objc private func handleSendMenuGesture(_ gesture: UILongPressGestureRecognizer) {
        let point = gesture.location(in: nil)
        switch gesture.state {
        case .began: presentSendMenu()
        case .changed: sendMenu?.trackFinger(point)
        case .ended: sendMenu?.releaseFinger(point)
        default: break
        }
    }

    /// Opens the send options over everything (keyboard included), as holding Send does.
    public func presentSendMenu() {
        let text = inputPanel.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard sendMenu == nil, !text.isEmpty, let scene = view.window?.windowScene else { return }
        let window = UIWindow(windowScene: scene)
        // Above the keyboard's window.
        window.windowLevel = UIWindow.Level(rawValue: 10_000_001)
        window.overrideUserInterfaceStyle = view.window?.overrideUserInterfaceStyle ?? .unspecified
        let root = UIViewController()
        root.view.backgroundColor = .clear
        window.rootViewController = root
        window.isHidden = false

        let textView = inputPanel.textView
        let editor = textView.convert(textView.bounds, to: nil)
        let send = inputPanel.convert(inputPanel.sendCapsuleFrame, to: nil)
        let menu = SendMenuView(frame: window.bounds, text: text, theme: theme, editorFrame: editor, sendFrame: send,
                                safeAreaInsets: view.window?.safeAreaInsets ?? .zero)
        root.view.addSubview(menu)
        // The real text and Send hide under their copies (CS:1412-1422).
        textView.alpha = 0
        inputPanel.sendCapsule.alpha = 0
        let restore = { [weak self] in
            self?.inputPanel.textView.alpha = 1
            self?.inputPanel.sendCapsule.alpha = 1
        }
        menu.onRestoreField = restore
        menu.onDismissed = { [weak self, weak window] in
            restore()
            window?.isHidden = true
            self?.sendMenuWindow = nil
            self?.sendMenu = nil
        }
        menu.onAction = { [weak self, weak menu] action in
            guard let self, let menu else { return }
            menu.dismiss(.outToEmpty)
            switch action {
            case .send, .sendSilently:
                self.inputPanel.text = ""
                self.send(text: text)
            case .schedule:
                self.presentScheduleTimePicker { date in
                    if let date { self.scheduleMessage(text, at: date) }
                }
            }
        }
        sendMenuWindow = window
        sendMenu = menu
        menu.present()
    }

    /// Telegram's schedule sheet. `completion` gets the picked moment, or nil if it was closed.
    public func presentScheduleTimePicker(initial: Date = Date().addingTimeInterval(10 * 60), completion: @escaping (Date?) -> Void) {
        present(ScheduleTimeSheet(theme: theme, initial: initial, completion: completion), animated: true)
    }

    /// Schedules `text` (see `onScheduleMessage`).
    public func scheduleMessage(_ text: String, at date: Date) {
        if let onScheduleMessage {
            onScheduleMessage(text, date)
        } else {
            inputPanel.text = ""
            inputPanel.setHasScheduledMessages(true, animated: true)
        }
    }

    /// An incoming message after a delay, as if the other side replied.
    public func receive(_ text: String, after delay: TimeInterval = 1, author: String? = nil) {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            self.insert(DemoMessage(text: text, isOutgoing: false, date: Date(), author: author), animated: true)
        }
    }
}

/// A view that lets touches through except on its subviews.
public final class PassthroughView: UIView {
    public override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        subviews.contains { !$0.isHidden && $0.alpha > 0.01 && $0.isUserInteractionEnabled && $0.frame.contains(point) }
    }
}
