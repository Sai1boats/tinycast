# Tinycast Sync

Notes runs at `https://101.132.115.46:60001/` and Todos at `https://101.132.115.46:60002/`. The two origins have independent manifests, workers, caches and notification subscriptions. Both use the same API, token and database. One Python 3.11 process owns both listeners and the 15-second reminder scheduler.

## Pair a device

1. Get the `sync_token` field from `/etc/tinycast-sync/config.json` over your trusted administrator connection. The file is owner-readable only. Device pairing exchanges the Bearer credential for a 30-day Secure, HttpOnly, SameSite=Lax application cookie.
2. Obtain the root certificate from `/etc/tinycast-sync/tls/ca.crt` or download the configuration profile at `/cert/tinycast-ca.mobileconfig`. Verify the SHA-256 fingerprint out of band before installing the root. The public certificate and profile may also be transferred over the administrator connection.
3. On iPhone or iPad install the profile in Settings, then enable full trust under **General → About → Certificate Trust Settings**. On Android import `/cert/ca.crt` as a CA certificate in the device's security settings. [Apple certificate trust instructions](https://support.apple.com/en-us/102390)
4. Open each app, pair it, and add it to the home screen. Enable notifications from **同步与设置** in the installed app. On iOS and iPadOS, Web Push requires a Home Screen web app and permission granted through a user gesture. [WebKit Web Push guide](https://webkit.org/blog/13878/web-push-for-web-apps-on-ios-and-ipados/)

## Local development and verification

Run from this directory with Python 3.11. On macOS the browser tests use installed Google Chrome. Elsewhere install the Playwright Chromium build with `python -m playwright install chromium`, or set `CHROME_BIN` to an installed Chromium executable. The integration tests bind ports 60001 and 60002 on loopback and generate their own config, certificate and storage directories.

```sh
python3.11 -m venv .venv
.venv/bin/pip install -r requirements-dev.txt
.venv/bin/pytest -q
TINYCAST_NO_TLS=1 TINYCAST_CONFIG_FILE="$PWD/.local/config.json" \
    TINYCAST_DATA_DIR="$PWD/.local/data" .venv/bin/python -m server.main
```

`TINYCAST_TLS_DIR` defaults to the `tls` directory alongside the config file. `TINYCAST_TLS_CERT` and `TINYCAST_TLS_KEY` select a certificate chain and its matching key. Health reports the fingerprint of the selected leaf. For externally supplied certificates, provision the corresponding public CA and profile through the same TLS directory.

## Production

Copy the source tree to `/opt/tinycast-sync`, excluding `.venv`, `.local`, caches and test logs. Run `/opt/tinycast-sync/deploy/install.sh` as root. It uses the system Python 3.11 and pip to install the Linux lockfile in the private venv. The service runs as `tinycast-sync` with systemd credentials for the token config and leaf key. The CA signing key stays root-only. Running the installer again preserves the database, pairing token, VAPID identity and root CA. To renew the leaf, rerun the installer within seven days of expiry. Verify both origins with `curl --cacert /etc/tinycast-sync/tls/ca.crt`.

## Sync contract

All application routes use `/api/v1`. `GET /health`, the PWA shell and the two public certificate downloads are public. Use an Authorization Bearer header for native clients. The browser pairs with `POST /auth/verify` or `POST /auth/session`, both with the header. Only event streams and asset image GETs additionally accept a query token. Access logging is disabled on both listeners.

- **Notes.** Use `GET /notes?include_deleted=1` for metadata and tombstones. `GET` or `PUT /notes/{filename}` reads or saves the raw UTF-8 Markdown. Send the last observed `base_sha256`, or the empty string for create-only. A 409 returns the current version. Renames compare the source revision and preserve its pin. `PATCH /notes/{filename}/pin` updates the pin. `DELETE` moves the file to `notes/.trash/`. `POST /notes/assets` accepts a multipart `file` or raw bytes with `?filename=photo.png`. It returns a Markdown-relative `assets/…` path.
- **Todos.** `GET /todos` returns the board with revision, origin and tombstones. `PUT /todos` accepts a full Swift-shaped board with optional `base_revision`, `updated_by` and `deleted_ids`. Per-item `updatedAt` is an ISO UTC sync extension that Swift Codable ignores. `reminder` accepts timezone-qualified ISO input and Swift's seconds since 2001-01-01 UTC. Responses and `todos.json` encode reminders as Swift seconds. A current-revision save preserves manual order and records omitted IDs as deleted. A stale save unions projects, keeps the newest item by timestamp, breaks ties by canonical JSON, and returns merged items in UUID order. Deleted UUIDs win. Subtasks follow their parent's deletion, project and completion. Use a new UUID for a new task.
- **Optional Todo fields.** `plannedDay` is an optional Gregorian `YYYY-MM-DD` date for planning. Only `reminder` schedules a notification. `sourceNote` is an optional Notes filename. Pass `include_note_links=false` to exclude note links from board reads and writes. An omitted field preserves its existing value and an explicit null clears it.
- **Focus.** `GET/PUT /pomodoro` share the session configuration, cycle index, running interval, paused remainder, elapsed time and daily counters. Writes identify the expected revision and their mutation UUID. An intervening write or completion returns the current session. The server settles each deadline in one transaction with the push and any task credit, and leaves the next phase ready to start. Focus and break completions use different notifications. The defaults for focus, short break, long break and the cycle length are 25, 5, 15 and 4.
- **Client compatibility.** `GET /health` advertises `todo-planned-day`, `todo-source-note` and `pomodoro-session-v2` when supported. Rerun the installer with the existing storage and credentials to upgrade. Installed PWAs update their cached pages when the new worker activates.
- **Events and devices.** `GET /events` streams named change events and heartbeat pings. Reconnects refresh the current snapshot. `POST /devices/heartbeat` records a device and `GET /devices` returns last-seen times.
- **Notifications.** `GET /push/vapid-public-key` supplies the application server key. `POST /push/subscribe`, `/push/unsubscribe` and `/push/test` manage delivery. The test endpoint accepts an endpoint or an app and reports sent, failed and pruned counts. Due reminders and finished timers enqueue one delivery per subscribed device. Successful deliveries are removed, transient failures remain queued, and 404/410 removes the subscription.

The database uses WAL and serializes transactions across both origins. A file operation journal replays committed changes to Markdown files, trash and the board mirror after interruption. `vapid.json`, `sync.db`, `todos.json` and `notes/` live under `/srv/tinycast-sync`. Physical push delivery can be retried if the process stops between provider acceptance and local acknowledgement. A stable notification tag groups such retries on the device.

