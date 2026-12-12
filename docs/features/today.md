# Today Dashboard

Open **Today Dashboard** or bind it under Settings → Commands. The dashboard reads the existing
task board, calendar and Pomodoro session. It owns no copy of those records.

## Invariants

- An unfinished item appears when its plan or reminder is due by the end of today. A due child
  appears under its own name with its parent's title for context. Toggling the child changes that
  child. Completing a parent follows the list's normal subtask rule.
- Completed rows count tasks planned for or reminded today. The board has no completion timestamp.
  Copy Summary writes these tasks, pending tasks and today's focus time as Markdown. It excludes
  calendar titles, meeting links and note bodies.
- When Calendar is enabled and authorized, the dashboard uses its selected calendars and shares
  MeetingClock. All-day, declined and past events are excluded. Overlapping intervals consume their
  union. The first available slot must fit a full configured focus session before local midnight.
  The suggested interval does not write an event or start a timer.
- Select a task title for details. The play button binds a top-level task to Pomodoro. New tasks
  open with today's plan and no reminder. Focus charts show 7 or 30 days recorded on this Mac.
  Disabled integrations lead to their settings or stay hidden.

Run `./Scripts/run-tests.sh today-test` for the calendar boundary, overlap and task selection cases.
