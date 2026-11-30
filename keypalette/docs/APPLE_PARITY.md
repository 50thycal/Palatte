# As good as Apple's keyboard, then better

Where Key Palette stands against the iOS keyboard (Nov 2026), what this round changed
in autocorrect, and the order to do the rest. "Beyond Apple" is the point of the
product (profiles, the Fix key, key morph). Parity is about removing every reason
to switch back.

## Autocorrect v2 (this change)

### What was wrong (measured)

A benchmark now runs in CI (`AutocorrectBenchmarkTests`, release step). On the old
engine:

- **It "corrected" real words.** The only word list was 30k words from subtitles, so
  any valid word outside it was fair game: feign → reign, tracts → tracks,
  commuting → committing, brightened → frightened, reuse → refuse, colours, realised.
  13,428 of the 15,982 words at ranks 30k–50k of a 50k frequency list were changed
  (many are slang and names, but thousands are ordinary English).
- **Sound-alike spelling failed** (22/37): fone → done, nite → nice, enuf → snuff,
  skool → skill, thanx → thank. Edit distance can't see that "ph" sounds like "f".
- **Missed letters were the weakest slip** (171/400 fixed). The cost model made adding
  two letters cheaper than one missing letter, so "mkes" became "me" instead of
  "makes", and "jut" became "but" instead of "just".
- First-two-letter swaps ("iwth") were never even considered.

### What changed

1. **A 105k-word validity lexicon** (`Data/lexicon-en.txt`, US and UK, every
   inflection, from SCOWL via Hunspell; permissive licence, notice in
   `Data/lexicon-en.LICENSE.txt`). It is used only to answer "is this a real word?".
   Correction targets still come from the ranked list, so a rare word is never
   *guessed*. It is stored as sorted bytes with binary search: about 1.5 MB, loads in
   a few ms.
2. **Phonetic respellings** (`Phonetic.swift`): ph↔f, -ite → -ight, -uf → -ough,
   sk → sch, x → ks, w → wh, -eez → -ease, … A respelling that lands on one of the
   15k most common words is a strong candidate. Strong rules earn credit; weak ones
   (k/c, vowel swaps) earn none, because they are also ordinary slips.
3. **Better slip costs:** a missed consonant costs 0.85 (was 1), a brushed extra key
   costs 0.7 (was 0.6), and a word of five letters or fewer can't lose two letters.
   Swapping the first two letters is now a candidate.
4. **Run-together words** are split (alot → a lot, eachother → each other,
   everytime → every time), plus a few irregulars no rule reaches (wensday,
   dosent).

### Results

