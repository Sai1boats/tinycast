# Quick Translate

**Quick Translate** opens a resizable floating panel. One launcher command or shortcut handles both
selected text and manual input. It opens the panel immediately and quietly tries to read the
selection from the app behind the launcher if Accessibility is already granted. A readable selection
fills the source, shows its app name and translates automatically. If there is no usable selection,
the source editor takes focus for manual input. Reopening a closed panel starts with a clean source.
Invoking the command again in an open panel keeps its text until a new selection is captured.

## Invariants

- `AppCore` owns `TranslationSettingsStore` and `TranslationCoordinator`. Views receive their
  dependencies through the environment. Request generations and panel sessions reject stale
  selection, streaming deltas, chunks and fallback responses after an edit, stop, switch or close.
- **AI Translation is the default.** It streams through Tinycast's `AIProviderFactory` and uses the
  model and reasoning effort chosen in **Settings → Translation**. **Follow AI Default** inherits
  the AI pane's default. Removed connections and unavailable installed providers are reconciled
  against the current catalog. Installed provider discovery follows the Translation route and runs
  while its Settings pane is open.
- **Fall back to traditional translation** is enabled by default. If AI fails, Quick Translate
  tries Baidu with configured credentials, or Apple Translation otherwise. Baidu failures that
  Apple can answer also fall back when Baidu was chosen directly. Invalid input and cancellation
  stop the request. The footer names the engine in use, the resolved languages and any fallback
  reasons. A missing AI route or Baidu credentials links to Settings.
- AI reasoning is separate from the translation, initially collapsed, and never goes into history,
  Copy Translation or Paste Translation. Only a complete translation can be copied or pasted with
  those actions.
- The command checks Accessibility trust without prompting. A known empty selection stays empty.
  Where the app cannot expose its selection, a borrowed clipboard copy may recover it. An edit
  wins over late selection capture. Paste writes to the captured app, and failed delivery copies
  the translation and reports it.
- Baidu APP ID and secret stay in the channel-specific `baidu-translation` Keychain scope.
  Translation preferences mirror into the opt-in settings file. The settings backup excludes
  Translation routing and prompt preferences. Source, results and the last 20 successful translations
  are in memory only.
- The translation models compile without AppKit or SwiftUI. The coordinator alone owns the panel
  session and request lifetime.

## Settings

**Settings → Translation** holds the Quick Translate shortcut, launcher alias and visibility, the
default engine, AI fallback, the model and effort, prompt templates and Baidu credentials. The panel
engine menu switches engines for the current session and retranslates any source already entered.
The gear menu contains text-size controls and **Translation Settings…**, which opens the native
Settings pane.

The **Customize prompts** disclosure shows the default system and user templates and lets you edit
or reset each. The system template asks for fluent, accurate translation of each complete source
item and preservation of tone, paragraph breaks, code and placeholders. The default user template
starts with `Translate to {{to}}:` followed by a blank line and `{{text}}`. The templates use the
target's concrete English name for `{{to}}` and the original input for `{{text}}`. Optional document
context fields `{{title_prompt}}`, `{{summary_prompt}}`, `{{terms_prompt}}` and `{{imt_style_guide}}`
render empty when not supplied. Trailing blank lines left by those fields are removed.

With an automatic target, AI detects the input language locally. Simplified Chinese, Traditional
Chinese and Cantonese target English. Other inputs target Simplified Chinese. An explicit target
uses the selected language. Swap uses the latest resolved direction and, if available, the
translation as the new source.

## Interaction

The glass panel opens at 960 × 560 points (minimum 680 × 420). The header shows the source app
when available and offers Options, expand or restore, pin and close. The next row groups the engine,
language direction and Translate controls. Source and translation sit side by side from 820 points
and stack at narrower widths.
**Stop** cancels the active request. While AI streams, the translation grows in place, with a
separate disclosure for thinking when the provider emits it.

- Return or ⌘Return translates. Shift-Return inserts a newline and IME confirmation stays with the editor.
- ⌥↑ and ⌥↓ browse session history. Moving forward from the newest item restores the draft's
  text, language direction and selection. Editing a history item starts a new draft, and switching
  engines returns to the draft before translating it. ⌘− and ⌘= change the text size of both panes.
- The footer shows **Copy Translation** (⌘⇧C) and, when the destination is available,
  **Paste to [app]** (⌘⇧Return). Both require a complete translation.
- The source card offers history arrows, clear, read clipboard and copy. The translation card can
  show the source with the translation, and its text view supports normal selection and scrolling.
- The pin keeps the panel open when it loses focus. Escape dismisses it.

## Traditional providers

Baidu sends HTTPS POST requests through a private ephemeral session, with no URL cache, cookies,
credential storage or automatic retries. The signing step hashes the original UTF-8 text with
Baidu's required MD5 signature before form encoding. A literal plus sign is sent as `%2B`.

`TranslationChunks` prefers line or sentence boundaries within 6000 UTF-8 bytes per chunk. If those
breaks would need more than ten chunks, it packs between grapheme clusters. Chunking preserves every
source byte. Whitespace-only chunks stay local, and translation fragments on the same source line join
without adding a newline. Baidu requests run 1.1 seconds apart and later requests use the resolved
languages. The pane shows translated output and the current part. Text that cannot fit within
the limits falls back to Apple before any translation request reaches Baidu.

Apple Translation uses installed language pairs on-device. The panel maps its language codes
to Apple identifiers, keeping Chinese scripts distinct while accepting equivalent regional spellings.
Cantonese has no Apple equivalent. An unavailable language pair reports where to download it.
Both traditional providers keep paragraph order and blank lines when aligning output with the source.

## Verification

`translation-test` covers exact AI prompt rendering, optional placeholders, engine selection and
fallback rules, Baidu signing, lossless bounded chunking, paragraph alignment, languages and history.
`translation-session-test` runs the shipped coordinator with service doubles. It covers silent
selection capture, late selection after typing, AI deltas and reasoning, stop, stale requests,
engine switching, draft restoration, IME gating and AI → Baidu → Apple fallback.

For live acceptance, use the command with and without selected text, switch engines during a stream,
and check the panel in light and dark appearances at widths above and below the stacking threshold.
Check Settings navigation, keyboard shortcuts, IME confirmation, pinning, history and the thinking
disclosure. Live providers require configured AI or Baidu access or an installed Apple language
pair. End-to-end selection and paste require Accessibility.
