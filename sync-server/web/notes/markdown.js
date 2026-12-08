import {esc, icon} from "/shared/ui.js";
import {imageFile, transaction} from "/shared/idb.js";

const safeAsset = /^assets\/[a-f0-9]{64}\.(?:png|jpe?g|gif|webp)$/;
const CALL = String.raw`\b[A-Za-z_$][\w$]*(?=\s*\()`;
const TYPE = String.raw`\b[A-Z][\w$]*\b`;
const NUM = String.raw`\b(?:0x[\da-fA-F]+|\d+(?:\.\d+)?(?:[eE][+-]?\d+)?)\b`;
const quote = String.raw`"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'`;
const blockComment = String.raw`\/\*[\s\S]*?\*\/`;
const hashComment = String.raw`#[^\n]*`;
const slashComment = String.raw`\/\/[^\n]*`;
const words = list => String.raw`\b(?:${list.join("|")})\b`;
const grammar = (pattern, classes) => ({pattern:new RegExp(pattern,"g"), classes});
const GRAMMARS = {
  json: grammar(`(${quote})|(${NUM})|\\b(true|false|null)\\b`, ["tok-str","tok-num","tok-key"]),
  swift: grammar(`(${blockComment}|${slashComment})|(${quote})|(${NUM})|(${words(["func","let","var","if","else","guard","return","for","while","switch","case","default","struct","class","enum","protocol","extension","import","init","deinit","subscript","static","public","private","internal","open","final","throws","try","catch","async","await","some","any","where","in","as","is","nil","true","false","self","Self","typealias","repeat","defer","inout","lazy","weak","override","get","set"])})|(${TYPE})|(${CALL})`,
    ["tok-com","tok-str","tok-num","tok-key","tok-type","tok-fn"]),
  js: grammar(`(${blockComment}|${slashComment})|(${quote}|\`[^\`]*\`)|(${NUM})|(${words(["const","let","var","function","return","if","else","for","while","class","extends","new","await","async","import","from","export","default","try","catch","finally","throw","typeof","instanceof","switch","case","break","continue","do","delete","void","yield","this","super","null","undefined","true","false"])})|(${TYPE})|(${CALL})`,
    ["tok-com","tok-str","tok-num","tok-key","tok-type","tok-fn"]),
  python: grammar(`(${hashComment})|(${quote}|"""[\\s\\S]*?"""|'''[\\s\\S]*?''')|(${NUM})|(${words(["def","class","return","if","elif","else","for","while","import","from","as","with","try","except","finally","raise","lambda","pass","break","continue","and","or","not","in","is","None","True","False","async","await","global","yield","del","assert"])})|(${TYPE})|(${CALL})`,
    ["tok-com","tok-str","tok-num","tok-key","tok-type","tok-fn"]),
  bash: grammar(`(${hashComment})|(${quote})|(${NUM})|(${words(["if","then","else","elif","fi","for","do","done","while","case","esac","function","return","export","local","source","alias","shift","exit","echo","sudo","git","curl","pip","brew","apt","ssh","rsync","systemctl"])})|(${CALL})`,
    ["tok-com","tok-str","tok-num","tok-key","tok-fn"]),
  css: grammar(`(${blockComment})|(${quote})|(${NUM})|(@[\\w-]+|!important)|(${TYPE}|[\\w-]+(?=\\s*:))|(${CALL})`,
    ["tok-com","tok-str","tok-num","tok-key","tok-type","tok-fn"]),
  html: grammar(`(<!--[^]*?-->)|(${quote})|(${NUM})|(<!\\w+|<\\/?[\\w-]+)|([\\w-]+)(?==)|(${CALL})`,
    ["tok-com","tok-str","tok-num","tok-key","tok-fn","tok-type"]),
  generic: grammar(`(${blockComment}|${slashComment}|${hashComment})|(${quote})|(${NUM})|(${words(["if","else","for","while","return","function","class","import","export","const","let","var","def","end","do","then"])})|(${TYPE})|(${CALL})`,
    ["tok-com","tok-str","tok-num","tok-key","tok-type","tok-fn"]),
};
const ALIASES = {javascript:"js",jsx:"js",ts:"js",typescript:"js",tsx:"js",node:"js",py:"python",python3:"python",sh:"bash",shell:"bash",zsh:"bash",console:"bash",scss:"css",less:"css",xml:"html",htm:"html",vue:"html",jsonc:"json",swiftui:"swift"};
function highlight(code, lang) {
  const rules = GRAMMARS[ALIASES[lang] || lang] || GRAMMARS.generic;
  let html = "", pos = 0;
  for (const m of code.matchAll(rules.pattern)) {
    if (m[0] === "") { rules.pattern.lastIndex++; continue; }
    html += esc(code.slice(pos, m.index)); pos = m.index + m[0].length;
    const hit = rules.classes.find((_, i) => m[i + 1] !== undefined);
    html += hit ? `<span class="${hit}">${esc(m[0])}</span>` : esc(m[0]);
  }
  return html + esc(code.slice(pos));
}
function inline(source) {
  const tokens = /!\[([^\]]*)\]\(([^)]+)\)|\[([^\]]+)\]\(([^)]+)\)|`([^`]+)`|\*\*(.+?)\*\*|__(.+?)__|\*([^*]+)\*|_([^_]+)_|~~(.+?)~~|(?<![\p{L}\p{N}_])#([\p{L}\p{N}_-]+)/gu;
  let html = "", pos = 0;
  for (const m of source.matchAll(tokens)) {
    html += esc(source.slice(pos,m.index)); pos = m.index + m[0].length;
    if (m[2]) html += safeAsset.test(m[2]) ? `<img loading="lazy" data-asset="${esc(m[2])}" alt="${esc(m[1] || "笔记图片")}">` : esc(m[0]);
    else if (m[4]) html += /^(https?:\/\/|mailto:)/i.test(m[4]) ? `<a href="${esc(m[4])}" target="_blank" rel="noreferrer">${esc(m[3])}</a>` : esc(m[3]);
    else if (m[5]) html += `<code>${esc(m[5])}</code>`;
    else if (m[6] || m[7]) html += `<strong>${esc(m[6] || m[7])}</strong>`;
    else if (m[8] || m[9]) html += `<em>${esc(m[8] || m[9])}</em>`;
    else if (m[10]) html += `<del>${esc(m[10])}</del>`;
    else html += `<span class="md-tag">#${esc(m[11])}</span>`;
  }
  return html + esc(source.slice(pos));
}
export function render(source) {
  const lines = source.split(/\r?\n/), body = [], headings = [];
  let fence = null, code = [], lang = "";
  const finish = () => {
    const label = lang || "code";
    body.push(`<div class="code-block"><div class="code-head"><span class="code-lang">${esc(label)}</span><button type="button" class="code-copy" data-act="copy-code">复制</button></div><pre><code class="language-${esc(label)}">${highlight(code.join("\n"), lang)}</code></pre></div>`);
    code = []; fence = null; lang = "";
  };
  for (const [i,line] of lines.entries()) {
    const marker = line.match(/^\s*(`{3,}|~{3,})\s*([\w+#-]*)/);
    if (fence) { if (marker && marker[1][0] === fence[0] && marker[1].length >= fence.length) finish(); else code.push(line); continue; }
    if (marker) { fence = marker[1]; lang = marker[2].toLowerCase(); continue; }
    const heading = line.match(/^(#{1,6})\s+(.*)$/);
    const task = line.match(/^\s*[-*+] \[([ xX])\]\s*(.*)$/);
    if (heading) {
      const level = heading[1].length;
      if (level <= 3) headings.push({level,line:i,text:heading[2]});
      body.push(`<h${level} id="line-${i}">${inline(heading[2])}</h${level}>`);
    } else if (task) {
      const checked = task[1].toLowerCase() === "x";
      body.push(`<button class="md-check ${checked?"done":""}" data-act="check-line" data-line="${i}" role="checkbox" aria-checked="${checked}"><i>${checked?icon("check"):""}</i>${inline(task[2])}</button>`);
    } else if (/^\s*(?:-{3,}|\*{3,}|_{3,})\s*$/.test(line)) body.push("<hr>");
    else if (/^\s*>/.test(line)) body.push("<blockquote>" + inline(line.replace(/^\s*>\s?/,"")) + "</blockquote>");
    else if (/^\s*[-*+] /.test(line)) body.push("<div class='md-li'>• " + inline(line.replace(/^\s*[-*+] /,"")) + "</div>");
    else if (line.trim()) body.push("<p>" + inline(line) + "</p>");
    else body.push('<div class="md-space"></div>');
  }
  if (fence) finish();
  return {html:body.join(""), headings};
}
const urls = new Map();
export async function loadImages(root) {
  const images = root.querySelectorAll("img[data-asset]");
  const active = new Set(Array.from(images,img=>img.dataset.asset));
  for (const [path,url] of urls) if (!active.has(path)) { URL.revokeObjectURL(url); urls.delete(path); }
  for (const img of images) {
    const path = img.dataset.asset;
    if (!urls.has(path)) {
      let blob = await imageFile(path);
      if (!blob) {
        const res = await fetch("/api/v1/notes/" + path);
        if (!res.ok) continue;
        blob = await res.blob();
        await transaction(["images"],"readwrite",({images})=>images.put(blob,path));
      }
      if (!img.isConnected) return;
      if (!urls.has(path)) urls.set(path,URL.createObjectURL(blob));
    }
    img.src = urls.get(path);
  }
}
