import * as db from "./idb.js";
import { $, esc, icon, modal, relative, report, toast } from "./ui.js";

export class ApiError extends Error {
  constructor(status, data) {
    super(typeof data.detail === "string" ? data.detail : "请求失败 · " + status);
    this.status = status; this.data = data;
  }
}
export async function api(path, {method = "GET", body, token, binary} = {}) {
  const headers = {};
  if (token) headers.Authorization = "Bearer " + token;
  if (body !== undefined && !binary) headers["Content-Type"] = "application/json";
  const response = await fetch("/api/v1" + path, {method, credentials:"same-origin", cache:"no-store",
    headers, body:binary || (body === undefined ? undefined : JSON.stringify(body))});
  if (!response.ok) throw new ApiError(response.status, await response.json().catch(() => ({})));
  return response.json();
}
const platform = /iPad/.test(navigator.userAgent) || navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1 ? "iPad"
  : /iPhone/.test(navigator.userAgent) ? "iPhone" : /Android/.test(navigator.userAgent) ? "Android" : /Mac/.test(navigator.platform) ? "Mac" : navigator.platform || "Web";
const device = localStorage.getItem("device-id") || Array.from(crypto.getRandomValues(new Uint8Array(16)), b => b.toString(16).padStart(2,"0")).join("");
localStorage.setItem("device-id", device);
export const deviceName = platform;
export const themePicker = () => {
  const mode = localStorage.getItem("theme") === "light" ? "light" : "dark";
  return `<div class="segmented" role="group" aria-label="主题">${[["dark","夜间"],["light","日间"]].map(([v,t]) =>
    `<button type="button" data-act="theme-set" data-value="${v}" class="${mode===v?"active":""}" aria-pressed="${mode===v}">${t}</button>`).join("")}</div>`;
};
export const switchTarget = () => location.port === "60001"
  ? {label:"切换到待办", href:`${location.protocol}//${location.hostname}:60002/`, glyph:"todos"}
  : {label:"切换到笔记", href:`${location.protocol}//${location.hostname}:60001/`, glyph:"notes"};
