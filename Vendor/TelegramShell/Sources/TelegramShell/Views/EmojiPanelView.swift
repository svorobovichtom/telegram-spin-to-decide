import AudioToolbox
import Lottie
import UIKit

/// Telegram's entity keyboard (the stickers and emoji panel), which takes the keyboard's place when the sticker or
/// smiley icon in the input field is tapped. Values from Telegram-iOS, paths relative to
/// `submodules/TelegramUI/Components/EntityKeyboard/Sources/` (EK) and
/// `submodules/TelegramUI/Components/ChatEntityKeyboardInputNode/Sources/ChatEntityKeyboardInputNode.swift` (CEK);
/// vertical positions that the sources leave to the layout system are measured on a recording of Telegram
/// (iPhone 402 × 874, dark theme, 2026-12-18) and marked so.
///
/// Two pages, Stickers and Emoji, side by side in a pager (GIFs is in the tab bar but has no page here). Each page
/// has its strip on top, the search row and its groups: Stickers "Recently Used" and the Utya Duck pack, Emoji
/// "Recently Used" and the start of "Emoji" (one group for all Unicode emoji, without category headers:
/// EmojiPagerContentSignals.swift:1262, :1319). Left out: custom emoji and sticker packs from the server, search,
/// sending a sticker, the expanded (full screen) mode.
@MainActor
public final class EmojiPanelView: UIView {
    public enum Tab: Int { case stickers, emoji }

    /// `standardInputHeight` for a 402 × 874 iPhone: keyboard 292, minus 1 on iOS 26, plus the 44pt predictive bar
    /// (Display/Source/DeviceMetrics.swift:401-489); it includes the home indicator. Measured the same in Telegram.
    public static let height: CGFloat = 335

    /// An emoji was tapped.
    public var onEmoji: ((String) -> Void)?
    /// The backspace button (EntityKeyboard.swift:669-704).
    public var onBackspace: (() -> Void)?
    /// The keyboard button on the left of the Emoji page: back to the system keyboard.
    public var onKeyboard: (() -> Void)?

    public var recent: [String] { didSet { emojiPage.groups = emojiGroups } }
    public var emoji: [String] { didSet { emojiPage.groups = emojiGroups } }
    public private(set) var tab: Tab = .emoji

    private let blurView = UIVisualEffectView(effect: UIBlurEffect(style: .dark))
    private let tintView = UIView()
    private let pager = UIView()
    private let stickersPage: Page
    private let emojiPage: Page
    private let bottomFade = CAGradientLayer()
    private let tabs = GlassView()
    private let tabLens = UIView()
    private let tabLabels = ["GIFs", "Stickers", "Emoji"].map { title -> UILabel in
        let label = UILabel()
        label.text = title
        label.font = .systemFont(ofSize: 14, weight: .medium)
        label.textAlignment = .center
        return label
    }
    private let tabButtons = [UIButton(type: .custom), UIButton(type: .custom), UIButton(type: .custom)]
    private let keyboardButton = GlassButton(icon: Graphics.asset("TGEntityInputGlobeIcon"))
    private let backspaceButton = GlassButton(icon: Graphics.asset("TGEntityInputClearIcon"))
    private let settingsButton = GlassButton(icon: Graphics.asset("TGEntityInputSettingsIcon"))

