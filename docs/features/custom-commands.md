# Custom commands

Custom commands let users add a searchable name and a shell command with **Create Custom Command**
in the launcher, and browse their library with **Search Custom Commands**. They appear in the launcher's Custom Commands section, share the normal fuzzy ranking,
and run from Return, a favorite slot, or an optional global shortcut. A command may declare
[arguments](#arguments) it is asked for first, and may [show what it printed](#show-output) when it
finishes.

The pane carries the feature switch — off out of the box — and its launcher-visibility companion,
both in `AppSettings` and in settings backups. Switching the feature off empties the launcher section and makes
`CustomCommandCoordinator.runCustomCommand` (the single funnel for palette activation and global shortcuts) refuse to
run anything; shortcuts leave Carbon but their bindings stay put, so re-enabling registers every
shortcut again. "Show in launcher" only hides the section; shortcuts keep working.

## Invariants

- **`Model/CustomCommand.swift` and `Service/ShellCommandRunner.swift` stay free of AppKit and
  SwiftUI** (Foundation plus Darwin for `mkstemp`) so `custom-command-test` can compile them standalone. That is why the confirmation gate
  lives in `CustomCommandCoordinator` and not in the runner.
- A command that runs arbitrary shell is a security surface: the confirmation step cannot be bypassed, and
  an import of executable commands warns before it applies.
- **A disabled command is inert, not gone.** `isEnabled == false` takes it out of the launcher slice
  and `runCustomCommand` refuses it, and its shortcut leaves Carbon, so neither a row nor a key runs it.
  Name, command text, arguments, alias, favorite slot and shortcut stay exactly as they were, and the
  **Settings → Commands** row is the one place that turns it back on.
- **An argument value is never spliced into the command text.** It is handed to zsh as a positional
  parameter, so a value carrying `;`, backticks or `$(…)` is data the script reads, never syntax the
  shell runs. `custom-command-test` asserts this directly.

## Ownership and persistence

`CustomCommandStore` is owned by `AppCore` and persists the ordered command array as JSON in
bundle-scoped `UserDefaults`. Each command has a stable UUID. Its launcher entry id is
`custom-command:<uuid>`, and its hotkey uses
`hotkey.customCommand.<uuid>` plus the `boundCustomCommandIDs` index.

Editing preserves the UUID and therefore its alias, favorite, visibility, and hotkey references. The row's
**Enabled** checkbox is the only writer of `isEnabled`, so the editor carries its current value through a
save rather than offering a second control for it. Deleting
goes through `CustomCommandCoordinator`, which unregisters the hotkey and clears those references before removing the
command. Native settings backups include both commands and bindings; import warns before accepting
executable content.
Deletion from Settings or the command browser confirms through Tinycast's dialog before removing the command.

## Launcher integration

`AppIndex` owns two slices: applications/System Settings discovered off-main and custom command
entries supplied on the main actor. It publishes the custom command slice ahead of the alphabetized
`CommandCatalog` built-ins, each its own launcher section. This keeps the visible row order identical
to the flat palette selection while allowing edits to invalidate fuzzy results without rescanning disk.

The command text is deliberately not searchable. Only the user-facing name enters fuzzy matching.

**Search Custom Commands** lists enabled commands on the left and previews their literal script on
the right, including commands hidden from root search. The rows use the same styled icon tiles as the
launcher. Below the script, Information shows Run In, output mode, declared positional arguments,
required confirmation and an assigned shortcut when present. The browser filters names, never script content.
Its header collects the same positional arguments as root search; Return uses the existing run funnel
and confirmation gates. Run and Edit share their action definitions with the launcher home.
⌘E edits, ⌘N creates, and the final destructive action deletes with ⌃X. An empty library or filter
still offers Create. Escape returns to the previous search; editing returns to the browser's query
and selection. Alias and hotkey assignment remain in Settings.

`showsInRootSearch == false` keeps a command out of that slice — and with it its alias — while its
shortcut still runs it. The editor's **Show in root search** toggle writes it, and so does the
launcher row's **Hide from Root Search** (⇧⌘H); the row marks a hidden command with `eye.slash`.

### Launcher editor

**Create Custom Command**, a command row's **Edit Custom Command** action, and the Settings **Add** and
**Edit** buttons open the same `CustomCommandEditorView` in the launcher. There is no second editor
in Settings; its rows still manage aliases, hotkeys, enabling and deletion.

`CustomCommandEditorSession` holds a draft of the existing options: name, icon, shell command,
working directory, root-search visibility, up to three arguments and the four execution checkboxes. The script keeps a
monospaced native textarea without smart substitutions; its content grows with the page rather than
scrolling internally. Tab walks the form, so ⌥Tab types a tab character.
Argument rows keep their identities when one is removed, and Tab skips Add at the three-argument cap.
⌘↵ validates and saves through the existing store, then confirms with a HUD: "Command created", or
"Command saved" for an edit. Escape discards the draft and restores the previous search and selection. Opening or saving is gated by the feature switch, just like running a command.
If the item is deleted from Settings during editing, Save reports that failure and keeps the draft.

## Execution contract

`ShellCommandRunner` executes asynchronously with:

- `/bin/zsh -lc <command>`, or `/bin/zsh -ilc <command>` when the command's **Load shell
  environment** flag is on — unless the text starts with `#!`, which picks
  [another interpreter](#another-interpreter)
- `tinycast` as `$0`, then the collected argument values as `$1`, `$2`, …
- the command's own **Run In** folder, or the home directory when it names none
- standard input reading EOF immediately
- `TINYCAST=1` added to the inherited environment
- up to 8 KiB of standard error retained for a failure dialog
- standard output discarded

**Show output** takes a different route entirely — see [Show output](#show-output). Nothing else does.

No Terminal window or pseudo-terminal is created. The exit wait blocks for the whole life of the
command, so it runs on a private concurrent `DispatchQueue` rather than a cooperative-pool thread a
long `brew upgrade` would hold for minutes. The streaming path blocks the same queue on `read`.

### Load shell environment

zsh reads `~/.zshrc` **only for interactive shells**, so the default `-lc` sees `.zprofile` and
`.zlogin` and nothing else — a user's aliases, functions and `PATH` edits are all absent, and the
command exits **127**. That is the single most common way a custom command fails. The flag switches to
`-ilc`, which sources the rc file.

It is per-command and off by default, because turning it on runs whatever the user's shell startup
does — oh-my-zsh's auto-update (`git pull`, network, seconds), powerlevel10k's `gitstatusd`,
`compinit` rewriting `~/.zcompdump`, or an `exec` that replaces the shell so the command never runs at
all. `TINYCAST=1` exists so an rc file can skip those sections: `[[ -n $TINYCAST ]] && return`.

Measured cost: ~10 ms for `-lc`, ~65 ms for `-ilc` against a real-world `~/.zshrc` (~11 ms against a
minimal one — the interactive shell itself is ~2 ms, the rest is the user's own config).

Interactive prompts still cannot block. Standard input is `/dev/null` — or, under **Show output**, a
pty already sent EOF — so a `read` gets EOF and
returns non-zero, and a launchd-launched app has no controlling terminal, so `/dev/tty` fails with
`device not configured`. A dev build launched _from a terminal_ inherits that terminal's tty, so an rc
file reading `/dev/tty` can hang there but not for real users. There is **no timeout** — Tinycast never kills a
running command except through the output window's Stop button, and a command outlives Tinycast
quitting.

Because standard error surfaces only on a non-zero exit and only its last 8 KiB, rc-file startup noise
is dropped while the actual error survives.

### Another interpreter

A command whose text starts with `#!` is not zsh text. The runner writes it to a `0700` file in the
per-user temporary folder and runs

```
/bin/zsh -lc 'exec "$0" "$@"' <file> <value1> <value2> …
```

so the kernel reads the `#!` line and starts what it names: `#!/opt/homebrew/bin/bash -l`,
`#!/usr/bin/env python3`, `#!/usr/bin/osascript`. This, not reading the login shell, is how someone
on another shell gets it. The same text means different things to different shells —
`a=(x y); echo "${a[1]}"` prints `x` in zsh and `y` in bash — so the text has to say which one it is
written for, and a backup carries that with the command. Text without `#!` runs exactly as before.

The zsh hop keeps one path for both run modes and for Stop's whole-session signal, and hands the
interpreter the login `PATH`, so `#!/usr/bin/env node` finds a Homebrew `node`. **Load shell
environment** still sources `~/.zshrc` before the `exec`: its exported variables reach the script,
its aliases and functions do not. Another shell's startup files are its `#!` line's business —
`bash -l` reads `.bash_profile`.

Values arrive as the script's own arguments — `$1` in bash, `$argv[1]` in fish, `sys.argv[1]` in
Python — so the [never-spliced invariant](#invariants) holds. A missing interpreter fails with 127
and `bad interpreter: <path>`. The file is removed when the command exits; one still running when
Tinycast quits leaves its file behind in the temporary folder.

### Arguments

A command may declare **up to three** arguments, each a name and an optional/required flag — Raycast's
own cap, and what keeps the fields on screen. `CustomCommandArgument.sanitized` enforces it on every
path in, so a stored or imported command carrying more keeps its first three and drops the rest, the
way Raycast ignores an `argument4`. The editor's **Add** stops at three.

They are filled **inline beside the search field** when the command's row is selected in root search,
as a quicklink's are (see [palette.md](palette.md#inline-row-arguments)).
`CustomCommandArgumentsAccessory` builds the strip; Tab walks into it, and ↵ with a required field
still empty focuses that field instead of running — Raycast's rule. An optional field left empty is
never marked as owed.

**The fields are keyed by position, not name** — `CustomCommandArgument.fieldID(at:)`, `$1` to `$3` —
because two arguments may share a name, and keying by name would give them one value and one focus.
`CustomCommand.positionalValues(from:)` turns the fields back into `$n` order, or nil while a required
one is empty.

`runCustomCommand(id:values:)` is still the one funnel for every entry point. A launcher row hands it
the typed values; a **global hotkey or favorite slot** hands it none. Either way, a required value still
missing opens root search onto that command alone — the query seeded with its name, its row the only
one listed, its first empty field focused — through `PaletteCoordinator.showArguments(of:values:)`.
That is what Raycast does for a hotkey. The row is listed even when the command is hidden from the
launcher, since its shortcut still has to be answered; typing anything else returns to a normal search.

Values reach zsh as **positional parameters**, never as text substituted into the command:

```
/bin/zsh -lc '<command>' tinycast <value1> <value2> …
```

so the script reads them as `$1`, `$2`, and a value containing `; rm -rf ~` is a string, not a second
command. An optional argument submitted empty still occupies its slot, so `$2` never becomes `$3`.

### Show output

Off by default. With it on the run goes through `ShellCommandRunner.stream` and a
`PseudoTerminal` instead of `run` and a pipe, the window opens **before the first byte**, and the log
fills in as the command prints it.

#### Why a pty and not a pipe

A pipe cannot deliver either half of what this promises, and both failures were measured rather than
assumed:

- **Nothing is live.** libc switches stdout from line-buffered to fully buffered the moment it is not
  a terminal. A command printing a line every 0.4 s delivered all four lines within 20 ms of each
  other, at exit.
- **The order is wrong.** stderr stays unbuffered while stdout does not, so stderr overtakes the
  stdout it followed. `print` / `write(stderr)` / `print` came out as 2, 1, 3 — through a *single
  merged pipe*. Merging is not enough; only a terminal restores line buffering, and with it the
  order. Under a pty the same command printed 1, 2, 3.

`PseudoTerminal` also spawns with `POSIX_SPAWN_SETSID`, which is what makes Stop honest: the command
leads its own session, so one `kill(-pid)` reaches the whole `a && b && c` chain. `Process.terminate`
signals only zsh — a `sleep` started behind it survives, verified.

The pty's stdin gets an EOT byte at spawn, which keeps the invariant a `/dev/null` stdin gave the
pipe path: a command that prompts reads EOF and moves on rather than waiting on a terminal that will
never answer.

#### What the window shows

One flat surface, no rules. The command's name, the shell text under it (`brew` alone says nothing
about what ran), the log, and a footer with a status dot, the outcome and the elapsed time. Copy is
always there; the second control is **Stop** while it runs and **Run Again** once it has.

Because a terminal makes tools colour their output, `ANSIInterpreter` renders SGR colour rather than
printing the escapes — that is what replaces the old red-stderr tint, which was a mistake: stderr is
where most tools log progress, so colouring it as an error made a successful `brew update` look
broken. A bare carriage return rewinds its line, so a progress bar redraws in place instead of
stacking a line per frame. A line the command has not ended is shown once the pty goes quiet for
40 ms, since a prompt or a picker's last line is followed by a wait, not a newline.

Block characters (`█`, `▀`, `▄` and fractional blocks) fill their text cells directly through
`TerminalBlockLayoutManager`, so terminal QR codes have no font-bearing or line-height gaps.
Their original characters remain selectable and copyable.

The log is an `NSTextView` and only the undrawn tail is appended; a quarter-megabyte of output
re-laid-out per line is seconds of work. The run publishes each append as an explicit `delta` and
`revision`, so the view adds just that when it is exactly one step behind and redraws from the whole
log otherwise — a new run, a trim, or a window reopened onto a finished one. Past 256 KiB the head is dropped. Following the tail stops
when the reader scrolls up and resumes when they reach the bottom, the same band the chat transcript
uses.

**The window replaces the failure dialog rather than joining it**, so a run is never reported twice;
the success pill is skipped for the same reason.

#### Consequences worth knowing

- **rc-file noise is now visible.** With **Load shell environment** on, anything `~/.zshrc` writes
  reaches the log. The guard is the documented `[[ -n $TINYCAST ]] && return`.
- **Stop is the one exception** to "Tinycast never kills a running command". Only the button does it;
  a second command superseding the window never touches the first.
- Escape closes the window without stopping its command.

#### The ad-hoc run

The launcher opens `ShellCommandScreen` when a root query starts with `# `. An empty prefix lists
fixed commands above the latest 100 distinct ordinary ad-hoc commands run in Tinycast, newest
first. Keywords after the prefix
filter history case-insensitively, requiring every whitespace-separated term to match. A nonempty
query keeps a direct execution row above its matching history. An exact saved command selects its
history row instead, preserving its management actions without duplicating the command.
Return runs the selected row; ⌘Return or **Edit Command** puts its text back in the field. An empty
prefix without history never starts a process.

`AppCore` owns `ShellCommandHistoryStore`, injected into `CustomCommandCoordinator`. Ad-hoc runs
are recorded before dispatch to any destination, including failed attempts and output-window
reruns. Repeating an ordinary command moves it to the front; blank commands are ignored.

A history row’s right-click / ⌘K menu offers **Delete Entry**, **Pin Command / Unpin Command**
(⌘.), and **Move to Top**. Pins lead in their own section, ordered by when they were pinned, and
are retained in addition to the latest 100 ordinary commands. Running a pin leaves its position
unchanged. Unpinning rejoins the newest ordinary position. Move to Top reorders the command’s
own block without executing it. Deleting also removes pin metadata. Selection and scrolling follow
a moved row; deleting the last row clamps selection to its surviving neighbor. Pin state and order
persist alongside command text in bundle-scoped `UserDefaults`. History stays separate from the
saved-command library and terminal apps’ own histories. The ordinary fallback and the explicit
prefix share **Settings → Commands → Run Shell Command → Execute in**.

The default **Tinycast (Internal)** builds a temporary `CustomCommand`, sources the interactive zsh
configuration, starts in the shell's [working directory](#a-terminal-in-the-palette), and streams into
the existing output window with Stop and Rerun. It is not gated on `customCommandsEnabled`, which governs the saved-command library.
`rerunOutput` checks `lastShellCommand` because this temporary command has no library entry.

External choices include installed **Terminal**, **iTerm**, and **cmux** applications discovered by
bundle identifier. Each run opens a separate interactive session starting in the shell's working
directory;
commands use that terminal's configured shell. The shell remains available afterward, including
changes such as `cd`, so another command can continue the session. Saved custom commands retain
their own execution and output options.

Terminal uses `do script` to create a window. cmux creates a window, pastes into that window's focused
terminal and submits Return through its public scripting action. The system `osascript` process gets
command text as an argument, never interpolated into AppleScript source; the working-directory prefix
quotes its shell word. Execution runs off-main, captures a bounded automation response, and reaps its
process on cancellation. Missing applications and Automation denial report through Tinycast's own
dialog without executing the command elsewhere.

[iTerm's current command URL](https://iterm2.com/documentation-url-scheme.html) opens its own review
page, where the user selects a new window or tab. Command and directory are encoded as distinct URL
query items; its deprecated AppleScript interface is not used.

#### A terminal in the palette

`ShellSession`, owned by `AppCore` and injected into `CustomCommandCoordinator`, gives the ad-hoc shell
a **working directory**. It starts at home on every launch and is never persisted. The shell screen
names it in its first header ("Working Directory: ~/src"), and every ad-hoc run — internal or in an
external terminal — starts there. Saved custom commands keep their own **Run In** folder.

A line that is only `cd`, `cd <folder>` or `cd -` is answered by Tinycast itself, because a child
process can never move its parent: `ShellBuiltin` parses it, `ShellPath` resolves `~`, relative paths,
`..` and the previous folder, and a folder that does not exist is reported without changing anything.
`cdf`, or **Use Finder's Folder** in any row's ⌘K menu, moves to the front Finder window's folder (the
Desktop when none is open) through the same `osascript` route as the terminals, so it asks for
Automation access to Finder the first time. A directory change is recorded in history like any line,
confirms the new folder in a HUD and leaves the palette on an empty `# ` prompt. A `cd` combined with
anything else — `cd src && make`, `cd $HOME` — is real shell and runs as typed, in a child shell.

**Tab** completes, zsh-style. In command position (the first word, after `|`, `;`, `&&`, `(` or after
`sudo`, `time`, `which`…) it offers command names; everywhere else, and for any word containing `/` or
starting with `~` or `.`, it offers files relative to the working directory. One match completes the
word (a folder ends in `/`, anything else in a space); several extend it to their shared prefix and
list under **Completions** at the top of the screen, where Tab and ⇧Tab walk them and Return inserts
the highlighted one. File matching ignores case and takes the file system's spelling; names are
backslash-escaped; dotfiles appear only for a word starting with `.`. With a different history line
highlighted, Tab instead takes that line into the field. Nothing to complete beeps.

Command names come from one interactive login zsh — `${(k)commands}`, aliases, functions, builtins and
reserved words — spawned on the **first Tab** of a launch, never on opening the screen, so the "no
process without a run" rule above still holds until the reader asks. It runs with `TINYCAST=1`, stdin
at `/dev/null`, output to a temporary file (a daemon the rc file starts could hold a pipe open), and is
terminated after 4 s; measured ~1 s against a real oh-my-zsh setup. An empty answer is retried on the
next Tab. Folder listings run off the main actor and are capped at 5000 entries.

`shellCommandDestination` defaults to `tinycast`; `settings.json` mirrors it as
`commands.shellDestination` with values `tinycast`, `terminal`, `iterm`, or `cmux`. Native settings
backups exclude it because it names applications installed on this Mac. A stored missing app remains
visible as unavailable in the picker until another destination is chosen.

### Run In

Each command may name the folder it starts in; empty means the home directory, which is what every
command did before. The path is stored abbreviated, so a `~` one survives a home directory that
moves, and expanded at run time.

A folder that has gone is **reported rather than ignored** — `resolvedWorkingDirectory` returns nil
and the run fails with the path in the message. Falling back to home would run a command somewhere it
did not expect, which is worse than not running it. A path that exists but is a file is refused the
same way.

### Icon

A command may carry its own SF Symbol; without one it draws `CustomCommand.sfSymbol`, the shared
terminal glyph. `CustomCommand.symbol` is the one place that fallback lives, and every surface reads
it — the launcher row, the Settings list, the confirmation and failure dialogs, and the output
window's header. The editor supplies its existing symbol list to the palette's searchable input menu;
the choices stay local to Custom Commands rather than being shared with another feature.

### Needs confirmation

`CustomCommandCoordinator.runCustomCommand(id:)` is the one funnel both palette activation and the global hotkey reach,
so the gate lives there and neither path can bypass it. The palette hides before the dialog it is a
floating panel and would sit above it. The dialog shows the command text as well as its name; ↵ runs
it and Escape cancels, with Cancel rendered on the left of the two buttons. It carries the `terminal`
glyph the command's launcher row uses, and reads neutral rather than destructive — running a command the
user wrote themselves wants a deliberate second tap, not a red alarm. The gate is Tinycast's own
dialog, not an `NSAlert` ([ui.md](../ui.md#dialogs--hud)): presentation is `async` with no nested run loop,
and the presenter itself refuses a second dialog while one is up, so a held shortcut can't stack them.

### Show confirmation

The pill shows the command's **last line of output**, falling back to `Ran <name>` for one that
printed nothing — a command that says "3 files cleaned" is worth more than one that says it ran. Only
the non-streaming path fills this: `run` keeps a 4 KiB stdout tail purely to find that line, and a
command showing its output reports through the window instead.

### Reporting

Tinycast dismisses an open palette before starting a custom command. With **Show output** off, a zero
exit status is silent; a launch failure or non-zero status opens a Tinycast dialog with the bounded
error detail. When the
status is 127 and **Load shell environment** is off, the dialog adds a one-line hint and an **Open
Settings…** button that lands on the Commands pane — the hint is gated on the status alone, not
on grepping stderr, since 127 is equally a plain typo. The command string itself is never logged.

### Manual checks

`requiresConfirmation` lives in `AppCore` (AppKit, `@MainActor`) and so is out of reach of the
Foundation-only harness. Verify by hand:

1. Activating a gated command from the palette hides the palette _before_ the dialog appears.
2. ↵ at the dialog runs the command; Escape or clicking **Cancel** cancels.
3. Pressing the command's hotkey while its dialog is up does not stack a second dialog.
4. A gated command triggered by hotkey with no palette open still confirms.
5. An rc-file-only alias with the flag off shows the 127 hint, and **Open Settings…** opens the pane.
6. A command with arguments triggered by hotkey opens root search on that row alone, first required
   field focused — including a command hidden from the launcher.
7. A gated command with arguments asks for every value first, and confirms only once.
8. Running a second output-showing command reuses the one window and does **not** kill the first.
9. A long command's output appears while it runs, not at the end; scrolling up stops the follow.
10. Stop during `brew update` leaves nothing behind — check with `pgrep -f brew`.
11. Clicking the Dock icon while a command runs raises the output window, not the launcher.
12. **Run Again clears the log before the new run prints.** The view draws deltas, so it keys what
    it has drawn on the run's id as well as the trim counter — a fresh run starts back at revision
    zero, and keying on the counter alone left the previous run's output on screen.
13. **Import Raycast Scripts** opens a folder chooser, then a warning dialog; Cancel there imports
    nothing. A folder holding no script commands says so instead of reporting zero.
14. Re-importing the same folder says nothing was left to import, rather than reporting zero.
15. An imported command with arguments asks for them and the script receives them — the `"$@"`
    forwarding has no harness coverage of the inline fields that fill it.
16. Two arguments sharing a name are separate fields; ↵ with a required one empty focuses it.
17. Create and Edit in the launcher or Settings open the same form with all existing options. Escape
    discards changes and returns to the previous search; saving preserves aliases and hotkeys.
18. Add three arguments, remove the middle one, then Tab and Shift-Tab through the remaining controls.
    The names and Optional flags stay on their original rows; the folder chooser's Cancel keeps the draft.
19. Search Custom Commands shows root-hidden commands but not disabled ones. Filtering selects the same
    command as the script preview and actions; Run collects arguments and respects confirmation.
20. From the browser, ⌘E opens the existing editor and Escape restores the query and row. ⌘N works
    with no matches; ⌃X opens the deletion confirmation, and Cancel leaves the command intact.

## Importing Raycast scripts

**Settings → Commands → Import Raycast Scripts** reads a folder of
[Raycast script commands](https://github.com/raycast/script-commands) and adds one custom command per
script. It is a one-shot import, not a watched folder: the drafts become ordinary commands, editable
and deletable like any other, and nothing keeps pointing back at the folder afterwards.

`Model/RaycastScriptImport.swift` does the parsing, and stays Foundation-only like the rest of
`Model/`. The scan is non-recursive and skips hidden files, matching Raycast's own script directories,
and runs on a detached task because it opens every file in the folder.

A file becomes a command only when it has **both** a shebang and an `@raycast.title`. Both are
mandatory in Raycast's own format, so anything failing either is a helper script the user keeps
alongside their commands, not a command — leaving them out is what lets one folder hold both. Only the
first 8 KiB of a file is read: the shebang and the metadata block are always at the top, and a
script's body can run to megabytes.

| Directive | Becomes |
| --- | --- |
| `@raycast.title` | the command name, and the only thing fuzzy search matches |
| `@raycast.mode` | `compact` / `fullOutput` turn **Show output** on; `silent` and `inline` leave it off |
| `@raycast.needsConfirmation` | **Needs confirmation** |
| `@raycast.argument1…3` | the [arguments](#arguments), named by each one's `placeholder` |
| `@raycast.currentDirectoryPath` | **Run In**, otherwise the script's own folder |

`@raycast.icon` is deliberately **not** imported. Raycast's icon is an emoji or an `.icns` path, and
`iconSymbol` holds an SF Symbol name; there is nothing to map one onto the other, and rendering
either would mean a second icon field on every surface that draws a command. Imported commands take
the shared terminal glyph, and the editor's picker is there to change it.
`@raycast.description`, `@raycast.packageName` and the authorship keys have nowhere to go and are
dropped.

The generated command text is the shebang's interpreter, the script's path single-quoted, and
`"$@"`:

```
/bin/bash '/Users/me/scripts/chrome cdp.sh' "$@"
```

Naming the interpreter rather than executing the file means the import never has to `chmod` a user's
script. The `"$@"` matters: [the runner](#execution-contract) puts argument values on **zsh's**
positional list, so without forwarding them the script would see none — and forwarding them quoted is
what keeps the [never-spliced invariant](#invariants) true across the extra hop.

An import warns before it applies, the same as a backup carrying custom commands, and it goes in as
one `CustomCommandStore.add(contentsOf:)` — one persist and one launcher rebuild for the whole folder
rather than one per script. A name already in the library is skipped and counted, so re-importing a
folder after adding one script to it adds only that script.
