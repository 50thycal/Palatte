# Typing log (opt-in)

What it is for: recording how *this person* actually types, so key morph, touch-aware
autocorrect and the slip costs can be tuned on real data instead of simulated taps.

## Turning it on

App › Setup › **Typing log** › *Record my typing for 7 days*. It stops by itself after
7 days (`ProfileStore.typingLogUntil`). **Export log** shares a JSON file; **Delete log**
removes it.

- In other apps the keyboard writes the log to the App Group, which needs **Allow Full
  Access**. Without it nothing is saved from other apps.
- In the app's **Try it** tab it always records.
- Never recorded in web address, email or number fields. iOS never shows a custom
  keyboard in password fields.
- It contains the letters typed. That is what tells a slip from a misspelling. It
  stays on the phone unless exported.

## Format (`keypalette-typing-log`, version 1)

```json
{ "format": "keypalette-typing-log", "version": 1, "started": "2026-11-30T18:00:00Z",
  "events": [
    { "kind": "letter", "t": 12.031, "dt": 0.142, "typed": "i", "key": "o",
      "dx": -0.46, "dy": 0.12, "keyW": 33, "keyH": 42, "landscape": false },
    { "kind": "space", "t": 12.2, "dt": 0.169 },
    { "kind": "autocorrect", "t": 12.2, "dt": 0, "from": "teh", "to": "the" },
    { "kind": "undoAutocorrect", "from": "teh", "to": "the", "t": 13.0, "dt": 0.8 }
  ] }
```

| Field | Meaning |
|---|---|
| `kind` | letter, space, backspace, wordDelete, punctuation, returnKey, suggestion, emoji, autocorrect, undoAutocorrect, feedback (a feedback note was saved here; `typed` is the note) |
| `t`, `dt` | Seconds since the log started, and since the event before (`dt` is missing after the keyboard reopens) |
| `typed` | What the keystroke typed (the letter, the suggestion, the emoji) |
| `key` | The key geometrically under the finger. When it differs from `typed`, adaptive keys moved the tap |
| `dx`, `dy` | Where the finger landed relative to `key`'s centre, in key widths and heights (right and down are positive; ±0.5 is the key's edge; past it is the gap between keys) |
| `keyW`, `keyH` | That key's size in points |
| `from`, `to` | Autocorrect: the word as typed and what it became. Suggestion: the word being replaced |

At most 100,000 events are kept (the oldest go first).

## What we do with it

- **Per-key aim offsets** (mean `dx`/`dy` per key) → personal tap targets (key morph phase 3).
- **Touch spread** (σ of `dx`/`dy`) → the touch model's σ, which is now a guess (0.38 × 0.30).
- **Autocorrect undone** (`undoAutocorrect`) → corrections the person didn't want: a test set.
- **Backspace runs after letters** → real slips with their touch points: a benchmark of
  this person's own errors, replacing the simulated one.
- **Inter-key timing** → when typing is fast, slips are likelier; correction confidence can use it.

The app shows a summary: keystrokes, speed within words, backspaces per letter,
autocorrections and how many were undone, taps adaptive keys moved, and the keys hit
furthest off-centre.

## Feedback notes

The speech-bubble button in the bar (beside select) opens a note over the suggestion
bar. The keys then type into the note, not the app; autocorrect still helps, and
nothing is learned from it. **Save** (or return) stores it; ✕ cancels.

Each note (`Feedback.swift`, `feedback.json` in the App Group, format
`keypalette-feedback`) keeps what was happening when the button was tapped:

- `text`: the note.
- `before` / `after`: up to 120 characters before the caret and 60 after.
- `field`, `profile`, `appVersion`.
- `recent`: the last 40 keystrokes, in the same format as the typing log, with `t` in
  seconds *before* the note. They are held in memory only and saved only with a note,
  so this works with the typing log off.
- `logTime`: the note's place in the typing log (seconds since its start), if it was on.
  The log also gets a `feedback` event there.

The app lists the notes under Setup › Feedback notes, with **Export notes** and
**Delete all notes**. Saving from other apps needs Allow Full Access; the Try it tab
always saves.