export function appSwitch(cls = "") {
  const target = switchTarget();
  return `<a class="app-switch ${cls}" href="${target.href}" title="${target.label}" aria-label="${target.label}">${icon(target.glyph)}<span class="mobile-only">${target.label.replace("切换到","")}</span></a>`;
}
export async function deviceList(node) {
  try {
    const result = await api("/devices");
    node.innerHTML = result.devices.map(d => `<div class="device-row">${icon(d.platform === "Mac" ? "desktop" : "device")}<span>${esc(d.device_name)} · ${d.app === "notes" ? "笔记" : "待办"}</span><small>${relative(d.last_seen_at)}</small></div>`).join("") || "尚无连接设备";
    return true;
  } catch { node.textContent = "连接服务器后可查看"; return false; }
}
export function certificate() {
  return modal("HTTPS 证书安装", `<p>先核对管理员提供的根证书 SHA-256 指纹。</p><h3>iPhone / iPad</h3><a class="control" href="/cert/tinycast-ca.mobileconfig">下载 Apple 描述文件</a><p>在设置中安装已下载的描述文件。在「通用 → 关于本机 → 证书信任设置」为 Tinycast Sync Root CA 开启完全信任。</p><h3>Android</h3><a class="control" href="/cert/ca.crt" download>下载根证书 .crt</a><p>在「安全 → 加密与凭据 → 安装证书 → CA 证书」中选择下载的文件。各设备的设置名称可能不同。</p>`);
}
export async function pushAction(kind, action) {
  if (!("serviceWorker" in navigator) || !("PushManager" in window) || !("Notification" in window))
    throw new Error("请先信任 HTTPS 证书，并在支持推送的浏览器中打开。iOS 请先添加到主屏幕。");
  if (action === "on" && await Notification.requestPermission() !== "granted")
    throw new Error("请在系统设置中允许此应用发送通知");
  const registration = await navigator.serviceWorker.ready;
  let sub = await registration.pushManager.getSubscription();
  if (action === "on") {
    const {public_key} = await api("/push/vapid-public-key");
    const key = Uint8Array.from(atob(public_key.replace(/-/g,"+").replace(/_/g,"/") + "=".repeat((4-public_key.length%4)%4)), c => c.charCodeAt(0));
    const existing = sub;
    sub ||= await registration.pushManager.subscribe({userVisibleOnly:true, applicationServerKey:key});
    const {endpoint, keys} = sub.toJSON();
    try {
      await api("/push/subscribe", {method:"POST",body:{endpoint, keys, app:kind, device_name:platform}});
    } catch (error) {
      if (!existing) await sub.unsubscribe();
      throw error;
    }
  } else if (action === "off" && sub) {
    await api("/push/unsubscribe",{method:"POST",body:{endpoint:sub.endpoint}});
    await sub.unsubscribe();
  } else if (action === "test") {
    if (!sub) throw new Error("请先在这台设备上开启系统推送");
    const stats = await api("/push/test",{method:"POST",body:{endpoint:sub.endpoint,app:kind}});
    toast(`已发送 ${stats.sent} · 失败 ${stats.failed} · 已清理 ${stats.pruned}`);
  }
}
export class Sync {
  constructor(kind, adapter, change) {
    this.kind = kind; this.adapter = adapter; this.change = change;
    this.status = "连接中"; this.pending = []; this.delay = 1000;
    this.channel = new BroadcastChannel("tinycast-updates");
    this.channel.onmessage = () => this.view().catch(report);
  }
  async start() {
    await this.view();
    if ("serviceWorker" in navigator) navigator.serviceWorker.register("/sw.js").catch(report);
    addEventListener("online", () => this.sync());
    addEventListener("offline", () => { this.status = "离线"; this.view(); });
    document.addEventListener("visibilitychange", () => { if (!document.hidden) this.sync(); });
    this.timer = setInterval(() => { if (!document.hidden && navigator.onLine) this.heartbeat().catch(() => {}); }, 60000);
    this.sync();
  }
  async view() {
    const [base, jobs] = await db.snapshot();
    this.pending = jobs;
    this.change(this.adapter.project(base || this.adapter.empty(), jobs));
    document.querySelectorAll("[data-status]").forEach(node => {
      node.textContent = jobs.some(j => j.error) ? "需要处理" : jobs.length ? `待同步 ${jobs.length}` : this.status;
    });
  }
  async enqueue(job, file) {
    await db.queue(job, file);
    this.channel.postMessage("edit");
    await this.view();
    clearTimeout(this.debounce);
    this.debounce = setTimeout(() => this.sync(), 320);
  }
  heartbeat() {
    return api("/devices/heartbeat",{method:"POST",body:{device_id:device, device_name:platform,platform,app:this.kind}});
  }
  async sync() {
    if (this.working) { this.again = true; return this.working; }
    const run = async () => {
      if (!navigator.onLine) { this.status = "离线"; return this.view(); }
      try {
        await this.heartbeat();
        this.connect();
        while (true) {
          const [base, pending] = await db.snapshot();
          const job = pending[0];
          if (!job || job.error) break;
          try {
            const result = await this.adapter.send(job, base || this.adapter.empty());
            await db.update((state, pending) => ({base:this.adapter.ack(state || this.adapter.empty(), job, result),
              drop:[job.id],replace:this.adapter.advance?.(job, result, pending) || []}));
          } catch (error) {
            if (!error.status || error.status === 401 || error.status >= 500) throw error;
            await db.mark({...job,error:{status:error.status,...error.data}});
            break;
          }
        }
        const [previous] = await db.snapshot();
        const fresh = await this.adapter.pull(previous || this.adapter.empty());
        await db.update(() => ({base:fresh}));
        this.status = "已同步"; this.delay = 1000;
      } catch (error) {
        if (error.status === 401) { this.status = "等待配对"; this.pair(); }
        else {
          this.status = "等待重连";
          clearTimeout(this.retry);
          this.retry = setTimeout(() => this.sync(), this.delay);
          this.delay = Math.min(30000,this.delay*2);
        }
      } finally {
        await this.view(); this.channel.postMessage("sync");
      }
    };
    this.working = (navigator.locks ? navigator.locks.request("tinycast-sync", run) : run()).finally(() => {
      this.working = null;
      if (this.again) { this.again = false; this.sync(); }
    });
    return this.working;
  }
  connect() {
    if (this.source) return;
    const source = new EventSource("/api/v1/events");
    this.source = source;
    source.onopen = () => { this.backoff = 1000; this.sync(); };
    for (const event of this.adapter.events) source.addEventListener(event, () => this.sync());
    source.onerror = () => {
      source.close(); this.source = null;
      clearTimeout(this.reconnect);
      this.reconnect = setTimeout(() => this.sync(), this.backoff || 1000);
      this.backoff = Math.min(30000,(this.backoff || 1000)*2);
    };
  }
  pair() {
    if ($("#pairing")) return;
    const title = this.kind === "notes" ? "笔记" : "待办";
    const box = modal("连接 Tinycast " + title, `<div class="pair-art">${icon(this.kind)}</div><form><label>同步令牌<input type="password" name="token" placeholder="粘贴 Sync Token" autocomplete="current-password" required></label><p>从服务器的 config.json 获取令牌，即可同步这台设备。</p><p class="error" role="alert"></p><button class="primary">配对设备</button></form><button class="text-button cert-link">HTTPS 证书安装指引</button>`, "pair-dialog");
    box.id = "pairing";
    $(".cert-link",box).onclick = certificate;
    $("form",box).onsubmit = async event => {
      event.preventDefault();
      try {
        await api("/auth/verify",{method:"POST",token:$("input",box).value.trim()});
        box.close(); await this.sync();
      } catch (error) { $(".error",box).textContent = error.status === 401 ? "令牌无效，请重新粘贴" : error.message; }
    };
  }
  async settings() {
    const box = modal("同步与设置", `<div class="section"><h3>外观</h3>${themePicker()}<h4>切换应用</h4>${appSwitch()}</div><div class="section"><h3>同步</h3><button class="control" data-sync>${icon("sync")}立即同步</button><h4>已连接设备</h4><div data-devices>正在读取…</div></div><div class="section"><h3>系统推送</h3><p>iPhone 与 iPad 请先将此应用添加到主屏幕。</p><button class="control" data-push>开启系统推送</button> <button class="control" data-test>发送测试推送</button></div><button class="control cert-link">${icon("lock")}HTTPS 证书安装指引</button>`, "settings");
    $(".cert-link",box).onclick = certificate;
    const devices = () => deviceList($("[data-devices]",box));
    $("[data-sync]",box).onclick = async () => { await this.sync(); await devices(); toast(this.status); };
    const toggle = $("[data-push]",box);
    const update = async () => {
      const reg = await navigator.serviceWorker?.getRegistration();
      const on = Boolean(await reg?.pushManager?.getSubscription());
      toggle.textContent = on ? "关闭系统推送" : "开启系统推送"; toggle.setAttribute("aria-pressed", String(on));
    };
    toggle.onclick = async () => { try { await pushAction(this.kind,toggle.getAttribute("aria-pressed") === "true" ? "off" : "on"); await update(); } catch (error) { report(error); } };
    $("[data-test]",box).onclick = () => pushAction(this.kind,"test").catch(report);
    await Promise.all([update(),devices()]);
  }
}

