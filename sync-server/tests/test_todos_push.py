import asyncio
import json
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
from uuid import uuid4

import pytest
import requests
from pywebpush import WebPushException

from server import push
from server.models import instant

API="/api/v1/"
TODOS=API+"todos"
A,B,C,D=[str(uuid4()).upper() for _ in range(4)]


def item(uid=A,title="Task",**kwargs):
    return dict(id=uid,title=title,isCompleted=False,**kwargs)


def save(client,items,projects=None,**kwargs):
    return client.put(TODOS,json=dict(projects=projects or [],items=items,**kwargs))


def test_swift_board_round_trip(client,runtime):
    assert client.get(TODOS).json()["revision"]==0
    t=item(project="P",reminder=600000000.25,notes="n",estimatedPomodoros=4,
           completedPomodoros=2,focusedMinutes=50,priority="high")
    state=save(client,[t,item(B,parentID=A,project="P")],["P"],projectColors={"P":"#A78BFA"},updated_by="Mac").json()
    assert state["revision"]==1 and state["updated_by"]=="Mac"
    mirrored=json.loads((runtime.store.data/"todos.json").read_bytes())
    assert mirrored=={k:state[k] for k in ("projects","items","projectColors")}
    assert {k:v for k,v in mirrored["items"][0].items() if k!="updatedAt"}==t
    assert save(client,[item(reminder=instant(600000000.25).isoformat())],base_revision=1).json()["items"][0]["reminder"]==600000000.25
    assert save(client,[],base_revision=2).json()["deleted_ids"]==sorted([A,B])
    assert save(client,[],base_revision=1000).status_code==409


@pytest.mark.parametrize(("projects","items"),[
    (["P","P"],[]),([""],[]),([],[item(),item()]),([],[item(title="")]),
    ([],[item(project="missing")]),([],[item(B,parentID=A)]),([],[item(),item(B,parentID=A),item(C,parentID=B)]),
    (["P"],[item(project="P"),item(B,parentID=A)]),([],[{**item(),"isCompleted":True},item(B,parentID=A)]),
    ([],[item("invalid")]),([],[item(reminder="not a date")]),([],[item(priority="critical")])])
def test_board_invariants(client,projects,items):
    assert save(client,items,projects).status_code==422
    assert client.get(TODOS).json()["revision"]==0


def test_stale_merge_unions_and_tombstones(client):
    day=lambda n:f"2026-11-{n:02d}T00:00:00Z"
    save(client,[item(updatedAt=day(1)),item(B,updatedAt=day(1)),item(C)])
    assert save(client,[item(title="newest",updatedAt=day(3)),item(B),item(D,project="Left")],
                ["Left"],base_revision=1,projectColors={"Left":"#38BDF8"},deleted_ids=[C]).status_code==200
    merged=save(client,[item(title="stale",updatedAt=day(2)),item(C),item(B,title="edited",updatedAt=day(29))],
                ["Right"],projectColors={"Right":"#A78BFA"},base_revision=1).json()
    by_id={i["id"]:i for i in merged["items"]}
    assert merged["revision"]==3 and set(merged["projects"])=={"Left","Right"}
    assert merged["projectColors"]=={"Left":"#38BDF8","Right":"#A78BFA"}
    assert set(by_id)=={A,B,D} and by_id[A]["title"]=="newest" and by_id[B]["title"]=="edited"
    assert merged["deleted_ids"]==[C]


def test_deterministic_tie_and_parent_delete(client):
    date="2026-11-01T00:00:00Z"
    save(client,[item(title="A",updatedAt=date)])
    state=save(client,[item(title="B",updatedAt=date)],base_revision=0).json()
    state=save(client,[item(title="A",updatedAt=date)],base_revision=0).json()
    assert state["items"][0]["title"]=="B"
    save(client,[],base_revision=3,deleted_ids=[A])
    merged=save(client,[item(),item(B,parentID=A)],base_revision=1).json()
    assert not merged["items"] and set(merged["deleted_ids"])=={A,B}


def test_concurrent_boards(client):
    with ThreadPoolExecutor(2) as pool:
        replies=list(pool.map(lambda id:save(client,[item(id)],base_revision=0),[A,B]))
    assert all(r.status_code==200 for r in replies)
    assert {i["id"] for i in client.get(TODOS).json()["items"]}=={A,B}


