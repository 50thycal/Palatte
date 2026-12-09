# Gestures layout (no space bar)

The owner's idea: drop the bottom row and give its height to the three letter rows
(each about 13% taller). Space and punctuation become strokes across the letters.

| Stroke (longer than about a key, from any letter) | Types |
|---|---|
| Down | space |
| Down twice quickly (within 0.7 s) | return (the space becomes a new line, or Send/Search/Go) |
| Right | . |
| Left, short (about a key) | delete a letter |
| Left, long (about 2½ keys) | delete the word |
| (Short flick up on M) | , |
| Up | ? |
| Up twice quickly (within 0.7 s) | ! (the ? becomes !) |

- **Short flicks keep their meaning.** Up types the key's symbol and down types the
  capital, even when the flick runs well past the key. A stroke needs a deliberate
  long swipe: at least 90 pt, or 2.5 key widths on wide keys (`Stroke.threshold`).
  The owner found 44 pt (about one key) too easy to reach by accident.
- **The letter rows hold only letters.** Shift, 123, return and delete share a short row
  below them, 0.55 of a letter row's height (`Layouts.gestureActionRowScale`). That makes
  the letter rows about 13% taller than the classic layout. Z–M are 20% wider than the
  other letters, so they stay close to their usual reach. 😀 moves to the bar. 🌐, when
  iOS asks for it, goes after 123.
- **The strip under the keys** (🌐 and 🎤 on Face ID iPhones) belongs to iOS: a
  keyboard can't draw in it or use its height.
- **Only on the letters layer in plain text fields.** The numbers and symbols layers keep
  their bottom row (ABC, space, return). Web address and email fields keep their own rows.
- **Hold the profile chip** to switch between Gestures and the classic space bar. The
  choice is kept in the keyboard's own settings, so it works without the App Group.

Code: `Stroke` and `PunctuationStrokes` (core, tested in `StrokeTests`),
`Layouts.gestureLetters()`, `KeyView.onStroke`, and `KeyboardView.stroke(_:)`.

## Layout v3 (the owner's changes after a week)

```
 Q W E R T Y U I O P
  A S D F G H J K L  ┃⌫┃   ← delete: a tall, narrow key at the right edge
   Z X C V B N M     ┃ ┃
 [⇧] [123] [   return  ]   ← return wide at the bottom right
```

- **The bar on the letters is all suggestions**, and it scrolls sideways (up to 8). The
  profile chip, select (⌶) and feedback buttons are on the **123** layer's bar. 😀 is on
  that layer's bottom row. Holding the chip still switches to the classic space bar.

## Layout v4

Return is gone from the letters: swipe down twice quickly. Delete takes its place, wide
at the bottom right. The A–L and Z–M rows are letters only again.

```
 Q W E R T Y U I O P
  A S D F G H J K L
   Z X C V B N M
 [⇧] [123] [  ⌫  ]
```
The 123 layer keeps its return key.
