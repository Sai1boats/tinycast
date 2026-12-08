import hashlib
import json
import os
import re
import time
import unicodedata
from pathlib import Path
from urllib.parse import quote
from urllib.request import Request, urlopen
from uuid import uuid4

import pytest
from playwright.sync_api import expect, sync_playwright

NOTES = "http://127.0.0.1:60001"
TODOS = "http://127.0.0.1:60002"
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"


def request(origin, path, token, method="GET", body=None):
    headers = {"Authorization": "Bearer " + token, "Content-Type": "application/json"}
    data = json.dumps(body).encode() if body is not None else None
    with urlopen(Request(origin + "/api/v1/" + path, data=data, headers=headers, method=method), timeout=4) as reply:
        return json.load(reply)


def until(fn, seconds=12):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if fn():
            return
        time.sleep(.07)
    assert fn()


@pytest.fixture
def browser(servers):
    with servers() as token, sync_playwright() as pw:
        executable = os.environ.get("CHROME_BIN") or (CHROME if Path(CHROME).exists() else None)
        chrome = pw.chromium.launch(executable_path=executable)
        try:
            yield chrome, token
        finally:
            chrome.close()


def pair(page, url, token):
    page.goto(url)
    page.locator('#pairing input').fill(token)
    page.get_by_role("button", name="配对设备").click()
    expect(page.locator("#pairing")).to_have_count(0)
    page.wait_for_function("navigator.serviceWorker.controller !== null")


def open_sheet(page, act="settings"):
    page.locator(f'[data-act="{act}"]').first.click()
    expect(page.locator("dialog[open] .sheet-grabber")).to_be_visible()


def drag(page, distance, steps=8, pause=70):
    grabber = page.locator("dialog[open] .sheet-grabber").bounding_box()
    x = grabber["x"] + grabber["width"] / 2
    y = grabber["y"] + grabber["height"] / 2
    page.mouse.move(x, y)
    page.mouse.down()
    page.wait_for_timeout(pause)
    for step in range(1, steps + 1):
        page.mouse.move(x, y + distance * step / steps)
        page.wait_for_timeout(pause)
    page.mouse.up()


def mobile_context(chrome, width=390, height=844, scheme="dark"):
    return chrome.new_context(viewport={"width": width, "height": height}, is_mobile=True, has_touch=True,
                              color_scheme=scheme)


def test_drag_bar_dismisses_sheet_and_short_drag_springs_back(browser):
    chrome, token = browser
    context = mobile_context(chrome)
    page = context.new_page()
    page.set_default_timeout(7000)
    try:
        pair(page, NOTES, token)
        open_sheet(page)
        drag(page, 44)
        expect(page.locator("dialog[open]")).to_have_count(1)
        page.wait_for_timeout(400)
        transform = page.locator("dialog[open]").evaluate("n => getComputedStyle(n).transform")
        assert transform in ("none", "matrix(1, 0, 0, 1, 0, 0)"), transform
        drag(page, 240)
        expect(page.locator("dialog[open]")).to_have_count(0)
    finally:
        context.close()


def test_mobile_sheets_hide_close_button_while_desktop_dialogs_stay_clickable(browser):
    chrome, token = browser
    mobile = mobile_context(chrome)
    page = mobile.new_page()
    page.set_default_timeout(7000)
    try:
        pair(page, TODOS, token)
        open_sheet(page)
        expect(page.locator("dialog[open] [data-act='close']")).to_be_hidden()
        page.keyboard.press("Escape")
        expect(page.locator("dialog[open]")).to_have_count(0)
    finally:
        mobile.close()
    desktop = chrome.new_context(viewport={"width": 1024, "height": 768})
    page = desktop.new_page()
    page.set_default_timeout(7000)
    try:
        pair(page, TODOS, token)
        page.locator('header [data-act="settings"]').click()
        expect(page.locator("dialog[open] [data-act='close']")).to_be_visible()
        page.locator("dialog[open] [data-act='close']").click()
        expect(page.locator("dialog[open]")).to_have_count(0)
    finally:
        desktop.close()


