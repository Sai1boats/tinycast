import hashlib
from concurrent.futures import ThreadPoolExecutor
from io import BytesIO
from urllib.parse import quote

import pytest
from PIL import Image

from server.models import NoteEdit
from server.store import Store

BASE="/api/v1/notes/"


def test_crud_conflict_rename_delete(client,runtime):
    content="# 计划\n\n- [ ] work\n- [x] done #工作\n![img](assets/abc.png)\n"
    created=client.put(BASE+"A.md",json={"content":content,"pinned":True,"base_sha256":""}).json()
    sha=hashlib.sha256(content.encode()).hexdigest()
    assert created["sha256"]==sha and (runtime.store.notes/"A.md").read_bytes()==content.encode()
    note=client.get(BASE+"A.md").json()
    assert note["content"]==content and note["pinned"]
    row=client.get(BASE.rstrip("/")).json()["notes"][0]
    assert (row["task_done"],row["task_total"],row["image_count"],row["tags"])==(1,2,1,["工作"])
    conflict=client.put(BASE+"A.md",json={"content":"draft","base_sha256":"outdated"})
    assert conflict.status_code==409 and conflict.json()==dict(detail="conflict",server_content=content,
        server_sha256=sha,server_updated_at=created["updated_at"],server_pinned=True)
    assert client.put(BASE+"A.md",json={"content":"draft","base_sha256":"outdated","force":True}).status_code==200
    renamed=client.put(BASE+"B.md",json={"content":"draft","rename_from":"A.md"}).json()
    assert renamed["pinned"] and client.get(BASE+"A.md").status_code==404
    assert not client.patch(BASE+"B.md/pin",json={"pinned":False}).json()["pinned"]
    assert client.delete(BASE+"B.md").status_code==200
    assert not client.get(BASE.rstrip("/")).json()["notes"]
    assert all(i["deleted_at"] for i in client.get(BASE.rstrip("/")+"?include_deleted=1").json()["notes"])
    assert any(f.read_text()=="draft" for f in runtime.store.trash.iterdir())


@pytest.mark.parametrize("name",[".hidden.md","sub/note.md","../outside.md","a\\b.md","a.txt",".md","a\x00.md"])
def test_unsafe_names(client,name):
    assert client.put(BASE+quote(name,safe=""),json={"content":"x"}).status_code in (404,405,422)


def test_symlinks_and_collision(client,runtime,tmp_path):
    private=tmp_path/"private.md";private.write_text("private")
    (runtime.store.notes/"linked.md").symlink_to(private)
    assert client.get(BASE+"linked.md").status_code==422
    assert client.put(BASE+"linked.md",json={"content":"no"}).status_code==422
    assert client.get(BASE.rstrip("/")).json()["notes"]==[]
    assert private.read_text()=="private"
    for key in ("One.md","Two.md"):
        client.put(BASE+key,json={"content":key})
    for dest in ("Two.md","twó.md"):
        assert client.put(BASE+dest,json={"content":"One","rename_from":"One.md","force":True}).status_code==409
    assert client.get(BASE+"Two.md").json()["content"]=="Two.md"


@pytest.mark.parametrize("fmt,ext",[("PNG","png"),("JPEG","jpeg"),("WEBP","webp"),("GIF","gif")])
def test_assets(clients,client,runtime,fmt,ext):
    buffer=BytesIO();Image.new("RGB",(12,10),"red").save(buffer,fmt);data=buffer.getvalue()
    reply=client.post(BASE+"assets",files={"file":("pic."+ext,data,"image/"+ext)})
    assert reply.status_code==200,reply.text
    saved=reply.json()
    assert saved["size"]==len(data) and saved["sha256"]==hashlib.sha256(data).hexdigest()
    assert client.post(BASE+"assets?filename=second."+ext,content=data).json()==saved
    assert len(list(runtime.store.assets.iterdir()))==1
    response=client.get(BASE+saved["path"])
    assert response.content==data and "immutable" in response.headers["cache-control"]
    other=clients[1]
    assert other.get(BASE+saved["path"]).status_code==401
    assert other.get(BASE+saved["path"],params={"token":runtime.config.token}).content==data


def test_reject_wrong_or_large_image(client):
    assert client.post(BASE+"assets?filename=pic.png",content=b"not an image").status_code==415
    assert client.post(BASE+"assets?filename=big.gif",content=b"a"*(20*1024*1024+1)).status_code==413


def test_concurrent_writers_and_recovery(client,runtime):
    sha=client.put(BASE+"One.md",json={"content":"base"}).json()["sha256"]
    def save(content):
        return client.put(BASE+"One.md",json={"content":content,"base_sha256":sha}).status_code
    with ThreadPoolExecutor(2) as pool:
        assert sorted(pool.map(save,["left","right"]))==[200,409]
    store=runtime.store
    with store.db:
        result=store.save("C.md",NoteEdit(content="interrupted"))
    reopened=Store(store.data)
    try:
        assert reopened.note("C.md")["sha256"]==result["sha256"]
        assert reopened.db.execute("SELECT COUNT(*) FROM file_ops").fetchone()[0]==0
    finally:
        reopened.db.close()


def test_macos_nfd_filenames_normalize_to_nfc(client, runtime):
    import unicodedata
    from urllib.parse import quote
    nfd = "Cafe\u0301-旅程.md"
    name = unicodedata.normalize("NFC", nfd)
    assert name != nfd
    content = "# 会议\r\n正文\r\n"
    created = client.put(BASE + quote(nfd, safe=""), json={"content": content}).json()
    assert created["filename"] == name
    assert [row["filename"] for row in client.get(BASE.rstrip("/")).json()["notes"]] == [name]
    for key in (nfd, name):
        note = client.get(BASE + quote(key, safe="")).json()
        assert note["content"] == content
        assert note["sha256"] == hashlib.sha256(content.encode()).hexdigest()
    assert client.get(BASE + quote(name, safe="")).json()["filename"] == name
    sha = hashlib.sha256(content.encode()).hexdigest()
    assert client.put(BASE + quote(name, safe=""), json={"content": "改写", "base_sha256": sha}).status_code == 200
    assert client.get(BASE + quote(nfd, safe="")).json()["content"] == "改写"
    assert (runtime.store.notes / name).read_text() == "改写"
