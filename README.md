# Spin to Decide

Send 🎡 on its own in a group and a wheel of the members' avatars spins in the chat and stops on one person, the same
one on every phone. "Who pays?" settled in one tap, and everyone sees it happen.

[![The group chat, the emoji panel with 🎡 in Recently Used, 🎡 in the field, the wheel spinning with motion blur, slowing down, the winner on the hub with confetti: frames from the demo](media/preview.jpg)](media/demo.mp4)

**Demo video:** [`media/demo.mp4`](media/demo.mp4) (night), [`media/demo-light.mp4`](media/demo-light.mp4) (day)

## Why

Every group has the moment: who pays, who books, who picks the film. Today it goes one of two ways. Someone sends 🎲
and everyone has to agree in advance which number is whose, or the chat drags on until one person gives in. Telegram
already has a fair, server-rolled random value that every client animates the same way: the dice. It just doesn't
know who is in the chat.

## What it does

1. **Send 🎡 alone**, from the emoji panel or the keyboard, as you would send 🎲. It leaves the field the way
   Telegram's interactive emoji do: the glyph grows from its place in the text into the message.
2. **The emoji opens into the wheel.** No bubble, the dice's square: one wedge per member in their avatar's colours,
   their faces on it, a gold rim with bulbs between the wedges and a red flapper on top.
3. **The spin.** A short wind-up back, then a throw that blurs the wedges into rings of colour, the flapper kicked by
   every bulb with a haptic tick, a long slowdown that often teases the next person, a small rock back.
4. **The result.** The others fade, the winner's wedge springs out, their avatar flies to the hub with the name under
   it, and Telegram's dice success plays: the haptic and the confetti.
5. **Everyone sees the same spin.** The server rolls the winner as it rolls a die; the path of the spin is seeded by
   the message, so every member watches the same wind-up, the same near miss, the same stop.

A tap on the wheel replays it. Scrolled back later, it shows how it ended, as a dice shows its value.

Nothing existing changes: 🎲 🎯 🏀 ⚽ 🎳 🎰 work as they do, and 🎡 in a sentence is just text.

## Edge cases

- **Day and night themes:** the wheel keeps its colours, as an emoji does; the losers fade darker at night and washed
  out by day.
- **Reduce Motion:** no motion blur, a shorter spin, the same landing.
- **Incoming 🎡:** spins as it appears, as an incoming die rolls.
- **Who is on the wheel:** in the demo, all ten members. A big group needs a rule (the members who wrote recently, or
  the ones @mentioned with the 🎡); not designed here.
- **Private chats:** two wedges, a coin toss (not in the demo).
- **Not covered by the demo:** the tooltip a tap on a dice shows ("Send 🎡 to spin"), reactions on the wheel, the
  server side (adding 🎡 to the dice list), older clients (they would show the 🎡 sticker, as with any new dice).

## How it works

| Piece | Where |
| --- | --- |
| The feature: 🎡 as a dice, the roll as the winner's place, the spin seeded by the message, the haptics and confetti | `Feature/SpinToDecideFeature.swift` |
| The wheel: the emoji opening into it, the wind-up, the spin and its motion blur, the flapper, the slowdown, the reveal | `Feature/SpinWheelView.swift` |
| Hands-free demo playback with a drawn finger | `App/DemoScenario.swift`, `Feature/ScenarioFingers.swift` |
| Telegram's chat, emoji panel, dice layout and send transition, rebuilt in plain UIKit for the demo | `Vendor/TelegramShell` |

**It is a dice.** Telegram already does everything the feature needs, it only draws a die where this draws a wheel:

- `interactiveEmojis` (ChatControllerNode.swift:5374-5376): a lone emoji from the server's list goes out as a dice
  instead of text. 🎡 joins the list.
- `TelegramMediaDice.value`: the server's roll. Here it is the winner's place on the wheel, 1-based like a die's.
- `ChatMessageAnimatedStickerItemNode`: draws a dice without a bubble in a 180pt square and rolls an incoming one
  (lines 3086-3096). The wheel goes in the same place.
- `animateContentFromTextInputField`: the transition from the input field, as for any interactive emoji.
- `animateDiceSuccess` (ChatController.swift:4794-4806): the haptic and confetti on a winning value.

The members on the wheel would come from the group's participant list the client already has, in an order every
phone agrees on (by user id), so every phone lays out the same wheel.

## Run

Open `SpinToDecide.xcodeproj`, pick an iPhone simulator, Run. No dependencies, UIKit, iOS 26+.
Tap the sticker icon in the field, pick 🎡 in Recently Used, send. `-autoplay` as a launch argument plays the demo by
itself, `-light` follows the system appearance instead of forcing dark.

---

The chat screen is transcribed from [Telegram-iOS](https://github.com/TelegramMessenger/Telegram-iOS) (GPL-2.0). A UX prototype, not a client.