@pytest.mark.parametrize("code",[404,410,503])
def test_push_dispatch(client,runtime,subscription,monkeypatch,code):
    key=client.get(API+"push/vapid-public-key").json()["public_key"]
    assert key==json.loads((runtime.store.data/"vapid.json").read_bytes())["public_key_b64url"]
    for suffix in ("ok","failed"):
        assert client.post(API+"push/subscribe",json={**subscription,"endpoint":subscription["endpoint"]+suffix}).status_code==200
    seen=[]
    def deliver(**kwargs):
        seen.append(kwargs)
        if kwargs["subscription_info"]["endpoint"].endswith("failed"):
            response=requests.Response();response.status_code=code
            raise WebPushException("failed",response=response)
    monkeypatch.setattr(push,"webpush",deliver)
    assert client.post(API+"push/test",json={"app":"notes"}).json()==dict(sent=0,failed=0,pruned=0)
    assert client.post(API+"push/test",json={"app":"todos","endpoint":subscription["endpoint"]+"ok"}).json()["sent"]==1
    assert client.post(API+"push/test",json={"app":"todos"}).json()==dict(sent=1,failed=int(code==503),pruned=int(code!=503))
    assert json.loads(seen[0]["data"])["title"] and seen[0]["vapid_claims"]=={"sub":"mailto:tinycast-sync@localhost"}
    assert client.post(API+"push/unsubscribe",json={"endpoint":subscription["endpoint"]+"ok"}).status_code==200
    assert len(push.subscribers(runtime.store,"todos"))==int(code==503)


def test_reminders_and_focus_dedup(client,runtime,subscription,monkeypatch):
    client.post(API+"push/subscribe",json=subscription)
    client.post(API+"push/subscribe",json={**subscription,"app":"notes","endpoint":subscription["endpoint"]+"other"})
    deliveries=[]
    monkeypatch.setattr(push,"webpush",lambda **k:deliveries.append(json.loads(k["data"])))
    now="2026-11-06T08:00:00Z"
    save(client,[item(reminder=now),{**item(B,reminder=now),"isCompleted":True},item(C,reminder="2029-11-06T08:00:00Z")])
    timer=dict(activeTaskID=A,activeTaskTitle="Task",phaseKind="focus",endsAt=now,isRunning=True,todayCount=0,todayMinutes=0)
    assert client.put(API+"pomodoro",json=timer).status_code==200
    tick=lambda:asyncio.run(runtime.push.tick(instant(now)))
    tick();tick()
    assert [p["title"] for p in deliveries]==["Tinycast 待办提醒","番茄专注已完成"]
    assert deliveries[0]["data"]=={"url":"/?task="+A,"taskId":A}
    assert client.get(API+"pomodoro").json()["notifiedForEndsAt"] and not client.get(API+"pomodoro").json()["isRunning"]
    assert client.get(TODOS).json()["items"][0]["completedPomodoros"]==1
    client.put(API+"pomodoro",json=timer);tick()
    assert len(deliveries)==2 and client.get(API+"pomodoro").json()["todayCount"]==1
    for date in ["2026-11-06T07:30:00Z",now]:
        save(client,[item(reminder=date)]);tick()
    assert len(deliveries)==3


