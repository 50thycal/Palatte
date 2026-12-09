# Key morph: keys that adapt as you type

**Decision.** Use **invisible, anchored, language-biased tap targets**: option (a), with a
small piece of (d) built in from the start. Visible keys never move or change size. Only
the boundaries *between* letter keys shift, and only by a capped amount. The middle of
every key always types that key. Ship it behind a setting that is on by default once the
on-device test below shows a win. Personalised aim (the rest of (d)) comes in phase 3,
and a subtle visual cue (c) is a later experiment, not the default.

The model is `Sources/KeyPaletteCore/KeyTargetModel.swift`, and the per-keystroke state
(the prior, held keys, the off-rules) is in `KeyMorphController.swift`. Both are pure
Swift, tested on Linux. Phase 1 is wired into the keyboard (see
[Integration](#integration-phase-1-built)).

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
- Fields whose keyboard type says the text is not language: URL, email, and the number
  and phone pads. Secure fields don't use custom keyboards at all. The field's
  `autocorrectionType` is *not* used: Key Palette's own autocorrect ignores it too,
  and some apps turn it off in fields where people write ordinary text.
- Trackpad drags, swipe-ups and holds: these decide on movement, not the touch-down
  point, so they use the key the touch began on, which `resolve` chose. The pop-up key
  preview shows the chosen key, so an override is visible as the letter you meant.
- **Rollover:** fast typists press the next key before the last one lifts. A letter
  that is held but not yet typed is added to the context for the next touch
  (`letterDown`), so the second finger after "q" already gets the "u" bias.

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

**Latency budget** (< 16 ms per keystroke), measured in a release build on Linux:
`resolve` (on the touch path) takes 0.00015 ms. `LetterPrior` runs once per edit, after
the keystroke is committed, and takes 0.2 ms mid-word. The word-start prior scans the
whole dictionary (8.4 ms cold), so it is computed when the keyboard loads and after a
profile switch (`warm()`), and the letter cache keeps it when it evicts. **Memory:** the
letter cache is capped at 500 prefixes (a few hundred KB); the offsets are 26 × 3
numbers. Both are negligible against the ~48 MB extension limit.

## Integration (phase 1, built)

1. **Touches are routed by the model.** `KeyboardView.hitTest` already gives every
   touch to the nearest key (no dead space). When that key is a letter, it asks
   `KeyMorphController.resolve` and returns the chosen letter's `KeyView`. That key gets
   the whole touch sequence, so swipe-up, hold, the pop-up preview and the colours all
   keep working. Action keys and hotkeys are never involved.
2. **The prior is fresh.** `afterEdit` tells the controller what happened: a letter
   (`letterTyped`, which keeps any other held keys pending), a backspace
   (`didBackspace`: the next tap is literal), or anything else (`textChanged`).
   `refresh()` (`textDidChange`, selection moves) only recomputes if the text really
   changed.
3. **Key rectangles** are rebuilt from the letter key frames in `layoutSubviews()`.
4. **Setting:** Setup tab › Typing › Adaptive keys: Off / Gentle (default) / Strong
   (reach 0.3 × 0.2). It is stored in the App Group defaults
   (`ProfileStore.keyMorph`), read by the keyboard each time it appears, and also
   applied to the in-app playground.
5. **Field types:** `KeyboardHost.textIsLanguage` (the extension checks
   `keyboardType`).

Not yet built: the debug overlay (tint keys by `KeyTargetModel.emphasis`, playground
only) moves to phase 2 with the measurement build.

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

1. **Phase 1 (built):** `KeyTargetModel` is wired into hit-testing, with gaps to the
   nearest key, the prior from `LetterPrior`, the off-rules above, rollover, and the
   Off / Gentle / Strong setting. Phase 1 has no visible change, apart from the setting.
2. **Phase 2, the measurement build:** the playground typing test, `KeyMorphStats` in
   the keyboard, and the debug overlay. Run the blind A/B and pick the defaults.
3. **Phase 3, personal aim:** learn `TouchOffsets` from taps that survive (not deleted
   within the next two keystrokes), per orientation, and pass them to `resolve`. This is
   Gboard's personalised offset means. Show "learned aim" in settings with a reset
   button.
4. **Phase 4, touch-aware correction (built, PR "touch-aware autocorrect"):** The keyboard records where the finger landed for each letter of the word being typed
   (`TouchTrace`, filled from `KeyboardView.hitTest`). A substitution then costs what the
   touch says: half the difference in squared Gaussian distance (σ as key morph) from the
   other key's centre and the typed key's, × 0.2, clamped to 0.1–1, in place of the fixed
   "neighbour = 0.55". A tap dead centre on "s" makes "e" expensive; a tap on their border
   makes it cheap. Insertions and deletions keep their costs; with no trace nothing changes.
   Measured on 1,656 simulated touch slips (common words, each letter tapped with σ 0.38 ×
   0.30 key noise, seeded): **1,398 → 1,537 fixed (84% → 93%), wrong fixes 235 → 111
   (−53%)**. The scale 0.2 was tuned on this set (the Bayesian 1/3 gave 1,496 and 142).
   The misspelling sets have no touches and are unchanged.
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

## Strong by default, Max, and aim (Dec 2026)

The owner kept hitting the key beside the one aimed at (J or U for I).

- **Default is now Strong.** The new **Max** level lets a likely key reach 0.40 × 0.30 of
  a key into a neighbour, with an anchor of 0.5 and a strength of 1.3.
- **Aim shift:** a touch on the letters is moved up by `aimShift` of a key's height
  (Off 0, Gentle 0.06, Strong 0.10, Max 0.14) before the key is decided. Fingers land
  below where the eye aims. It applies only among letters, never onto an action key. The
  typing log still records where the finger really landed.
- **On the keyboard:** a target button in the 123 layer's bar cycles Off → Gentle →
  Strong → Max. It's stored by the keyboard, so it works even without the App Group.

Personal aim offsets per key, from the typing log, are the next step (`TouchOffsets`
already exists in `resolve`).
