"""Capture 2x retina 1:1 renders of the live PWAs into docs/pwa-prototypes/renders/.

Run manually: python tests/render_previews.py
"""
import json
import os
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from urllib.request import Request, urlopen

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT.parent / "docs" / "pwa-prototypes" / "renders"
NOTES = "http://127.0.0.1:60001"
TODOS = "http://127.0.0.1:60002"
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"

NOTE_BODY = """# 产品周报 · 第 47 周

本周聚焦 **同步体验** 与移动端手感，所有修改都保存在 Markdown 文件里。

## 本周安排
- [x] 校对文稿
- [ ] 完成 PWA 视觉升级
- [ ] 部署同步服务器

> 所有设备共享同一份数据，离线也能继续写作。

```json
{"theme": "obsidian", "sync": true}
```

```swift
let ready = true // 全部就绪
```

#工作
"""

TODO_PARENT = "F2C1A2B0-1111-4000-8000-000000000001"
TODO_CHILD = "F2C1A2B0-1111-4000-8000-000000000002"
TODO_OTHER = "F2C1A2B0-1111-4000-8000-000000000003"
REFERENCE = 978307200  # Date.UTC(2001, 0, 1) / 1000


def api(origin, path, token, method="GET", body=None):
    from urllib.parse import quote
    headers = {"Authorization": "Bearer " + token, "Content-Type": "application/json"}
    data = json.dumps(body).encode() if body is not None else None
    url = origin + "/api/v1/" + "/".join(quote(part, safe="") for part in path.split("/"))
    with urlopen(Request(url, data=data, headers=headers, method=method), timeout=8) as reply:
        return json.load(reply)


def start_server(tmp):
    config = tmp / "config.json"
    env = {**os.environ, "TINYCAST_DATA_DIR": str(tmp / "data"), "TINYCAST_CONFIG_FILE": str(config),
           "TINYCAST_NO_TLS": "1", "PYTHONUNBUFFERED": "1"}
    proc = subprocess.Popen([sys.executable, "-m", "server.main"], cwd=ROOT, env=env)
    try:
        for _ in range(150):
            if proc.poll() is not None:
                raise RuntimeError("server exited")
            if config.exists():
                try:
                    for port in (60001, 60002):
                        with __import__("socket").create_connection(("127.0.0.1", port), timeout=.15):
                            pass
                    break
                except OSError:
                    pass
            time.sleep(.05)
        else:
            raise RuntimeError("server startup timed out")
        yield json.loads(config.read_text())["sync_token"]
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=8)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()


def seed(token):
    api(NOTES, "notes/产品周报.md", token, "PUT", {"content": NOTE_BODY, "pinned": True})
    api(NOTES, "notes/灵感.md", token, "PUT", {"content": "# 灵感\n\n- [ ] 写一篇同步架构笔记 #写作\n"})
    tomorrow = time.time() + 18 * 3600 - REFERENCE
    api(TODOS, "todos", token, "PUT", dict(projects=["本周", "写作"], projectColors={"本周": "#38BDF8", "写作": "#2DD4BF"}, items=[
        dict(id=TODO_PARENT, title="完成 PWA 视觉升级", isCompleted=False, project="本周", priority="high",
             estimatedPomodoros=4, completedPomodoros=2, focusedMinutes=50,
             reminder=time.time() + 2 * 3600 - REFERENCE),
        dict(id=TODO_CHILD, title="校对手势细节", isCompleted=False, project="本周", parentID=TODO_PARENT),
        dict(id=TODO_OTHER, title="写一篇同步架构笔记", isCompleted=False, project="写作", priority="medium",
             estimatedPomodoros=2, reminder=tomorrow)]))
    api(TODOS, "pomodoro", token, "PUT", dict(activeTaskID=TODO_PARENT, activeTaskTitle="完成 PWA 视觉升级",
        phaseKind="focus", isRunning=True, endsAt=time.time() + 18 * 60 - REFERENCE, todayCount=3, todayMinutes=75,
        remainingSeconds=18 * 60, statsDate=time.strftime("%Y-%m-%d"), timeZone="Asia/Shanghai"))


def pair(page, url, token):
    page.goto(url)
    page.locator('#pairing input').fill(token)
    page.get_by_role("button", name="配对设备").click()
    page.locator("#pairing").wait_for(state="detached")
    page.wait_for_function("navigator.serviceWorker.controller !== null")
    page.wait_for_timeout(250)


