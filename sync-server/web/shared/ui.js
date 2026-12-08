const paths = {
  notes: "M5 3h10l4 4v14H5z M14 3v5h5 M8 12h8 M8 16h6",
  todos: "M9 6h11 M9 12h11 M9 18h11 M3 6l1 1 2-3 M3 12l1 1 2-3 M3 18l1 1 2-3",
  plus: "M12 5v14 M5 12h14", close: "M6 6l12 12 M18 6 6 18", search: "M16 16l5 5 M18 10a8 8 0 1 1-16 0 8 8 0 0 1 16 0",
  sync: "M20 7a8 8 0 0 0-14-2L3 8 M3 3v5h5 M4 17a8 8 0 0 0 14 2l3-3 M21 21v-5h-5",
  theme: "M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0 M12 3v18 M12 6a6 6 0 0 1 0 12z",
  inbox: "M3 14l3-10h12l3 10v6H3z M3 14h5l2 3h4l2-3h5", today: "M4 6h16v15H4z M8 3v6 M16 3v6 M4 11h16 M8 15h3",
  calendar: "M3 6h18v15H3z M7 3v6 M17 3v6 M3 11h18 M7 15h2 M12 15h2", all: "M4 4h6v6H4z M14 4h6v6h-6z M4 14h6v6H4z M14 14h6v6h-6z",
  folder: "M3 6h7l2 3h9v11H3z", focus: "M20 13a8 8 0 1 1-16 0 8 8 0 0 1 16 0 M12 9v5l3 2 M9 2h6",
  pin: "M8 3h8l-1 5 4 5v2H5v-2l4-5z M12 15v6", check: "M4 12l5 5L20 6",
  down: "m6 9 6 6 6-6", right: "m9 6 6 6-6 6", back: "m14 5-7 7 7 7", edit: "m4 15 12-12 5 5L9 20l-6 1z M13 6l5 5",
  trash: "M3 6h18 M9 6V3h6v3 M6 6l1 15h10l1-15 M10 10v7 M14 10v7", image: "M3 4h18v16H3z M3 17l5-5 4 4 4-6 5 7 M8 8h.1",
  outline: "M4 5h3 M10 5h10 M6 12h3 M12 12h8 M8 19h3 M14 19h6", link: "m10 13 4-4 M8 16l-1 1a4 4 0 0 1-6-6l5-5a4 4 0 0 1 6 0 M16 8l1-1a4 4 0 0 1 6 6l-5 5a4 4 0 0 1-6 0",
  code: "m7 7-5 5 5 5 M17 7l5 5-5 5 M14 4l-4 16", quote: "M3 8h7v7l-4 4 M14 8h7v7l-4 4",
  bullet: "M4 6h1 M4 12h1 M4 18h1 M9 6h12 M9 12h12 M9 18h12", task: "M3 4h17v16H3z M7 12l3 3 6-7",
  hr: "M3 12h18", clock: "M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0 M12 6v6l4 2",
  format: "m3 16 12-12 5 5L8 21H3z M13 6l5 5", preview: "M2 12s4-7 10-7 10 7 10 7-4 7-10 7S2 12 2 12 M15 12a3 3 0 1 1-6 0 3 3 0 0 1 6 0",
  bell: "M4 17h16l-2-3V9A6 6 0 0 0 6 9v5z M10 20h4", lock: "M5 10h14v11H5z M8 10V7a4 4 0 1 1 8 0v3 M12 14v3",
  device: "M7 2h10v20H7z M11 18h2", desktop: "M2 4h20v13H2z M12 17v4 M8 21h8",
  send: "M12 19V5 M6 11l6-6 6 6", flag: "M5 21V3 M5 4c5-4 9 4 15 0v10c-6 4-10-4-15 0", play: "m7 4 14 8-14 8z",
  pause: "M7 5v14 M17 5v14", skip: "m4 5 12 7-12 7z M20 5v14", unplug: "m4 4 16 16 M10 4l3 3 M15 3l3 3 M4 20l5-5 M6 10l8 8",
  sheet: "M5 3h10l4 4v14H5z M14 3v5h5 M8 12h8 M8 16h5", stack: "m2 7 10-5 10 5-10 5z M2 12l10 5 10-5 M2 17l10 5 10-5",
  filter: "M3 6h18 M6 12h12 M9 18h6", more: "M4 12h1 M11 12h1 M18 12h1", tag: "M3 3h8l10 10-8 8L3 11z M7 7h.2",
  sun: "M12 8.5a3.5 3.5 0 1 1 0 7 3.5 3.5 0 0 1 0-7 M12 2.5v2.2 M12 19.3v2.2 M4.6 4.6l1.6 1.6 M17.8 17.8l1.6 1.6 M2.5 12h2.2 M19.3 12h2.2 M4.6 19.4l1.6-1.6 M17.8 6.2l1.6-1.6",
  moon: "M21 12.8A9 9 0 1 1 11.2 3 7 7 0 0 0 21 12.8z",
  install: "M12 3v10 M8 9.5l4 4 4-4 M4 16.5V20h16v-3.5",
  up: "m6 15 6-6 6 6",
  tomato: "M12 9.2c3.7 0 6.5 2.5 6.5 5.9 0 3.4-2.9 5.9-6.5 5.9s-6.5-2.5-6.5-5.9c0-3.4 2.8-5.9 6.5-5.9z M12 9.3c-.3-1.9-1.4-3-3.3-3.4.2 1.8 1.3 2.9 3.3 3.4z M12 9.3c.3-1.9 1.4-3 3.3-3.4-.2 1.8-1.3 2.9-3.3 3.4z M12 9V6.4 M12 6.4c-.9-.5-1.2-1.4-.9-2.4 1 .5 1.3 1.4.9 2.4z",
};
export const $ = (selector, node = document) => node.querySelector(selector);
export const esc = value => String(value ?? "").replace(/[&<>"']/g, c => ({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
export const icon = (name, cls = "") => `<svg class="icon ${cls}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.65" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="${paths[name] || paths.sheet}"/></svg>`;
export const button = (action, glyph, label, cls = "") => `<button type="button" class="icon-btn ${cls}" data-act="${action}" title="${esc(label)}" aria-label="${esc(label)}">${icon(glyph)}</button>`;
export function icons(root = document) {
  root.querySelectorAll("[data-icon]").forEach(node => node.innerHTML = icon(node.dataset.icon));
}
export function actions(root, callback) {
  root.addEventListener("click", event => {
    const target = event.target.closest("[data-act]");
    if (target && root.contains(target)) Promise.resolve(callback(target.dataset.act, target, event)).catch(report);
  });
}
export function toast(message) {
  const dialog = Array.from(document.querySelectorAll("dialog[open]")).at(-1);
  let node = dialog?.querySelector(".dialog-feedback") || $("#toast");
  if (dialog && node.id === "toast") {
    node = document.createElement("p");
    node.className = "dialog-feedback";
    node.setAttribute("role","status");
    dialog.append(node);
  }
  node.textContent = message;
  node.hidden = false;
  clearTimeout(toast.timer);
  toast.timer = setTimeout(() => node.hidden = true, 4000);
}
export const report = error => toast(error?.message || String(error));
const sheetMode = () => matchMedia("(max-width: 740px)").matches;
const EASE_OUT = "cubic-bezier(.32,.72,0,1)";
function dragToDismiss(node) {
  let drag = null;
  node.addEventListener("pointerdown", event => {
    if (event.pointerType === "mouse" && event.button !== 0) return;
    const handle = event.target.closest(".sheet-grabber,.dialog-head");
    if (!handle || !node.contains(handle) || !sheetMode()) return;
    if (event.target.closest("button,a,input,textarea,select,label")) return;
    drag = {id:event.pointerId, y:event.clientY, dy:0, vy:0, lastY:event.clientY, lastT:performance.now()};
    node.setPointerCapture(event.pointerId);
    node.style.animation = "none";
    node.style.transition = "none";
    event.preventDefault();
  });
  node.addEventListener("pointermove", event => {
    if (!drag || event.pointerId !== drag.id) return;
    const now = performance.now(), dt = now - drag.lastT;
    if (dt > 0) drag.vy = (event.clientY - drag.lastY) / dt;
    drag.lastY = event.clientY; drag.lastT = now;
    const raw = event.clientY - drag.y;
    drag.dy = raw > 0 ? raw : raw * 0.16;
    node.style.transform = `translateY(${drag.dy}px)`;
    node.style.setProperty("--drag-veil", String(Math.max(.15, 1 - drag.dy / 420)));
  });
  const release = event => {
    if (!drag || event.pointerId !== drag.id) return;
    const {dy, vy, id} = drag; drag = null;
    try { node.releasePointerCapture(id); } catch {}
    const height = node.getBoundingClientRect().height;
    if (dy > Math.min(110, height * 0.25) || vy > 0.45) {
      node.style.transition = `transform 200ms ${EASE_OUT}`;
      node.style.transform = `translateY(${window.innerHeight}px)`;
      node.addEventListener("transitionend", () => node.close(), {once:true});
      setTimeout(() => { if (node.open) node.close(); }, 280);
    } else {
      node.style.transition = `transform 220ms ${EASE_OUT}`;
      node.style.transform = "translateY(0)";
      node.style.setProperty("--drag-veil", "1");
    }
  };
  node.addEventListener("pointerup", release);
  node.addEventListener("pointercancel", release);
}
export function modal(title, body, cls = "") {
  const node = document.createElement("dialog");
  node.className = "dialog " + cls;
  node.setAttribute("aria-label", title);
  node.innerHTML = `<div class="sheet-grabber" aria-hidden="true"><i></i></div><div class="dialog-head"><h2>${esc(title)}</h2>${button("close","close","关闭")}</div>${body}`;
  document.body.append(node);
  node.querySelector('[data-act="close"]').onclick = () => node.close();
  node.addEventListener("close", () => node.remove(), {once:true});
  node.addEventListener("click", event => { if (event.target === node) {
    const box = node.getBoundingClientRect();
    if (event.clientX < box.left || event.clientX > box.right || event.clientY < box.top || event.clientY > box.bottom) node.close();
  }});
  dragToDismiss(node);
  node.showModal();
  return node;
}
export function ask(title, label, initial = "") {
  const box = modal(title, `<form method="dialog"><label>${esc(label)}<input name="value" value="${esc(initial)}" required autofocus></label><button class="primary" value="save">保存</button></form>`);
  const field = $("input", box);
  field.focus(); field.select();
  return new Promise(resolve => {
    box.addEventListener("close", () => resolve(box.returnValue === "save" ? field.value.trim() : null));
  });
}
export function confirmAction(title, detail) {
  const box = modal(title, `<form method="dialog"><p>${esc(detail)}</p><button value="yes" class="danger-button">确认删除</button></form>`);
  return new Promise(resolve => box.addEventListener("close", () => resolve(box.returnValue === "yes")));
}
export function relative(value) {
  if (!value) return "";
  const seconds = Math.max(0, (Date.now() - Date.parse(value)) / 1000);
  if (seconds < 60) return "刚刚";
  if (seconds < 3600) return Math.floor(seconds / 60) + " 分钟前";
  if (seconds < 86400) return Math.floor(seconds / 3600) + " 小时前";
  return new Date(value).toLocaleDateString("zh-CN", {month:"short",day:"numeric"});
}
export const dateText = d => d.toLocaleString("zh-CN",{month:"short",day:"numeric",hour:"2-digit",minute:"2-digit",hour12:false});
export function nav(items) {
  $("#tabs").innerHTML = items.map(([action,glyph,label]) => `<button data-act="${action}">${icon(glyph)}<span>${label}</span></button>`).join("");
}
export const themeMode = () => document.documentElement.dataset.theme === "light" ? "light" : "dark";
export function paintThemeControls() {
  const dark = themeMode() === "dark";
  const glyph = dark ? "sun" : "moon", label = dark ? "切换至日间模式" : "切换至夜间模式";
  document.querySelectorAll('[data-act="theme"]').forEach(node => {
    const svg = node.querySelector("svg");
    if (svg) svg.outerHTML = icon(glyph);
    node.setAttribute("aria-label", label);
    node.setAttribute("title", label);
    node.setAttribute("aria-pressed", String(!dark));
  });
}
export function toggleTheme() {
  window.setTheme(themeMode() === "dark" ? "light" : "dark");
  paintThemeControls();
}
document.addEventListener("click", event => {
  const target = event.target.closest('[data-act="theme-set"]');
  if (!target) return;
  window.setTheme(target.dataset.value);
  paintThemeControls();
  const mode = themeMode();
  document.querySelectorAll('[data-act="theme-set"]').forEach(node => {
    const on = node.dataset.value === mode;
    node.classList.toggle("active", on);
    node.setAttribute("aria-pressed", String(on));
  });
});

export const isStandalone = () =>
  matchMedia("(display-mode: standalone)").matches ||
  matchMedia("(display-mode: window-controls-overlay)").matches ||
  navigator.standalone === true;
let deferredPrompt = null;
function refreshInstall() {
  document.querySelectorAll('[data-act="install"]').forEach(node => node.hidden = isStandalone());
}
addEventListener("beforeinstallprompt", event => { event.preventDefault(); deferredPrompt = event; refreshInstall(); });
addEventListener("appinstalled", () => { deferredPrompt = null; refreshInstall(); });
matchMedia("(display-mode: standalone), (display-mode: window-controls-overlay)").addEventListener("change", refreshInstall);
export {refreshInstall};
refreshInstall();
export const installControl = (cls = "") =>
  `<button class="icon-btn install-btn ${cls}" data-act="install" aria-label="安装应用" title="安装应用">${icon("install")}</button>`;
function installGuide() {
  const ios = /iPad|iPhone|iPod/.test(navigator.userAgent) ||
    (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1);
  const steps = ios
    ? ["点击浏览器底部的「分享」按钮", "在分享菜单中选择「添加到主屏幕」", "确认名称后点击「添加」，即可从主屏幕启动"]
    : ["打开浏览器菜单（右上角 ⋯ 或「更多」）", "选择「安装应用」或「添加到主屏幕」", "确认后即可从桌面直接启动 Tinycast"];
  return modal("安装 Tinycast 应用",
    `<p>${ios ? "在 Safari 中把 Tinycast 添加到主屏幕，离线也能打开。" : "把 Tinycast 安装为应用，获得独立窗口与离线支持。"}</p>
     <ol class="install-steps">${steps.map(step => `<li>${esc(step)}</li>`).join("")}</ol>
     <p class="muted">安装后此按钮会自动隐藏。</p>`);
}
export async function installApp() {
  if (isStandalone()) return;
  if (deferredPrompt) {
    const prompt = deferredPrompt;
    deferredPrompt = null;
    await prompt.prompt().catch(() => {});
    const choice = await prompt.userChoice.catch(() => ({outcome: "dismissed"}));
    refreshInstall();
    if (choice.outcome === "accepted") return;
  }
  installGuide();
}