def test_notes_editing_hides_tabs_and_keeps_single_capsule(browser):
    chrome, token = browser
    context = mobile_context(chrome)
    page = context.new_page()
    page.set_default_timeout(7000)
    try:
        pair(page, NOTES, token)
        page.get_by_role("button", name="新建笔记").first.click()
        page.locator("#source").fill("# 便签\n正文")
        expect(page.locator("#tabs")).to_be_hidden()
        expect(page.locator(".capsule")).to_have_count(1)
        expect(page.locator(".capsule")).to_be_visible()
        page.get_by_role("button", name="返回笔记列表").click()
        expect(page.locator("#tabs")).to_be_visible()
    finally:
        context.close()


def test_code_block_language_badge_and_syntax_highlighting(browser):
    chrome, token = browser
    body = "```json\n{\"plan\": 3, \"name\": \"a\"}\n```\n\n```swift\nlet ready = true // 注释\n```"
    request(NOTES, "notes/Code.md", token, "PUT", {"content": body})
    context = mobile_context(chrome)
    page = context.new_page()
    page.set_default_timeout(7000)
    try:
        pair(page, NOTES, token)
        page.locator(".note-row", has_text="Code").first.click()
        expect(page.locator(".code-block .code-lang").first).to_have_text("json")
        expect(page.locator(".code-block .code-lang").nth(1)).to_have_text("swift")
        expect(page.locator(".code-block .code-copy").first).to_be_visible()
        assert page.locator(".code-block .tok-str").count() >= 2
        assert page.locator(".code-block .tok-key").count() >= 2
        assert page.locator(".code-block .tok-com").count() == 1
        expect(page.locator("code.language-json")).to_contain_text('"plan"')
    finally:
        context.close()


def test_todos_inspector_stepper_presets_and_subtask_project_pill(browser):
    chrome, token = browser
    parent, child = str(uuid4()).upper(), str(uuid4()).upper()
    request(TODOS, "todos", token, "PUT", dict(projects=["设计"], projectColors={"设计": "#38BDF8"}, items=[
        dict(id=parent, title="主任务", isCompleted=False, project="设计", estimatedPomodoros=2),
        dict(id=child, title="子任务", isCompleted=False, project="设计", parentID=parent)]))
    context = chrome.new_context(viewport={"width": 1024, "height": 768}, color_scheme="dark")
    page = context.new_page()
    page.set_default_timeout(7000)
    try:
        pair(page, TODOS, token)
        page.locator('#projects .nav-item').click()
        expect(page.locator(".task-row .meta-project")).to_have_count(1)
        page.locator('[data-act="expand"]').first.click()
        expect(page.locator(".children .meta-project")).to_have_count(0)
        page.locator(".task-content").first.click()
        expect(page.locator("output[data-pomodoro]")).to_have_text("2")
        page.get_by_role("button", name="增加预计番茄数").click()
        page.get_by_role("button", name="增加预计番茄数").click()
        page.get_by_role("button", name="减少预计番茄数").click()
        expect(page.locator("output[data-pomodoro]")).to_have_text("3")
        expect(page.locator('button[data-act="reminder-preset"]')).to_have_count(4)
        page.locator('button[data-act="reminder-preset"][data-preset="30"]').click()
        until(lambda: any(t.get("reminder") for t in request(TODOS, "todos", token)["items"]))
        expect(page.locator('button[data-act="reminder-preset"][data-preset="30"]')).to_have_attribute("data-set", "")
    finally:
        context.close()


def test_smart_default_view_avoids_empty_inbox(browser):
    chrome, token = browser
    request(TODOS, "todos", token, "PUT", dict(projects=["写作"], projectColors={"写作": "#A78BFA"}, items=[
        dict(id=str(uuid4()).upper(), title="今天要做", isCompleted=False, project="写作",
             reminder=time.time() - 60 - 978307200),
        dict(id=str(uuid4()).upper(), title="稍后再说", isCompleted=False, project="写作",
             reminder=time.time() + 4 * 86400 - 978307200)]))
    context = chrome.new_context(viewport={"width": 1024, "height": 768}, color_scheme="dark")
    page = context.new_page()
    page.set_default_timeout(7000)
    try:
        pair(page, TODOS, token)
        expect(page.locator("#view-name")).to_have_text("今天")
        expect(page.locator(".task-content")).to_have_count(1)
    finally:
        context.close()