def test_custom_focus_resume_across_midnight_and_long_break(client,runtime,subscription,monkeypatch):
    path=API+"pomodoro"
    client.post(API+"push/subscribe",json=subscription)
    deliveries=[]
    monkeypatch.setattr(push,"webpush",lambda **kw:deliveries.append(json.loads(kw["data"])))
    save(client,[item()])
    config=dict(focusMinutes=10,shortBreakMinutes=2,longBreakMinutes=7,longBreakEvery=2)
    paused=dict(activeTaskID=A,activeTaskTitle="Task",phaseKind="focus",configuration=config,
                cycleIndex=1,remainingSeconds=420,elapsedSeconds=180,statsDate="2080-06-01",
                todayCount=8,todayFocusSeconds=9180,todayMinutes=153,timeZone="Asia/Shanghai",
                revision=0,mutationID=str(uuid4()))
    paused=client.put(path,json=paused).json()
    assert paused["remainingSeconds"]==420 and not paused["isRunning"]
    resumed={**paused,"isRunning":True,"startedAt":"2080-06-01T15:56:00Z","statsThrough":"2080-06-01T15:56:00Z",
             "endsAt":"2080-06-01T16:03:00Z","mutationID":str(uuid4())}
    running=client.put(path,json=resumed).json()
    assert running["revision"]==2
    tick=lambda at:asyncio.run(runtime.push.tick(instant(at)))
    tick("2080-06-01T16:04:00Z")
    settled=client.get(path).json()
    assert settled["phaseKind"]=="longBreak" and settled["remainingSeconds"]==420 and not settled["isRunning"]
    assert settled["cycleIndex"]==2 and settled["statsDate"]=="2080-06-02"
    assert (settled["todayCount"],settled["todayFocusSeconds"],settled["todayMinutes"])==(1,180,3)
    board=client.get(TODOS).json()
    assert (board["items"][0]["completedPomodoros"],board["items"][0]["focusedMinutes"])==(1,10)
    assert client.put(path,json=running).json()==settled
    tick("2080-06-01T16:05:00Z")
    assert client.get(TODOS).json()==board

    rest={**settled,"isRunning":True,"startedAt":"2080-06-01T16:04:00Z","endsAt":"2080-06-01T16:11:00Z",
          "mutationID":str(uuid4())}
    client.put(path,json=rest).raise_for_status()
    tick("2080-06-01T16:12:00Z")
    tick("2080-06-01T16:13:00Z")
    after=client.get(path).json()
    assert after["phaseKind"]=="focus" and after["remainingSeconds"]==600 and not after["isRunning"]
    assert after["cycleIndex"]==0 and after["todayCount"]==1 and after["todayMinutes"]==3
    assert client.get(TODOS).json()==board
    assert [p["title"] for p in deliveries]==["番茄专注已完成","番茄休息已结束"]
    assert deliveries[1]["data"]=={"url":"/"}


def test_focus_settles_before_stale_pause_without_recounting_shared_seconds(client,runtime):
    path=API+"pomodoro"
    save(client,[item()])
    config=dict(focusMinutes=5)
    edit=dict(activeTaskID=A,phaseKind="focus",configuration=config,isRunning=True,
              startedAt="2080-06-01T11:00:00Z",endsAt="2080-06-01T11:02:00Z",elapsedSeconds=480,
              todayFocusSeconds=540,statsThrough="2080-06-01T11:01:00Z",statsDate="2080-06-01",
              revision=0,mutationID=str(uuid4()))
    running=client.put(path,json=edit).json()
    pause={**running,"isRunning":False,"endsAt":None,"remainingSeconds":0,"mutationID":str(uuid4())}
    from server.models import Pomodoro
    current,_=runtime.store.transaction(runtime.push.edit_pomodoro,Pomodoro.model_validate(pause).record(),
                                        instant("2080-06-01T11:03:00Z"))
    assert current["phaseKind"]=="shortBreak" and current["todayMinutes"]==10
    assert client.get(TODOS).json()["items"][0]["focusedMinutes"]==10


def test_planned_child_and_note_link_round_trip_and_privacy(client,runtime):
    day="2028-02-29"
    state=save(client,[item(),item(B,parentID=A,plannedDay=day,sourceNote="讨论.md")]).json()
    assert state["items"][1]["plannedDay"]==day and "reminder" not in state["items"][1]
    assert state["items"][1]["sourceNote"]=="讨论.md"
    redacted=client.get(TODOS+"?include_note_links=false").json()
    assert "sourceNote" not in redacted["items"][1]
    old_edit=save(client,[item(),item(B,parentID=A,title="Edited by an older PWA")],base_revision=1).json()
    assert old_edit["items"][1]["plannedDay"]==day and old_edit["items"][1]["sourceNote"]=="讨论.md"
    private=client.put(TODOS+"?include_note_links=false",
                       json={"projects":[],"items":[item(),item(B,parentID=A,sourceNote="私有.md")]}).json()
    assert "sourceNote" not in private["items"][1]
    assert client.get(TODOS).json()["items"][1]["sourceNote"]=="讨论.md"
    assert save(client,[item(),item(B,parentID=A,plannedDay="2027-02-29")]).status_code==422
    assert save(client,[item(),item(B,parentID=A,sourceNote="../notes/private.md")]).status_code==422
    settled=save(client,[item(),item(B,parentID=A,plannedDay=None,sourceNote=None)]).json()
    assert "plannedDay" not in settled["items"][1] and "sourceNote" not in settled["items"][1]
    asyncio.run(runtime.push.tick(instant("2080-06-01T11:03:00Z")))
    assert runtime.store.db.execute("SELECT COUNT(*) FROM reminder_history").fetchone()[0]==0


