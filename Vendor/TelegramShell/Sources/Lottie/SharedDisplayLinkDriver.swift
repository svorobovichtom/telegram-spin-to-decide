import QuartzCore

/// Telegram-iOS's copy of lottie-ios drives one workaround through `SharedDisplayLinkDriver` from its Display module
/// (AnimationView.swift). This is the least of it that the copy needs here: a callback on every frame.
final class SharedDisplayLinkDriver {
    static let shared = SharedDisplayLinkDriver()

    final class Link: NSObject {
        private var displayLink: CADisplayLink?
        private let update: (CGFloat) -> Void

        fileprivate init(_ update: @escaping (CGFloat) -> Void) {
            self.update = update
            super.init()
            let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
            link.add(to: .main, forMode: .common)
            displayLink = link
        }

        @objc private func tick(_ link: CADisplayLink) {
            update(CGFloat(link.targetTimestamp - link.timestamp))
        }

        func invalidate() {
            displayLink?.invalidate()
            displayLink = nil
        }
    }

    func add(_ update: @escaping (CGFloat) -> Void) -> Link {
        Link(update)
    }
}
