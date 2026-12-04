# Gestures layout (no space bar)

The owner's idea: drop the bottom row and give its height to the three letter rows
(each about 30% taller). Space and punctuation become strokes across the letters.

| Stroke (longer than about a key, from any letter) | Types |
|---|---|
| Down | space |
| Left | . |
| Right | , |
| Up | ? |
| Up twice quickly (within 0.7 s) | ! (the ? becomes !) |

- **Short flicks keep their meaning.** Up types the key's symbol and down types the
  capital. A stroke needs at least 44 pt, or 1.25 key widths on wide keys
  (`Stroke.threshold`), so a sloppy fast tap stays a tap.
- **123 and return** sit at the ends of the A–L row (0.8 keys each), in its old margins.
  😀 moves to the bar. 🌐, when iOS asks for it, goes before 123.
- **Only on the letters layer in plain text fields.** The numbers and symbols layers keep
  their bottom row (ABC, space, return). Web address and email fields keep their own rows.
- **Hold the profile chip** to switch between Gestures and the classic space bar. The
  choice is kept in the keyboard's own settings, so it works without the App Group.

Code: `Stroke` and `PunctuationStrokes` (core, tested in `StrokeTests`),
`Layouts.gestureLetters()`, `KeyView.onStroke`, and `KeyboardView.stroke(_:)`.