    public init(recent: [String] = EmojiPanelView.defaultRecent, emoji: [String] = EmojiPanelView.smileys) {
        self.recent = recent
        self.emoji = emoji
        stickersPage = Page(kind: .stickers, stripItems: [.recent] + Self.stickerPacks.map { .image($0) })
        emojiPage = Page(kind: .emoji, stripItems: [.recent, .lottie("emojicat_smiles")])
        super.init(frame: .zero)
        // CEK:35, :2023-2035: a blur with the panel colour over it, top corners rounded 30.
        blurView.layer.cornerRadius = 30
        blurView.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        blurView.clipsToBounds = true
        addSubview(blurView)
        tintView.isUserInteractionEnabled = false
        blurView.contentView.addSubview(tintView)

        pager.clipsToBounds = true
        addSubview(pager)
        pager.addSubview(stickersPage)
        pager.addSubview(emojiPage)
        stickersPage.groups = [("Recently Used", Self.recentStickers.map { .sticker($0) }, true),
                               ("Utya Duck", Self.packStickers.map { .sticker($0) }, false)]
        emojiPage.groups = emojiGroups
        emojiPage.onItem = { [weak self] item in
            if case let .emoji(value) = item {
                AudioServicesPlaySystemSound(1104)
                self?.onEmoji?(value)
            }
        }

        layer.addSublayer(bottomFade)
        addSubview(tabs)
        tabLens.isUserInteractionEnabled = false
        tabs.contentView.addSubview(tabLens)
        for (index, (label, button)) in zip(tabLabels, tabButtons).enumerated() {
            tabs.contentView.addSubview(label)
            tabs.contentView.addSubview(button)
            button.addAction(UIAction { [weak self] _ in
                guard let tab = Tab(rawValue: index - 1) else { return }
                self?.select(tab, animated: true)
            }, for: .touchUpInside)
        }
        for button in [keyboardButton, backspaceButton, settingsButton] { addSubview(button) }
        keyboardButton.addAction(UIAction { [weak self] _ in self?.onKeyboard?() }, for: .touchUpInside)
        backspaceButton.addAction(UIAction { [weak self] _ in
            AudioServicesPlaySystemSound(1155)
            self?.onBackspace?()
        }, for: .touchUpInside)
        updateTabState()
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: Content

    /// A plausible "Recently Used" for the demo; concepts set their own.
    public static let defaultRecent = ["😂", "❤️", "👍", "🔥", "🥲", "🙏", "😭", "🤌", "😅", "🥳", "👀", "😎", "🎉", "🤔", "💯", "😍"]
    /// The start of the Unicode "Emoji" group: Smileys & People.
    public static let smileys = Array("😀😃😄😁😆🥹😅😂🤣🥲☺️😊😇🙂🙃😉😌😍🥰😘😗😙😚😋😛😝😜🤪🤨🧐🤓😎🥸🤩🥳😏😒😞😔😟😕🙁☹️😣😖😫😩🥺😢😭😮‍💨😤😠😡🤬🤯😳🥵🥶😱😨😰😥😓🫣🤗🫡🤔🫢🤭🤫🤥😶😐😑😬🫨🫠🙄😯😦😧😮😲🥱😴🤤😪😵🫥🤐🥴🤢🤮🤧😷🤒🤕🤑🤠😈👿👹👺🤡💩👻💀☠️👽👾🤖🎃😺😸😹😻😼😽🙀😿😾").map(String.init)

    /// Stickers: stills of Telegram's own Utya the duck animations (TelegramUI/Resources/Animations/*.tgs),
    /// Telegram's mascot and a real sticker pack, rendered once at 66pt @3x.
    private static let recentStickers = ["Invite", "ClearCache", "Requests", "Banned", "Location", "Passcode", "Cake", "Celebrate", "Files", "Cop"]
        .map { "TGSticker" + $0 }
    private static let packStickers = ["Channel", "Diamond", "HandRestrict", "Devices", "Location", "Requests", "Banned", "Invite", "Files", "Cake"]
        .map { "TGSticker" + $0 }
    private static let stickerPacks = ["TGStickerInvite", "TGStickerCake", "TGStickerCop", "TGStickerDiamond"]

    private var emojiGroups: [(String, [Page.Item], Bool)] {
        (recent.isEmpty ? [] : [("Recently Used", recent.map { .emoji($0) }, true)]) + [("Emoji", emoji.map { .emoji($0) }, false)]
    }

    /// Where an emoji's cell is, in this view's coordinates (the first one, if it is in both groups).
    public func frame(of emoji: String) -> CGRect? {
        layoutIfNeeded()
        return emojiPage.frame(of: .emoji(emoji)).map { emojiPage.convert($0, to: self) }
    }

    /// Where a tab of the bottom bar is, in this view's coordinates.
    public func frame(of tab: Tab) -> CGRect {
        layoutIfNeeded()
        return tabs.contentView.convert(tabLabels[tab.rawValue + 1].frame, to: self)
    }

    /// What a tap on the emoji's cell does (for a scripted demo).
    public func tapEmoji(_ emoji: String) {
        emojiPage.tap(.emoji(emoji))
    }

    // MARK: Tabs

    /// Telegram builds the panel anew each time it opens: on the Emoji page when the field has text, on Stickers
    /// otherwise (ChatControllerNode.swift:4216, `defaultToEmojiTab`).
    public func reset(to tab: Tab) {
        select(tab, animated: false)
        stickersPage.scrollToTop()
        emojiPage.scrollToTop()
    }

    /// Goes to a page: the pages slide, the lens moves to its tab and the side buttons cross-fade, with the
    /// pager's 0.4 s `.spring` curve (PagerComponent.swift:468-501), a cubic bezier (0.38, 0.7, 0.125, 1)
    /// (Display/Source/CAAnimationUtils.swift:186).
    public func select(_ tab: Tab, animated: Bool) {
        self.tab = tab
        guard animated else {
            updateTabState()
            setNeedsLayout()
            layoutIfNeeded()
            return
        }
        let animator = UIViewPropertyAnimator(duration: 0.4, timingParameters: UICubicTimingParameters(
            controlPoint1: CGPoint(x: 0.38, y: 0.7), controlPoint2: CGPoint(x: 0.125, y: 1)))
        animator.addAnimations {
            self.updateTabState()
            self.layoutPager()
            self.layoutTabs()
        }
        animator.startAnimation()
    }

    private func updateTabState() {
        keyboardButton.alpha = tab == .emoji ? 1 : 0
        backspaceButton.alpha = tab == .emoji ? 1 : 0
        settingsButton.alpha = tab == .stickers ? 1 : 0
    }

    // MARK: Theme

    func apply(_ theme: Theme) {
        overrideUserInterfaceStyle = theme.isDark ? .dark : .light
        blurView.effect = UIBlurEffect(style: theme.isDark ? .dark : .light)
        // inputMediaPanel.backgroundColor: day white α0.7 (DefaultDayPresentationTheme.swift:984), night ≈ #242424
        // α0.665 (DefaultDarkPresentationTheme.swift:682, :707).
        tintView.backgroundColor = theme.isDark ? UIColor(rgb: 0x242424).withAlphaComponent(0.665) : UIColor.white.withAlphaComponent(0.7)
        stickersPage.apply(theme)
        emojiPage.apply(theme)
        // panelControlColor: black by day, white at night (EntityKeyboardBottomPanelComponent.swift:71).
        for label in tabLabels { label.textColor = theme.isDark ? .white : .black }
        // The tab group and its lens: darker than the side buttons at night (measured: group ≈ 58, lens ≈ 34 of 255).
        tabs.tint = theme.isDark ? UIColor(white: 0, alpha: 0.35) : theme.glassTint
        tabLens.backgroundColor = theme.isDark ? UIColor.black.withAlphaComponent(0.4) : UIColor.white.withAlphaComponent(0.85)
        for button in [keyboardButton, backspaceButton, settingsButton] {
            button.glass.tint = theme.glassTint
            button.iconView.tintColor = theme.controlColor
        }
        // The bottom fade: the panel colour ×0.8 over 80pt (EntityKeyboardBottomPanelComponent.swift:539-543).
        let fade = tintView.backgroundColor ?? .clear
        bottomFade.colors = [fade.withAlphaComponent(0).cgColor, fade.withAlphaComponent(fade.cgColor.alpha * 0.8).cgColor]
    }

    // MARK: Layout

    public override func layoutSubviews() {
        super.layoutSubviews()
        blurView.frame = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height + 32)
        tintView.frame = blurView.bounds
        pager.frame = bounds
        layoutPager()
        layoutTabs()
    }

