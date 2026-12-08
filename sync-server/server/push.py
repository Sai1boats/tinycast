import asyncio
import base64
import ipaddress
import json
import logging
import socket
from datetime import datetime, timezone
from urllib.parse import urlsplit
from zoneinfo import ZoneInfo

import certifi
import requests
import urllib3
from cryptography.hazmat.primitives.asymmetric import ec
from fastapi import HTTPException
from py_vapid import Vapid
from pywebpush import WebPushException, webpush

from .board import write_board
from .files import now, packed
from .models import instant, iso

logger = logging.getLogger(__name__)


def address(endpoint):
    url = urlsplit(endpoint)
    if url.scheme != "https" or not url.hostname or url.username or url.password or url.fragment or url.port not in (443, None):
        raise ValueError("expected an HTTPS push endpoint")
    return url


class PushTransport:
    def post(self, endpoint, data, headers, timeout):
        url = address(endpoint)
        addresses = [ipaddress.ip_address(r[4][0]) for r in socket.getaddrinfo(url.hostname, 443, type=socket.SOCK_STREAM)]
        if not addresses or not all(ip.is_global and not ip.is_multicast for ip in addresses):
            raise ValueError("push endpoint must be public")
        # Connect to the checked address, retaining the origin for SNI and certificate validation.
        with urllib3.HTTPSConnectionPool(str(addresses[0]), port=443, server_hostname=url.hostname,
                                         assert_hostname=url.hostname, ca_certs=certifi.where(),
                                         cert_reqs="CERT_REQUIRED") as pool:
            path = url.path or "/"
            if url.query:
                path += "?" + url.query
            reply = pool.urlopen("POST", path, body=data, headers={**headers, "Host": url.hostname},
                                 timeout=timeout, retries=False, redirect=False, preload_content=False)
            result = requests.Response()
            result.status_code, result.reason = reply.status, reply.reason
            result._content = reply.read(2048)
            reply.close()
            return result


def subscribe(store, sub):
    address(sub.endpoint)
    try:
        binary = lambda s: base64.b64decode(s + "=" * (-len(s) % 4), altchars=b"-_", validate=True)
        ec.EllipticCurvePublicKey.from_encoded_point(ec.SECP256R1(), binary(sub.keys.p256dh))
        if len(binary(sub.keys.auth)) != 16:
            raise ValueError("invalid auth key")
    except ValueError as exc:
        raise HTTPException(422, "invalid subscription keys") from exc
    stamp = now()
    store.db.execute("""INSERT INTO push_subscriptions VALUES(?,?,?,?,?,?,?) ON CONFLICT(endpoint)
      DO UPDATE SET p256dh=excluded.p256dh,auth=excluded.auth,app=excluded.app,
      device_name=excluded.device_name,last_used_at=excluded.last_used_at""",
                     (sub.endpoint, sub.keys.p256dh, sub.keys.auth, sub.app, sub.device_name, stamp, stamp))
    return {"subscribed": True}


def unsubscribe(store, endpoint):
    store.db.execute("DELETE FROM push_queue WHERE endpoint=?", (endpoint,))
    store.db.execute("DELETE FROM push_subscriptions WHERE endpoint=?", (endpoint,))
    return {"subscribed": False}


def subscribers(store, app, endpoint=None):
    rows = store.db.execute("SELECT * FROM push_subscriptions WHERE app=? AND (? IS NULL OR endpoint=?)",
                            (app, endpoint, endpoint))
    return [dict(r) for r in rows]


