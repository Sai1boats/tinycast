# Local Todos

## Invariants

- Each channel owns its projects and tasks in `~/Library/Application Support/<bundle-id>/todos.json`.
  Existing flat lists open in Inbox with their original IDs, titles and completion states. The first
  successful edit atomically writes the project document. Unreadable data is never overwritten.
- A project holds tasks with one level of subtasks. Moving or deleting a task includes its subtasks.
  Completing a task completes its subtasks. Reopening a subtask also reopens its parent.
- Pending local notifications belong to macOS and use each task's UUID. Startup and committed
  task changes reconcile future incomplete reminders with Notification Center. Renaming, moving,
  rescheduling, completion and deletion update the pending requests.
- Only explicitly saving a new reminder asks for notification access. Failed authorization leaves
  the editor intact. Scheduling failures after a successful save can be retried in the window.
- Title and notes drafts belong to task IDs. Saving another field leaves them intact. Switching tasks,
  closing details or closing the window submits drafts, and quitting waits for pending disk writes.
  If a title or notes draft is still pending at quit, it is recovered from a companion drafts file.
- The coordinator serializes writes and applies each edit to the latest committed board. Deletion Undo
  restores only the removed task and its subtasks. A failed restoration stays available for retry.

## Using the list

Open **Local Todos** in the launcher or assign a shortcut in Settings → Commands. The resizable
Focus Panel opens at 1150 × 650 with a sidebar and task list. Double-click a task, press Return
with a row selected, or use the toolbar button to open details. A wide window adds a 310 pt
inspector. A narrow window opens details in the content area. The sidebar provides smart views
(**Inbox**, **Today**, **Scheduled**, **All**), colored
custom **Projects**, and an embedded **Focus Dock** when Pomodoro is enabled. Click the plus beside
**Projects** and enter its name in the dialog.

With the list focused, use Up and Down to select a row, Space to toggle completion, Return to open
details and Escape to leave an editor, close details, or close the window. Hover a task row to
start a Pomodoro (`⌘P`), add an inline subtask, edit its title in place, or open the context
menu to move or delete it. `⌘Z` can undo deletion for five seconds while the list has focus.
The inspector edits the title, notes, priority, pomodoro estimate (`0–8`), planned date, reminder
and subtasks. Completed root tasks collapse under **Completed (N)**.

The bottom composer cycles priority and shows the selected plan and reminder dates before
submission. Tasks added in **Today** start with today's planned date. Tasks added in **Scheduled**
start with tomorrow's. **Today** shows tasks with a planned date or reminder due today or earlier.
**Scheduled** shows tasks with either date. A qualifying subtask brings its parent into the view
and opens the group.

Right-click a custom project and choose **Rename** to update its name and the project on its tasks and reminders.
Delete a custom project from its header or sidebar context menu. Confirmation moves its tasks and
subtasks to Inbox with their reminder times intact.

Select the **Time reminder** bell to set a notification. The evening preset changes to
**Tomorrow 18:00** at 18:00. Overdue incomplete reminders highlight in red. Delivery follows this
Mac's notification and Focus settings. Clicking a reminder opens its project and task. Clear the
reminder and save to cancel it.

In the launcher, type `todo` or `待办` followed by a title to prepare a task in the composer.
Quick entry opens a confirmation with the parsed date, reminder, and project when available.
In Notes, send selected text to Todos to prepare a task with a link back to its source note.


## Cross-device sync

Enable **Sync Todos** in **Settings → Backup → Remote Sync** to share this board and its Pomodoro
session. The header’s cloud button requests a pass and shows the most recent result. Accepted
boards go through the coordinator’s write queue and the same reminder reconciliation as a local
edit. The Mac preserves in-progress editor input when another device changes the same row.
See [Remote Sync](remote-sync.md) for revisions, deletion tombstones and focus accounting.

Choose **Local Todos** when exporting a backup to include tasks and projects. Import adds new
task IDs and retains the contents of existing tasks.

## Snooze a reminder

On an open task or subtask with a reminder, use **Snooze Reminder** in the row menu. The 15, 30
and 60 minute choices count from the later of now and the existing reminder. Tomorrow at 09:00
appears only when it would move the reminder later. This updates the same task and notification
through the normal save path. Its planned day stays unchanged.
