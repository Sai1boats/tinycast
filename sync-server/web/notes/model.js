import {api, ApiError} from "/shared/api.js";

const nfc = name => String(name).normalize("NFC");
const route = name => "/notes/" + encodeURIComponent(nfc(name));
export const sha = async bytes => Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",
  typeof bytes === "string" ? new TextEncoder().encode(bytes) : bytes)), n => n.toString(16).padStart(2,"0")).join("");
export function visibleLine(text) {
  return text.slice(0,1024).split(/\r?\n/).filter(line => !/^\s*([`]{3,}|~{3,})/.test(line)).map(s => s.replace(/!\[[^\]]*\]\([^)]+\)/g,"").replace(/^\s*(?:#{1,6}\s+|>\s*|[-*+]\s+(?:\[[ xX]\]\s*)?)/,"")
    .replace(/\[([^\]]+)\]\([^)]+\)/g,"$1").replace(/[*_`~]/g,"").trim()).find(s => s && !/^[-=]+$/.test(s))?.slice(0,120) || "";
}
export function title(note) {
  const name = note.filename.slice(0,-3);
  return /^Untitled(?: \d+)?$/.test(name) ? visibleLine(note.content) || name.replace("Untitled","无标题") : name;
}
export function metadata(content) {
  const prose = content.replace(/(?:```|~~~)[\s\S]*?(?:```|~~~|$)/g,"");
  const tasks = [...prose.matchAll(/^\s*[-*+] \[([ xX])\]\s/gm)];
  return {preview:visibleLine(prose), tags:[...new Set([...prose.matchAll(/(?:^|\s)#([\p{L}\p{N}_-]+)/gu)].map(m=>m[1]))],
    task_done:tasks.filter(m=>m[1].toLowerCase()==="x").length,task_total:tasks.length,image_count:(prose.match(/!\[[^\]]*\]\([^)]+\)/g)||[]).length};
}
function apply(base, job, reply) {
  const state = {...base};
  const name = nfc(job.name);
  if (job.kind === "put") {
    const from = nfc(job.body.rename_from || name);
    const old = state[from];
    if (from !== name) delete state[from];
    state[name] = {filename:name, content:job.body.content, sha256:job.sha,
      pinned:job.body.pinned ?? old?.pinned ?? false,updated_at:job.at,...metadata(job.body.content),...reply};
  } else if (job.kind === "delete") delete state[name];
  else if (job.kind === "pin" && state[name]) state[name] = {...state[name], pinned:job.pinned,...reply};
  return state;
}
export const adapter = {
  empty:() => ({}), events:["notes_changed"],
  project:(base, jobs) => jobs.reduce((state,job) => apply(state,job),base),
  ack:apply,
  async pull(previous) {
    const {notes} = await api("/notes");
    const state = {};
    for (const row of notes) {
      const key = nfc(row.filename);
      const old = previous[key];
      try {
        const body = old?.sha256 === row.sha256 ? {content:old.content} : await api(route(key));
        state[key] = {...row,...body};
      } catch (error) { if (error.status !== 404) throw error; }
    }
    return state;
  },
  async send(job) {
    if (job.kind === "asset") return api("/notes/assets?filename=" + encodeURIComponent(job.original),{method:"POST",binary:job.blob});
    try {
      if (job.kind === "put") return await api(route(job.name),{method:"PUT",body:job.body});
      if (job.kind === "pin") return await api(route(job.name)+"/pin",{method:"PATCH",body:{pinned:job.pinned}});
      return await api(route(job.name),{method:"DELETE"});
    } catch (error) {
      if (job.kind === "delete" && error.status === 404) return {};
      if (job.kind === "put" && error instanceof ApiError && [404,409].includes(error.status)) {
        const current = await api(route(job.name)).catch(() => null);
        if (current?.sha256 === job.sha && (job.body.pinned == null || current.pinned === job.body.pinned)
            && (!job.body.rename_from || !(await api(route(job.body.rename_from)).catch(() => null)))) return current;
      }
      throw error;
    }
  }
};