    private func layoutPager() {
        let width = bounds.width
        let offset = CGFloat(tab.rawValue) * width
        stickersPage.frame = CGRect(x: -offset, y: 0, width: width, height: bounds.height)
        emojiPage.frame = CGRect(x: width - offset, y: 0, width: width, height: bounds.height)
    }

    /// The bottom bar (EntityKeyboardBottomPanelComponent.swift, EntityKeyboard.swift:724): 40pt glass circles on the
    /// sides, between them the tabs, each its text + 24 wide and overlapping by 8, in a 40pt glass group with the
    /// current one lit, inset 3 (:483-530). Measured: the bar's centre 56pt above the bottom, the circles' centres
    /// 55pt from the sides.
    private func layoutTabs() {
        let width = bounds.width
        let centerY = bounds.height - 56
        bottomFade.frame = CGRect(x: 0, y: bounds.height - 80, width: width, height: 80)
        keyboardButton.frame = CGRect(x: 55 - 20, y: centerY - 20, width: 40, height: 40)
        backspaceButton.frame = CGRect(x: width - 55 - 20, y: centerY - 20, width: 40, height: 40)
        settingsButton.frame = backspaceButton.frame
        for button in [keyboardButton, backspaceButton, settingsButton] {
            button.glass.frame = button.bounds
            button.iconView.frame = button.glass.bounds
        }
        let widths = tabLabels.map { ceil($0.intrinsicContentSize.width) + 24 }
        let total = widths.reduce(0, +) - 8 * CGFloat(widths.count - 1) + 6
        tabs.frame = CGRect(x: (width - total) / 2, y: centerY - 20, width: total, height: 40)
        var x: CGFloat = 3
        for (index, labelWidth) in widths.enumerated() {
            tabLabels[index].frame = CGRect(x: x, y: 6, width: labelWidth, height: 28)
            tabButtons[index].frame = CGRect(x: x, y: 0, width: labelWidth, height: 40)
            x += labelWidth - 8
        }
        let selected = tabLabels[tab.rawValue + 1].frame
        tabLens.frame = CGRect(x: selected.minX, y: 3, width: selected.width, height: 34)
        tabLens.layer.cornerRadius = 17
    }
}

