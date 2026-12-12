import Foundation

struct LocalTransferPage: Sendable {
    private let title = String(localized: "Local Transfer")
    private let trusted = String(localized: "Use a trusted local network. Transfers are not encrypted.")
    private let sendText = String(localized: "Send Text")
    private let sendFile = String(localized: "Send File")
    private let text = String(localized: "Text")
    private let file = String(localized: "File")
    private let limit = String(localized: "Up to 32 MiB per file or 64 KiB of text.")
    private let shared = String(localized: "Shared by Mac")
    private let empty = String(localized: "No items shared yet.")
    private let connecting = String(localized: "Connecting to Mac…")
    private let unavailable = String(localized: "Session unavailable. Open a new link from the Mac.")
    private let download = String(localized: "Download")
    private let showText = String(localized: "Show Text")
    private let selectText = String(localized: "Select Text")
    private let sent = String(localized: "Sent to Mac.")
    private let sending = String(localized: "Sending…")
    private let queueFull = String(localized: "The receive queue is full. Clear an item on the Mac and try again.")
    private let failed = String(localized: "Transfer failed. Check the file name and size, then try again.")
    private let language = Bundle.main.preferredLocalizations.first ?? "en"

    func response() -> LocalTransferHTTP.Response {
        let nonce = UUID().uuidString
        let html = """
            <!doctype html>
            <html lang="\(escape(language))">
            <head>
                <meta charset="utf-8">
                <meta name="viewport" content="width=device-width, initial-scale=1">
                <title>\(escape(title))</title>
                <style nonce="\(nonce)">\(Self.style)</style>
            </head>
            <body>
                <main
                    data-text="\(escape(text))" data-empty="\(escape(empty))" data-unavailable="\(escape(unavailable))"
                    data-download="\(escape(download))" data-show="\(escape(showText))" data-select="\(escape(selectText))"
                    data-sent="\(escape(sent))" data-sending="\(escape(sending))" data-queue-full="\(escape(queueFull))"
                    data-failed="\(escape(failed))" data-limit="\(escape(limit))">
                    <header>
                        <h1>\(escape(title))</h1>
                        <p>\(escape(trusted))</p>
                    </header>
                    <section aria-labelledby="shared">
                        <h2 id="shared">\(escape(shared))</h2>
                        <p id="connection" role="status">\(escape(connecting))</p>
                        <ul id="items"></ul>
                    </section>
                    <section aria-label="\(escape(sendText))">
                        <label for="text">\(escape(text))</label>
                        <textarea id="text" rows="3" maxlength="65536"></textarea>
                        <button type="button" id="send-text" disabled>\(escape(sendText))</button>
                    </section>
                    <section aria-label="\(escape(sendFile))">
                        <label for="file">\(escape(file))</label>
                        <input type="file" id="file">
                        <button type="button" id="send-file" disabled>\(escape(sendFile))</button>
                        <p class="hint">\(escape(limit))</p>
                    </section>
                    <p id="result" role="status"></p>
                </main>
                <script nonce="\(nonce)">\(Self.script)</script>
            </body>
            </html>
            """
        return .init(type: "text/html; charset=utf-8", body: Data(html.utf8), nonce: nonce)
    }

