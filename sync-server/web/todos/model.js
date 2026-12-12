import {api,deviceName} from "/shared/api.js";
export const reference = Date.UTC(2001,0,1)/1000;
export const swift = date => date.getTime()/1000-reference;
export const asDate = value => typeof value === "number" ? new Date((value+reference)*1000) : new Date(value);
export const priorities = ["none","low","medium","high"];
export const labels = ["无","低","中","高"];
export const palette = ["#38BDF8","#2DD4BF","#34D399","#FBBF24","#FB7185","#60A5FA"];
const standard = {focusMinutes:25,shortBreakMinutes:5,longBreakMinutes:15,longBreakEvery:4};
const browserZone = Intl.DateTimeFormat().resolvedOptions().timeZone;
const configurations = new Map();
export const blank = () => ({board:{projects:[],projectColors:{},items:[],revision:0,deleted_ids:[]},
  timer:{activeTaskID:null,activeTaskTitle:"",phaseKind:"focus",endsAt:null,isRunning:false,todayCount:0,todayMinutes:0,
    remainingSeconds:standard.focusMinutes*60,statsDate:null,timeZone:browserZone,configuration:standard,cycleIndex:0}});
export function diff(before, next) {
  const old = new Map(before.items.map(i=>[i.id,i])), ids = new Set(next.items.map(i=>i.id));
  return {upserts:next.items.filter(i=>JSON.stringify(i)!==JSON.stringify(old.get(i.id))),
    del:before.items.filter(i=>!ids.has(i.id)).map(i=>i.id),addProjects:next.projects.filter(n=>!before.projects.includes(n)),
    dropProjects:before.projects.filter(n=>!next.projects.includes(n)),
    colors:Object.fromEntries(Object.entries(next.projectColors).filter(([k,v])=>before.projectColors[k]!==v))};
}
function apply(board, delta) {
  const projects = [...new Set([...board.projects.filter(n=>!delta.dropProjects.includes(n)),...delta.addProjects])];
  const colors = Object.fromEntries(Object.entries({...board.projectColors,...delta.colors}).filter(([k])=>projects.includes(k)));
  const deleted = new Set([...board.deleted_ids,...delta.del]);
  const items = new Map(board.items.map(i=>[i.id,{...i}]));
  for (const i of delta.upserts) {
    if (!items.has(i.id) || (items.get(i.id).updatedAt || "") <= (i.updatedAt || "")) items.set(i.id,{...i});
  }
  for (const [id,i] of items) {
    if (deleted.has(id) || deleted.has(i.parentID)) { items.delete(id); deleted.add(id); }
    else if (i.project && !projects.includes(i.project)) delete i.project;
  }
  for (const item of items.values()) {
    if (!item.parentID) continue;
    const parent = items.get(item.parentID);
    if (!parent || parent.parentID) delete item.parentID;
    else {item.project=parent.project; if(parent.isCompleted)item.isCompleted=true;}
  }
  return {...board,projects,projectColors:colors,items:[...items.values()],deleted_ids:[...deleted]};
}
export const adapter = {
  empty:blank, events:["todos_changed","pomodoro_changed"],
  project(base,jobs) {
    return jobs.reduce((s,j) => j.kind === "board" ? {...s,board:apply(s.board,j.delta)} : {...s,timer:j.value},base);
  },
  ack(base,job,result) {return job.kind === "board" ? {...base,board:result} : {...base,timer:result};},
  advance(job,result,jobs) {
    const next = jobs.find(j=>j.id>job.id && j.kind===job.kind);
    if(!next)return [];
    if(job.kind==="board")return [{...next,board:apply(result,next.delta),revision:result.revision}];
    const sameEdit=result.mutationID===job.value.mutationID && result.isRunning===job.value.isRunning
      && result.phaseKind===job.value.phaseKind;
    if(sameEdit)return [{...next,value:{...next.value,revision:result.revision}}];
    return [];
  },
  async pull() {const [board,timer] = await Promise.all([api("/todos"),api("/pomodoro")]);return {board,timer};},
  async send(job,base) {
    if(job.kind==="timer"){
      const value={...job.value,revision:job.value.revision ?? base.timer.revision ?? (await api("/pomodoro")).revision};
      if(value.revision==null)throw upgradeRequired();
      return api("/pomodoro",{method:"PUT",body:value});
    }
    const {projects,projectColors,items,deleted_ids} = job.board;
    if(items.some(t=>Object.hasOwn(t,"plannedDay"))){
      const {capabilities}=await api("/health");
      if(!capabilities?.includes("todo-planned-day"))throw upgradeRequired();
    }
    return api("/todos",{method:"PUT",body:{projects,projectColors,items,deleted_ids,base_revision:job.revision,updated_by:deviceName}});
  }
};
export function preset(key, now=new Date()) {
  const date = new Date(now);
  if(key==="30") return new Date(+date+1800000);
  if(key==="tonight") {date.setHours(18,0,0,0);if(date<=now)date.setDate(date.getDate()+1);}
  if(key==="tomorrow") {date.setDate(date.getDate()+1);date.setHours(9,0,0,0);}
  if(key==="monday") {date.setDate(date.getDate()+((8-date.getDay())%7 || 7));date.setHours(9,0,0,0);}
  return date;
}
export const localDay = (date=new Date()) => `${date.getFullYear()}-${String(date.getMonth()+1).padStart(2,"0")}-${String(date.getDate()).padStart(2,"0")}`;
const upgradeRequired = () => Object.assign(new Error("请升级 Tinycast 同步服务端"),{
  status:409,data:{detail:"请升级 Tinycast 同步服务端后重试"}});