@pytest.mark.parametrize("width,height", [(390, 844), (412, 915), (1024, 768)])
@pytest.mark.parametrize("scheme", ["dark", "light"])
def test_zero_horizontal_overflow(browser, width, height, scheme):
    chrome, token = browser
    context = chrome.new_context(viewport={"width": width, "height": height}, color_scheme=scheme)
    page = context.new_page()
    page.set_default_timeout(7000)

    def check():
        assert page.evaluate("document.documentElement.scrollWidth <= innerWidth"), \
            f"{width}x{height} {scheme} overflow at " + page.url

    try:
        pair(page, NOTES, token)
        check()
        page.evaluate("setTheme(%r)" % scheme)
        page.get_by_role("button", name="新建笔记").first.click()
        page.locator("#source").fill("# 溢出检查\n\n```js\nconst wide = 'x'.repeat(400)\n```\n")
        check()
        pair(page, TODOS, token)
        page.evaluate("setTheme(%r)" % scheme)
        page.locator("#new-title").fill("检查横向溢出")
        page.get_by_role("button", name="添加待办", exact=True).click()
        check()
        page.locator(".task-content").first.click()
        check()
    finally:
        context.close()


# --- 1. Focus Dock: collapsed to a single tomato icon by default -------------------------
def test_focus_dock_collapses_to_tomato_icon(browser):
    chrome, token = browser
    context = chrome.new_context(viewport={"width": 1024, "height": 768}, color_scheme="dark")
    page = context.new_page()
    page.set_default_timeout(7000)
    try:
        pair(page, TODOS, token)
        tomato = page.locator("#dock .dock-tomato")
        expect(tomato).to_be_visible()
        expect(tomato.locator("svg.icon")).to_be_visible()
        assert page.locator("#dock .countdown").count() == 0
        page.locator('[data-act="dock-expand"]').click()
        expect(page.locator("#dock .countdown")).to_be_visible()
        expect(page.locator('[data-act="dock-collapse"]')).to_be_visible()
        page.locator('[data-act="timer-toggle"]').click()
        until(lambda: request(TODOS, "pomodoro", token)["isRunning"])
        page.locator('[data-act="dock-collapse"]').click()
        expect(tomato).to_be_visible()
        expect(page.locator("#dock .dock-tick")).to_be_visible()
        page.locator('[data-act="dock-expand"]').click()
        expect(page.locator("#dock .countdown")).to_be_visible()
    finally:
        context.close()


# --- 2. Task Inspector: hidden by default, opens on task click --------------------------
def test_inspector_hidden_by_default_and_opens_on_task_click(browser):
    chrome, token = browser
    uid = str(uuid4()).upper()
    request(TODOS, "todos", token, "PUT", dict(projects=[], projectColors={}, items=[
        dict(id=uid, title="整理发布说明", isCompleted=False)]))
    context = chrome.new_context(viewport={"width": 1024, "height": 768}, color_scheme="dark")
    page = context.new_page()
    page.set_default_timeout(7000)
    try:
        pair(page, TODOS, token)
        expect(page.locator("#inspector")).to_be_hidden()
        assert "inspecting" not in (page.locator("body").get_attribute("class") or "")
        page.locator(".task-content").first.click()
        expect(page.locator("#inspector")).to_be_visible()
        expect(page.locator('#inspector [data-field="title"]')).to_have_value("整理发布说明")
        page.locator('#inspector [data-act="close-inspector"]').click()
        expect(page.locator("#inspector")).to_be_hidden()
        assert "inspecting" not in (page.locator("body").get_attribute("class") or "")
    finally:
        context.close()


