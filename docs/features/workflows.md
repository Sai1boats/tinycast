# Workflows

Open **Workflows** from the launcher. Use the plus menu to start from a blank workflow, clean clipboard
text, open an entered website, or open the Tinycast tools for a focus session. Name the workflow, add
steps, edit their configuration and change their order with the up and down buttons. Each saved
workflow is searchable by name. To assign a global shortcut, find the workflow under
**Settings → Commands** and use its shortcut recorder. The editor runs or previews its draft,
while the launcher, hotkeys and Finder use the saved definition.

Finder bindings use a saved workflow’s UUID. A Finder run starts with the selected paths as plain
text, in selection order, separated by LF. **Ask for Text Before Running** opens an editable copy
of that text. Without a prompt the workflow runs immediately. Steps such as **Read Clipboard Text**
can replace the initial value. A cold launch waits for the saved library to load. Missing workflows,
invalid selections and input larger than 1 MiB fail before any step runs.

## Invariants

- A workflow's UUID stays stable when it is renamed or edited. Names are unique after trimming
  whitespace and folding case and accents. Step identities stay stable when their order changes.
- Steps share one text value, initialized to the user's input or the empty string. Each condition
  reads that value as it is when the step begins. The text transforms preserve a trailing line ending
  when output remains and normalize separators to LF.
- **Run** waits for each action to finish before starting the next. If an action fails, later steps
  stay unrun and the error identifies the failing step. Effects already completed stay in place.
  Stopping cancels further steps after the action that is currently in flight settles.
- **Preview** reads clipboard text and performs text transformations. App launches, website opens,
  window placement, Tinycast commands and clipboard writes appear as planned steps.
- Applications use Launch Services bundle identifiers. Websites accept complete HTTP and HTTPS URLs.
  Tinycast actions are a fixed list, and a window layout references its saved UUID.
- The library is versioned JSON in the current bundle's Application Support folder. Writes use atomic
  replacement and compare the file with the snapshot the editor loaded. Missing files initialize an
  empty library. Damaged or newer files are surfaced as errors and retain their bytes.

## Steps and inputs

| Step | Behavior |
| --- | --- |
| Read Clipboard Text | Loads readable plain text. Clipboard items marked sensitive are excluded. |
| Set Text | Replaces the current text with the editor's value. |
| Remove Blank Lines | Drops lines containing only whitespace, including empty lines. |
| Remove Duplicate Lines | Keeps the first occurrence of each line. |
| Sort Lines | Sorts lines in ascending, case-sensitive order. |
| Copy to Clipboard | Copies the current text as plain text. |
| Open Application | Opens the chosen installed app. |
| Open Website | Opens a fixed URL or uses the current text as its URL. |
| Open Tinycast Tool | Opens To-Dos or Notes, or starts Pomodoro. |
| Apply Window Layout | Applies a saved layout through Window Management and waits for placement. |

**Ask for Text Before Running** displays the configured prompt at run or preview time. The **Run
when** picker supports always, empty text, nonempty text, and substring matching. The empty-text
conditions treat whitespace as empty. Substring matching is case-sensitive.

## Verification

`./Scripts/run-tests.sh workflows-test` covers workflow identity, reordering, duplicate names, load and
save, preserving damaged storage, conditions, preview, failures, cancellation and ordered window
placement with injected effects, plus Finder path ordering and input limits.

For the native sweep, create the clipboard-cleanup template, preview it with multiline text and
inspect the output before running it. Rename the workflow and confirm its launcher row and shortcut
still run. Create a URL-input workflow and cancel its prompt, then run it again with a valid URL.
Apply a saved window layout before a following action and verify that the next step waits. Reopen
Tinycast, confirm both workflows remain, and delete one through its editor action menu.
