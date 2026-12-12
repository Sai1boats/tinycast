import json
import os
import time
from datetime import datetime, timedelta, timezone
from pathlib import Path
from urllib.request import Request, urlopen
from uuid import uuid4

import pytest
from playwright.sync_api import expect, sync_playwright

NOTES="http://127.0.0.1:60001"
TODOS="http://127.0.0.1:60002"
CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"


def request(origin,path,token,method="GET",body=None):
    headers={"Authorization":"Bearer "+token,"Content-Type":"application/json"}
    data=json.dumps(body).encode() if body is not None else None
    with urlopen(Request(origin+"/api/v1/"+path,data=data,headers=headers,method=method),timeout=4) as reply:
        return json.load(reply)


def until(fn,seconds=12):
    end=time.monotonic()+seconds
    while time.monotonic()<end:
        if fn():return
        time.sleep(.07)
    assert fn()


@pytest.fixture
def browser(servers):
    with servers() as token, sync_playwright() as pw:
        executable=os.environ.get("CHROME_BIN") or (CHROME if Path(CHROME).exists() else None)
        chrome=pw.chromium.launch(executable_path=executable)
        try:
            yield chrome,token
        finally:
            chrome.close()


def pair(page,url,token):
    page.goto(url)
    page.locator('#pairing input').fill(token)
    page.get_by_role("button",name="配对设备").click()
    expect(page.locator("#pairing")).to_have_count(0)
    page.evaluate("navigator.serviceWorker.ready.then(()=>true)")
    page.wait_for_function("navigator.serviceWorker.controller !== null")


def test_browser_notes_offline_and_conflict(browser):
    chrome,token=browser
    context=chrome.new_context(viewport={"width":390,"height":844},is_mobile=True,has_touch=True)
    page=context.new_page()
    page.set_default_timeout(7000)
    errors=[];page.on("pageerror",lambda e:errors.append(str(e)))
    try:
        pair(page,NOTES,token)
        page.get_by_role("button",name="新建笔记").first.click()
        text="# 日记\n- [ ] 阅读\n正文 #今天"
        page.locator("#source").fill(text)
        until(lambda:any(n["task_total"]==1 for n in request(NOTES,"notes",token)["notes"]))
        page.locator('[data-act="raw"]').click()
        page.get_by_role("checkbox").click()
        until(lambda:request(NOTES,"notes/Untitled.md",token)["content"].startswith("# 日记\n- [x]"))
        page.locator('[data-act="raw"]').click()
        context.set_offline(True)
        page.locator("#source").fill("离线草稿")
        expect(page.locator("[data-status]").first).to_contain_text("待同步")
        page.reload()
        page.locator("#rows .note-row").first.click()
        expect(page.locator("#preview")).to_contain_text("离线草稿")
        request(NOTES,"notes/Untitled.md",token,"PUT",{"content":"另一台设备"})
        context.set_offline(False)
        expect(page.get_by_role("button",name="保留草稿")).to_be_visible(timeout=16000)
        page.get_by_role("button",name="保留草稿").click()
        until(lambda:request(NOTES,"notes/Untitled.md",token)["content"]=="离线草稿")
        page.get_by_role("button",name="重命名").click()
        page.locator("dialog input").fill("旅程")
        page.get_by_role("button",name="保存",exact=True).click()
        until(lambda:any(n["filename"]=="旅程.md" for n in request(NOTES,"notes",token)["notes"]))
        page.get_by_role("button",name="返回笔记列表").click()
        page.evaluate("setTheme('dark')")
        page.get_by_role("button",name="主题",exact=True).click()
        assert page.locator("html").get_attribute("data-theme")=="light"
        assert page.locator('meta[name="theme-color"]').get_attribute("content")=="#FFFFFF"
        assert page.locator("dialog[open]").count()==0
        assert not errors,errors
    except Exception:
        print("Browser errors",errors,"Visible UI",page.locator("body").inner_text())
        raise
    finally:
        context.close()