class Push:
    def __init__(self, store, keys, publish):
        self.store, self.publish = store, publish
        self.signer = Vapid.from_pem(keys["private_key_pem"].encode())
        self.subject = keys["subject"]

    def send_one(self, sub, payload):
        try:
            webpush(subscription_info={"endpoint": sub["endpoint"], "keys": {k: sub[k] for k in ("p256dh", "auth")}},
                    data=packed(payload), vapid_private_key=self.signer, vapid_claims={"sub": self.subject},
                    ttl=3600, timeout=6, requests_session=PushTransport())
        except WebPushException as exc:
            if exc.response is not None and exc.response.status_code in (404, 410):
                return "pruned"
            return "failed"
        except (OSError, ValueError, urllib3.exceptions.HTTPError, requests.RequestException):
            return "failed"
        return "sent"

    async def deliver(self, sub, payload, event=None):
        result = await asyncio.to_thread(self.send_one, sub, payload)
        def record():
            if result == "sent":
                self.store.db.execute("UPDATE push_subscriptions SET last_used_at=? WHERE endpoint=?", (now(), sub["endpoint"]))
                if event:
                    self.store.db.execute("DELETE FROM push_queue WHERE event=? AND endpoint=?", (event, sub["endpoint"]))
            elif result == "pruned":
                unsubscribe(self.store, sub["endpoint"])
        await self.store.call(record)
        return result

    async def test(self, app, endpoint):
        stats = {"sent": 0, "failed": 0, "pruned": 0}
        rows = await self.store.call(subscribers, self.store, app, endpoint)
        for row in rows:
            result = await self.deliver(row, {"title": "Tinycast 测试推送", "body": "这台设备已连接", "data": {"url": "/"}})
            stats[result] += 1
        return stats

    def enqueue(self, event, title, body, data):
        self.store.db.execute("""INSERT OR IGNORE INTO push_queue
          SELECT ?, endpoint, ? FROM push_subscriptions WHERE app='todos'""",
                              (event, packed(dict(title=title, body=body, tag=event, data=data))))

    def collect(self, at):
        db, state = self.store.db, self.store.board()
        due = {}
        for item in state["items"]:
            if item["isCompleted"] or item.get("reminder") is None or instant(item["reminder"]) > at:
                continue
            task, reminder = item["id"], iso(item["reminder"])
            due[task + "/" + reminder] = item["title"]
            added = db.execute("INSERT OR IGNORE INTO reminder_history VALUES(?,?)", (task, reminder))
            if added.rowcount:
                self.enqueue(task + "/" + reminder, "Tinycast 待办提醒", item["title"], {"url": "/?task=" + task, "taskId": task})
                db.execute("INSERT OR REPLACE INTO reminder_notifications VALUES(?,?,?)", (task, reminder, now()))
        changed = []
        session = self.store.pomodoro()
        end = session["endsAt"]
        if session["isRunning"] and end and instant(end) <= at:
            fresh = db.execute("INSERT OR IGNORE INTO pomodoro_history VALUES(?)", (end,)).rowcount
            focus = session["phaseKind"] == "focus"
            if fresh and session["notifiedForEndsAt"] != end:
                task = session["activeTaskID"]
                self.enqueue("focus/" + end, "番茄专注已完成", session["activeTaskTitle"] or "休息一下吧",
                             {"url": "/?task=" + task, "taskId": task} if task else {"url": "/"})
                if focus:
                    day = at.astimezone(ZoneInfo(session.get("timeZone", "UTC"))).date().isoformat()
                    if session["statsDate"] and session["statsDate"] != day:
                        session.update(todayCount=0, todayMinutes=0)
                    session.update(statsDate=day, todayCount=session["todayCount"] + 1, todayMinutes=session["todayMinutes"] + 25)
                    item = next((i for i in state["items"] if i["id"] == task), None)
                    if item:
                        item.update(completedPomodoros=item.get("completedPomodoros", 0) + 1,
                                    focusedMinutes=item.get("focusedMinutes", 0) + 25, updatedAt=now())
                        state.update(revision=state["revision"] + 1, updated_at=now(), updated_by="pomodoro")
                        write_board(db, state)
                        changed.append("todos_changed")
            phase = ("longBreak" if session["todayCount"] % 4 == 0 else "shortBreak") if focus else "focus"
            session.update(isRunning=False, notifiedForEndsAt=end, phaseKind=phase, endsAt=None,
                           remainingSeconds={"longBreak": 900, "shortBreak": 300, "focus": 1500}[phase])
            self.store.save_pomodoro(session)
            changed.append("pomodoro_changed")
        rows = db.execute("""SELECT s.*, q.event, q.payload FROM push_queue q
          JOIN push_subscriptions s ON s.endpoint=q.endpoint ORDER BY q.rowid LIMIT 100""")
        deliveries = []
        for row in rows.fetchall():
            delivery = dict(row)
            event = delivery["event"]
            if not event.startswith("focus/"):
                if event not in due:
                    db.execute("DELETE FROM push_queue WHERE event=?", (event,))
                    continue
                payload = json.loads(delivery["payload"])
                payload["body"] = due[event]
                delivery["payload"] = packed(payload)
            deliveries.append(delivery)
        return changed, deliveries

    async def tick(self, at=None):
        changed, rows = await self.store.call(self.collect, at or datetime.now(timezone.utc))
        for event in changed:
            self.publish(event)
        for row in rows:
            await self.deliver(row, json.loads(row["payload"]), row["event"])

    async def scheduler(self):
        while True:
            try:
                await self.tick()
            except Exception:
                logger.exception("Reminder scheduler iteration failed")
            await asyncio.sleep(15)