// MARK: - A page

extension EmojiPanelView {
    /// One page of the pager: its strip on top, the search row and the groups, scrolling together under the strip.
    @MainActor
    final class Page: UIView {
        enum Kind { case stickers, emoji }
        enum StripItem { case recent, lottie(String), image(String) }
        enum Item: Equatable { case emoji(String), sticker(String) }

        var groups: [(String, [Item], Bool)] = [] { didSet { rebuild() } }
        var onItem: ((Item) -> Void)?

        private let kind: Kind
        private let scrollView = UIScrollView()
        private let strip = UIView()
        private var stripViews: [UIView] = []
        private let recentHighlight = UIView()
        private let searchField = UIView()
        private let searchIcon = UIImageView(image: Graphics.asset("TGSearchLoupe"))
        private let searchPlaceholder = UILabel()
        private let searchCategories: [UIImageView]
        private var headers: [UILabel] = []
        private var clearIcons: [UIImageView] = []
        private var cells: [(item: Item, view: UIImageView)] = []
        private var theme: Theme?

        init(kind: Kind, stripItems: [StripItem]) {
            self.kind = kind
            // The search row's category icons come from the server (EmojiSearchSearchBarComponent.swift:168-185);
            // these SF Symbols stand in for the first of them (love, approval, disapproval, party, smile).
            searchCategories = ["heart", "hand.thumbsup", "hand.thumbsdown", "party.popper", "face.smiling"].map {
                let view = UIImageView(image: UIImage(systemName: $0, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .regular)))
                view.contentMode = .center
                return view
            }
            super.init(frame: .zero)
            scrollView.showsVerticalScrollIndicator = false
            scrollView.alwaysBounceVertical = true
            scrollView.contentInsetAdjustmentBehavior = .never
            addSubview(scrollView)
            searchField.layer.cornerRadius = 18
            scrollView.addSubview(searchField)
            searchIcon.contentMode = .scaleAspectFit
            searchField.addSubview(searchIcon)
            searchPlaceholder.text = "Search"
            searchPlaceholder.font = .systemFont(ofSize: 17)
            searchField.addSubview(searchPlaceholder)
            for view in searchCategories { searchField.addSubview(view) }
            scrollView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))

            addSubview(strip)
            recentHighlight.isUserInteractionEnabled = false
            strip.addSubview(recentHighlight)
            for item in stripItems {
                switch item {
                case .recent:
                    let view = UIImageView(image: Graphics.asset("TGPanelRecentIcon"))
                    view.contentMode = .scaleAspectFit
                    stripViews.append(view)
                case let .lottie(name):
                    // The Emoji item: its smiley, one of the category Lotties (EntityKeyboardTopPanelComponent.swift:787).
                    if let url = Bundle.module.url(forResource: name, withExtension: "json"),
                       let data = try? Data(contentsOf: url), let animation = try? Lottie.Animation.from(data: data) {
                        let view = AnimationView(animation: animation, configuration: LottieConfiguration(renderingEngine: .mainThread, decodingStrategy: .codable))
                        view.currentProgress = 1
                        view.isUserInteractionEnabled = false
                        stripViews.append(view)
                    }
                case let .image(name):
                    let view = UIImageView(image: UIImage(named: name, in: .module, with: nil))
                    view.contentMode = .scaleAspectFit
                    stripViews.append(view)
                }
            }
            for view in stripViews { strip.addSubview(view) }
        }

        required init?(coder: NSCoder) { fatalError() }

        func scrollToTop() { scrollView.contentOffset = .zero }

        private func rebuild() {
            for cell in cells { cell.view.removeFromSuperview() }
            for view in headers + clearIcons { view.removeFromSuperview() }
            cells = []
            headers = []
            clearIcons = []
            for (title, items, clearable) in groups {
                let header = UILabel()
                // GroupHeaderLayer.swift:215-216, :310: medium 13, uppercased, centred.
                header.text = title.uppercased()
                header.font = .systemFont(ofSize: 13, weight: .medium)
                header.textAlignment = .center
                scrollView.addSubview(header)
                headers.append(header)
                // The Recent group's clear "×" (GroupHeaderLayer.swift:175, :438).
                let clear = UIImageView(image: Graphics.asset("TGGridDismissIcon"))
                clear.contentMode = .center
                clear.isHidden = !clearable
                scrollView.addSubview(clear)
                clearIcons.append(clear)
                for item in items {
                    let view: UIImageView
                    switch item {
                    case let .emoji(value): view = UIImageView(image: Self.image(of: value))
                    case let .sticker(name): view = UIImageView(image: UIImage(named: name, in: .module, with: nil))
                    }
                    view.contentMode = .scaleAspectFit
                    scrollView.addSubview(view)
                    cells.append((item, view))
                }
            }
            if let theme { apply(theme) }
            setNeedsLayout()
        }

        private static var images: [String: UIImage] = [:]

        /// A Unicode emoji as the panel draws it: regular 32 in a 40pt square, centred by its drawn bounds
        /// (EmojiKeyboardItemLayer.swift:277-292).
        private static func image(of emoji: String) -> UIImage {
            if let cached = images[emoji] { return cached }
            let size = CGSize(width: 40, height: 40)
            let text = NSAttributedString(string: emoji, attributes: [.font: UIFont.systemFont(ofSize: 32)])
            let bounds = text.boundingRect(with: size, options: [.usesLineFragmentOrigin], context: nil)
            let image = UIGraphicsImageRenderer(size: size).image { _ in
                text.draw(at: CGPoint(x: (size.width - bounds.width) / 2 - bounds.minX, y: (size.height - bounds.height) / 2 - bounds.minY))
            }
            images[emoji] = image
            return image
        }

        func frame(of item: Item) -> CGRect? {
            layoutIfNeeded()
            guard let cell = cells.first(where: { $0.item == item }) else { return nil }
            return scrollView.convert(cell.view.frame, to: self)
        }

        @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
            let point = recognizer.location(in: scrollView)
            guard let cell = cells.first(where: { $0.view.frame.contains(point) }) else { return }
            tap(cell.item)
        }

        /// EmojiPagerContentComponent.swift:1925-1937: down to 0.7 in 0.08 s, linear, back with the 0.2 s spring.
        func tap(_ item: Item) {
            guard let view = cells.first(where: { $0.item == item })?.view else { return }
            UIView.animate(withDuration: 0.08, delay: 0, options: [.curveLinear, .allowUserInteraction]) {
                view.transform = CGAffineTransform(scaleX: 0.7, y: 0.7)
            } completion: { _ in
                UIView.animate(springDuration: 0.2, bounce: 0.2) { view.transform = .identity }
            }
            onItem?(item)
        }

        func apply(_ theme: Theme) {
            self.theme = theme
            // panelContentVibrantOverlayColor: day #999999 α0.65, night #808080 (DefaultDay…:966, DefaultDark…:689).
            let overlay = theme.isDark ? UIColor(rgb: 0x808080) : UIColor(rgb: 0x999999).withAlphaComponent(0.65)
            for header in headers { header.textColor = overlay }
            for icon in clearIcons { icon.tintColor = overlay }
            // panelContentControlVibrantSelectionColor (EmojiSearchHeaderView.swift:409; measured at night: the field
            // ≈ 13 levels above the panel, fainter than its white α0.1 because of the vibrancy) and the search
            // overlay (EmojiSearchSearchBarComponent.swift:750-762).
            searchField.backgroundColor = theme.isDark ? UIColor.white.withAlphaComponent(0.055) : UIColor(white: 0.85, alpha: 0.1)
            let searchOverlay = theme.isDark ? UIColor(rgb: 0x808080) : UIColor(white: 0.6, alpha: 0.55)
            searchPlaceholder.textColor = searchOverlay
            searchIcon.tintColor = searchOverlay
            for view in searchCategories { view.tintColor = searchOverlay }
            // inputPanel.inputControlColor for Recent: black / white α0.5 (DefaultDay…:952, DefaultDark…:673);
            // panelHighlightedIconBackgroundColor: day #858E99 α0.2, night #808080 α0.25 (EntityKeyboardTopPanelComponent.swift:2014).
            stripViews.first?.tintColor = theme.isDark ? UIColor.white.withAlphaComponent(0.5) : UIColor.black.withAlphaComponent(0.5)
            recentHighlight.backgroundColor = theme.isDark ? UIColor(rgb: 0x808080).withAlphaComponent(0.25) : UIColor(rgb: 0x858E99).withAlphaComponent(0.2)
            // panelIconColor: day #858E99, night #808080 (EntityKeyboardTopPanelComponent.swift:803-812).
            let iconColor = theme.isDark ? UIColor(rgb: 0x808080) : UIColor(rgb: 0x858E99)
            for case let view as AnimationView in stripViews {
                view.setValueProvider(ColorValueProvider(iconColor.lottieColorValue), keypath: AnimationKeypath(keypath: "**.Color"))
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            let width = bounds.width
            scrollView.frame = bounds

            // The strip: items 28 from 12 in, 8 apart (EntityKeyboardTopPanelComponent.swift:1237, :1414-1427), the
            // recent icon 22 in its 28 circle; measured, their centres 23.5pt below the panel's top.
            strip.frame = CGRect(x: 0, y: 0, width: width, height: 44)
            for (index, view) in stripViews.enumerated() {
                let cell = CGRect(x: 12 + CGFloat(index) * 36, y: 9.5, width: 28, height: 28)
                view.frame = cell.insetBy(dx: index == 0 ? 3 : 2, dy: index == 0 ? 3 : 2)
                if index == 0 {
                    recentHighlight.frame = cell
                    recentHighlight.layer.cornerRadius = 14
                }
            }

            // The search field: 12 in, 36 tall, radius 18, the text 40 into it, the loupe 4 before
            // (EmojiSearchHeaderView.swift:396-414); category icons 24 wide, 11 apart, 8 from the right
            // (EmojiSearchSearchBarComponent.swift:168-185). Measured: its top 57pt below the panel's top.
            searchField.frame = CGRect(x: 12, y: 57, width: width - 24, height: 36)
            searchIcon.frame = CGRect(x: 40 - 4 - 24, y: 6, width: 24, height: 24)
            searchPlaceholder.frame = CGRect(x: 40, y: 0, width: 100, height: 36)
            var iconX = searchField.bounds.width - 8 - 24
            for view in searchCategories.reversed() {
                view.frame = CGRect(x: iconX, y: 6, width: 24, height: 24)
                iconX -= 24 + 11
            }

            // Groups: a 24pt header 16 in from the sides, rows from 24 below it
            // (EmojiPagerContentComponent.swift:1023-1040, :3564-3576). Emoji: 40pt items, at least 8 a row and 9
            // apart, 9 between rows; stickers: 66pt (70 don't fit 5 a row), at least 12 apart, 2 between rows
            // (:1011-1062). Measured: the first header 102pt below the panel's top, and 7pt from a group's last row
            // to the next header.
            let item: CGFloat = kind == .emoji ? 40 : 66
            let minSpacing: CGFloat = kind == .emoji ? 9 : 12
            let sideInset: CGFloat = kind == .emoji ? 7 : 10
            let rowSpacing: CGFloat = kind == .emoji ? 9 : 2
            let space = width - sideInset * 2
            let perRow = max(kind == .emoji ? 8 : 5, Int((space + minSpacing) / ((kind == .emoji ? 40 : 70) + minSpacing)))
            let spacing = floor((space - item * CGFloat(perRow)) / CGFloat(perRow - 1) * 3) / 3
            let used = item * CGFloat(perRow) + spacing * CGFloat(perRow - 1)
            let left = floor((width - used) / 2 * 3) / 3
            var y: CGFloat = 102
            var cellIndex = 0
            for (groupIndex, (_, items, _)) in groups.enumerated() {
                headers[groupIndex].frame = CGRect(x: 16, y: y + 1, width: width - 32, height: 24)
                clearIcons[groupIndex].frame = CGRect(x: width - 16 - 24, y: y + 1, width: 24, height: 24)
                let rowsTop = y + 24
                for index in items.indices {
                    let row = index / perRow, column = index % perRow
                    cells[cellIndex].view.frame = CGRect(x: left + CGFloat(column) * (item + spacing),
                                                         y: rowsTop + CGFloat(row) * (item + rowSpacing), width: item, height: item)
                    cellIndex += 1
                }
                let rows = (items.count + perRow - 1) / perRow
                y = rowsTop + CGFloat(rows) * (item + rowSpacing) - rowSpacing + 7
            }
            scrollView.contentSize = CGSize(width: width, height: y + 88)
        }
    }
}