def test_retry_transient_push(client,runtime,subscription,monkeypatch):
    client.post(API+"push/subscribe",json=subscription)
    save(client,[item(reminder=0)])
    def failing(**kw):
        response=requests.Response();response.status_code=503
        raise WebPushException("unavailable",response=response)
    monkeypatch.setattr(push,"webpush",failing)
    asyncio.run(runtime.push.tick())
    assert runtime.store.db.execute("SELECT COUNT(*) FROM push_queue").fetchone()[0]==1
    sent=[]
    monkeypatch.setattr(push,"webpush",lambda **kw:sent.append(kw))
    asyncio.run(runtime.push.tick());asyncio.run(runtime.push.tick())
    assert len(sent)==1 and runtime.store.db.execute("SELECT COUNT(*) FROM push_queue").fetchone()[0]==0


def test_encrypted_provider_request(client,subscription,monkeypatch):
    import base64
    from http_ece import decrypt
    from cryptography.hazmat.primitives import serialization
    from cryptography.hazmat.primitives.asymmetric import ec
    private=ec.generate_private_key(ec.SECP256R1())
    key=private.public_key().public_bytes(serialization.Encoding.X962,serialization.PublicFormat.UncompressedPoint)
    subscription["keys"]["p256dh"]=base64.urlsafe_b64encode(key).decode().rstrip("=")
    client.post(API+"push/subscribe",json=subscription)
    messages=[]
    def post(self,endpoint,data,headers,timeout):
        assert headers["authorization"].startswith("vapid ")
        messages.append(json.loads(decrypt(data,private_key=private,auth_secret=bytes(16),version="aes128gcm")))
        response=requests.Response();response.status_code=201;response._content=b""
        return response
    monkeypatch.setattr(push.PushTransport,"post",post)
    assert client.post(API+"push/test",json={"app":"todos"}).json()["sent"]==1
    assert messages[0]["title"]=="Tinycast 测试推送"


def test_reject_invalid_push(client,subscription):
    for bad in ({**subscription,"endpoint":"http://invalid/"},{**subscription,"keys":{"p256dh":"bad","auth":"bad"}}):
        assert client.post(API+"push/subscribe",json=bad).status_code==422


@pytest.mark.parametrize("value",[0.1,123456789.12345679,-0.123456789])
def test_swift_fractional_seconds_are_preserved(client,value):
    reply=save(client,[item(reminder=value)])
    assert reply.json()["items"][0]["reminder"]==value


def test_bootstraps_native_flat_list(tmp_path):
    from server.store import Store
    path=tmp_path/"todos.json"
    legacy=[item(title="原有任务",reminder=42.5)]
    path.write_text(json.dumps(legacy))
    store=Store(tmp_path)
    try:
        state=store.board()
        assert state["projects"]==[] and state["items"][0]["id"]==A
        assert json.loads(path.read_bytes())["items"][0]["title"]=="原有任务"
    finally:
        store.db.close()


@pytest.mark.parametrize("change",["completed","deleted","rescheduled"])
def test_pending_retry_reconciles_changed_reminders(client,runtime,subscription,monkeypatch,change):
    client.post(API+"push/subscribe",json=subscription)
    save(client,[item(reminder=0)])
    def failed(**kw):
        response=requests.Response();response.status_code=503
        raise WebPushException("temporarily unavailable",response=response)
    monkeypatch.setattr(push,"webpush",failed)
    asyncio.run(runtime.push.tick())
    after=[] if change=="deleted" else [{**item(reminder="2099-01-01T00:00:00Z" if change=="rescheduled" else 0),"isCompleted":change=="completed"}]
    save(client,after)
    sent=[]
    monkeypatch.setattr(push,"webpush",lambda **k:sent.append(k))
    asyncio.run(runtime.push.tick())
    assert not sent
    assert runtime.store.db.execute("SELECT COUNT(*) FROM push_queue").fetchone()[0]==0