def test_browser_todos_offline_inspector_and_deep_link(browser):
    chrome,token=browser
    context=chrome.new_context(viewport={"width":1150,"height":760})
    page=context.new_page()
    page.set_default_timeout(7000)
    errors=[];page.on("pageerror",lambda e:errors.append(str(e)))
    try:
        pair(page,TODOS,token)
        page.locator('[data-act="new-project"]').click()
        page.locator('dialog input[name="name"]').fill("本周")
        page.get_by_role("button",name="保存项目").click()
        expect(page.locator("dialog[open]")).to_have_count(0)
        expect(page.locator("#view-name")).to_have_text("本周")
        page.locator("#new-title").fill("读书")
        page.get_by_role("button",name="添加待办",exact=True).click()
        page.locator(".task-content").first.click()
        page.locator('[data-sub] input').fill("第二章")
        page.locator('[data-sub] input').press("Enter")
        until(lambda:len(request(TODOS,"todos",token)["items"])==2)
        page.locator('[data-act="dock-expand"]').click()
        page.get_by_role("button",name="专注此任务").click()
        until(lambda:request(TODOS,"pomodoro",token)["isRunning"])
        page.locator('[data-act="timer-toggle"]').click()
        until(lambda:not request(TODOS,"pomodoro",token)["isRunning"])
        page.get_by_role("button",name="删除任务").click()
        page.get_by_role("button",name="撤销",exact=True).click()
        expect(page.locator(".task-content").first).to_be_visible()
        context.set_offline(True)
        page.locator(".task-content").first.click()
        page.locator('textarea[data-field="notes"]').fill("离线备注")
        expect(page.locator("[data-status]").first).to_contain_text("待同步")
        page.reload()
        page.locator('[data-value="p:本周"]').first.click()
        page.locator(".task-content").first.click()
        expect(page.locator('textarea[data-field="notes"]')).to_have_value("离线备注")
        context.set_offline(False)
        until(lambda:any(t.get("notes")=="离线备注" for t in request(TODOS,"todos",token)["items"]))
        uid=request(TODOS,"todos",token)["items"][0]["id"]
        page.set_viewport_size({"width":375,"height":812})
        page.goto(TODOS+"/?task="+uid)
        expect(page.locator('dialog [data-field="title"]')).to_have_value("读书")
        page.keyboard.press("Escape")
        assert page.evaluate("document.documentElement.scrollWidth<=innerWidth")
        assert not errors,errors
    except Exception:
        print("Browser errors",errors,"Visible UI",page.locator("body").inner_text())
        raise
    finally:
        context.close()


def test_browser_uses_shared_durations_and_shows_plan_only_subtasks(browser):
    chrome,token=browser
    context=chrome.new_context(viewport={"width":390,"height":844},is_mobile=True,has_touch=True)
    page=context.new_page()
    page.set_default_timeout(7000)
    parent,child=[str(uuid4()).upper() for _ in range(2)]
    try:
        request(TODOS,"todos",token,"PUT",dict(projects=["书单"],items=[
            dict(id=parent,title="读书",project="书单",isCompleted=False),
            dict(id=child,parentID=parent,title="复习一章",project="书单",isCompleted=False,plannedDay="2028-02-29")]))
        config=dict(focusMinutes=10,shortBreakMinutes=2,longBreakMinutes=7,longBreakEvery=3)
        request(TODOS,"pomodoro",token,"PUT",
                dict(revision=0,mutationID=str(uuid4()),configuration=config,remainingSeconds=600))
        pair(page,TODOS,token)
        page.locator('#mobile-smart [data-value="scheduled"]').click()
        expect(page.locator("#tasks")).to_contain_text("复习一章")
        page.get_by_text("复习一章",exact=True).click()
        expect(page.locator('dialog [data-act="planned-day"]')).to_contain_text("2028-02-29")
        page.keyboard.press("Escape")
        page.locator('#tabs [data-act="focus"]').click()
        expect(page.locator("#focus-page")).to_contain_text("短休息 2m")
        expect(page.locator("#focus-page")).to_contain_text("长休息 7m")
        expect(page.locator("#focus-page [data-clock]")).to_have_text("10:00")

        page.locator('#focus-page [data-act="timer-toggle"]').click()
        until(lambda:request(TODOS,"pomodoro",token)["isRunning"])
        running=request(TODOS,"pomodoro",token)
        end=datetime.now(timezone.utc)-timedelta(seconds=1)
        started=end-timedelta(minutes=10)
        request(TODOS,"pomodoro",token,"PUT",{**running,"startedAt":started.isoformat(),
                "endsAt":end.isoformat(),"statsThrough":started.isoformat(),"mutationID":str(uuid4())})
        expect(page.locator("#focus-page [data-clock]")).to_have_text("02:00")
        expect(page.get_by_role("button",name="开始休息",exact=True).first).to_be_visible()
        expect(page.locator("#focus-page [data-focus-stats]")).to_contain_text("1 次 · 10 分钟")
    finally:
        context.close()


