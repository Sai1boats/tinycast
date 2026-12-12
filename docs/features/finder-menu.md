# Finder menu

Open **Settings → Finder Menu → Manage Extension…** and enable **Tinycast Finder** in System
Settings. Right-click selected items or the background of a Finder window and open **Tinycast**.
For selected files, **Services → Tinycast Finder Tools…** opens the same actions through the host.
The original **Services → Batch Process Files with Tinycast…** shortcut still opens its preview.

## Invariants

- The Finder Sync extension supplies a contextual menu. It registers the file system root for menu
  coverage and has no badge, crawl or directory observation implementation. Only a menu invocation
  passes the selection to the main app. Background menus ignore stale selections.
- The extension and app share a team-prefixed app group scoped to the channel. A localized menu
  snapshot contains enabled actions, destination folders and the names and IDs of bound workflows.
  The extension writes a single-use request and targets the containing app with a UUID link. The
  host consumes the file once and checks its age, paths and allowed arguments. Raw paths, workflow
  definitions and action names from external URLs have no execution route.
- Finder menu preferences control visibility, order, favorite folders and workflow IDs. The settings
  mirror carries these preferences. Only macOS controls extension activation. Renaming a bound
  workflow updates its menu title. Deleting it removes it from the menu.
- The app owns the operations and their lifetimes. The extension keeps no clipboard or cut history.
  When files are selected, new documents and cut items go into the enclosing directory. Selecting
  one folder targets that folder. The Finder background targets the current directory.

## Actions

- [Create, move, copy, cut and paste](finder-files.md). Desktop, Downloads and Documents are the
  initial destinations. Add or remove favorites in Settings or choose a different folder on demand.
- [Batch processing](file-batch.md) opens the existing preview with the Finder selection.
- Copy full paths, file names or relative paths. Each item gets its own line. The nearest Git
  working tree is the base for relative paths, with the home directory as the base elsewhere.
  **Copy Contents as Plain Text** accepts UTF-8 files up to 4 MiB combined.
- Open the destination folder in Terminal or the selected items in Visual Studio Code or Cursor.
  Editors must be installed. These actions pass URLs directly to Launch Services.
- [Calculate hashes, find duplicates and change dates](finder-inspect.md).
- [Local Transfer](local-transfer.md) stages the selected files for review before sharing.
- [Workflows](workflows.md) receive paths separated by line breaks. Enable each workflow in
  **Settings → Finder Menu**. The submenu only appears when a saved workflow is bound.
- **Show or Hide Hidden Files** sends Finder its own shortcut and needs Accessibility access.
  **Refresh Finder** asks Finder to update the folder through Automation, keeping windows open.

## Checks

Run the `finder-menu-test`, `finder-files-test` and `finder-inspect-test` harnesses. For a signed
installation, right-click two disposable files and verify both names and digests in the hash tool.
Check that the Services menu still opens batch processing. Change visibility and order in Settings
and reopen the context menu. Create a Markdown file in a test folder and verify it appears there.
