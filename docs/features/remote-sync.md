# Remote Sync

**Settings → Backup → Remote Sync** connects this Mac to the Tinycast Notes and Todos web apps. Search Settings for “Remote Sync”, “Sync Token” or “PWA” to reach the pairing controls.

## Invariants

- Sync is off by default. Only the local Settings toggle grants permission to send content.
- A generic-password Keychain item holds the bearer token under service `<bundle-id>.remote-sync` and account `sync-token`. Its scope includes the API origin and certificate pin. Changing either requires saving a token for the new destination.
- Each connection uses a private ephemeral URL session with caching, cookies and credential storage disabled. Requests carry the bearer in the Authorization header. The client declines redirects.
- A configured SHA-256 pin must match a certificate in the expected host’s chain. Security.framework validates the TLS connection with that certificate as its trust anchor. An empty pin selects the Mac’s system trust settings.
- `AppCore` owns `RemoteSyncStore`. It connects the Notes, Todos and Pomodoro stores at startup and drains local checkpoint writes at termination. A new configuration cancels its predecessor’s requests and event stream.

## Pair this Mac

1. Enter the server origin and a device name. The deployed Notes origin is `https://101.132.115.46:60001`. Both production ports expose the same API.
2. For a private certificate, enter the SHA-256 fingerprint supplied by the administrator over a trusted channel. Colons, spaces and letter case are accepted. A root pin survives leaf renewal under that root.
3. Enter the Sync Token and click **Save**. **Test Connection** reads public health and verifies the bearer. Clear the field and save to remove the credential.
4. Choose **Sync Notes** and/or **Sync Todos**, then turn on **Enable Remote Sync**. The Todos switch includes the shared Pomodoro session. **Sync Now** requests an immediate pass. The cloud button in either window also shows the last sync time or error.
5. **Open Notes PWA** opens port 60001 and **Open Todos PWA** opens port 60002. Each web app pairs independently. A custom single-origin installation uses its configured port for both buttons. Plain HTTP is accepted only on loopback.

## Notes and images

The planner compares each filename’s saved local and server hashes with its last shared baseline. Creates use an empty base hash. Edits and identifiable same-content renames submit the last server hash. Pins merge independently of content. A concurrently edited remote file takes precedence over a local deletion, and a locally edited file can be recreated after a remote tombstone.

A remote edit of a dirty open note installs a revision-checked disk version and leaves the draft in the editor. **View Changes** compares the draft and disk version. Choose **Keep Draft** to continue editing, **Load Disk Version** to open the synced version, or **Save Draft as Copy** to preserve the draft as a separate note. If the saved local Markdown also diverged, Tinycast first writes a separate conflict copy. A tombstone moves an unchanged local file to the Mac’s Trash. The Mac defers deletion of an active dirty draft.

Image uploads use content-addressed names returned by the server. Tinycast keeps the original local links and records their server paths. Received image bytes must match their filename’s SHA-256 before installation. If a locally named image goes missing, sync downloads the portable copy and repairs that reference. HEIC remains in the local library and travels as a PNG. Both the asset store and note repository check paths before writing.

Stage 1 supports revision checks for note PUT. DELETE accepts only a filename. Tinycast reads the current revision and pin immediately before deleting. An edit between those requests can still move to the server’s `notes/.trash/` directory.

## Todos and focus

Per-task UTC edit timestamps, the last agreed board and deletion tombstones drive the merge. New tasks from both devices survive. A newer task wins over an older edit and deletion wins for a retired UUID. The merge preserves manual ordering on a current board, reconciles projects and colors, and normalizes subtasks before calling `TodoBoard.validated()`. A local reminder date stays a number of seconds since 2001-01-01 UTC on the wire.

The coordinator serializes accepted boards with local saves and reconciles Notification Center. Sync waits through the deletion Undo window. A pull that would replace a row or inspector field being edited retries after the edit. The optional `plannedDay` field is a Gregorian `YYYY-MM-DD` used for Today and Scheduled. Only a reminder instant schedules a notification. In the Todos PWA a matching subtask brings its parent into Today or Scheduled.

A task can link to a Notes filename. The Mac shares this association only when both Notes and Todos sync are enabled. With Todos sync alone, the association stays on the Mac and is preserved when the server board updates. Clients that omit a plan or note link preserve the server's value, while an explicit null clears it.

Focus actions share the configuration, bound task, phase, cycle, deadline, paused remainder, elapsed running time and daily counters. Paused time has no effect on either counter. The server records each accepted deadline once and leaves the next phase ready to start on either device. Focus completion credits the bound task by its elapsed minutes and issues a focus push. Break completion issues a break push and leaves task statistics intact. The daily bucket uses the session time zone and attributes focus time at midnight to the day it was spent. A settled or newer shared timer supersedes edits based on an older revision.

Servers that predate this protocol still sync Notes and ordinary Todo fields. The Mac displays an upgrade message and keeps planned dates and note links on this Mac. To enable shared timing and planned dates, upgrade the server using the existing configuration, TLS files, and data directory, then choose **Sync Now**. The browser updates its cached app shell when the new service worker activates.

The Notes and Todos title bars show a cloud icon while sync is enabled. Setup errors and failed
requests have a visible label. Hover to read the reason and use Retry to try a failed connection
again. During a request, the indicator reports the current operation.

## Scheduling and storage

Enabling a configured connection starts a sync pass and a cancellable server-sent event stream. Connecting or reconnecting refreshes the snapshot. Notes, Todos and Pomodoro events request another pass. Concurrent requests coalesce, local writes debounce for 450 ms, and a 60-second poll covers dropped events. Reconnect delays grow to one minute.

Each origin has an atomic JSON checkpoint under `~/Library/Application Support/<bundle-id>/RemoteSync/`. Changing the Notes folder starts a fresh Notes comparison for that directory. Local commits made while offline are reconciled at the next successful connection. The checkpoint stays on this Mac. The five non-secret preferences participate in the settings mirror and settings backups.

The native harness is `./Scripts/run-tests.sh remote-sync-test`. With the Stage 1 development
dependencies installed, run `sync-server/.venv/bin/python Scripts/test-remote-sync.py` from the
repository root for end-to-end verification. The runner starts a loopback HTTPS server on a free
port. It generates a private CA, a leaf certificate and a bearer token in a temporary directory.
The harness exercises TLS and SSE, pairs a temporary Keychain item, and runs the native stores
through conflict resolution, reminders and focus. The runner closes its listener and removes the
fixture when the harness exits.
