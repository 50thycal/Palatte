# Select mode

Selecting text on an iPhone is fiddly. Select mode puts it on the keyboard: **hold the
space bar**, pick what to select, slide to adjust it, then copy, cut, delete, fix or
change its case.

## What iOS allows a keyboard (Nov 2026)

- **No API sets a selection in the app.** A keyboard can insert text, delete before the
  caret, move the caret by a number of characters, and read the text around the caret
  (`documentContextBeforeInput` / `AfterInput`, usually about a paragraph each side).
  See Apple's "Handling text interactions in custom keyboards" and `UITextDocumentProxy`.
- **It can read the system's selection** (`selectedText`) when the person selected text
  with the usual handles, and replace or delete it.
- **The system clipboard needs Full Access** (`RequestsOpenAccess`, with the person
  switching on "Allow Full Access"), for both copy and paste.

## The design

So the selection lives **in the keyboard**: a range around the caret that the keyboard
shows and acts on with those operations (`Selection.swift`, tested on Linux).

- **Hold space** (0.38 s) to open the panel over the letter rows. The space row stays.
- **Scopes:** Word (the word at or just before the caret), Sentence, Paragraph, All
  (everything the field shows the keyboard). They work on both sides of the caret.
- **Adjust:** keep holding and slide. Each 22 pt is one word. Sliding away from the moving
  edge grows the selection. "◀ start / end ▶" switches the edge that moves.
- **Actions:** Copy, Cut, Delete, **Fix** (the Fix key's spelling and phrase fixes, on
  just the selection), **Aa** (lower → Title → UPPER; the panel stays open), Paste, and
  the **clip tray**.
- **How an action edits:** the caret moves to the end of the range, then the range is
  deleted and the result inserted. The caret ends after the new text.
- **The system's selection:** if text is already selected with the system's handles, the
  panel shows it and acts on it (insert replaces it; one delete removes it). Scopes don't
  apply to it.

### Copy and paste: optional Full Access

- **Without Full Access** (the default): Copy and Cut go to Key Palette's **own
  clipboard**, which holds the last 20 clips (in the keyboard's own defaults). Paste them
  from the clip tray, in any app. iOS's own Paste menu doesn't see them.
- **With Full Access:** each Copy and Cut also goes to the system clipboard, and a
  **Paste** button pastes the system clipboard (read only when tapped; iOS may show its
  paste notice). Nothing else changes, and nothing is ever sent anywhere.
- The extension declares `RequestsOpenAccess: true`, so iOS shows the switch. The Setup
  screen says exactly what it does.

### Limits

- Long text: the keyboard only sees part of it, so All means "everything visible to the
  keyboard", about a paragraph each side of the caret. The preview shows exactly what
  will be acted on.
- A selection is not highlighted in the app itself (no API). The panel's preview is the
  highlight.
- Fields that aren't language (URLs, email, numbers) don't open select mode, unless text
  is selected there with the system's handles.

## Phases

1. **(This PR)** The panel, scopes, slide to adjust, Copy/Cut/Delete/Fix/Aa, the clip
   tray, and optional Full Access for the system clipboard.
2. Select by sentence count while sliding (a long slide jumps by sentences), and keep
   the panel open after Copy for several actions in a row.
3. The clip tray as its own layer, with pinned clips (addresses, links) that sync with a
   profile's hotkeys.
4. Read beyond the visible context for "All" in long documents, by moving the caret in
   steps and reading each part. It is slow and moves the caret, so only on request.
