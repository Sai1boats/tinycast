import {Sync, appSwitch, deviceList} from "/shared/api.js";
import * as db from "/shared/idb.js";
import {$, actions, ask, button, confirmAction, esc, icon, icons, installApp, nav, paintThemeControls, relative, report, toast, toggleTheme} from "/shared/ui.js";
import {adapter, metadata, sha, title} from "./model.js";
import {loadImages, render} from "./markdown.js";

const source = $("#source"), preview = $("#preview"), search = $("#search");
let collection = {}, name = localStorage.getItem("note") || "", liveText = "", liveSha = "", displayed = "", rendering = "";
let requestedNote = new URL(location.href).searchParams.get("note");
let livePreview = false;
let filter = "全部", raw = false, expanded = true, stat = 0, writes = Promise.resolve(), writing = 0;
let outlineOpen = localStorage.getItem("outline") === "open";
const sync = new Sync("notes", adapter, update);
const current = () => collection[name];
let devicesAt = 0;
function refreshDevices() {
  const now = Date.now();
  if (now - devicesAt < 15000) return;
  devicesAt = now;
  deviceList($("#doc-devices")).then(ok => { if (!ok) devicesAt = 0; });
}
const setRaw = value => { raw = value; rendering = ""; paintDocument(); if (raw) source.focus(); };
function changeText(content) {
  const key = name, previous = liveText;
  if (!key || content === previous) return writes;
  liveText = content;
  if (source.value !== content) source.value = content;
  paintDocument();
  writing++;
  writes = writes.then(async () => {
    // base must be the server-side sha of the version this edit builds on, not a rehash of local text.
    const base = liveSha;
    const digest = await sha(content);
    liveSha = digest;
    await sync.enqueue({kind:"put", name:key, sha:digest, at:new Date().toISOString(), body:{content,base_sha256:base}});
  }).catch(report).finally(() => writing--);
  return writes;
}
function select(key, mobile = true) {
  name = key; localStorage.setItem("note",key); displayed = ""; rendering = "";
  if (mobile) document.body.classList.add("editing");
  update(collection);
}
function list() {
  const rows = Object.values(collection).sort((a,b) => Number(b.pinned)-Number(a.pinned) || b.updated_at.localeCompare(a.updated_at));
  const filters = ["全部","已置顶","含待办",...new Set(rows.flatMap(n => n.tags.map(t=>"#"+t)))];
  if (!filters.includes(filter)) filter = "全部";
  $("#filters").innerHTML = filters.map(t=>`<button class="chip ${t===filter?"active":""}" data-act="filter" data-value="${esc(t)}" aria-pressed="${t===filter}">${esc(t)}</button>`).join("");
  const query = search.value.trim().toLocaleLowerCase();
  const found = rows.filter(n => (filter === "全部" || filter === "已置顶" && n.pinned || filter === "含待办" && n.task_total > n.task_done || filter.startsWith("#") && n.tags.includes(filter.slice(1))) &&
    (!query || (n.filename+"\n"+n.content).toLocaleLowerCase().includes(query)));
  $("#note-count").textContent = rows.length;
  $("#rows").innerHTML = found.map(n=>`<button class="note-row ${n.filename===name?"active":""}" data-act="open" data-name="${esc(n.filename)}"><strong>${esc(title(n))}</strong><p>${esc(n.preview || "空白笔记")}</p><span class="note-meta">${n.pinned?icon("pin","pinned"):""}${relative(n.updated_at)} ${n.task_total?icon("task")+n.task_done+"/"+n.task_total:""} ${n.image_count?icon("image")+n.image_count:""}</span></button>`).join("") ||
    `<p class="intro-list">${rows.length?"没有符合条件的笔记":"还没有笔记，点按 + 新建。"}</p>`;
}
function update(next) {
  collection = next;
  if (requestedNote && Object.hasOwn(next,requestedNote)) {
    name = requestedNote;
    localStorage.setItem("note",name);
    document.body.classList.add("editing");
    requestedNote = null;
  }
  if (!current()) name = Object.keys(next)[0] || "";
  if (displayed !== name || (!writing && current()?.content !== liveText)) {
    displayed = name; liveText = current()?.content ?? ""; liveSha = current()?.sha256 ?? ""; rendering = "";
    if (source.value !== liveText) source.value = liveText;
  }
  list(); paintDocument(); refreshDevices();
  const broken = sync.pending.find(j=>j.error);
  const box = $("#conflict"); box.hidden = !broken;
  if (broken) {
    const conflict = broken.error.detail === "conflict";
    box.innerHTML = `<span class="grow">${esc(broken.name || broken.original)} · ${conflict?"云端版本已更改":esc(broken.error.detail || "无法同步")}</span>${conflict?'<button class="control" data-act="keep">保留草稿</button>':""}<button class="control" data-act="cloud">载入云端</button>`;
    if (!name || broken.name !== name) {
      $("#note-list").prepend(box);
    } else $("#document .paper").before(box);
  }
}
function paintDocument() {
  const note = current();
  $("#document").hidden = !note; $("#note-empty").hidden = Boolean(note);
  if (!note) { $("#outline").textContent = "暂无标题"; return; }
  $("#title").textContent = title({...note,content:liveText});
  $("#note-info").textContent = relative(note.updated_at) + " · Markdown";
  $("#note-actions").innerHTML = `<button class="control note-edit" data-act="edit-mode" aria-pressed="${raw}" aria-label="${raw?"完成编辑":"编辑笔记"}">${icon(raw?"check":"edit")}<span>${raw?"完成":"编辑"}</span></button>` +
    `<button class="icon-btn desktop-only" data-act="outline-toggle" aria-pressed="${outlineOpen}" title="文档大纲" aria-label="文档大纲">${icon("outline")}</button>` +
    button("pin","pin",note.pinned?"取消置顶":"置顶",note.pinned?"active":"") + button("rename","edit","重命名") +
    button("live-preview","preview",livePreview?"关闭实时预览":"打开实时预览",(livePreview?"active ":"")+"desktop-only") + button("delete","trash","删除笔记");
  source.hidden = !raw; preview.hidden = raw && !livePreview;
  $(".paper").classList.toggle("split",raw && livePreview);
  if (rendering !== name + "/" + raw + "/" + liveText) {
    const doc = render(liveText);
    if (!raw || livePreview) {
      preview.innerHTML = doc.html || '<p class="muted">空白笔记</p><button class="control" data-act="raw">开始写作</button>';
      loadImages(preview).catch(() => {});
    }
    $("#outline").innerHTML = doc.headings.map(h => `<button class="outline-link" data-act="jump" data-line="${h.line}" style="padding-left:${4+(h.level-1)*12}px">${esc(h.text)}</button>`).join("") || '<small>暂无标题</small>';
    rendering = name + "/" + raw + "/" + liveText;
  }
  const info = metadata(liveText), words = [...new Intl.Segmenter("zh",{granularity:"word"}).segment(liveText)].filter(s=>s.isWordLike).length;
  const chars = Array.from(liveText).length, read = Math.ceil(words/220);
  $("#doc-stats").innerHTML = `<div class="stat-grid"><span><b>${chars}</b>字符数</span><span><b>${words}</b>词数</span><span><b>${read}</b>分钟阅读</span><span><b>${info.image_count}</b>图片</span></div>
  <div><div class="stat-grid" style="margin-bottom:6px"><span>待办完成</span><span class="mono">${info.task_done}/${info.task_total}</span></div><div class="mini-progress"><i style="width:${info.task_total?info.task_done/info.task_total*100:0}%"></i></div></div>`;
  const stats = [chars+" 字",words+" 词",read+" 分钟",info.task_done+"/"+info.task_total+" 待办",info.image_count+" 图片"];
  const formats = [["bold","B","粗体"],["italic","I","斜体"],["code","code","行内代码"],["link","link","链接"],["quote","quote","引用"],["bullet","bullet","无序列表"],
    ["task","task","待办"],["image","image","插入图片"],["hr","hr","分隔线"],["timestamp","clock","时间戳"]];
  $("#format").innerHTML = button("expand","format",expanded?"收起格式栏":"展开格式栏") + `<button class="fmt" data-act="raw" aria-pressed="${raw}">${icon(raw?"code":"preview")} ${raw?"源码":"渲染"}</button>` +
    (expanded?formats.map(([a,g,l])=>`<button class="fmt" data-act="${a}" title="${l}" aria-label="${l}">${g==="B"?"<strong>B</strong>":g==="I"?"<em>I</em>":icon(g)}</button>`).join(""):"") +
    `<button class="fmt mono" data-act="stat" aria-label="切换统计">${stats[stat]}</button>`;
}
async function create() {
  await writes;
  let number = 1, key = "Untitled.md";
  while (collection[key]) key = `Untitled ${++number}.md`;
  await sync.enqueue({kind:"put",name:key,sha:await sha(""),at:new Date().toISOString(),body:{content:"",base_sha256:""}});
  select(key); setRaw(true);
}
function insert(before, after="", fallback="") {
  const wasRaw = raw; setRaw(true);
  const start = wasRaw ? source.selectionStart : liveText.length, end = wasRaw ? source.selectionEnd : start;
  const selected = liveText.slice(start,end) || fallback;
  changeText(liveText.slice(0,start)+before+selected+after+liveText.slice(end));
  source.setSelectionRange(start + before.length,start + before.length + selected.length);
}
async function upload(file) {
  if (!file || !current()) return;
  if (file.size > 20*1024*1024) throw new Error("图片最大为 20 MB");
  const types = {"image/png":"png","image/jpeg":"jpg","image/webp":"webp","image/gif":"gif"};
  const suffix = file.name.split(".").pop()?.toLowerCase();
  const ext = types[file.type] || (!file.type && ["png","jpg","jpeg","gif","webp"].includes(suffix) && (suffix==="jpeg"?"jpg":suffix));
  if (!ext) throw new Error("请选择 PNG、JPEG、WebP 或 GIF 图片");
  const key = name, digest = await sha(await file.arrayBuffer()), path = "assets/"+digest+"."+ext;
  await sync.enqueue({kind:"asset",blob:file,original:"image."+ext,name:key},{blob:file,path});
  if (key === name) insert("\n!["+file.name.replace(/[[\]\r\n]/g,"")+"]("+path+")\n");
}
async function recover(keep) {
  await writes;
  const broken = sync.pending.find(j=>j.error); if (!broken) return;
  await db.update((base,jobs) => {
    if (keep) {
      const retry = {...broken,body:{...broken.body,base_sha256:broken.error.server_sha256}};
      delete retry.error;
      return {replace:[retry]};
    }
    const names = new Set([broken.name,broken.body?.rename_from]);
    const drop = [];
    for (const job of jobs) if (job.id >= broken.id && (names.has(job.name) || (job.body?.rename_from && names.has(job.body.rename_from)))) {
      drop.push(job.id); names.add(job.name);
    }
    return {drop};
  });
  displayed=""; await sync.view(); await sync.sync();
}
const tools = {bold:["**","**","粗体"],italic:["*","*","斜体"],code:["`","`","代码"],link:["[","](https://)","链接"],quote:["\n> "],bullet:["\n- "],task:["\n- [ ] "],hr:["\n\n---\n\n"]};
async function act(action,target) {
  await writes;
  if (action === "new") return create();
  if (action === "open") { raw=false; return select(target.dataset.name); }
  if (action === "list" || action === "search") { document.body.classList.remove("editing"); if(action==="search") search.focus(); return; }
  if (action === "settings") return sync.settings();
  if (action === "theme") return toggleTheme();
  if (action === "install") return installApp();
  if (action === "edit-mode") return setRaw(!raw);
  if (action === "outline-toggle") {
    outlineOpen = !outlineOpen;
    localStorage.setItem("outline", outlineOpen ? "open" : "closed");
    document.body.classList.toggle("outline-open", outlineOpen);
    paintDocument();
    return;
  }
  if (action === "filter") { filter=target.dataset.value; list(); return; }
  if (action === "keep" || action === "cloud") return recover(action === "keep");
  if (action === "copy-code") {
    const code = target.closest(".code-block")?.querySelector("code")?.textContent ?? "";
    try { await navigator.clipboard.writeText(code); toast("已复制代码"); } catch { toast("复制失败，请手动选择"); }
    return;
  }
  if (!current()) return;
  if (action === "pin") return sync.enqueue({kind:"pin",name,pinned:!current().pinned});
  if (action === "rename") {
    const old = name, value = await ask("重命名笔记","文件名",old.slice(0,-3)); if (!value) return;
    const key = value.replace(/\.md$/,"")+".md";
    if (key === old) return;
    if (collection[key] || /[/\\\x00-\x1f]/.test(key) || key.startsWith(".")) return toast("文件名无效或已被使用");
    const note=collection[old];
    await sync.enqueue({kind:"put",name:key,sha:note.sha256,at:new Date().toISOString(),
      body:{rename_from:old,content:note.content,base_sha256:note.sha256}}); select(key); return;
  }
  if (action === "delete") {
    const key = name; if (!await confirmAction("删除笔记",`将「${title(current())}」移至废纸篓？`)) return;
    await sync.enqueue({kind:"delete",name:key}); document.body.classList.remove("editing"); return;
  }
  if (action === "check-line") {
    const lines = liveText.split(/(?<=\n)/), i=Number(target.dataset.line);
    lines[i] = lines[i].replace(/^(\s*[-*+] \[)([ xX])\]/,(_,s,v)=>s+(v===" "?"x":" ")+"]");
    return changeText(lines.join(""));
  }
  if (action === "jump") {
    const i=Number(target.dataset.line);
    $("#outline").querySelectorAll(".outline-link").forEach(row => row.classList.toggle("active", row === target));
    if (raw) { const offset=liveText.split("\n").slice(0,i).reduce((a,s)=>a+s.length+1,0); source.focus(); source.setSelectionRange(offset,offset); source.blur(); source.focus(); }
    else $("#line-"+i)?.scrollIntoView({block:"start"}); return;
  }
  if (action==="live-preview") { livePreview=!livePreview; rendering=""; }
  if (action==="expand") expanded=!expanded;
  if (action==="stat") stat=(stat+1)%5;
  if (action==="raw") return setRaw(!raw);
  if (action==="image") return $("#image-file").click();
  if (action==="timestamp") return insert(new Date().toLocaleString("sv-SE").slice(0,16));
  if (tools[action]) return insert(...tools[action]);
  paintDocument();
}
source.addEventListener("input",()=>changeText(source.value)); search.oninput=list;
preview.addEventListener("click", event => {
  if (event.target.closest("a,button,input,select,textarea")) return;
  if (!raw) setRaw(true);
});
preview.addEventListener("dblclick", event => {
  if (event.target.closest("a,button,input,select,textarea")) return;
  setRaw(true);
});
document.addEventListener("paste",e=>{
  const file=Array.from(e.clipboardData?.files || []).find(f=>f.type.startsWith("image/"));
  if (file && current() && !document.querySelector("dialog[open]")) {e.preventDefault();upload(file).catch(report);}
});
$("#image-file").onchange=e=>{upload(e.target.files[0]).catch(report);e.target.value="";};
icons(); $("#topbar-switch").innerHTML = appSwitch();
document.body.classList.toggle("outline-open", outlineOpen);
paintThemeControls();
refreshDevices();
nav([["list","notes","笔记"],["search","search","搜索"],["settings","sync","同步/推送"],["theme","theme","主题"]]);
$("#tabs button").classList.add("active"); actions($("#app"),act);
sync.start().catch(report);
