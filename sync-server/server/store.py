import asyncio
import hashlib
import json
import os
import sqlite3
import threading
import uuid

from fastapi import HTTPException
from fastapi.responses import JSONResponse

from . import board, notes
from .files import atomic, directory, now, packed, read_file, regular, sync_dir
from .models import BoardEdit, Pomodoro

SCHEMA = """
CREATE TABLE IF NOT EXISTS notes_meta(filename TEXT PRIMARY KEY, sha256 TEXT, updated_at TEXT,
 pinned INTEGER, deleted_at TEXT, size INTEGER, preview TEXT, tags_json TEXT, task_done INTEGER,
 task_total INTEGER, image_count INTEGER);
CREATE TABLE IF NOT EXISTS todos_state(id INTEGER PRIMARY KEY CHECK(id=1), revision INTEGER,
 updated_at TEXT, updated_by TEXT, board_json TEXT, deleted_ids_json TEXT);
CREATE TABLE IF NOT EXISTS pomodoro_state(id INTEGER PRIMARY KEY CHECK(id=1), state_json TEXT, updated_at TEXT);
CREATE TABLE IF NOT EXISTS push_subscriptions(endpoint TEXT PRIMARY KEY, p256dh TEXT, auth TEXT, app TEXT,
 device_name TEXT, created_at TEXT, last_used_at TEXT);
CREATE TABLE IF NOT EXISTS reminder_notifications(task_id TEXT PRIMARY KEY, reminder_iso TEXT, notified_at TEXT);
CREATE TABLE IF NOT EXISTS reminder_history(task_id TEXT, reminder_iso TEXT, PRIMARY KEY(task_id, reminder_iso));
CREATE TABLE IF NOT EXISTS pomodoro_history(ends_at TEXT PRIMARY KEY);
CREATE TABLE IF NOT EXISTS push_queue(event TEXT, endpoint TEXT, payload TEXT, PRIMARY KEY(event, endpoint));
CREATE TABLE IF NOT EXISTS devices(device_id TEXT PRIMARY KEY, device_name TEXT, platform TEXT, app TEXT,
 last_seen_at TEXT);
CREATE TABLE IF NOT EXISTS file_ops(id INTEGER PRIMARY KEY, op TEXT, name TEXT, content BLOB, target TEXT);
"""


