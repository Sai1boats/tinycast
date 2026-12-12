# Finder checksums, duplicate files and dates

## Invariants

- The three Finder commands share one Focus Panel. A fresh request replaces an unfinished scan.
  Confirmation and application lock the selection. Closing the window cancels outstanding work and
  invalidates callbacks. **Stop** leaves any completed changes in place.
- File reads, directory traversal, comparison and writes run off the main actor. Only regular files
  are eligible. A file with multiple hard links is ineligible for Trash and date edits.
- A scan makes no changes. Both operations require confirmation through Tinycast's dialog controller.
  The runner checks file identity, link count, size and nanosecond timestamps against the preview.
  An error belongs to the affected row. Refresh before retrying.
- No results or file contents are saved by this tool. Copy buttons write one digest to the clipboard.

## Commands

**Calculate MD5 and SHA-256** streams each selected file in 512 KiB blocks and computes both digests
in a single pass. The two lowercase hexadecimal values are individually selectable and copyable.

**Find Duplicate Files** accepts files and folders. Folder traversal skips hidden entries, symbolic
links and package contents. Scans are limited to 20,000 distinct paths including the selected roots.
Only same-size candidates need SHA-256. Each group starts unselected and must keep at least one file.
Before each move the runner compares the selected copy and a retained file byte for byte, then
rechecks both paths. The comparison covers file contents and excludes metadata such as Finder tags.
The macOS Trash call uses a path, so another process could still replace a file between the final
check and the move. There is no permanent deletion fallback.

**Change File Dates** accepts individual files. Select creation time, modification time or both.
The preview uses local time and the controls set minute precision. The runner sets both attributes
in one descriptor-based call, preserving the exact original value of an unchecked field. This keeps
APFS from silently moving creation time backwards when modification time is backdated. The runner
reads the dates back and reports any discrepancy.

## Verification

Run the standalone `finder-inspect-test` with `FinderInspectPlan.swift` and `FinderInspectRunner.swift`.
It uses disposable files and substitutes a move inside its temporary directory for Trash. It checks
known digests, grouping, a simulated hash collision, retention, stale inputs, hard and symbolic links,
cancellation and separate and combined date edits. For manual verification, inspect each panel in both
appearances at its initial and minimum sizes. Confirm cancelling either dialog leaves all files intact.