def capture(page,name):
    directory=os.environ.get("TINYCAST_SCREENSHOT_DIR")
    if directory:
        path=Path(directory);path.mkdir(parents=True,exist_ok=True)
        page.screenshot(path=path/(name+".png"))


def test_markdown_live_preview_images_outline_and_light(browser):
    from io import BytesIO
    from PIL import Image
    chrome,token=browser
    context=chrome.new_context(viewport={"width":1060,"height":756},color_scheme="dark",reduced_motion="reduce")
    page=context.new_page()
    try:
        body="# 跨设备笔记\n\n## 今天的安排\n在书桌前整理 **会议记录**，同步到随身设备。\n\n- [ ] 校对文稿\n- [x] 归档图片\n\n> 所有修改保存在 Markdown 文件中。\n\n#工作"
        request(NOTES,"notes/Workspace.md",token,"PUT",{"content":body,"pinned":True})
        pair(page,NOTES,token)
        page.locator('[data-act="outline-toggle"]').click()
        expect(page.locator("#outline")).to_contain_text("今天的安排")
        expect(page.locator("#preview strong")).to_have_text("会议记录")
        page.get_by_role("button",name="今天的安排",exact=True).click()
        capture(page,"notes-ipad-dark")
        page.locator('[data-act="raw"]').click()
        page.get_by_role("button",name="打开实时预览").click()
        page.locator('[data-act="outline-toggle"]').click()
        page.locator("#source").fill(body+"\n\n### 附件")
        expect(page.locator("#preview h3")).to_have_text("附件")
        image=BytesIO();Image.new("RGB",(20,10),"teal").save(image,"JPEG")
        page.locator("#image-file").set_input_files({"name":"附件.jpeg","mimeType":"image/jpeg","buffer":image.getvalue()})
        expect(page.locator("#preview img")).to_have_attribute("src",__import__("re").compile("^blob:"))
        until(lambda:"assets/" in request(NOTES,"notes/Workspace.md",token)["content"])
        page.locator('[data-act="raw"]').click()
        page.evaluate("setTheme('light')")
        page.set_viewport_size({"width":412,"height":882})
        page.locator(".note-row").first.click()
        expect(page.locator("#preview h1")).to_have_text("跨设备笔记")
        assert page.evaluate("document.documentElement.scrollWidth===innerWidth")
        capture(page,"notes-phone-light")
    finally:
        context.close()


def test_project_move_reminder_and_undo_deadline(browser):
    from uuid import uuid4
    chrome,token=browser
    context=chrome.new_context(viewport={"width":1060,"height":756},color_scheme="dark")
    page=context.new_page()
    try:
        project="设计评审"
        uid,child=[str(uuid4()).upper() for _ in range(2)]
        items=[dict(id=uid,title="核对界面细节",isCompleted=False,project=project,priority="high",estimatedPomodoros=3),
               dict(id=child,title="检查手机布局",isCompleted=False,project=project,parentID=uid)]
        request(TODOS,"todos",token,"PUT",dict(projects=[project],projectColors={project:"#38BDF8"},items=items))
        pair(page,TODOS,token)
        page.locator('#projects .nav-item').click()
        page.locator('.task-content').first.click()
        page.locator('[data-act="reminder"]').click()
        page.locator('dialog [data-preset="30"]').click()
        until(lambda:any(t.get("reminder") for t in request(TODOS,"todos",token)["items"]))
        page.locator('[data-act="expand"]').first.click()
        capture(page,"todos-ipad-dark")
        page.locator('[data-act="manage-project"]').click()
        page.locator('dialog input[name="name"]').fill("进度")
        page.get_by_role("button",name="保存项目").click()
        expect(page.locator("#view-name")).to_have_text("进度")
        page.locator('[data-act="manage-project"]').click()
        page.get_by_role("button",name="删除项目",exact=True).click()
        page.get_by_role("button",name="确认删除").click()
        until(lambda:not request(TODOS,"todos",token)["projects"])
        state=request(TODOS,"todos",token)
        assert all(not t.get("project") for t in state["items"])
        assert any(t.get("reminder") for t in state["items"])
        page.set_viewport_size({"width":390,"height":844})
        capture(page,"todos-phone-dark")
        page.locator('.task-content').first.click()
        page.get_by_role("button",name="删除任务").click()
        until(lambda:not request(TODOS,"todos",token)["items"])
        assert set(request(TODOS,"todos",token)["deleted_ids"])=={uid,child}
    finally:
        context.close()