class Store:
    def __init__(self, data):
        self.data = data
        self.notes = data / "notes"
        self.assets = self.notes / "assets"
        self.trash = self.notes / ".trash"
        for folder in (self.data, self.notes, self.assets, self.trash):
            directory(folder)
        self.lock = threading.RLock()
        self.files_seen = {}
        self.db = sqlite3.connect(data / "sync.db", check_same_thread=False)
        self.db.row_factory = sqlite3.Row
        self.db.execute("PRAGMA journal_mode=WAL")
        self.db.executescript(SCHEMA)
        self.flush()
        with self.db:
            if self.db.execute("SELECT 1 FROM todos_state").fetchone() is None:
                mirror = data / "todos.json"
                initial = json.loads(read_file(mirror)) if regular(mirror) else {"projects": [], "items": []}
                if isinstance(initial, list):
                    initial = {"projects": [], "items": initial}
                edit = BoardEdit.model_validate(initial)
                base = dict(revision=0, items=[], projects=[], projectColors={}, deleted_ids=[])
                state = board.merge(base, edit, now())
                state["revision"] = 0
                board.write_board(self.db, state)
            else:
                state = board.read_board(self.db)
                body = packed({k: state[k] for k in ("projects", "projectColors", "items")}).encode()
                if not regular(data / "todos.json") or read_file(data / "todos.json") != body:
                    self.db.execute("INSERT INTO file_ops(op,name,content) VALUES('board','todos.json',?)", (body,))
            self.db.execute("INSERT OR IGNORE INTO pomodoro_state VALUES(1,?,?)", (packed(Pomodoro().record()), now()))
            self.index_notes()
        self.flush()

    async def call(self, method, *args):
        return await asyncio.to_thread(self.transaction, method, *args)

    def transaction(self, method, *args):
        with self.lock:
            directory(self.notes)
            self.flush()
            with self.db:
                result = method(*args)
            self.flush()
            return result

    def flush(self):
        # SQLite commits the replayable file operations and metadata in the same transaction.
        for row in self.db.execute("SELECT * FROM file_ops ORDER BY id").fetchall():
            op, name = row["op"], row["name"]
            if op == "board":
                atomic(self.data / "todos.json", row["content"])
            elif op == "write":
                atomic(self.notes / notes.filename(name), row["content"])
                self.files_seen.pop(name, None)
            elif op == "trash":
                src, dest = self.notes / notes.filename(name), self.trash / row["target"]
                directory(self.trash)
                if regular(src):
                    os.replace(src, dest)
                    sync_dir(self.notes)
                    sync_dir(self.trash)
                self.files_seen.pop(name, None)
            with self.db:
                self.db.execute("DELETE FROM file_ops WHERE id=?", (row["id"],))

    def meta(self, name):
        return self.db.execute("SELECT * FROM notes_meta WHERE filename=?", (name,)).fetchone()

    def set_meta(self, name, content, pinned, stamp):
        data = content.encode()
        digest = hashlib.sha256(data).hexdigest()
        preview, tags, done, total, images = notes.summary(content)
        self.db.execute("INSERT OR REPLACE INTO notes_meta VALUES(?,?,?,?,NULL,?,?,?,?,?,?)",
                        (name, digest, stamp, bool(pinned), len(data), preview, packed(tags), done, total, images))
        return digest

    def refresh(self, name):
        name = notes.filename(name)
        path = self.notes / name
        row = self.meta(name)
        if regular(path):
            info = path.stat()
            signature = (info.st_ino, info.st_mtime_ns, info.st_size)
            if self.files_seen.get(name) != signature:
                data = read_file(path)
                if not row or row["deleted_at"] or hashlib.sha256(data).hexdigest() != row["sha256"]:
                    self.set_meta(name, data.decode(), row and row["pinned"] and not row["deleted_at"], now())
                    row = self.meta(name)
                self.files_seen[name] = signature
        elif row and not row["deleted_at"]:
            self.tombstone(name, now())
            row = self.meta(name)
        return row

    def index_notes(self):
        known = {row[0] for row in self.db.execute("SELECT filename FROM notes_meta WHERE deleted_at IS NULL")}
        for path in self.notes.iterdir():
            if path.name.startswith(".") or path.suffix != ".md":
                continue
            if path.is_symlink() or not path.is_file():
                continue
            name = notes.filename(path.name)
            if name != path.name:
                if regular(self.notes / name):
                    continue
                os.replace(path, self.notes / name)
                self.files_seen.pop(name, None)
            self.refresh(name)
            known.discard(name)
        for name in known:
            self.tombstone(name, now())

    def listing(self, include_deleted):
        self.index_notes()
        query = "SELECT * FROM notes_meta"
        if not include_deleted:
            query += " WHERE deleted_at IS NULL"
        result = []
        for row in self.db.execute(query + " ORDER BY pinned DESC, updated_at DESC, filename"):
            item = dict(row)
            item["tags"] = json.loads(item.pop("tags_json"))
            item["pinned"] = bool(item["pinned"])
            result.append(item)
        return dict(notes=result, server_time=now())

    def live(self, name):
        row = self.refresh(name)
        if not row or row["deleted_at"]:
            raise HTTPException(404, "note not found")
        return row

    def note(self, name):
        name = notes.filename(name)
        row = self.live(name)
        return dict(filename=name, content=read_file(self.notes / name).decode(), sha256=row["sha256"],
                    updated_at=row["updated_at"], pinned=bool(row["pinned"]))

    def tombstone(self, name, stamp):
        self.db.execute("UPDATE notes_meta SET deleted_at=?,updated_at=? WHERE filename=?", (stamp, stamp, name))
        self.files_seen.pop(name, None)

    def trash_note(self, name, stamp):
        self.tombstone(name, stamp)
        target = name
        if (self.trash / name).exists():
            stem = name[:-3].encode()[:210].decode("utf-8", errors="ignore")
            target = f"{stem}-{uuid.uuid4().hex}.md"
        self.db.execute("INSERT INTO file_ops(op,name,target) VALUES('trash',?,?)", (name, target))

    def save(self, name, edit):
        name = notes.filename(name)
        source = name if edit.rename_from is None else notes.filename(edit.rename_from)
        rename = source != name
        row = self.refresh(source)
        exists = row is not None and not row["deleted_at"]
        digest = row["sha256"] if exists else ""
        if edit.base_sha256 is not None and not edit.force and edit.base_sha256 != digest:
            return JSONResponse(dict(detail="conflict", server_content=read_file(self.notes / source).decode() if exists else "",
                                     server_sha256=digest, server_updated_at=row["updated_at"] if row else None,
                                     server_pinned=bool(exists and row["pinned"])), status_code=409)
        if rename and not exists:
            raise HTTPException(404, "rename source not found")
        if rename or not exists:
            regular(self.notes / name)
            for entry in self.notes.iterdir():
                if entry.name != source and notes.folded(entry.name) == notes.folded(name):
                    raise HTTPException(409, "filename already in use")
        stamp = now()
        pinned = edit.pinned if edit.pinned is not None else bool(exists and row["pinned"])
        if rename:
            self.trash_note(source, stamp)
        sha = self.set_meta(name, edit.content, pinned, stamp)
        self.db.execute("INSERT INTO file_ops(op,name,content) VALUES('write',?,?)", (name, edit.content.encode()))
        return dict(filename=name, sha256=sha, updated_at=stamp, pinned=pinned)

    def pin(self, name, pinned):
        name = notes.filename(name)
        self.live(name)
        stamp = now()
        self.db.execute("UPDATE notes_meta SET pinned=?,updated_at=? WHERE filename=?", (pinned, stamp, name))
        return dict(filename=name, pinned=pinned, updated_at=stamp)

    def delete(self, name):
        name = notes.filename(name)
        self.live(name)
        self.trash_note(name, now())
        return {"deleted": name}

    def asset(self, name):
        directory(self.assets)
        if not notes.ASSET.fullmatch(name) or not regular(self.assets / name):
            raise HTTPException(404, "asset not found")
        return self.assets / name

    def upload(self, original, data):
        name, digest = notes.image_name(original, data)
        directory(self.assets)
        if not regular(self.assets / name):
            atomic(self.assets / name, data)
        return dict(path="assets/" + name, sha256=digest, size=len(data))

    def board(self):
        return board.read_board(self.db)

    def save_board(self, edit):
        state = board.merge(self.board(), edit, now())
        board.write_board(self.db, state)
        return state

    def pomodoro(self):
        raw = json.loads(self.db.execute("SELECT state_json FROM pomodoro_state WHERE id=1").fetchone()[0])
        session = Pomodoro.model_validate(raw).record()
        if session["revision"] is None:
            session["revision"] = 0
        return session

    def accept_pomodoro(self, state):
        current = self.pomodoro()
        revision = state["revision"]
        if state == current or (state["mutationID"] and state["mutationID"] == current["mutationID"]):
            return current
        if (revision is None and current["mutationID"]) or (revision is not None and revision != current["revision"]):
            return current
        if state["isRunning"] and self.db.execute("SELECT 1 FROM pomodoro_history WHERE ends_at=?", (state["endsAt"],)).fetchone():
            return current
        state.update(revision=current["revision"] + 1, notifiedForEndsAt=current["notifiedForEndsAt"],
                     completedPhaseKind=current["completedPhaseKind"])
        return self.save_pomodoro(state)

    def save_pomodoro(self, state):
        self.db.execute("UPDATE pomodoro_state SET state_json=?, updated_at=? WHERE id=1", (packed(state), now()))
        return state

    def heartbeat(self, device):
        values = device.model_dump()
        values["last_seen_at"] = now()
        self.db.execute("""INSERT OR REPLACE INTO devices VALUES(:device_id,:device_name,:platform,:app,:last_seen_at)""", values)
        return values

    def devices(self):
        return {"devices": [dict(r) for r in self.db.execute("SELECT * FROM devices ORDER BY last_seen_at DESC")]}
