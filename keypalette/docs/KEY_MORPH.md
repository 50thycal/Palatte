# Key morph: keys that adapt as you type

**Decision.** Use **invisible, anchored, language-biased tap targets**: option (a), with a
small piece of (d) built in from the start. Visible keys never move or change size. Only
the boundaries *between* letter keys shift, and only by a capped amount. The middle of
every key always types that key. Ship it behind a setting that is on by default once the
on-device test below shows a win. Personalised aim (the rest of (d)) comes in phase 3,
and a subtle visual cue (c) is a later experiment, not the default.

The model is `Sources/KeyPaletteCore/KeyTargetModel.swift`, tested in
`Tests/KeyPaletteCoreTests/KeyTargetModelTests.swift`. It is pure Swift. It is not
yet wired into the keyboard view (see [Integration](#integration-phase-1)).

## The idea

The owner types fast and spells badly. After "q", "u" is almost certain, so a tap that
lands on the left edge of "i" should type "u". The keyboard should morph to the typist,
and no tap should be lost in the gaps between keys.

## What real keyboards do (research, Nov 2026)

- **Apple** has done this since the iPhone 3G (US patent 8,232,973, filed June 2008): it
  enlarges the *effective* area of likely keys from a predictive model **without resizing
  the visual keyboard**. Microsoft Research called key-target resizing one of the
  iPhone's marketed features. Apple never shows it, and it has never shipped visible
  resizing.
- **Goodman, Venolia, Steury & Parker, "Language modeling for soft keyboards" (IUI/AAAI
  2002)** set out the source-channel model: P(key | touch) ∝ P(touch | key) · P(key |
  text so far). A touch model times a letter language model. This cut keystroke errors by
  a factor of 1.67 to 1.87.
- **Gunawardana, Paek & Meek, "Usability guided key-target resizing" (IUI 2010)** found
  that aggressive resizing can make a key *impossible to type* in some contexts. That
  breaks the user's basic expectations about how a keyboard works. Their fix is
  **anchoring**: the centre of every key always returns that key, and only the area
  around it is contested. Anchored targets reduced errors further. This is the main
  safety rule here.
- **Gboard** (Sivek & Riley, "Spatial model personalization in Gboard", 2022) uses a
  Gaussian touch model per key, centred on the key, and personalises it with per-key
  **offset means** (and optionally covariances) learned from the user's own taps. The
  gains are small but significant in speed and accuracy. Gboard decodes whole words
  (spatial score + LM score) rather than letter by letter. That needs a big decoder we
  don't need yet.
- **Visible resizing** (BigKey, Al Faraj et al. 2009, enlarged the predicted keys; a
  2016 study resized keys and highlighted likely targets) showed gains in lab tasks.
  But no major keyboard ships it. Moving keys fights motor memory, which is exactly what
  a fast typist relies on. (The search found no study that measured disorientation
  directly, so this is an inference from the commercial landscape and from the
  Gunawardana result.)

## Options compared

| | (a) Invisible targets | (b) Visible resizing | (c) Hybrid cue | (d) Full Bayesian + personal |
|---|---|---|---|---|
| Motor memory | Untouched: keys never move | Broken: neighbours shrink and shift | Mostly kept (1–3% scale or glow) | Untouched (it is invisible) |
| Disorientation | None | High at speed: the board changes every keystroke | Low; glow flicker can distract | None |
| Gain for a fast typist | Most of it: the finger lands where it always did | In theory more, but you aim at a moving target | Same as (a); the cue only helps a slow, looking typist | (a) plus fixing their systematic offsets |
| Failure mode | Wrong override (fixed by the anchor + cap) | Rare keys become hard to hit | Same as (a), plus visual noise | Bad offsets if learned from mistaps |
| Cost to build | An afternoon (model is done) | Fights the layout and animation code | (a) + a layer per key | (a) + offset store + filtering |
| Per-keystroke cost | ~26 log ops per touch; the prior is computed once per edit | Relayout of 26 views per keystroke | Opacity change on 1–3 views | Same as (a) |

A fast typist doesn't look at the keys, so a visual change can only hurt them (it moves
targets their thumb has learned) or do nothing (they don't see it). The benefit is all
in *where a touch resolves*, and that is invisible by nature. **(a) with the anchor and
cap**, plus Gboard-style offsets later, gets almost all of the value at almost no risk.

## How the model works

For a touch at (x, y), after the text before the caret:

1. **Geometry first.** Find the key under the finger. In a gap, take the nearest key:
   **zero dead space**, and no tap is ever lost.
2. **Anchor.** If the touch is in the central `anchorFraction` (60%) of that key's width
   and height, type it. Done. Every key is typeable in every context.
3. **Score the contenders.** For each letter key within reach, compute
   `strength · log P(letter) − ½(dx²/σx² + dy²/σy²)`, where distances are measured from
   the key centre (plus the person's learned offset, phase 3) in key widths and heights.
   Take the best. This is Goodman's model, with a Gaussian touch likelihood.
4. **Cap.** A key may claim a touch at most `maxReach` past its plain boundary with a
   neighbour (the line half way between their centres). Then it can never take over its
   neighbour's anchor. It can never reach two keys away.

The prior `P(letter)` comes from `LetterPrior.compute(engine:before:)`:

- `nextLetterProbs(prefix)` (dictionary frequency + the active profile's `words`),
  blended 50/50 with the letters that the profile's **phrase model** (bigrams and
  trigrams) predicts after the previous one or two words. So after "good o" in Cargo
  Ship, "v" (for "overall") gets a boost.
- **Smoothed** with 15% uniform, so no letter is ever impossible.
- **No opinion, no bias.** If the prefix has no known continuation (a misspelt or
  invented word: "xqzv", "kubectl"), the prior is empty and the touch resolves by
  geometry. For a poor speller, the bias therefore only pushes toward *real* spellings
  while the word is still on track. Once it is off track, the model steps aside and the
  autocorrector takes over at the space.
- It is ignored when the most likely letter is below `minTopProbability` (0.2). A flat
  prior has nothing to gain and only adds noise.

### First letter of a word

At a word start the prior is the frequency of first letters, sharpened by the phrase
model ("good " → "o" for "overall"). It is far less certain than mid-word, so it is
applied at **half strength** (`wordStartStrength` 0.5). Mid-word priors (after "q",
"th", "tio") are where the wins are.

### Layers, shift, landscape

- **Shift / caps:** the prior is over lowercase letters, so shift doesn't change
  anything. The view keeps deciding case at tap time.
- **Numbers and symbols layers:** off (pass no prior). There is no useful model, and
  numbers must be exact.
- **Action keys** (shift, backspace, space, return, layer, globe) are never in the
  model. They can't steal taps and can't lose them: only letter keys are passed in.
- **Landscape and other phones:** every length is in key widths and heights, so the same
  defaults hold. Two-thumb landscape typing is less precise, if anything, so no special
  case.

### When it is off

- The setting is off, or the strength is "Off".
- Numbers and symbols layers.
- **The tap right after a backspace.** The person is re-aiming on purpose, so trust the
  finger. (The view sets the prior to empty for one tap.)
- Fields whose traits say text is not language: `keyboardType` URL, email, number pad,
  ASCII-capable with autocorrect off, and `autocorrectionType == .no`. Code, usernames
  and IDs. Secure fields don't use custom keyboards at all.
- Trackpad drags, swipe-ups and holds: these decide on movement, not the touch-down
  point, so they use the key the touch began on, which `resolve` chose.

## Parameters and defaults (`KeyMorphParameters`)

| Parameter | Default | Meaning / why |
|---|---|---|
| `enabled` | true | Master switch |
| `strength` | 1.0 | LM weight. A sweep showed 0.5–1.5 all work; reach matters more |
| `sigmaX`, `sigmaY` | 0.40, 0.45 | Touch spread in key widths/heights; a typical thumb on a 6.1" phone |
| `maxReachX`, `maxReachY` | 0.20, 0.15 | **The cap.** A key's tap target grows by at most 0.2 key widths into each neighbour: about a third wider than plain. Vertical is smaller (rows are further apart, and row errors are rarer) |
| `anchorFraction` | 0.6 | The middle 60% of every key is fixed |
| `smoothing` | 0.15 | Uniform mix so nothing is impossible |
| `wordStartStrength` | 0.5 | Weaker at word starts |
| `minTopProbability` | 0.2 | Skip flat priors |
| `TouchOffsets.rate/limit/minCount` | 0.05 / 0.3 / 20 | Phase 3 aim learning: slow, clamped, and only after 20 taps on a key |
| `LetterPrior.phraseWeight` | 0.5 | Profile phrase model vs dictionary |

**Offline simulation** (`KeyMorphSimulationTests`, a seeded run over 1,500 common words,
QWERTY at iPhone portrait pitch):

| Typist (Gaussian noise, key units) | Off | On (defaults) |
|---|---|---|
| Fast and sloppy (σ 0.38 × 0.30) | 13.8% letters wrong | **8.2%** (−40%) |
| Precise (σ 0.15 × 0.12) | 0.03% | 0% |

A parameter sweep (sloppy typist; out-of-vocabulary set = 20 slang, code and game words
× 40):

| strength / reach | dictionary words wrong | OOV wrong (off: 536/4040) |
|---|---|---|
| 0.5 / 0.20 | 658 / 7903 | 525 |
| 1.0 / 0.15 | 722 | 535 |
| **1.0 / 0.20** | **649** | **537** |
| 1.0 / 0.30 | 560 | 548 |
| 2.0 / 0.30 | 574 | 562 |

OOV words barely suffer: their prefixes quickly have no prediction, so the model steps
aside. Reach 0.3 is the next thing to try on device if 0.2 feels good. The simulation
is optimistic in two ways: the noise is centred on the key, with no systematic offset
(phase 3's job), and the test words are common dictionary words. The phone test below
is the real judge.

**Latency budget** (< 16 ms per keystroke): `resolve` is one pass over 26 keys,
about 0.006 ms in a debug build on Linux (10k resolves in about 60 ms). `LetterPrior`
runs once per edit, *after* the keystroke is committed, not on the touch path. It reads
the cached `nextLetterProbs` and costs a few ms mid-word in a debug build. The
word-start prior scans the whole dictionary once, and is then cached. **Memory:** the
letter cache is capped at 500 prefixes (a few hundred KB); the offsets are 26 × 3
numbers. Both are negligible against the ~48 MB extension limit.

## Integration (phase 1)

The view files are being changed in another session, so this is the hook, not a diff.

1. **Route touches by the model.** Letter `KeyView`s each handle their own touches. The
   least invasive hook is `hitTest(_:with:)` on the view that holds the letter rows:
   when the point is over a letter key (or a gap between letters), return the `KeyView`
   that `KeyTargetModel.resolve` picks. Everything else (swipe-up, hold, trackpad,
   colour) keeps working, because the chosen key gets the whole touch sequence. Gaps
   resolve to the nearest key, so the row `gap` stops being dead space. Coordinate this
   with the hit-testing work in progress.
2. **Keep the prior fresh.** In `afterEdit()` (and on `textDidChange`), compute
   `LetterPrior.compute(engine: brain.engine, before: before)` and store it. Set it to
   empty after a backspace, on the numbers and symbols layers, and in fields whose
   traits say "not language".
3. **Key rectangles.** Build `[KeyTarget]` from the letter key frames in
   `layoutSubviews()`, in the hit-test view's coordinates. Rebuild them only on layout.
4. **Setting.** Add "Adaptive keys: Off / Gentle / Strong" to the app's settings
   (strength 0 / 1.0 reach 0.2 / 1.0 reach 0.3). Store it in the extension's defaults,
   which need no Full Access.
5. **Debug overlay (playground only).** Tint each key by `KeyTargetModel.emphasis` so
   the owner can see what the model thinks. This is never shown in the real keyboard.

## Measuring it

### On-device typing test (in the app's playground)

The playground hosts the same `KeyboardView` in-process, so it can log everything with
no Full Access and no network.

- **Material:** 40 short phrases (everyday English plus a few from the active profile),
  shown one at a time. Type each as fast as is comfortable, fixing errors as you go.
- **Design:** 4 blocks of 10 phrases, ABBA order (on, off, off, on), with the order
  randomised per run. **Blind:** the feature is invisible, so the screen doesn't say
  which mode is active.
- **Per block:** words per minute; **corrected error rate** (backspaces per letter);
  uncorrected error rate (edit distance between the final text and the phrase, over its
  length); and for "on" blocks, the override rate and the **override regret** (overrides
  deleted with the next keystroke).
- **Pass:** corrected errors fall by ≥ 15% with "on", WPM is no lower, and regret is
  < 0.25. Run it on three different days before deciding. If regret is high, lower the
  reach. If the gain is small and regret is low, try reach 0.3.

### What to log locally

- **In the keyboard** (the extension's own `UserDefaults`, no Full Access):
  `KeyMorphStats` per mode: letter taps, overrides, overrides undone, letter taps
  undone (the mistap proxy), autocorrections. These are counters only, never text. The
  app's settings show them (copied through the App Group if readable, otherwise shown in
  a keyboard long-press panel).
- **In the playground test:** one record per letter tap, saved as a JSON file in the
  app's Documents folder, shareable by the owner from a share sheet:
  `{target, geometric, resolved, dx, dy (key units), P(target), P(resolved), wordStart, mode, ms since last tap}`.
  These records tune σ, the reach and the strength, and seed the phase 3 offsets.
- **Nothing leaves the phone.** There is no network and no Full Access. This matches
  `DESIGN.md`.

## Phased plan

1. **Phase 1, an afternoon:** wire `KeyTargetModel` into hit-testing (after the other
   session's hit-testing change lands), with gaps to the nearest key, the prior from
   `LetterPrior`, the off-rules above, and the Off / Gentle / Strong setting. Ship to
   TestFlight. Phase 1 has no visible change.
2. **Phase 2, the measurement build:** the playground typing test, `KeyMorphStats` in
   the keyboard, and the debug overlay. Run the blind A/B and pick the defaults.
3. **Phase 3, personal aim:** learn `TouchOffsets` from taps that survive (not deleted
   within the next two keystrokes), per orientation, and pass them to `resolve`. This is
   Gboard's personalised offset means. Show "learned aim" in settings with a reset
   button.
4. **Phase 4, decode on space:** keep the raw touch points of the current word, and let
   the autocorrector score candidates with the touch likelihood (Gboard-style
   spatial + LM) instead of edit distance alone. This is the bigger win for poor spelling,
   because it catches errors the letter-by-letter model can't.
5. **Experiment only, (c):** a subtle glow (≤ 3% brightness, no scale) on the top letter
   when P > 0.8, behind a separate toggle. Keep it only if the typing test shows no
   speed cost.

## Sources

- [Apple granted patent for predictive text input UI (AppleInsider)](https://appleinsider.com/articles/12/07/31/apple_granted_patent_for_predictive_text_input_ui)
- [The iPhone's future predictive keyboard (Gizmodo)](https://gizmodo.com/the-iphones-future-predictive-keyboard-makes-certain-ke-5930577)
- [Goodman et al., Language Modeling for Soft Keyboards (MSR)](https://www.microsoft.com/en-us/research/wp-content/uploads/2016/02/p194-goodman.pdf)
- [Gunawardana, Paek & Meek, Usability Guided Key-Target Resizing (MSR)](https://www.microsoft.com/en-us/research/publication/usability-guided-key-target-resizing-for-soft-keyboards)
- [Sivek & Riley, Spatial model personalization in Gboard (arXiv 2209.11311)](https://arxiv.org/pdf/2209.11311)
- [The Machine Intelligence Behind Gboard (Google Research)](https://research.google/blog/the-machine-intelligence-behind-gboard/)
- [Al Faraj et al., BigKey (Springer)](https://link.springer.com/doi/10.1007/978-3-642-02580-8_1)
