import {api,deviceName} from "/shared/api.js";
export const reference = Date.UTC(2001,0,1)/1000;
export const swift = date => date.getTime()/1000-reference;
export const asDate = value => typeof value === "number" ? new Date((value+reference)*1000) : new Date(value);
export const priorities = ["none","low","medium","high"];
export const labels = ["无","低","中","高"];
export const palette = ["#38BDF8","#2DD4BF","#34D399","#FBBF24","#FB7185","#60A5FA"];
export const blank = () => ({board:{projects:[],projectColors:{},items:[],revision:0,deleted_ids:[]},
  timer:{activeTaskID:null,activeTaskTitle:"",phaseKind:"focus",endsAt:null,isRunning:false,todayCount:0,todayMinutes:0,
    notifiedForEndsAt:null,remainingSeconds:1500,statsDate:null,timeZone:Intl.DateTimeFormat().resolvedOptions().timeZone}});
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
    if (job.kind !== "board") return [];
    const next = jobs.find(j=>j.id>job.id && j.kind==="board");
    return next ? [{...next,board:apply(result,next.delta),revision:result.revision}] : [];
  },
  async pull() {const [board,timer] = await Promise.all([api("/todos"),api("/pomodoro")]);return {board,timer};},
  send(job) {
    if(job.kind==="timer")return api("/pomodoro",{method:"PUT",body:job.value});
    const {projects,projectColors,items,deleted_ids} = job.board;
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
export const left = timer => timer.isRunning && timer.endsAt ? Math.max(0,Math.ceil((Date.parse(timer.endsAt)-Date.now())/1000)) : timer.remainingSeconds;
export const clock = s => `${String(Math.floor(s/60)).padStart(2,"0")}:${String(s%60).padStart(2,"0")}`;
export function matches(item,scope) {
  if(scope.startsWith("p:")) return item.project===scope.slice(2);
  if(scope==="inbox")return !item.project;
  if(scope==="scheduled")return item.reminder!=null;
  if(scope==="today"){const end=new Date();end.setHours(23,59,59,999);return item.reminder!=null && asDate(item.reminder)<=end;}
  return true;
}
