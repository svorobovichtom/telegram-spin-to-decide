# Lottie

The copy of [lottie-ios](https://github.com/airbnb/lottie-ios) (3.x, Apache-2.0, see LICENSE) that Telegram-iOS ships
in `submodules/lottie-ios`, taken from there unchanged except for:

- `Public/macOS` is left out;
- `import Display` is removed from `Public/Animation/AnimationView.swift`, and `SharedDisplayLinkDriver.swift` here
  stands in for the one class it used from Telegram's Display module.

Telegram plays reaction effects through it (ReactionSelectionNode/Sources/ReactionContextNode.swift); the shell uses
it for the same.