# --- 3. No view progress bars anywhere --------------------------------------------------
def test_progress_bar_removed_from_every_view(browser):
    chrome, token = browser
    parent = str(uuid4()).upper()
    request(TODOS, "todos", token, "PUT", dict(projects=["写作"], projectColors={"写作": "#38BDF8"}, items=[
        dict(id=parent, title="写一篇同步架构笔记", isCompleted=False, project="写作"),
        dict(id=str(uuid4()).upper(), title="今天要做", isCompleted=False, project="写作",
             reminder=time.time() + 3600 - 978307200)]))
    context = chrome.new_context(viewport={"width": 1024, "height": 768}, color_scheme="dark")
    page = context.new_page()
    page.set_default_timeout(7000)
    try:
        pair(page, TODOS, token)
        for value in ("inbox", "today", "scheduled", "all"):
            page.locator(f'#todo-sidebar [data-value="{value}"]').click()
            assert page.locator(".progress").count() == 0, value
            assert page.locator("#progress").count() == 0, value
        page.locator('#todo-sidebar [data-value="p:写作"]').click()
        assert page.locator(".progress").count() == 0
        assert page.locator("#progress").count() == 0
        expect(page.locator("#progress-count")).to_have_text(re.compile(r"^\d+/\d+$"))
    finally:
        context.close()


# --- 4. Theme: one-click sun/moon toggle, zero dialogs ----------------------------------
def test_theme_toggles_instantly_without_dialog(browser):
    chrome, token = browser
    context = chrome.new_context(viewport={"width": 1024, "height": 768}, color_scheme="dark")
    page = context.new_page()
    page.set_default_timeout(7000)
    try:
        pair(page, NOTES, token)
        page.evaluate("setTheme('dark')")
        button = page.locator("header [data-act='theme']")
        expect(button).to_have_attribute("aria-label", "切换至日间模式")
        assert button.locator("svg path").get_attribute("d").startswith("M12 8.5"), "dark mode shows a sun"
        button.click()
        assert page.locator("html").get_attribute("data-theme") == "light"
        assert page.locator('meta[name="theme-color"]').get_attribute("content") == "#FFFFFF"
        assert page.locator("dialog[open]").count() == 0
        expect(button).to_have_attribute("aria-label", "切换至夜间模式")
        assert button.locator("svg path").get_attribute("d").startswith("M21 12.8"), "light mode shows a moon"
        assert page.evaluate("localStorage.getItem('theme')") == "light"
        button.click()
        assert page.locator("html").get_attribute("data-theme") == "dark"
        assert page.locator('meta[name="theme-color"]').get_attribute("content") == "#16181D"
        page.locator("header [data-act='settings']").click()
        assert page.locator("dialog select").count() == 0
        expect(page.locator('dialog [data-act="theme-set"]', has_text="夜间")).to_be_visible()
        expect(page.locator('dialog [data-act="theme-set"]', has_text="日间")).to_be_visible()
        page.locator('dialog [data-act="theme-set"][data-value="light"]').click()
        assert page.locator("html").get_attribute("data-theme") == "light"
        assert page.locator("dialog[open]").count() == 1, "toggling from the drawer opens no popup"
    finally:
        context.close()


# --- 5. Install PWA button: hidden when standalone, guided otherwise --------------------
DISPLAY_MODE_STUB = """
  window.__displayMode = "browser";
  window.__displayMQLs = [];
  const original = window.matchMedia.bind(window);
  window.matchMedia = query => {
    if (!query.includes("display-mode")) return original(query);
    const mql = {
      media: query, onchange: null, handlers: new Set(),
      get matches() { return query.includes(`(display-mode: ${window.__displayMode})`); },
      addEventListener(type, fn) { if (type === "change") this.handlers.add(fn); },
      removeEventListener(type, fn) { this.handlers.delete(fn); },
      addListener(fn) { this.handlers.add(fn); },
      removeListener(fn) { this.handlers.delete(fn); },
    };
    window.__displayMQLs.push(mql);
    return mql;
  };
  window.__setDisplayMode = mode => {
    window.__displayMode = mode;
    window.__displayMQLs.forEach(mql => {
      const event = {matches: mql.matches, media: mql.media};
      mql.handlers.forEach(fn => fn(event));
    });
  };
"""