    private func escape(_ string: String) -> String {
        string.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static let style = """
        :root {
            color-scheme: light dark;
            --page: light-dark(#eef1f5, #15171c);
            --card: light-dark(#fff, #20232a);
            --line: light-dark(#d5dae3, #383e4c);
            --ink: light-dark(#182137, #eef2fa);
            --quiet: light-dark(#526079, #b0bad1);
            --accent: light-dark(#234eb8, #a6bfff);
            font: 16px system-ui, sans-serif;
        }
        * { box-sizing: border-box; }
        body { margin: 0; background: var(--page); color: var(--ink); }
        main { width: min(100%, 34rem); margin: auto; padding: 1.5rem 1rem 2rem; }
        header { margin: 0 .25rem 1.25rem; }
        h1 { font-size: 1.6rem; line-height: 1.2; letter-spacing: -.025em; margin: 0 0 .5rem; }
        p { margin: 0; color: var(--quiet); line-height: 1.4; }
        section { margin-bottom: .75rem; padding: 1rem; border: 1px solid var(--line);
                  border-radius: 1rem; background: var(--card); }
        h2, label { font-size: .95rem; font-weight: 650; display: block; margin: 0 0 .55rem; }
        textarea, input { display: block; width: 100%; font: inherit; color: inherit; }
        textarea { resize: vertical; background: var(--page); border: 1px solid var(--line);
                   border-radius: .65rem; padding: .7rem; }
        input { padding: .25rem 0; }
        button, a { display: inline-flex; align-items: center; min-height: 44px; font: inherit;
                    font-weight: 600; color: var(--accent); border: 1px solid var(--line);
                    border-radius: .65rem; background: var(--page); padding: .55rem .8rem;
                    margin: .6rem .35rem 0 0; text-decoration: none; }
        button:disabled { opacity: .55; }
        .hint { font-size: .85rem; margin-top: .6rem; }
        #result:not(:empty) { padding: .5rem .25rem; }
        #connection:empty, ul:empty { display: none; }
        ul { list-style: none; margin: 0; padding: 0; }
        li { overflow-wrap: anywhere; padding: .7rem 0 0; margin-top: .7rem; border-top: 1px solid var(--line); }
        li img { display: block; max-width: 100%; max-height: 10rem; margin-top: .5rem; border-radius: .5rem; }
        li textarea { margin-top: .55rem; }
        """

    private static let script = """
        'use strict';
        const node = id => document.getElementById(id);
        const copy = document.querySelector('main').dataset;
        const items = node('items');
        const connection = node('connection');
        const result = node('result');
        const text = node('text');
        const file = node('file');
        let online = false;
        let busy = false;
        let refreshing = false;
        let revision = '';
        const header = {'X-Tinycast-Transfer': '1'};
        const request = (path, options = {}) =>
            fetch('./' + path, {cache: 'no-store', credentials: 'omit', redirect: 'error', headers: header, ...options});

        function buttons() {
            node('send-text').disabled = !online || busy || !text.value.trim();
            node('send-file').disabled = !online || busy || !file.files.length;
        }

        function addItem(item) {
            const row = document.createElement('li');
            const label = document.createElement('strong');
            label.textContent = item.kind === 'text' ? copy.text : item.name;
            row.append(label);
            const size = document.createElement('p');
            size.className = 'hint';
            const mib = item.size >= 1048576;
            size.textContent = new Intl.NumberFormat(document.documentElement.lang, {maximumFractionDigits: 1})
                .format(mib ? item.size / 1048576 : item.size / 1024) + (mib ? ' MiB' : ' KiB');
            row.append(size);
            if (item.preview) {
                const image = document.createElement('img');
                image.alt = item.name;
                image.src = './preview/' + encodeURIComponent(item.id);
                row.append(image);
            }
            if (item.kind === 'file') {
                const link = document.createElement('a');
                link.textContent = copy.download;
                link.href = './file/' + encodeURIComponent(item.id);
                link.download = item.name;
                row.append(link);
            } else {
                const show = document.createElement('button');
                show.type = 'button';
                show.textContent = copy.show;
                show.onclick = async () => {
                    show.disabled = true;
                    try {
                        const response = await request('text/' + encodeURIComponent(item.id));
                        if (!response.ok) throw Error();
                        const preview = document.createElement('textarea');
                        preview.readOnly = true;
                        preview.rows = 4;
                        preview.setAttribute('aria-label', copy.text);
                        preview.value = await response.text();
                        row.append(preview);
                        show.textContent = copy.select;
                        show.onclick = () => { preview.focus(); preview.select(); };
                    } catch {
                        result.textContent = copy.unavailable;
                        refresh();
                    } finally {
                        show.disabled = false;
                    }
                };
                row.append(show);
            }
            items.append(row);
        }

        async function refresh() {
            if (refreshing) return;
            refreshing = true;
            try {
                const response = await request('items');
                if (!response.ok) throw Error();
                const shared = await response.json();
                const updated = JSON.stringify(shared);
                connection.textContent = shared.length ? '' : copy.empty;
                if (updated !== revision) {
                    revision = updated;
                    items.replaceChildren();
                    shared.forEach(addItem);
                }
                online = true;
            } catch {
                online = false;
                revision = '';
                connection.textContent = copy.unavailable;
                items.replaceChildren();
            } finally {
                refreshing = false;
                buttons();
            }
        }

        async function send(body, uploadedName) {
            if (!online || busy) return;
            if (body.size > (uploadedName === undefined ? 65536 : 33554432)) {
                result.textContent = copy.limit;
                return;
            }
            const originalText = text.value;
            busy = true;
            buttons();
            result.textContent = copy.sending;
            try {
                const headers = {...header, 'Content-Type': 'application/octet-stream'};
                if (uploadedName !== undefined) headers['X-Tinycast-Filename'] = encodeURIComponent(uploadedName);
                const response = await request(uploadedName === undefined ? 'send-text' : 'send-file',
                    {method: 'POST', headers, body});
                if (response.ok) {
                    result.textContent = copy.sent;
                    if (uploadedName === undefined) {
                        if (text.value === originalText) text.value = '';
                    } else if (file.files[0] === body) {
                        file.value = '';
                    }
                } else if (response.status === 409) {
                    result.textContent = copy.queueFull;
                } else {
                    result.textContent = copy.failed;
                }
            } catch {
                result.textContent = copy.failed;
                refresh();
            } finally {
                busy = false;
                buttons();
            }
        }

        node('send-text').addEventListener('click', () => {
            send(new Blob([text.value], {type: 'application/octet-stream'}));
        });
        node('send-file').addEventListener('click', () => {
            const selection = file.files[0];
            if (selection) send(selection, selection.name);
        });
        text.addEventListener('input', buttons);
        file.addEventListener('change', buttons);
        document.addEventListener('visibilitychange', () => { if (!document.hidden) refresh(); });
        setInterval(() => { if (!document.hidden) refresh(); }, 4000);
        refresh();
        """
}