| Test | Before | After |
|---|---|---|
| Misspellings (tuned on) | 187/216 | **204/218** |
| Misspellings, **held out** (never tuned on) | 108/124 | **112/124** (wrong fixes 15 → 10) |
| Fast-typing slips fixed (1,857 slips that don't make a real word) | 1,569 (84%) | **1,629 (88%)** |
| Wrong slip fixes | 282 | **227** (−20%) |
| Real words "corrected" | thousands | 0 of the lexicon's 105k |

Speed: about 3 ms per correction in a release build (budget 15 ms).

### What still fails, and what fixes it

- **Ambiguous short slips** ("ths" → the or this? "jut" → but or just? "wnat" → want
  or what?). Word-by-word, these are coin flips. They need **context** (the words
  before) and **touch positions** (where the finger actually landed). See 1 and 2
  below.
- **Real-word errors** ("form" for "from", "rite" for "right"). The typo is a word,
  so it is never checked. This needs context too.
- **Letters moved two places** ("tounge"). These are rare; a cheaper long-distance
  transposition in the cost model would cover them.

## Autocorrect: next, in order

1. **Learn from the person's own typing (built, PR #25).** `TypingHistory` counts the
   word pairs and triples they keep (one word late, so a word deleted straight away
   isn't learned). It feeds autocorrect and next-word suggestions alongside the
   profile's phrases ("I wnat" → "I want" once they've typed "I want"). A word typed
   and kept three times becomes theirs. It is stored in the keyboard's own container
   (no Full Access), capped and decaying, and never recorded in URL, email or number
   fields. Settings: **Learn from my typing**, and **Forget what it learned**.
   Also built: contact names from the **supplementary lexicon** (item 3).
   **Real-word typos (built, PR #26):** a typo that is itself a word ("jut" for
   "just", "form" for "from") is replaced when the person's history or the profile's
   phrases have seen the close word in this place repeatedly (two sightings of a
   three-word phrase, or three of a pair) and never the typed one. Frequency alone
   was measured and rejected: at any threshold it fixed at most 10 of 128 real-word
   slips while changing hundreds of rare real words (aback → back, beset → best,
   bellow → below). Context shares are now smoothed (two unseen sightings), so thin
   evidence counts for less everywhere.
2. **Touch-aware correction (built, key morph phase 4).** The keyboard records where the finger landed for each letter of the word being typed
   (`TouchTrace`, filled from `KeyboardView.hitTest`). A substitution then costs what the
   touch says: half the difference in squared Gaussian distance (σ as key morph) from the
   other key's centre and the typed key's, × 0.2, clamped to 0.1–1, in place of the fixed
   "neighbour = 0.55". A tap dead centre on "s" makes "e" expensive; a tap on their border
   makes it cheap. Insertions and deletions keep their costs; with no trace nothing changes.
   Measured on 1,656 simulated touch slips (common words, each letter tapped with σ 0.38 ×
   0.30 key noise, seeded): **1,398 → 1,537 fixed (84% → 93%), wrong fixes 235 → 111
   (−53%)**. The scale 0.2 was tuned on this set (the Bayesian 1/3 gave 1,496 and 142).
   The misspelling sets have no touches and are unchanged.
3. **(Built: Text Replacements in PR #23, contact names in PR #25.) The system's supplementary lexicon:** `requestSupplementaryLexicon` gives a
   keyboard the person's **contact names** and their **iOS Text Replacements**. Names
   then aren't corrected, and shortcuts they already set up in Settings work in Key
   Palette. Apple documents it for keyboards; check on device that it works without
   Full Access.
4. **A general English context model.** Add a compact bigram table so even a new user
   gets "of the" over "of they". The open source found (Google Books n-grams, CC BY)
   only publishes the top 5,000 pairs, so this needs a better source or generating
   our own. Do this after 1, which serves this person better.
5. **Confidence:** when the top two candidates are close and context doesn't decide,
   don't autocorrect. Show both in the bar. A wrong fix costs more than a missed one.

## Parity: what Apple has that Key Palette lacks

| Feature | Apple | Key Palette | Effort | Notes |
|---|---|---|---|---|
| Emoji | Full emoji keyboard, emoji prediction | Built (PR #29): 😀 key → every emoji iOS 17 draws, recents first, the system's categories; the bar offers the emoji for the word ("pizza" → 🍕) | — | No skin-tone picker yet; data from github/gemoji (MIT) |
| Long-press accents | Yes | In PR #22 (hold a letter key: an accents strip) | — | Also in #22: swipe left on delete for word delete, swipe down for capitals |
| Return key label | Send / Search / Go / Done, from `returnKeyType` | Built (PR #28): the field's label, in blue when it isn't "return" | — | |
| Field-aware layouts | @ and . in email fields, .com/ in URL fields, number pad in number fields | Built (PR #28): URL row (. / .com, no space), email row (space @ .), number/decimal/phone pads; no autocorrect, capitals or word suggestions there | — | Numbers-and-punctuation fields open on the numbers layer |
| Haptics | Typing haptics | None (needs Full Access) | S | Optional: offer haptics as the one reason to grant Full Access, explained honestly |
| Swipe typing (QuickPath) | Yes | None | L | A shape decoder over the word list. Key morph's touch model is the start of it |
| Undo / redo | Shake, three-finger swipe | Backspace undoes the last autocorrect only | M | An undo stack of `Edit`s; the hotkey row can host ↶ |
| Cursor and selection | Hold space for trackpad; two fingers to select | Drag on space moves the cursor | S | Add select-while-dragging (a second finger, or a hold first) |
| Contact names / Text Replacements | Yes | No | S | `requestSupplementaryLexicon` (above) |
| Learning | Learns words and habits | Learns un-corrected words only | M | Autocorrect next, item 1 |
| Dictation | Mic key | Impossible for third-party keyboards | — | The setup screen already explains 🌐 |
| Multilingual | Several languages at once | English only | L | Later |
| One-handed mode | Yes | No | S | Shrink and shift the key area left or right |

## On the docket (the owner's)

- **Select mode:** long-press space to select (last word, sentence, everything), with
  copy variants and drag-to-adjust. Parked by the owner for later. Open questions
  first: whether a keyboard can set a selection at all (`UITextDocumentProxy` has no
  public API for it), and whether copying needs Full Access.

## Beyond Apple (Key Palette's own)

Already built: **profiles** (vocabulary, phrases, shortcuts, hotkeys per project),
the **Fix key**, **swipe-up symbols**, **key morph**, **no dead space** between keys,
**text shortcuts** with `{date}` and `{cursor}`.

Next, in the same spirit:

- **Profile learns as you type:** the phrases and words you use in a profile are added
  to it, with your approval in the app.
- **Fix key v2:** fix the whole sentence before the cursor (spelling + phrase fixes +
  capitalisation) in one tap, with the corrections shown in the bar so one tap undoes
  each.
- **Per-word undo** in the bar: after an autocorrect, the original stays in the left
  slot until the next word ("“definately”" → tap to restore and learn).
- **Personal tap-aim** (key morph phase 3), shown in the app as a heat map of where
  you hit each key.
- **Typing stats** (local only): speed, corrections, the words you misspell most.
  "Your top 10 misspellings" could become a profile's typo list in one tap.

## Recommended order

1. ~~Autocorrect learning from your typing, plus the supplementary lexicon~~ (PR #25).
2. ~~Field-aware keyboard: the return key label and the email/URL/number layouts~~
   (PR #28; long-press accents are in PR #22).
3. ~~Emoji layer with recents and word→emoji suggestions~~ (PR #29).
4. Touch-aware correction (key morph phase 4).
5. Undo stack and selection on the space-bar trackpad.
6. Swipe typing: a big project, built on the touch model.
