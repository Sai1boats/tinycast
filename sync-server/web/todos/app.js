import {Sync, appSwitch, switchTarget} from "/shared/api.js";
import {kv, update as updateDB} from "/shared/idb.js";
import {$, actions, button, confirmAction, dateText, esc, icon, icons, installApp, modal, nav, paintThemeControls, report, toast, toggleTheme} from "/shared/ui.js";
import {adapter, asDate, blank, checkpoint, clock, diff, duration, labels, left, localDay, matches, palette, preset, priorities, selectPhase, skipPhase, startPause, swift, timerStats} from "./model.js";

let {board,timer}=blank(), scope=localStorage.getItem("scope") || "", scopePinned=Boolean(localStorage.getItem("scope")), selected="", showDone=false;
let composingPriority="none", composingDate=null, composingPlan, sort=localStorage.getItem("sort") || "manual", undo=null;
let requestedDeadline=null;
let inspectorBox, projectBox, undoTimeout, chain=Promise.resolve(), deep=new URL(location.href).searchParams.get("task")?.toUpperCase();
let dockCollapsed=localStorage.getItem("dock")!=="open", mobileTab="list";
const expanded=new Set(), collapsed=new Set(), knownViews=[["inbox","inbox","收件箱","smart-inbox","#38BDF8"],["today","today","今天","smart-today","#FBBF24"],["scheduled","calendar","已排期","smart-scheduled","#FB7185"],["all","all","全部","smart-all","#34D399"]];
const phaseLabel={focus:"专注",shortBreak:"短休息",longBreak:"长休息",break:"休息"};
const phaseTint={focus:"#2F81F7",shortBreak:"#3FB950",longBreak:"#58A6FF",break:"#58A6FF"};
const sync=new Sync("todos",adapter,render);
const itemBy=id=>board.items.find(t=>t.id===id);
const children=id=>board.items.filter(t=>t.parentID===id);
const roots=()=>board.items.filter(t=>!t.parentID && !undo?.ids.includes(t.id));
const visibleChildren=id=>children(id).filter(child=>!undo?.ids.includes(child.id));
const matchingChild=(t,s)=>(s==="today" || s==="scheduled") && visibleChildren(t.id).some(c=>matches(c,s));
const inScope=(t,s)=>matches(t,s) || matchingChild(t,s);
const isExpanded=t=>expanded.has(t.id) || !collapsed.has(t.id) && matchingChild(t,scope);
const defaultPlan=()=>scope==="today"?localDay():scope==="scheduled"?localDay(preset("tomorrow")):null;
function sourceNoteMarkup(filename) {
  if(!filename)return "";
  const link=new URL(switchTarget().href);
  link.searchParams.set("note",filename);
  return `<a class="control" href="${esc(link.href)}">${icon("notes")}查看来源笔记</a>`;
}
const startLabel=()=>timer.isRunning?"暂停":left(timer)<duration(timer)?"继续":timer.phaseKind==="focus"?"开始专注":"开始休息";
const priorityName=p=>labels[priorities.indexOf(p||"none")];
const color=name=>/^#[a-f\d]{6}$/i.test(board.projectColors[name]||"")?board.projectColors[name]:palette[Math.max(0,board.projects.indexOf(name))%palette.length];
const dot=name=>`<i class="dot" style="background:${color(name)}"></i>`;
const wrap=fn=>{const result=chain.then(fn);chain=result.catch(report);return result;};
function mutate(fn) {
  return wrap(async()=>{
    const next=structuredClone(board);fn(next);
    const delta=diff(board,next);if(!Object.values(delta).some(v=>Object.keys(v).length))return;
    const stamp=new Date().toISOString();
    for(const row of delta.upserts)row.updatedAt=stamp;
    next.deleted_ids=[...new Set([...next.deleted_ids,...delta.del])];
    await sync.enqueue({kind:"board",delta,board:next,revision:board.revision});
  });
}
function edit(id,fields) {
  return mutate(b=>{
    const item=b.items.find(t=>t.id===id);if(!item)return;
    Object.assign(item,fields);
    if("project" in fields && !item.parentID) b.items.filter(t=>t.parentID===id).forEach(t=>t.project=item.project);
    if("isCompleted" in fields) {
      if(fields.isCompleted && !item.parentID)b.items.filter(t=>t.parentID===id).forEach(t=>t.isCompleted=true);
      else if(!fields.isCompleted && item.parentID)b.items.find(t=>t.id===item.parentID).isCompleted=false;
    }
  });
}
function create(title,parent,priority="none",reminder=null,plannedDay=null) {
  const id=crypto.randomUUID().toUpperCase();
  return mutate(b=>{
    const root=parent && b.items.find(t=>t.id===parent);
    if(parent&&!root)return;
    const item={id,title,isCompleted:false,priority};
    const project=root?.project || (scope.startsWith("p:")?scope.slice(2):null);
    if(project)item.project=project;
    if(root){item.parentID=root.id;root.isCompleted=false;}
    if(reminder!=null)item.reminder=reminder;
    if(plannedDay!=null)item.plannedDay=plannedDay;
    b.items.push(item);
  });
}
function setScope(value) {
  scope=value;scopePinned=true;localStorage.setItem("scope",scope);selected="";$("#search").value="";
  collapsed.clear();composingPlan=undefined;
  projectBox?.close();render({board,timer});
}
function sideMarkup() {
  const count=scope=>roots().filter(t=>!t.isCompleted && inScope(t,scope)).length;
  const smart=knownViews.map(([key,glyph,name,cls])=>`<button class="nav-item ${cls} ${scope===key?"active":""}" data-act="scope" data-value="${key}">${icon(glyph)}<span>${name}</span><small class="count">${count(key)}</small></button>`).join("");
  const projects=board.projects.map(n=>`<div class="project-nav"><button class="nav-item ${scope==="p:"+n?"active":""}" data-act="scope" data-value="p:${esc(n)}">${dot(n)}<span>${esc(n)}</span><small class="count">${count("p:"+n)}</small></button><button class="icon-btn" data-act="manage-project" data-name="${esc(n)}" aria-label="编辑项目 ${esc(n)}">${icon("more")}</button></div>`).join("");
  $("#smart").innerHTML=smart;$("#projects").innerHTML=projects||'<small>暂无项目</small>';
  $("#mobile-smart").innerHTML=knownViews.map(([key,,name,,tint])=>`<button class="chip ${scope===key?"active":""}" data-act="scope" data-value="${key}"><i class="dot" style="background:${tint}"></i>${name} <span class="count">${count(key)}</span></button>`).join("");
  if(projectBox?.open)$(".project-content",projectBox).innerHTML=smart+projects;
}
function focusMarkup() {
  const phase=phaseLabel[timer.phaseKind] || "专注";
  const tint=phaseTint[timer.phaseKind] || phaseTint.focus;
  const total=duration(timer), remain=left(timer);
  const daily=timerStats(timer);
  const bound=Boolean(timer.activeTaskID);
  return `<div class="dock-title"><i class="dot" style="background:${tint}"></i>${phase}<span class="grow"></span><small data-focus-stats>${daily.todayCount} · ${daily.todayMinutes}m</small>${button("dock-collapse","up","收起专注面板","dock-collapse")}</div>
  <div class="countdown" data-clock>${clock(remain)}</div>
  <p class="dock-task">${bound?`<span>${esc(timer.activeTaskTitle || "未绑定任务")}</span>${button("timer-unbind","close","解除绑定","dock-unbind")}`:`<span class="muted">未绑定任务</span>${button("timer-bind","link","绑定任务","dock-bind")}`}</p>
  <div class="dock-actions"><button type="button" class="control" data-act="timer-toggle">${icon(timer.isRunning?"pause":"play")}${startLabel()}</button><button type="button" class="control" data-act="timer-skip">${icon("skip")}跳过</button></div>
  <div class="dock-bar"><i style="width:${Math.max(0,Math.min(100,(1-remain/total)*100))}%"></i></div>`;
}
function dockMarkup() {
  if (!dockCollapsed) return focusMarkup();
  return `<button type="button" class="dock-tomato" data-act="dock-expand" aria-expanded="false" aria-label="展开专注面板" title="专注面板">${icon("tomato")}${timer.isRunning?`<span class="dock-tick" data-clock>${clock(left(timer))}</span>`:""}</button>`;
}
function focusPageMarkup() {
  const total=duration(timer);
  const remain=left(timer), bound=Boolean(timer.activeTaskID);
  const daily=timerStats(timer);
  const radius=54, span=2*Math.PI*radius;
  const ring=`<svg viewBox="0 0 120 120" aria-hidden="true"><circle class="ring-track" cx="60" cy="60" r="${radius}"/><circle class="ring-bar" id="ring-bar" cx="60" cy="60" r="${radius}" stroke-dasharray="${span.toFixed(1)}" stroke-dashoffset="${(span*Math.max(0,1-remain/total)).toFixed(1)}"/></svg>`;
  return `<div class="phase-bar" role="group" aria-label="专注阶段">${["focus","shortBreak","longBreak"].map(key=>
    `<button type="button" class="chip ${timer.phaseKind===key?"active":""}" data-act="focus-phase" data-value="${key}" aria-pressed="${timer.phaseKind===key}">${phaseLabel[key]} ${duration(timer,key)/60}m</button>`).join("")}</div>
  <div class="focus-ring">${ring}<div class="ring-center"><div class="ring-clock mono" data-clock>${clock(remain)}</div><small>${phaseLabel[timer.phaseKind] || "专注"}</small></div></div>
  <div class="focus-task-card">${bound?`<span>${esc(timer.activeTaskTitle || "未绑定任务")}</span><button type="button" class="control" data-act="timer-bind">切换任务</button><button type="button" class="control" data-act="timer-unbind">解绑</button>`:`<span class="muted">未绑定专注任务</span><button type="button" class="control" data-act="timer-bind">选择专注任务</button>`}</div>
  <div class="focus-actions"><button type="button" class="primary wide" data-act="timer-toggle">${icon(timer.isRunning?"pause":"play")}${startLabel()}</button>
  <div class="row"><button type="button" class="control" data-act="timer-skip">${icon("skip")}跳过阶段</button><button type="button" class="control" data-act="timer-reset">${icon("sync")}重置</button></div></div>
  <p class="focus-stats" data-focus-stats="full">今日已完成 ${daily.todayCount} 次 · ${daily.todayMinutes} 分钟</p>`;
}
function paintFocusView() {
  const focusing=mobileTab==="focus" && matchMedia("(max-width:740px)").matches;
  document.body.classList.toggle("focus-view",focusing);
  $("#focus-page").hidden=!focusing;
  if(focusing) $("#focus-page").innerHTML=focusPageMarkup();
  document.querySelectorAll("#tabs button").forEach(b=>b.classList.toggle("active",b.dataset.act===(focusing?"focus":"list")));
}
function paintRing() {
  const ring=$("#ring-bar");if(!ring)return;
  const total=duration(timer), span=2*Math.PI*54;
  ring.style.strokeDashoffset=(span*Math.max(0,1-left(timer)/total)).toFixed(1);
}
function paintSort() {
  $("#sort").querySelectorAll("button").forEach(b=>{
    const on=b.dataset.value===sort;
    b.classList.toggle("active",on);b.setAttribute("aria-pressed",String(on));
  });
}
function focusMini() {
  const mini=$("#focus-mini"), active=timer.isRunning || timer.activeTaskID || left(timer)<duration(timer) || timer.phaseKind!=="focus";
  mini.hidden=!active;
  if(!active) return;
  mini.innerHTML=`<button type="button" class="grow" data-act="mini-focus">${timer.isRunning?'<i class="pulse-dot"></i>':""}<span class="grow"><b>${esc(timer.activeTaskTitle || phaseLabel[timer.phaseKind])}</b></span><span class="clock" data-clock>${clock(left(timer))}</span></button><button type="button" class="mini-btn" data-act="mini-toggle">${startLabel()}</button>`;
}
function row(t,nested=false) {
  const id=esc(t.id),subs=visibleChildren(t.id), late=t.reminder!=null && !t.isCompleted && +asDate(t.reminder)<Date.now();
  const p=t.priority||"none",focus=t.id===timer.activeTaskID, open=!nested && isExpanded(t);
  return `<div class="task-row ${t.isCompleted?"completed":""} ${selected===t.id?"selected":""}" data-id="${id}"><button class="task-check ${p} ${t.isCompleted?"done":""}" data-act="complete" aria-label="${t.isCompleted?"重新打开":"完成"} ${esc(t.title)}"><i>${t.isCompleted?icon("check"):""}</i></button>
  <button class="task-content" data-act="inspect"><span class="task-title">${focus?'<i class="pulse-dot"></i>':""}${esc(t.title)}</span><span class="task-meta">${t.plannedDay?`<span>${icon("calendar")}${esc(t.plannedDay)}</span>`:""}${t.reminder!=null?`<span class="${late?"overdue":""}">${icon("bell")}${dateText(asDate(t.reminder))}${late?" · 已逾期":""}</span>`:""}${!nested && t.project?`<span class="meta-project">${dot(t.project)}${esc(t.project)}</span>`:""}${p!=="none"?`<span>${icon("flag")}${priorityName(p)}</span>`:""}${t.estimatedPomodoros||t.completedPomodoros||t.focusedMinutes?`<span class="focus-text">${icon("focus")}${t.completedPomodoros||0}/${t.estimatedPomodoros||0} · ${t.focusedMinutes||0}m</span>`:""}</span></button>
  ${focus?`<span class="focus-badge">${timer.isRunning?'<i class="pulse-dot"></i>':""}<span data-clock>${clock(left(timer))}</span></span>`:""}
  ${!nested?`<button class="icon-btn" data-act="expand" aria-expanded="${open}" aria-label="${open?"收起":"展开"}子任务">${icon(open?"down":"right")}</button>`:""}</div>
  ${open?`<div class="children">${subs.map(c=>row(c,true)).join("")}${subForm(t.id)}</div>`:""}`;
}
function subForm(id) {
  return `<form class="inline-form" data-sub="${esc(id)}"><input name="title" placeholder="添加子任务…" aria-label="子任务标题" required><button class="icon-btn" aria-label="添加子任务">${icon("plus")}</button></form>`;
}
function list() {
  const all=roots().filter(t=>inScope(t,scope)),count=all.filter(t=>t.isCompleted).length;
  const name=knownViews.find(([k])=>k===scope)?.[2]||scope.slice(2);
  $("#view-name").textContent=name;$("#progress-count").textContent=count+"/"+all.length;
  const query=$("#search").value.trim().toLocaleLowerCase();
  const found=all.filter(t=>[t.title,t.notes,...children(t.id).map(c=>c.title)].some(s=>s?.toLocaleLowerCase().includes(query)));
  if(sort==="reminder")found.sort((a,b)=>(a.reminder??Infinity)-(b.reminder??Infinity));
  if(sort==="priority")found.sort((a,b)=>priorities.indexOf(b.priority||"none")-priorities.indexOf(a.priority||"none"));
  const completed=found.filter(t=>t.isCompleted), open=found.filter(t=>!t.isCompleted);
  const empty=`<div class="empty"><span class="empty-icon">${icon(scope==="today"?"today":"inbox")}</span><h2>${query?"没有匹配的待办":scope==="today"?"今天还没有待办":"这里还没有待办"}</h2><p>${query?"可以搜索任务标题、备注或子任务。":"在下方输入任务，按回车添加。"}</p></div>`;
  const tasks=$("#tasks");
  if(!tasks.contains(document.activeElement) || !document.activeElement.matches("input"))
    tasks.innerHTML=open.map(t=>row(t)).join("")+(completed.length?`<button class="completed-toggle" data-act="show-done" aria-expanded="${showDone}">${icon(showDone?"down":"right")} 已完成 (${completed.length})</button>`+(showDone?completed.map(t=>row(t)).join(""):""):"")||empty;
}
function inspector() {
  const t=itemBy(selected);
  document.body.classList.toggle("inspecting",Boolean(t) && !undo?.ids.includes(t.id));
  if(!t || undo?.ids.includes(t.id)) {
    inspectorBox?.close();$("#inspector").innerHTML=`<div class="panel-head"><h2>任务详情</h2>${button("close-inspector","close","收起详情")}</div><div class="empty grow"><span class="empty-icon">${icon("task")}</span><p>选择任务以编辑详情</p></div>`;return;
  }
  const focusOn=timer.isRunning&&timer.phaseKind==="focus"&&timer.activeTaskID===t.id;
  const mark=k=>t.reminder!=null && Math.abs(asDate(t.reminder)-preset(k))<60000 ? "data-set" : "";
  const body=`<div class="inspector-inner" data-id="${esc(t.id)}"><div class="section"><input class="title-bare" data-field="title" value="${esc(t.title)}" aria-label="任务标题" required><button class="control" data-act="complete">${icon(t.isCompleted?"check":"task")}${t.isCompleted?"已完成 · 重新打开":"标记完成"}</button>${sourceNoteMarkup(t.sourceNote)}</div>
  <div class="section focus-card"><h3>番茄专注</h3><div class="row focus-summary"><span class="focus-text">${t.completedPomodoros||0} 完成 · ${t.focusedMinutes||0}m</span><span class="grow"></span><div class="stepper" role="group" aria-label="预计番茄数"><button type="button" data-act="pomodoro-step" data-value="-1" aria-label="减少预计番茄数">−</button><output class="mono" data-pomodoro>${t.estimatedPomodoros||0}</output><button type="button" data-act="pomodoro-step" data-value="1" aria-label="增加预计番茄数">+</button></div></div>
  <button class="primary wide" data-act="focus-task">${icon(focusOn?"pause":"play")}${focusOn?"专注中 · 暂停":"专注此任务"}</button></div>
  <div class="section"><label>备注<textarea data-field="notes" placeholder="添加备注…">${esc(t.notes||"")}</textarea></label><h3>优先级</h3><div class="actions priority-choice">${priorities.map((p,i)=>`<button class="chip ${p===(t.priority||"none")?"active":""}" aria-pressed="${p===(t.priority||"none")}" data-act="priority" data-value="${p}">${labels[i]}</button>`).join("")}</div>
  <h3>计划日期</h3><button type="button" class="control" data-act="planned-day">${icon("calendar")}${esc(t.plannedDay || "设置日期")}</button>
  <h3>提醒</h3><div class="preset-grid">${[["30","30 分钟后"],["tonight","今晚 18:00"],["tomorrow","明天 09:00"],["monday","下周一"]].map(([k,n])=>`<button type="button" ${mark(k)} data-act="reminder-preset" data-preset="${k}">${n}</button>`).join("")}</div>
  <div class="row reminder-links"><button class="text-button" data-act="reminder">${icon("bell")}${t.reminder!=null?esc(dateText(asDate(t.reminder))):"自定义时间"}</button>${t.reminder!=null?'<button class="text-button" data-act="reminder-clear">清除提醒</button>':""}</div>
  <h3>项目</h3>${t.parentID?'<p class="muted">子任务跟随主任务项目</p>':`<button class="control project-pill" data-act="pick-project">${dot(t.project)}${esc(t.project||"收件箱")}${icon("down")}</button>`}</div>
  ${!t.parentID?`<div class="section"><h3>子任务</h3>${children(t.id).filter(c=>!undo?.ids.includes(c.id)).map(c=>`<div class="inside-child" data-id="${esc(c.id)}">${button("complete",c.isCompleted?"check":"task",c.isCompleted?"重新打开":"完成")}<span>${esc(c.title)}</span>${button("inspect","right","编辑子任务")}</div>`).join("")}${subForm(t.id)}</div>`:""}</div>
  <div class="inspect-footer"><span class="pill" data-status>${sync.status || "已同步"}</span><button class="text-button danger-text" data-act="delete">${icon("trash")}删除任务</button></div>`;
  const dest=inspectorBox?.open ? $(".sheet-body",inspectorBox) : $("#inspector");
  const active=document.activeElement;
  if(dest.contains(active) && active.matches("input,textarea") && active.closest("[data-id]")?.dataset.id===t.id)return;
  dest.innerHTML=(dest.id==="inspector"?`<div class="panel-head"><h2>任务详情</h2>${button("close-inspector","close","收起详情")}</div>`:"")+body;
}
function render(next) {
  board=next.board;timer=next.timer;
  if(scope.startsWith("p:") && !board.projects.includes(scope.slice(2))) scope="inbox";
  if(!scopePinned) {
    const open=s=>roots().filter(t=>!t.isCompleted && inScope(t,s)).length;
    scope=open("inbox")?"inbox":open("today")?"today":open("all")?"all":"inbox";
  }
  if(deep && itemBy(deep)) {
    const t=itemBy(deep);deep=null;scope=t.project?"p:"+t.project:"inbox";scopePinned=true;selected=t.id;
    if(t.parentID)expanded.add(t.parentID);if(t.isCompleted)showDone=true;
    if(matchMedia("(max-width:740px)").matches)openInspector();
  }
  sideMarkup();list();inspector();
  $("#dock").innerHTML=dockMarkup();
  focusMini();paintFocusView();paintSort();paintRing();
  $("#compose-priority").innerHTML=icon("flag")+"优先级 · "+priorityName(composingPriority);
  $("#compose-reminder").innerHTML=icon("bell")+(composingDate?dateText(composingDate):"提醒");
  $("#compose-plan").innerHTML=icon("calendar")+esc((composingPlan===undefined?defaultPlan():composingPlan) || "计划日期");
  const broken=sync.pending.find(j=>j.error);
  let retry=$("#todo-error");
  if(broken && !retry){retry=document.createElement("div");retry.id="todo-error";retry.className="banner";$("#tasks").before(retry);}
  if(retry){retry.hidden=!broken;if(broken)retry.innerHTML=`<span>无法同步 · ${esc(broken.error.detail?.toString() || broken.error.status)}</span><button class="control" data-act="retry">重试</button>`;}
}
function openInspector() {
  if(!matchMedia("(max-width:740px)").matches || inspectorBox?.open)return;
  inspectorBox=modal("任务详情",'<div class="sheet-body"></div>',"sheet");
}
function reminderPicker(initial,save) {
  const value=initial?new Date(initial):preset("30");
  const local=new Date(+value-value.getTimezoneOffset()*60000).toISOString().slice(0,16);
  const box=modal("时间提醒",`<div class="presets">${[["30","30分钟后"],["tonight","今晚 18:00"],["tomorrow","明天 09:00"],["monday","下周一"]].map(([k,n])=>`<button class="control" data-preset="${k}">${n}</button>`).join("")}</div><form><label>自定义日期和时间<input type="datetime-local" required value="${local}"></label><button class="primary">设置提醒</button></form><button class="text-button" data-clear>清除提醒</button>`,"sheet");
  function finish(date){box.close();Promise.resolve(save(date)).catch(report);}
  box.querySelectorAll("[data-preset]").forEach(b=>b.onclick=()=>finish(preset(b.dataset.preset)));
  $("[data-clear]",box).onclick=()=>finish(null);
  $("form",box).onsubmit=e=>{e.preventDefault();const d=new Date($("input",box).value);if(d<=new Date())return toast("请选择未来的时间");finish(d);};
}
function plannedDayPicker(initial,save) {
  const box=modal("计划日期",`<form><label>日期<input type="date" required value="${esc(initial || localDay())}"></label><button class="primary">保存日期</button></form><button class="text-button" data-clear>清除计划日期</button>`,"sheet");
  function finish(day){box.close();Promise.resolve(save(day)).catch(report);}
  $("[data-clear]",box).onclick=()=>finish(null);
  $("form",box).onsubmit=e=>{e.preventDefault();finish($("input",box).value);};
}
function projectEditor(old="") {
  const initial=old?color(old):palette[board.projects.length%palette.length];
  const box=modal(old?"编辑项目":"新建项目",`<form><label>项目名称<input required name="name" autofocus value="${esc(old)}"></label><label>项目颜色<select name="color">${palette.map((c,i)=>`<option value="${c}" ${c===initial?"selected":""}>${["天蓝","青碧","薄荷绿","琥珀","玫瑰","湖蓝"][i]}</option>`).join("")}</select></label><button class="primary">保存项目</button></form>${old?'<button class="danger-button" data-remove>删除项目</button>':""}`);
  $("form",box).onsubmit=async e=>{
    e.preventDefault();const name=$('[name=name]',box).value.trim(), tint=$("select",box).value;
    if(!name || (old!==name&&board.projects.includes(name)))return toast("请输入唯一的项目名称");
    await mutate(b=>{if(old){b.projects=b.projects.map(p=>p===old?name:p);delete b.projectColors[old];b.items.filter(t=>t.project===old).forEach(t=>t.project=name);}else b.projects.push(name);b.projectColors[name]=tint;});
    box.close();setScope("p:"+name);
  };
  if(old)$("[data-remove]",box).onclick=async()=>{
    if(!await confirmAction("删除项目",`将「${old}」的待办和子任务移至收件箱？`))return;
    await mutate(b=>{b.projects=b.projects.filter(p=>p!==old);delete b.projectColors[old];b.items.filter(t=>t.project===old).forEach(t=>delete t.project);});
    box.close();setScope("inbox");
  };
}
async function finishDelete() {
  if(!undo)return;
  const pending=undo;clearTimeout(undoTimeout);
  await mutate(b=>{b.items=b.items.filter(t=>!pending.ids.includes(t.id)&&!pending.ids.includes(t.parentID));});
  undo=null;await kv("undo",null);paintUndo();render({board,timer});
}
function paintUndo(){
  const bar=$("#undo");bar.hidden=!undo;
  if(undo)bar.innerHTML='已删除待办 <button class="text-button" data-act="undo">撤销</button>';
}
async function deleteLater(id){
  if(undo)await finishDelete();
  undo={ids:[id,...children(id).map(c=>c.id)],until:Date.now()+5000};
  await kv("undo",undo);selected="";inspectorBox?.close();paintUndo();render({board,timer});
  undoTimeout=setTimeout(()=>finishDelete().catch(report),Math.max(0,undo.until-Date.now()));
}
function saveTimer(fn) {
  return wrap(async()=>{
    if(timer.isRunning && left(timer)===0){await sync.sync();return;}
    const now=Date.now(), value=checkpoint(timer,now);
    fn(value,now);
    await sync.enqueue({kind:"timer",value});
  });
}
async function act(action,target) {
  const id=target.closest("[data-id]")?.dataset.id || selected, t=itemBy(id);
  if(action==="settings")return sync.settings();
  if(action==="theme")return toggleTheme();
  if(action==="install")return installApp();
  if(action==="scope")return setScope(target.dataset.value);
  if(action==="list" || action==="focus"){
    mobileTab=action==="focus"?"focus":"list";
    inspectorBox?.close();projectBox?.close();
    return render({board,timer});
  }
  if(action==="dock-expand" || action==="dock-collapse"){
    dockCollapsed=action==="dock-collapse";
    localStorage.setItem("dock",dockCollapsed?"closed":"open");
    return render({board,timer});
  }
  if(action==="close-inspector"){
    selected="";
    return render({board,timer});
  }
  if(action==="projects"){
    projectBox=modal("智能视图与项目",'<div class="project-content"></div><button class="control" data-act="new-project">新建项目</button>',"sheet");sideMarkup();return;
  }
  if(action==="new-project" || action==="manage-project")return projectEditor(target.dataset.name);
  if(action==="show-done"){showDone=!showDone;return list();}
  if(action==="expand" && t){
    if(isExpanded(t)){expanded.delete(id);collapsed.add(id);}else{expanded.add(id);collapsed.delete(id);}
    return list();
  }
  if(action==="inspect" && t){selected=id;openInspector();inspector();list();return;}
  if(action==="complete" && t)return edit(id,{isCompleted:!t.isCompleted});
  if(action==="priority")return edit(id,{priority:target.dataset.value});
  if(action==="sort"){sort=target.dataset.value;localStorage.setItem("sort",sort);paintSort();return list();}
  if(action==="pomodoro-step")return edit(id,{estimatedPomodoros:Math.max(0,Math.min(8,(t?.estimatedPomodoros||0)+Number(target.dataset.value)))});
  if(action==="reminder-preset" && t)return edit(id,{reminder:swift(preset(target.dataset.preset))});
  if(action==="reminder-clear" && t)return edit(id,{reminder:null});
  if(action==="pick-project"){
    modal("移动到项目",`<div class="picker-list"><button class="picker-item" data-act="choose-project" data-value="">${dot(null)}收件箱</button>${board.projects.map(n=>`<button class="picker-item" data-act="choose-project" data-value="${esc(n)}">${dot(n)}${esc(n)}</button>`).join("")}</div>`);
    return;
  }
  if(action==="choose-project"){
    const value=target.dataset.value||null;
    target.closest("dialog")?.close();
    return edit(id,{project:value});
  }
  if(action==="mini-focus")return act("focus",target);
  if(action==="mini-toggle")return saveTimer(startPause);
  if(action==="compose-priority"){composingPriority=priorities[(priorities.indexOf(composingPriority)+1)%4];return render({board,timer});}
  if(action==="reminder")return reminderPicker(t.reminder==null?null:asDate(t.reminder),date=>edit(id,{reminder:date?swift(date):null}));
  if(action==="compose-reminder")return reminderPicker(composingDate,date=>{composingDate=date;render({board,timer});});
  if(action==="planned-day" && t)return plannedDayPicker(t.plannedDay,day=>edit(id,{plannedDay:day}));
  if(action==="compose-plan")return plannedDayPicker(composingPlan===undefined?defaultPlan():composingPlan,day=>{
    composingPlan=day;render({board,timer});
  });
  if(action==="delete" && t)return deleteLater(id);
  if(action==="undo" && undo){clearTimeout(undoTimeout);undo=null;await kv("undo",null);paintUndo();render({board,timer});return;}
  if(action==="timer-toggle")return saveTimer(startPause);
  if(action==="focus-phase" && timer.phaseKind!==target.dataset.value)return saveTimer((s,now)=>selectPhase(s,target.dataset.value,now));
  if(action==="timer-reset")return saveTimer((s,now)=>{s.cycleIndex=0;selectPhase(s,"focus",now);});
  if(action==="timer-skip")return saveTimer(skipPhase);
  if(action==="timer-unbind")return saveTimer(s=>{s.activeTaskID=null;s.activeTaskTitle="";});
  if(action==="timer-bind"){
    const box=modal("绑定任务",board.items.some(t=>!t.isCompleted)?`<label>任务<select><option value="">选择任务…</option>${board.items.filter(t=>!t.isCompleted).map(t=>`<option value="${t.id}">${esc(t.title)}</option>`).join("")}</select></label>`:"<p>添加一项待办后即可绑定。</p>");
    const picker=$("select",box);if(picker)picker.onchange=()=>{const task=itemBy(picker.value);if(task)saveTimer(s=>{s.activeTaskID=task.id;s.activeTaskTitle=task.title;});box.close();};return;
  }
  if(action==="focus-task" && t)return saveTimer((s,now)=>{
    const sameRunningFocus=s.isRunning && s.phaseKind==="focus" && s.activeTaskID===id;
    Object.assign(s,{activeTaskID:id,activeTaskTitle:t.title});
    if(s.phaseKind!=="focus")selectPhase(s,"focus",now);
    if(sameRunningFocus || !s.isRunning)startPause(s,now);
  });
  if(action==="retry"){await updateDB((base,jobs)=>({replace:jobs.filter(j=>j.error).map(({error,...j})=>j)}));return sync.sync();}
}
$("#composer").onsubmit=async e=>{
  e.preventDefault();const field=$("#new-title"), title=field.value.trim();if(!title)return;
  await create(title,null,composingPriority,composingDate?swift(composingDate):null,
    composingPlan===undefined?defaultPlan():composingPlan);
  field.value="";composingPriority="none";composingDate=null;composingPlan=undefined;render({board,timer});field.focus();
};
document.addEventListener("submit",async e=>{
  const form=e.target.closest("[data-sub]");if(!form)return;e.preventDefault();
  const title=form.elements.title.value.trim();if(!title)return;
  await create(title,form.dataset.sub,"none",null,defaultPlan());form.reset();expanded.add(form.dataset.sub);list();
});
function fieldChanged(e) {
  const field=e.target.dataset.field;if(!field)return;
  const id=e.target.closest("[data-id]").dataset.id;
  let value=e.target.value;
  if(field==="estimatedPomodoros")value=Number(value);
  if(field==="title"&&!value.trim())return;
  edit(id,{[field]:field==="project"?(value||null):value}).catch(report);
}
document.addEventListener("input",e=>{if(e.target.matches("input[data-field],textarea[data-field]"))fieldChanged(e);});
document.addEventListener("change",e=>{if(e.target.matches("select[data-field]"))fieldChanged(e);});
$("#search").oninput=list;
navigator.serviceWorker?.addEventListener("message",e=>{if(e.data.type==="notification"){deep=new URL(e.data.url).searchParams.get("task")?.toUpperCase();render({board,timer});sync.sync();}});
setInterval(()=>{
  const remain=left(timer);
  document.querySelectorAll("[data-clock]").forEach(n=>n.textContent=clock(remain));
  const daily=timerStats(timer);
  document.querySelectorAll("[data-focus-stats]").forEach(n=>n.textContent=n.dataset.focusStats==="full" ?
    `今日已完成 ${daily.todayCount} 次 · ${daily.todayMinutes} 分钟` : `${daily.todayCount} · ${daily.todayMinutes}m`);
  const rail=$(".dock-bar i");
  if(rail)rail.style.width=`${Math.max(0,Math.min(100,(1-remain/duration(timer))*100))}%`;
  paintRing();
  if(timer.isRunning && remain===0 && navigator.onLine && requestedDeadline!==timer.endsAt){
    requestedDeadline=timer.endsAt;sync.sync();
  }
},1000);
icons();$("#topbar-switch").innerHTML=appSwitch();
paintThemeControls();
nav([["list","todos","待办"],["projects","folder","项目"],["focus","focus","专注"],["settings","sync","同步"]]);
paintFocusView();actions(document,act);
undo=await kv("undo");paintUndo();await sync.start();
if(undo)undoTimeout=setTimeout(()=>finishDelete().catch(report),Math.max(0,undo.until-Date.now()));