def shoot(browser, token, url, size, scheme, prepare, name):
    context = browser.new_context(viewport={"width": size[0], "height": size[1]}, device_scale_factor=2,
                                  color_scheme=scheme, is_mobile=size[0] < 800, has_touch=size[0] < 800)
    page = context.new_page()
    page.set_default_timeout(15000)
    pair(page, url, token)
    prepare(page)
    page.wait_for_timeout(450)
    path = OUT / name
    page.screenshot(path=path)
    context.close()
    return path


def font(size):
    for candidate in ("/System/Library/Fonts/Hiragino Sans GB.ttc", "/System/Library/Fonts/STHeiti Medium.ttc",
                      "/System/Library/Fonts/Helvetica.ttc"):
        if Path(candidate).exists():
            try:
                return ImageFont.truetype(candidate, size, index=0)
            except OSError:
                continue
    return ImageFont.load_default()


def board(shots, labels, out, title):
    pad, gap, top = 48, 44, 96
    images = [Image.open(p).convert("RGB") for p in shots]
    width = sum(im.width for im in images) + gap * (len(images) - 1) + pad * 2
    height = max(im.height for im in images) + top + pad
    canvas = Image.new("RGB", (width, height), "#0C0D10")
    draw = ImageDraw.Draw(canvas)
    draw.text((pad, 30), title, font=font(34), fill="#F4F5F7")
    x = pad
    for im, label in zip(images, labels):
        draw.text((x, top - 34), label, font=font(20), fill="#9CA3AF")
        canvas.paste(im, (x, top))
        x += im.width + gap
    canvas.save(out)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp)
        gen = start_server(tmp)
        token = next(gen)
        seed(token)
        from playwright.sync_api import sync_playwright
        executable = os.environ.get("CHROME_BIN") or (CHROME if Path(CHROME).exists() else None)
        with sync_playwright() as pw:
            browser = pw.chromium.launch(executable_path=executable)
            try:
                def note_doc(page):
                    page.locator(".note-row", has_text="产品周报").first.click()
                    page.locator(".code-block").first.scroll_into_view_if_needed()

                def note_list(page):
                    page.wait_for_timeout(200)

                def note_ipad(page):
                    page.locator(".note-row", has_text="产品周报").first.click()
                    page.wait_for_timeout(200)

                def todo_list(page):
                    page.wait_for_timeout(300)

                def todo_ipad(page):
                    page.locator("#projects .nav-item").first.click()
                    page.locator('[data-act="expand"]').first.click()
                    page.wait_for_timeout(250)

                def todo_sheet(page):
                    page.locator(".task-content").first.click()
                    page.locator("dialog[open] .sheet-grabber").wait_for()
                    page.wait_for_timeout(350)

                def todo_focus(page):
                    page.locator('#tabs [data-act="focus"]').click()
                    page.locator("#focus-page").wait_for()
                    page.wait_for_timeout(350)

                iphone = (390, 844)
                android = (412, 915)
                ipad = (1024, 768)
                notes = [
                    shoot(browser, token, NOTES, iphone, "dark", note_doc, "_notes-iphone-dark.png"),
                    shoot(browser, token, NOTES, android, "light", note_list, "_notes-android-light.png"),
                    shoot(browser, token, NOTES, ipad, "dark", note_ipad, "_notes-ipad-dark.png"),
                ]
                todos = [
                    shoot(browser, token, TODOS, iphone, "dark", todo_list, "_todos-iphone-dark.png"),
                    shoot(browser, token, TODOS, android, "light", todo_list, "_todos-android-light.png"),
                    shoot(browser, token, TODOS, ipad, "dark", todo_ipad, "_todos-ipad-dark.png"),
                ]
                shoot(browser, token, TODOS, iphone, "dark", todo_sheet, "v2-live-mobile-sheet.png")
                shoot(browser, token, TODOS, iphone, "dark", todo_focus, "v2-live-mobile-focus.png")
                labels = ["iPhone 390×844 · Dark", "Android 412×915 · Light", "iPad 1024×768 · Dark"]
                board(notes, labels, OUT / "v2-live-notes-board.png", "Tinycast 笔记 · 真机 1:1 渲染（2× Retina）")
                board(todos, labels, OUT / "v2-live-todos-board.png", "Tinycast 待办 · 真机 1:1 渲染（2× Retina）")
                for shot in notes + todos:
                    shot.unlink()
            finally:
                browser.close()
        next(gen, None)
    print("renders written to", OUT)


if __name__ == "__main__":
    main()