def test_install_button_hidden_in_standalone_and_guides_in_tab(browser):
    chrome, token = browser
    context = mobile_context(chrome)
    context.add_init_script(DISPLAY_MODE_STUB)
    page = context.new_page()
    page.set_default_timeout(7000)
    try:
        pair(page, NOTES, token)
        install = page.locator('[data-act="install"]')
        expect(install).to_be_visible()
        page.evaluate("__setDisplayMode('standalone')")
        expect(install).to_be_hidden()
        page.evaluate("__setDisplayMode('browser')")
        expect(install).to_be_visible()
        install.click()
        expect(page.locator("dialog[open] .install-steps")).to_be_visible()
        expect(page.locator("dialog[open]")).to_contain_text("安装 Tinycast 应用")
        assert page.locator("dialog[open] .install-steps li").count() == 3
        page.keyboard.press("Escape")
        expect(page.locator("dialog[open]")).to_have_count(0)
        pair(page, TODOS, token)
        expect(page.locator('[data-act="install"]')).to_be_visible()
        page.evaluate("__setDisplayMode('standalone')")
        expect(page.locator('[data-act="install"]')).to_be_hidden()
    finally:
        context.close()


# --- 6. Notes outline panel: collapsed by default --------------------------------------
def test_notes_outline_collapsed_by_default(browser):
    chrome, token = browser
    request(NOTES, "notes/" + quote("提纲.md", safe=""), token, "PUT", {"content": "# 主题\n\n## 第一节\n正文\n\n## 第二节\n正文\n"})
    context = chrome.new_context(viewport={"width": 1024, "height": 768}, color_scheme="dark")
    page = context.new_page()
    page.set_default_timeout(7000)
    try:
        pair(page, NOTES, token)
        page.locator(".note-row", has_text="提纲").first.click()
        inspector = page.locator("aside.inspector")
        expect(inspector).to_be_hidden()
        toggle = page.locator('[data-act="outline-toggle"]')
        expect(toggle).to_have_attribute("aria-pressed", "false")
        toggle.click()
        expect(inspector).to_be_visible()
        expect(page.locator("#outline")).to_contain_text("第一节")
        expect(toggle).to_have_attribute("aria-pressed", "true")
        toggle.click()
        expect(inspector).to_be_hidden()
    finally:
        context.close()


# --- 7. macOS-synced note: click paragraph -> edit -> clean save (no 409) ---------------
def test_macos_synced_note_clicks_into_edit_and_saves_cleanly(browser):
    chrome, token = browser
    nfd = "Cafe\u0301-旅程.md"
    name = unicodedata.normalize("NFC", nfd)
    assert name != nfd
    body = "# 会议纪要\r\n\r\n从 macOS 同步的段落内容。\r\n\r\n- [ ] 待办一\r\n"
    reply = request(NOTES, "notes/" + quote(nfd, safe=""), token, "PUT", {"content": body})
    assert reply["filename"] == name
    listing = request(NOTES, "notes", token)["notes"]
    assert [n["filename"] for n in listing] == [name]
    assert request(NOTES, "notes/" + quote(nfd, safe=""), token)["content"] == body
    server_sha = hashlib.sha256(body.encode()).hexdigest()
    context = mobile_context(chrome)
    context.add_init_script("""
      window.__net = [];
      const originalFetch = window.fetch;
      window.fetch = (input, init) => {
        window.__net.push({url: String(input && input.url || input), method: (init && init.method) || "GET",
          body: init && typeof init.body === "string" ? init.body : null});
        return originalFetch(input, init);
      };
    """)
    page = context.new_page()
    page.set_default_timeout(7000)
    puts = lambda: [json.loads(e["body"]) for e in page.evaluate("window.__net")
                    if e["method"] == "PUT" and "/notes/" in e["url"]]
    try:
        pair(page, NOTES, token)
        page.locator(".note-row", has_text="旅程").first.click()
        expect(page.locator("#preview")).to_contain_text("从 macOS 同步的段落内容")
        page.locator("#preview p", has_text="从 macOS").click()
        expect(page.locator("#source")).to_be_visible()
        expect(page.locator("#source")).to_be_focused()
        expect(page.locator("#preview")).to_be_hidden()
        edited = body.replace("\r\n", "\n").replace("- [ ] 待办一", "- [x] 待办一") + "\n新增：补充段落。\n"
        page.locator("#source").fill(edited)
        until(lambda: any(job.get("base_sha256") == server_sha for job in puts()))
        until(lambda: request(NOTES, "notes/" + quote(name, safe=""), token)["content"] == edited)
        assert page.locator("#conflict").is_hidden()
        again = edited + "第二次编辑。\n"
        page.locator("#source").fill(again)
        until(lambda: request(NOTES, "notes/" + quote(name, safe=""), token)["content"] == again)
        assert page.locator("#conflict").is_hidden()
        assert "需要处理" not in page.locator("[data-status]").first.inner_text()
    finally:
        context.close()


