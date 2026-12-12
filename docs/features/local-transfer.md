# Local Transfer

The **Local Transfer** launcher command opens a native Focus Panel for sharing files, photos and
plain text between this Mac and a phone browser. Use a trusted Wi-Fi or Ethernet network that lets
the two devices reach each other. Transfers use HTTP without encryption or any internet service.

## Invariants

- A draft can be typed before starting the listener. Starting does not publish that draft.
  Send Text is a separate explicit action.
- Opening the window does not create a listener. **Start Sharing** binds an ephemeral port on the
  selected local IPv4 address. Connections must come from its private subnet. A random 192-bit
  token identifies each session. Anyone who can reach the address and has the link can use it.
- **Stop Sharing**, closing the window, app quit, Mac sleep, loss of the chosen address and the
  15-minute deadline cancel the listener and its connections and discard the temporary queues.
  A new session issues a fresh link. Keep the window open while using the link.
- The server accepts a small, fixed set of HTTP/1.1 requests. It checks the host and token, rejects
  cross-site fetches, requires the exact same origin and a custom header for uploads, and allows
  one request per connection. The page loads all assets from the session itself. Its responses
  disable caching and referrer propagation.
- Files are capped at 32 MiB and text at 64 KiB. Each queue holds eight items and 64 MiB. The
  listener bounds request headers, connections and time per request. An upload reserves a queue
  slot and its declared bytes before reading the body.
- Only text explicitly sent and files explicitly selected on the Mac are visible in the browser.
  Picking a file stages a bounded snapshot. Requests address items by ID. Received files are
  never web downloads, and received text reaches the pasteboard only when copied.
- The Mac previews supported raster images as bounded PNG thumbnails and renders text literally.
  Other files show their name and size and download as binary attachments. Received files are only
  written after you confirm a destination folder. They receive macOS quarantine metadata, and a
  filename collision adds a numeric suffix without replacing existing files.

## Finder selection

From Finder, select up to eight regular files and choose the sharing action. Review the paths,
remove unwanted files and choose **Share Selected Files**. This confirmation reads a bounded
snapshot of each file and starts sharing on the chosen address or adds the files to the active
session. The whole selection must fit in the remaining queue. Unreadable files, symbolic links,
folders and unsupported filenames reject the batch before publication. **Cancel** clears the
selection and preserves the text draft and any active session.

## Interaction

1. Open **Local Transfer** from the launcher, then select **Start Sharing**. Choose the network
   address first if the Mac has multiple eligible addresses.
2. Scan the QR code with a phone on the same network, or copy the link and open it on that phone.
3. On the Mac, type or paste text and select **Send Text**, or select **Share File…**. The phone's
   browser shows them under **Shared by Mac**. On the phone, use **Send Text** or **Send File** to
   queue content in the Mac's **Receive from Phone** card.
4. Review received content before choosing **Copy Text**, **Save File…**, or **Dismiss**.
   Choose **Stop Sharing** when finished.

If the browser cannot connect, confirm both devices are on the same network and check Tinycast's
Local Network access in System Settings. Guest Wi-Fi can prevent devices from reaching each other.

`local-transfer-test` runs through the real listener on loopback. It covers request policy,
bidirectional Unicode text and image bytes, downloads and previews, queue limits, exclusive saves,
Finder batches, session expiry and disconnecting an in-flight request on stop.
