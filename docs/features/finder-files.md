# Finder file operations

## Invariants

- AppCore owns one main-actor `FinderFileCoordinator`. It accepts one operation at a time. All
  filesystem work runs off the main actor in `FinderFileService`.
- Cut captures the selected paths and file identities in memory. The files stay in place and
  the system clipboard remains untouched. A new cut replaces that selection. Stopping the
  coordinator clears it.
- Paste moves each captured item independently. Only unsuccessful or unprocessed items remain
  available for another paste. A file that replaced a cut item at its old path fails validation.
- Move and paste use an exclusive rename on the same volume. Across volumes, choose Copy and
  verify the result before removing anything at the source. A same-folder transfer, a name
  collision (including a dangling symlink), overlapping source folders or a folder inside
  itself cannot overwrite or merge files.
- Creation and copying stage their output in a private directory on the destination volume.
  The final exclusive rename publishes one complete item. A selected symlink transfers as a link.
- Click the progress HUD to stop a transfer. An in-flight system copy may finish writing its
  temporary item before cancellation discards it. Already published items stay in place.

## New File

The Finder menu passes `txt`, `md`, `json`, `docx` or `xlsx`. Text and Markdown start empty.
JSON starts with an empty object. Word starts with an empty paragraph and Excel with a blank
worksheet. The Office documents contain small stored ZIP packages with Open XML relationships
and content types. Their CRCs use the existing platform implementation.

The app uses the localized Untitled stem, adding a number on collision. Finder selects the
new document after publication.

## Verification

Run `./Scripts/run-tests.sh finder-files-test`. The harness uses disposable directories and
checks the package structure, concurrent creation, partial retries, source replacement, links,
nested directories and cancellation. For a manual check, open the new Office files in a compatible
editor and paste a mixed selection into a folder containing one conflicting name. Resolve that
conflict and paste again. Only the skipped item should move on the second paste.