# --- 8. Sort pills switch live (no reload) + mobile two-row controls --------------------
def test_sort_pills_switch_live_without_reload(browser):
    chrome, token = browser
    a, b, c = (str(uuid4()).upper() for _ in range(3))
    request(TODOS, "todos", token, "PUT", dict(projects=[], projectColors={}, items=[
        dict(id=a, title="无提醒无优先", isCompleted=False),
        dict(id=b, title="有提醒", isCompleted=False, reminder=time.time() + 3600 - 978307200),
        dict(id=c, title="高优先", isCompleted=False, priority="high")]))
    context = chrome.new_context(viewport={"width": 1024, "height": 768}, color_scheme="dark")
    page = context.new_page()
    page.set_default_timeout(7000)
    try:
        pair(page, TODOS, token)
        titles = lambda: page.locator("#tasks .task-title").all_inner_texts()
        assert titles() == ["无提醒无优先", "有提醒", "高优先"]
        page.locator('#sort [data-value="reminder"]').click()
        assert "active" in page.locator('#sort [data-value="reminder"]').get_attribute("class")
        assert page.locator('#sort [data-value="reminder"]').get_attribute("aria-pressed") == "true"
        assert page.locator('#sort [data-value="manual"]').get_attribute("aria-pressed") == "false"
        assert titles() == ["有提醒", "无提醒无优先", "高优先"], "earliest reminder first, no reminder last"
        page.locator('#sort [data-value="priority"]').click()
        assert "active" in page.locator('#sort [data-value="priority"]').get_attribute("class")
        assert titles() == ["高优先", "无提醒无优先", "有提醒"], "high priority first"
        page.locator('#sort [data-value="manual"]').click()
        assert titles() == ["无提醒无优先", "有提醒", "高优先"], "manual restores board order"
    finally:
        context.close()


def test_mobile_list_controls_stack_in_two_rows(browser):
    chrome, token = browser
    context = mobile_context(chrome, width=390, height=844)
    page = context.new_page()
    page.set_default_timeout(7000)
    try:
        pair(page, TODOS, token)
        controls = page.locator(".list-controls")
        expect(controls).to_be_visible()
        assert controls.evaluate("n => getComputedStyle(n).flexDirection") == "column"
        box, search, sort = controls.bounding_box(), page.locator(".list-controls .search").bounding_box(), page.locator("#sort").bounding_box()
        assert abs(search["width"] - box["width"]) < 4, search
        assert abs(sort["width"] - box["width"]) < 4, sort
        assert sort["y"] >= search["y"] + search["height"] - 2, "sort sits on its own row below search"
        cells = [button.bounding_box() for button in page.locator("#sort button").all()]
        assert all(cell["width"] > 60 for cell in cells), cells
        assert max(abs(cell["y"] - cells[0]["y"]) for cell in cells) < 2, "three sort segments share one row"
        assert page.evaluate("document.documentElement.scrollWidth <= innerWidth")
    finally:
        context.close()