export function duration(timer,phase=timer.phaseKind) {
  const key=(phase==="break"?"shortBreak":phase)+"Minutes";
  return ((timer.configuration || standard)[key] ?? standard.focusMinutes)*60;
}
export function remaining(timer,now=Date.now()) {
  return timer.isRunning && timer.endsAt ? Math.max(0,(Date.parse(timer.endsAt)-now)/1000) : timer.remainingSeconds;
}
export const left = timer => Math.ceil(remaining(timer));
function sessionDay(timeZone,stamp) {
  if(!configurations.has(timeZone))configurations.set(timeZone,new Intl.DateTimeFormat("sv-SE",{timeZone,dateStyle:"short"}));
  return configurations.get(timeZone).format(stamp);
}
export function timerStats(timer,now=Date.now()) {
  const zone=timer.timeZone || browserZone, day=sessionDay(zone,now);
  const sameDay=!timer.statsDate || day===timer.statsDate;
  let seconds=sameDay?(timer.todayFocusSeconds ?? timer.todayMinutes*60):0;
  if(timer.isRunning && timer.phaseKind==="focus" && timer.startedAt){
    const end=Math.min(now,Date.parse(timer.endsAt));
    let start=Math.max(Date.parse(timer.startedAt),Date.parse(timer.statsThrough || timer.startedAt));
    if(start<end && sessionDay(zone,end)===day){
      if(sessionDay(zone,start)!==day){
        let before=start, after=end;
        while(after-before>1){
          const middle=Math.floor((before+after)/2);
          if(sessionDay(zone,middle)===day)after=middle;
          else before=middle;
        }
        start=after;
      }
      seconds+=(end-start)/1000;
    }
  }
  return {statsDate:day,todayCount:sameDay?timer.todayCount:0,todayFocusSeconds:seconds,
    todayMinutes:Math.floor((seconds+0.001)/60)};
}
export function checkpoint(timer,now) {
  const timeZone=timer.revision===0 && !timer.mutationID ? browserZone : timer.timeZone || browserZone;
  const value={...timer,timeZone};
  return {...value,...timerStats(value,now),statsThrough:value.isRunning?new Date(now).toISOString():null,
    mutationID:crypto.randomUUID()};
}
export function startPause(timer,now) {
  if(timer.isRunning){
    const started=timer.startedAt ? Date.parse(timer.startedAt) : Date.parse(timer.endsAt)-duration(timer)*1000;
    timer.elapsedSeconds=(timer.elapsedSeconds || 0)+Math.max(0,(Math.min(now,Date.parse(timer.endsAt))-started)/1000);
    timer.remainingSeconds=remaining(timer,now);
    Object.assign(timer,{isRunning:false,endsAt:null,startedAt:null,statsThrough:null});
  }else{
    const startedAt=new Date(now).toISOString();
    Object.assign(timer,{isRunning:true,startedAt,statsThrough:startedAt,
      endsAt:new Date(now+Math.round(timer.remainingSeconds*1000)).toISOString()});
  }
}
export function selectPhase(timer,phase,now,run=false) {
  Object.assign(timer,{phaseKind:phase,remainingSeconds:duration(timer,phase),elapsedSeconds:0,
    isRunning:false,startedAt:null,endsAt:null,statsThrough:null});
  if(run)startPause(timer,now);
}
export function skipPhase(timer,now) {
  const phase=timer.phaseKind;
  const next=phase==="focus" ?
    (timer.cycleIndex>=(timer.configuration || standard).longBreakEvery?"longBreak":"shortBreak") : "focus";
  if(phase==="longBreak")timer.cycleIndex=0;
  selectPhase(timer,next,now,timer.isRunning);
}
export const clock = s => `${String(Math.floor(s/60)).padStart(2,"0")}:${String(s%60).padStart(2,"0")}`;
export function matches(item,scope) {
  if(scope.startsWith("p:")) return item.project===scope.slice(2);
  if(scope==="inbox")return !item.project;
  if(scope==="scheduled")return item.plannedDay!=null || item.reminder!=null;
  if(scope==="today"){
    const end=new Date();end.setHours(23,59,59,999);
    return item.plannedDay!=null && item.plannedDay<=localDay(end) || item.reminder!=null && asDate(item.reminder)<=end;
  }
  return true;
}
