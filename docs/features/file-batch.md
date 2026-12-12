# File batch processing

## Invariants

- Finder offers **Batch Process Files with Tinycast…** in the selected files' context menu under
  **Services**. Finder hands over file URLs through a native macOS file service. The launcher command
  opens the same window with a file chooser.
- The Focus Panel previews each source, destination and reason for skipping an entry. **Apply Changes**
  runs the displayed plan. Previewing and changing options leave the files untouched.
- Each write uses an exclusive rename on the destination filesystem. Existing files, directories
  and symlinks are preserved. Sources that change between preview and execution fail individually.
- Only regular files are processed. **Stop** cancels pending work. Any files committed before stopping
  stay in place and the window marks what completed, failed, was skipped or remains pending.

## Operations

- **Rename** can find and replace text in a filename stem, add a prefix or suffix and append sequence
  numbers. The preview keeps the original extension and numbers files in natural filename order.
- **Compress / Convert Images** writes separate JPEG, HEIC or PNG copies beside the originals.
  JPEG and HEIC expose a quality control. All three can limit the long edge without enlarging an
  image. The decoder applies orientation when producing a fresh image. JPEG renders transparency
  against white and animations or multiple frames are skipped.
- **Organize** moves each file into a subfolder of its original folder, using the lowercase extension
  (or `No Extension`) or a `YYYY-MM` modification month in the current time zone.

Preview and execution run off the main actor. The coordinator owns cancellation and publishes
one result per attempted file. Image copies are encoded in a private temporary directory and
promoted only after encoding succeeds. Finder registration uses `NSServices`, with
`NSApplicationIdentifier = com.apple.finder` and a port tied to the built bundle name.

## Verification

Select two disposable files in Finder and choose **Services → Batch Process Files with Tinycast…**.
Confirm both rows appear without prompting for a file path. Set a rename prefix, check the preview
and apply it. Repeat with image copies and sorting by extension. Copy a same-named destination
into place after preview and confirm it stays untouched. `file-batch-test` also covers this race,
source changes, symlink protection, cancellation, date grouping and ImageIO output.

macOS may show disabled services under **System Settings → Keyboard → Keyboard Shortcuts → Services**.