# --- 9. Mobile focus is a dedicated full page, not a sheet -----------------------------
def test_mobile_focus_tab_opens_full_page_focus_view(browser):
    chrome, token = browser
    uid = str(uuid4()).upper()
    request(TODOS, "todos", token, "PUT", dict(projects=[], projectColors={}, items=[
        dict(id=uid, title="写周报", isCompleted=False)]))
    request(TODOS, "pomodoro", token, "PUT", dict(activeTaskID=uid, activeTaskTitle="写周报", phaseKind="focus",
        isRunning=False, remainingSeconds=1500, todayCount=2, todayMinutes=50,
        statsDate=time.strftime("%Y-%m-%d"), timeZone="Asia/Shanghai"))
    context = mobile_context(chrome)
    page = context.new_page()
    page.set_default_timeout(7000)
    try:
        pair(page, TODOS, token)
        page.locator('#tabs [data-act="focus"]').click()
        expect(page.locator("#focus-page")).to_be_visible()
        expect(page.locator("#tasks")).to_be_hidden()
        expect(page.locator("dialog[open]")).to_have_count(0), "focus is a page, never a sheet"
        bar = page.locator("#focus-page .phase-bar")
        for label in ("专注 25m", "短休息 5m", "长休息 15m"):
            expect(bar).to_contain_text(label)
        expect(page.locator("#ring-bar")).to_be_visible()
        expect(page.locator("#focus-page .ring-clock")).to_have_text("25:00")
        expect(page.locator("#focus-page .focus-task-card")).to_contain_text("写周报")
        expect(page.locator('#focus-page [data-act="timer-toggle"]')).to_contain_text("开始专注")
        expect(page.locator("#focus-page .focus-stats")).to_contain_text("今日已完成 2 次 · 50 分钟")
        page.locator('#focus-page [data-value="shortBreak"]').click()
        expect(page.locator("#focus-page .ring-clock")).to_have_text("05:00")
        page.locator('#focus-page [data-act="timer-toggle"]').click()
        until(lambda: request(TODOS, "pomodoro", token)["isRunning"])
        expect(page.locator('#focus-page [data-act="timer-toggle"]')).to_contain_text("暂停")
        page.locator('#focus-page [data-act="timer-reset"]').click()
        expect(page.locator("#focus-page .ring-clock")).to_have_text("05:00")
        page.locator('#tabs [data-act="list"]').click()
        expect(page.locator("#focus-page")).to_be_hidden()
        expect(page.locator("#tasks")).to_be_visible()
        assert "active" in page.locator('#tabs [data-act="list"]').get_attribute("class")
        assert "active" not in (page.locator('#tabs [data-act="focus"]').get_attribute("class") or "")
        page.locator('#tabs [data-act="projects"]').click()
        expect(page.locator("dialog[open] .sheet-grabber")).to_be_visible()
        page.keyboard.press("Escape")
    finally:
        context.close()


# --- 10. Zero purple: tokens, scripts, icons -------------------------------------------
PURPLE_LITERALS = ["863BFF", "7C3AED", "A78BFA", "C4B5FD", "a775ff", "7431ed", "5625a8",
                   "552399", "6230ce", "AD3DA4", "a78bfa", "c4b5fd"]


def test_no_purple_tokens_icons_or_progress_left():
    from PIL import Image
    root = Path(__file__).resolve().parents[1] / "web"
    offenders = []
    for path in sorted(root.rglob("*")):
        if path.suffix not in {".js", ".css", ".html", ".webmanifest"}:
            continue
        text = path.read_text()
        for purple in PURPLE_LITERALS:
            if purple.lower() in text.lower():
                offenders.append(f"{path.relative_to(root)}:{purple}")
    assert not offenders, offenders
    theme = (root / "shared" / "theme.css").read_text()
    for token in ("#2F81F7", "#79C0FF", "#16181D", "#111317", "#1C1F26", "#2563EB", "#1D4ED8", "#F4F6F9"):
        assert token in theme, token
    for name in ("index.html", "app.js", "style.css"):
        text = (root / "todos" / name).read_text()
        assert 'class="progress"' not in text, name
        assert 'id="progress"' not in text, name
        assert not re.search(r"\.progress[ ,{.i]", text), name
    for app in ("notes", "todos"):
        image = Image.open(root / app / "icon-512.png").convert("RGB").resize((32, 32))
        raw = image.tobytes()
        pixels = [tuple(raw[i:i + 3]) for i in range(0, len(raw), 3)]
        mean = tuple(sum(p[i] for p in pixels) / len(pixels) for i in range(3))
        assert mean[2] > mean[1] > mean[0], (app, mean)
