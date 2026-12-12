# Port Manager

Open **Port Manager** to find local TCP listeners by port, PID, process name or path.
Select a row to inspect the executable and working directory. Copy Port copies only the number.
Show in Finder reveals the working directory when macOS reports one. Command-R refreshes the snapshot.

## Invariants

- The scanner reads local process and socket metadata with libproc. It sends no network traffic,
  requests no elevation, keeps no history and does no polling. macOS may hide other users' processes.
- IPv4 and IPv6 listeners for the same process and port share a row. The selection includes PID,
  process start time and port. Filtering never targets a hidden row.
- Stop Process asks for confirmation. The request checks ownership, executable, start time and
  listening port again immediately before sending SIGTERM. It never targets Tinycast itself,
  PID 1, a root process or another user's process. A successful request does not guarantee exit.
  A new snapshot shows processes that kept running. No forced termination is attempted.
- Closing the window cancels the current operation and clears the snapshot.

`./Scripts/run-tests.sh ports-test` creates a loopback listener and covers filtering, identity changes
and refusal to signal the harness itself.
