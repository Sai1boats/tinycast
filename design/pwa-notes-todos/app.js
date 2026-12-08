/* Tinycast Pocket — interactive prototype.
   One document, two directions, four device sizes. Query params drive every state. */

const q = new URLSearchParams(location.search);
const isB = q.get('style') === 'B';
const STYLE = isB ? 's-b' : 's-a';
const WIDTH = Math.min(innerWidth, document.documentElement.clientWidth || innerWidth);
const isPhone = WIDTH < 720;
let os = q.get('os') || (isPhone ? 'ios' : 'ipados');
let view = q.get('view') === 'todos' ? 'todos' : 'notes';
let detail = q.get('detail') === '1';
let sync = q.get('sync') || 'synced';
let sheet = q.get('sheet') || '';
let noteId = Number(q.get('note') ?? 0);
let taskId = Number(q.get('task') ?? 2);
let filter = q.get('filter') || '全部';
let scope = q.get('scope') || '今天';
let query = '';
let showDone = false;
let noteChecks = [true, false, false, false];

const ICONS = {
  bolt: '<path d="M18.83 9.18A2 2 0 0 0 17 8h-1.81l1.33-3.26a2 2 0 0 0-.19-1.84A2.06 2.06 0 0 0 14.62 2h-4.34a2 2 0 0 0-1.91 1.27L5.14 11.3a2 2 0 0 0 .2 1.83A2.06 2.06 0 0 0 7.05 14h2.76L8 20.74a1 1 0 0 0 .5 1.15A1.1 1.1 0 0 0 9 22a1 1 0 0 0 .76-.35l8.8-10.37a2 2 0 0 0 .27-2.1Z"/>',
  cloud: '<path d="M7 18a5 5 0 0 1-.7-9.95A6.5 6.5 0 0 1 18.7 9.4 4.3 4.3 0 0 1 18 18Z"/>',
  cloudcheck: '<path d="M7 18a5 5 0 0 1-.7-9.95A6.5 6.5 0 0 1 18.7 9.4 4.3 4.3 0 0 1 18 18Z"/><path d="m9 14 2 2 4-4"/>',
  cloudoff: '<path d="M7 18a5 5 0 0 1-.7-9.95A6.5 6.5 0 0 1 18.7 9.4 4.3 4.3 0 0 1 18 18Z"/><path d="m4 4 16 16"/>',
  sync: '<path d="M4 10a8 8 0 0 1 13.5-4.6L20 8"/><path d="M20 4v4h-4"/><path d="M20 14a8 8 0 0 1-13.5 4.6L4 16"/><path d="M4 20v-4h4"/>',
  search: '<circle cx="10.5" cy="10.5" r="6.5"/><path d="m15.4 15.4 4.6 4.6"/>',
  plus: '<path d="M12 5v14M5 12h14"/>',
  filter: '<path d="M4 6h16M7 12h10M10 18h4"/>',
  pin: '<path d="m14 3 7 7-4 1-3 5-3-3-6 6 6-6-3-3 5-3z"/>',
  chevronLeft: '<path d="m14.5 5-7 7 7 7"/>',
  chevronDown: '<path d="m6 9.5 6 6 6-6"/>',
  list: '<path d="M9 6h12M9 12h12M9 18h12M3.5 6h.01M3.5 12h.01M3.5 18h.01"/>',
  clock: '<circle cx="12" cy="12" r="8.5"/><path d="M12 7v5.2l3.2 1.9"/>',
  bell: '<path d="M5.5 16.5h13l-1.7-2.8V9.5a4.8 4.8 0 0 0-9.6 0v4.2z"/><path d="M10 20h4"/>',
  flag: '<path d="M5.5 21V4.5c4.2-3.6 9.3 3.6 13.5 0v9.3c-4.2 3.6-9.3-3.6-13.5 0"/>',
  timer: '<circle cx="12" cy="13.5" r="7"/><path d="M9.5 3h5M12 6.5V3.2"/><path d="m13.5 11.5 2.5-2"/>',
  check: '<path d="m4.5 12.5 4.7 4.7L19.5 6.5"/>',
  more: '<circle cx="5" cy="12" r="1"/><circle cx="12" cy="12" r="1"/><circle cx="19" cy="12" r="1"/>',
  edit: '<path d="m4 16.5-.8 4.3 4.3-.8L20 7.5 16.5 4z"/><path d="m13.5 7 3.5 3.5"/>',
  image: '<rect x="3.5" y="4.5" width="17" height="15" rx="2"/><circle cx="9" cy="10" r="1.6"/><path d="m4 17 5-5 4.5 4.5 2.5-2.5 4 4"/>',
  note: '<path d="M5.5 3.5h9l4.5 4.5v12.5h-13.5z"/><path d="M14.5 3.5v4.5H19"/><path d="M8.5 12h7M8.5 15.5h5"/>',
  tasks: '<rect x="3.5" y="3.5" width="17" height="17" rx="4"/><path d="m7.5 12 3 3 6-6"/>',
  laptop: '<rect x="4" y="4.5" width="16" height="11" rx="1.6"/><path d="M2.5 19h19"/>',
  tablet: '<rect x="5" y="3" width="14" height="18" rx="2.4"/><path d="M11 18.2h2"/>',
  phone: '<rect x="7" y="2.5" width="10" height="19" rx="2.4"/><path d="M10.5 18.4h3"/>',
  x: '<path d="m6 6 12 12M18 6 6 18"/>',
  share: '<path d="M12 3v11"/><path d="m8 6.5 4-3.5 4 3.5"/><path d="M5 12v7.5h14V12"/>',
  inbox: '<path d="m3.5 14 3.8-9h9.4l3.8 9v5h-17z"/><path d="M3.5 14h4.7l1.8 2h4l1.8-2h4.7"/>',
  calendar: '<rect x="3.5" y="4.5" width="17" height="16" rx="3"/><path d="M8 2.5v4M16 2.5v4M3.5 9.5h17"/>',
  folder: '<path d="M3.5 6.5h6l2 2.5h9v10h-17z"/>',
  focus: '<circle cx="12" cy="12" r="8.5"/><circle cx="12" cy="12" r="3"/><path d="M12 1.5v3M12 19.5v3M1.5 12h3M19.5 12h3"/>',
  arrow: '<path d="M5 12h13"/><path d="m13 6.5 5.5 5.5-5.5 5.5"/>'
};
const icon = (name, cls = '') => `<svg class="i ${cls}" aria-hidden="true" viewBox="0 0 24 24">${ICONS[name] || ''}</svg>`;
const bolt = `<svg aria-hidden="true" viewBox="0 0 24 24">${ICONS.bolt}</svg>`;
const esc = (s = '') => String(s).replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');

const NOTES = [
  { id: 0, title: '苏州河声音散步', preview: '外白渡桥边的第一段录音，留下了清晨的水声。', tags: ['声音采集', '城市散步'], when: '今天 09:26', pinned: true, words: 386, images: 1, tasks: 4, doneTasks: 1 },
  { id: 1, title: '随身录音装备', preview: '出门前再听一遍底噪，把备用电池放在侧袋。', tags: ['器材'], when: '昨天', pinned: false, words: 142, images: 0, tasks: 3, doneTasks: 2 },
  { id: 2, title: '十一月阅读摘记', preview: '读到一段关于听觉记忆的描述，先抄在这里。', tags: ['阅读'], when: '11 月 28 日', pinned: false, words: 268, images: 0, tasks: 0, doneTasks: 0 },
  { id: 3, title: '访谈提纲', preview: '从哪一种声音开始，你会意识到自己到家了？', tags: ['访谈计划'], when: '11 月 26 日', pinned: false, words: 312, images: 0, tasks: 5, doneTasks: 3 },
  { id: 4, title: '桥洞回声备忘', preview: '低桥洞和高的桥洞，回声的尾巴不一样长。', tags: ['声音采集'], when: '11 月 24 日', pinned: false, words: 96, images: 0, tasks: 1, doneTasks: 0 },
  { id: 5, title: '周末器材清单', preview: '防风毛套、备用卡、两节五号电池。', tags: ['器材'], when: '11 月 21 日', pinned: false, words: 74, images: 0, tasks: 4, doneTasks: 4 }
];

const TASKS = [
  { id: 0, title: '给录音机充电', time: '08:00', project: '声音采集', prio: '低', done: true, estimate: 0, subs: [] },
  { id: 1, title: '备份昨天的素材', time: '09:40', project: '声音采集', prio: '中', done: true, estimate: 1, subs: [] },
  { id: 2, title: '剪出桥下的环境声', time: '11:30', project: '声音采集', prio: '高', done: false, estimate: 2, notes: '从清晨的素材里选出一段连续的水声，保留桥面上第一辆自行车经过的瞬间。', subs: [['备份原始录音', true], ['标记干净的水声片段', false]] },
  { id: 3, title: '归还便携录音机', time: '14:00', project: '收件箱', prio: '中', done: false, estimate: 1, notes: '检查存储卡和防风罩，一起放回器材包。', subs: [] },
  { id: 4, title: '给访谈对象发确认消息', time: '16:30', project: '访谈计划', prio: '中', done: false, estimate: 1, notes: '确认周六上午十点，在桥西侧的咖啡馆碰面。', subs: [] },
  { id: 5, title: '整理本月读书摘录', time: '20:30', project: '阅读计划', prio: '低', done: false, estimate: 1, notes: '把手写的两段摘录录入笔记。', subs: [] }
];
const PROJECTS = [
  ['声音采集', 'var(--accent)'],
  ['访谈计划', '#8fc7b0'],
  ['阅读计划', '#e0b87a']
];
const SCOPES = ['收件箱', '今天', '已计划', '全部'];

const SYNC_TEXT = {
  synced: { label: '已同步', title: '全部已同步', body: '今天 09:41 · 3 台设备', badge: 'cloudcheck', tone: '' },
  offline: { label: '离线 · 3 处', title: '当前离线', body: '3 处修改已保存在本机，联网后自动上传。', badge: 'cloudoff', tone: 'warn' },
  syncing: { label: '同步中', title: '正在同步', body: '本机草稿已保存，正在等待云端确认。', badge: 'sync', tone: '' },
  error: { label: '同步失败', title: '暂时无法连接', body: '修改仍保存在本机，可以稍后重试。', badge: 'cloudoff', tone: 'bad' },
  conflict: { label: '1 处冲突', title: '一篇笔记需要处理', body: '本机和另一台设备都修改了《苏州河声音散步》。', badge: 'cloud', tone: 'bad' }
};
const RIBBONS = {
  offline: ['离线 · 3 处修改待同步', '查看', 'sync'],
  error: ['无法连接云端 · 修改已保存在本机', '重试', 'sync'],
  conflict: ['《苏州河声音散步》有两个版本', '处理', 'conflict']
};

/* ————— chrome ————— */
function statusIcons() {
  if (os === 'android') {
    return `<svg viewBox="0 0 20 12"><path d="M0 9h3v3H0zM5 6.5h3V12H5zM10 3.5h3V12h-3zM15 0h3v12h-3z" opacity=".92"/></svg>
      <svg viewBox="0 0 20 14"><path d="M10 12.6 7.2 9.4a4.2 4.2 0 0 1 5.6 0z"/><path d="M4.6 6.6a8 8 0 0 1 10.8 0l-1.6 1.8a5.6 5.6 0 0 0-7.6 0z" opacity=".9"/></svg>
      <svg viewBox="0 0 24 12"><rect x="1" y="1.5" width="17" height="9" rx="2.4" fill="none" stroke="currentColor" stroke-width="1.3"/><rect x="3" y="3.5" width="11" height="5" rx="1"/><path d="M20 4.5v3" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"/></svg>`;
  }
  return `<svg viewBox="0 0 18 12"><rect x="0" y="8" width="3" height="4" rx="1"/><rect x="5" y="6" width="3" height="6" rx="1"/><rect x="10" y="3.5" width="3" height="8.5" rx="1"/><rect x="15" y="1" width="3" height="11" rx="1"/></svg>
    <svg viewBox="0 0 17 13"><path d="M8.5 12 5.7 8.9a4.1 4.1 0 0 1 5.6 0z"/><path d="M3.2 6.2a7.8 7.8 0 0 1 10.6 0l-1.5 1.7a5.5 5.5 0 0 0-7.6 0z" opacity=".94"/><path d="M.7 3.5a11.5 11.5 0 0 1 15.6 0l-1.5 1.7a9.2 9.2 0 0 0-12.6 0z" opacity=".86"/></svg>
    <svg viewBox="0 0 26 12"><rect x="0.7" y="1.4" width="21" height="9.2" rx="2.8" fill="none" stroke="currentColor" stroke-width="1.2" opacity=".55"/><rect x="2.3" y="3" width="17" height="6" rx="1.6"/><path d="M23.4 4.4v3.2" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" opacity=".55"/></svg>`;
}
function statusbar() {
  return `<div class="statusbar"><span class="clock">9:41</span>${os === 'ios' ? '<span class="island"></span>' : ''}<span class="statusicons">${statusIcons()}</span></div>`;
}
function syncMeta() { return SYNC_TEXT[sync] || SYNC_TEXT.synced; }
function syncLabel() {
  if (isB && sync === 'synced') return '3 台设备 · 已同步';
  return syncMeta().label;
}
function syncTone() {
  return sync === 'offline' ? 'warn' : (sync === 'error' || sync === 'conflict') ? 'bad' : sync === 'syncing' ? 'busy' : '';
}
function appbar() {
  const nav = isPhone ? '' : `<nav class="topnav" aria-label="主导航">
    <button class="${view === 'notes' ? 'on' : ''}" data-act="view" data-value="notes">笔记</button>
    <button class="${view === 'todos' ? 'on' : ''}" data-act="view" data-value="todos">待办</button>
  </nav>`;
  return `<header class="appbar">
    <div class="brand"><span class="mark">${bolt}</span><span class="name">Tinycast</span></div>
    ${nav}
    <button class="syncpill ${syncTone()}" data-act="sheet" data-value="sync" aria-label="同步状态：${esc(syncLabel())}">
      ${icon(syncMeta().badge)}<span>${esc(syncLabel())}</span>
    </button>
  </header>`;
}
function ribbon() {
  const r = RIBBONS[sync];
  if (!r) return '';
  const bad = sync === 'error' || sync === 'conflict';
  return `<div class="ribbon ${bad ? 'bad' : ''}">${icon(sync === 'conflict' ? 'cloud' : 'cloudoff')}<span>${esc(r[0])}</span><button data-act="sheet" data-value="${r[2]}">${r[1]}</button></div>`;
}
function homebar() { return os === 'ipados' ? '' : '<div class="homebar"></div>'; }

/* ————— notes ————— */
function visibleNotes() {
  const tagFilter = filter.startsWith('#') ? filter.slice(1) : '';
  return NOTES.filter(n => {
    const okFilter = filter === '全部' || (filter === '置顶' && n.pinned) || (filter === '待勾选' && n.tasks > n.doneTasks) || (tagFilter && n.tags.includes(tagFilter));
    const okQuery = !query || (n.title + n.preview + n.tags.join(' ')).includes(query);
    return okFilter && okQuery;
  });
}
function featureA(n) {
  return `<a href="#" class="feature-card" data-act="note" data-value="${n.id}">
    <img src="creek.jpg" alt="苏州河清晨的桥与河面">
    <div class="feature-body">
      <span class="pinbadge">${icon('pin')}置顶</span>
      <h2>${esc(n.title)}</h2>
      <p>${esc(n.preview)}</p>
      <div class="metarow"><span class="tag">#${esc(n.tags[0])}</span><span class="meta">${esc(n.when)}</span></div>
    </div>
  </a>`;
}
function noteRowA(n) {
  return `<li><a href="#" class="note-row" data-act="note" data-value="${n.id}">
    <span class="main">
      <h3>${esc(n.title)}</h3>
      <p>${esc(n.preview)}</p>
      <span class="rowfoot"><span class="tag">#${esc(n.tags[0])}</span><span class="meta">${n.tasks ? `${n.doneTasks}/${n.tasks} 待办` : `${n.words} 字`}</span></span>
    </span>
    <time>${esc(n.when)}</time>
  </a></li>`;
}
function listLabel(pin) {
  if (filter.startsWith('#')) return `标签 ${filter}`;
  if (filter !== '全部') return filter;
  return pin ? '最近编辑' : '全部笔记';
}
function notesBodyA() {
  const list = visibleNotes();
  const pin = list.find(n => n.pinned);
  const rest = list.filter(n => n !== pin);
  return `${pin ? featureA(pin) : ''}
    <div class="section-label"><span>${listLabel(pin)}</span><span>${rest.length} 篇</span></div>
    ${rest.length ? `<ul class="note-list">${rest.map(noteRowA).join('')}</ul>` : `<p class="empty">没有匹配的笔记</p>`}`;
}
function featureB(n) {
  return `<article class="feature"><a href="#" data-act="note" data-value="${n.id}">
    <figure class="figure"><img src="creek.jpg" alt="苏州河清晨的桥与河面"><figcaption>苏州河，清晨的第一处收音点。</figcaption></figure>
    <span class="pinmark">${icon('pin')}置顶</span>
    <h2>${esc(n.title)}</h2>
    <p class="dek">${esc(n.preview)}</p>
    <div class="metaline">#${esc(n.tags[0])} · #${esc(n.tags[1])} · ${esc(n.when)}</div>
  </a></article>`;
}
function noteRowB(n) {
  return `<a href="#" class="index-row" data-act="note" data-value="${n.id}">
    <span>
      <h3>${esc(n.title)}</h3>
      <p>${esc(n.preview)}</p>
      <span class="rowfoot"><span class="tag">#${esc(n.tags[0])}</span>${n.tasks ? `<span class="meta">${n.doneTasks}/${n.tasks} 待办</span>` : ''}</span>
    </span>
    <time>${esc(n.when)}</time>
  </a>`;
}
function notesBodyB() {
  const list = visibleNotes();
  const pin = list.find(n => n.pinned);
  const rest = list.filter(n => n !== pin);
  return `${pin ? featureB(pin) : ''}
    <div class="index">
      <div class="section-label"><span>${listLabel(pin)}</span><span>${rest.length} 篇</span></div>
      ${rest.length ? rest.map(noteRowB).join('') : `<p class="empty">没有匹配的笔记</p>`}
    </div>`;
}
function chips() {
  const items = ['全部', '置顶', '待勾选'];
  if (filter.startsWith('#')) items.push(filter);
  return `<div class="chips">${items.map(x => `<button class="chip ${filter === x ? 'on' : ''}" data-act="filter" data-value="${x}">${x}</button>`).join('')}
    <button class="chip ghost" data-act="sheet" data-value="filters" aria-label="按标签筛选">${icon('filter')}</button></div>`;
}
function notesLibrary() {
  if (isB) {
    return `<section class="pane library">
      <div class="folio-head"><p class="kicker">十一月三十日 · 星期一</p><h1>笔记</h1><p class="sub">12 篇 · 3 个标签 · 上次同步 09:41</p>
        <button class="folio-new" data-act="sheet" data-value="compose" aria-label="新建笔记">${icon('edit')}</button></div>
      <label class="search">${icon('search')}<input id="search" placeholder="搜索标题或正文" value="${esc(query)}" aria-label="搜索笔记"></label>
      ${chips()}
      <div id="notes-body">${notesBodyB()}</div>
    </section>`;
  }
  return `<section class="pane library">
    <div class="screen-head">
      <div><h1>笔记</h1><p class="sub">12 篇 · 3 个标签</p></div>
      <button class="iconbtn accent" data-act="sheet" data-value="compose" aria-label="新建笔记">${icon('plus')}</button>
    </div>
    <label class="search">${icon('search')}<input id="search" placeholder="搜索标题或正文" value="${esc(query)}" aria-label="搜索笔记"></label>
    ${chips()}
    <div id="notes-body">${notesBodyA()}</div>
  </section>`;
}
function prose(n) {
  if (n.id !== 0) {
    return `<h2>${esc(n.tags[0])}</h2><p>${esc(n.preview)}</p><p>这是一篇示例笔记。原型里保留了 Markdown 渲染、待办勾选、标签与置顶这些真实功能，内容只用于演示排版。</p>`;
  }
  return `<h2>现场记录</h2>
    <p>从外白渡桥往西走。桥面上先传来自行车的铃声，等红灯的人群散去以后，才听见水拍在桥墩上的声音。</p>
    <p>风从河面翻上来，带着一点潮湿的铁锈味。我把录音机放在栏杆内侧，让防风罩避开正对桥洞的风。桥下偶尔有驳船经过，引擎声从水面反弹回来，比在岸上听起来更近。</p>
    <p>九点过后，晨练的人渐渐多了。有人在桥头压腿，收音机里放着评弹，声音和河水混在一起，反倒成了这一段录音里最城市的部分。</p>
    <blockquote>城市的声音不是背景，它有自己的潮汐。</blockquote>
    <h2>回去要做</h2>
    ${['记录收音位置', '截取桥洞下的水声', '给这段录音写三行描述', '补录雨后的屋檐声'].map((x, i) => `<button class="taskline ${noteChecks[i] ? 'done' : ''}" data-act="check-note" data-value="${i}"><span class="check">${noteChecks[i] ? icon('check') : ''}</span><span>${esc(x)}</span></button>`).join('')}`;
}
function notesDoc() {
  const n = NOTES[noteId] || NOTES[0];
  const tools = isB
    ? `<button class="textbtn outline-btn" data-act="sheet" data-value="outline">目录</button><button class="textbtn">编辑</button>`
    : `<button class="textbtn outline-btn" data-act="sheet" data-value="outline">${icon('list')}大纲</button><button class="textbtn solid">编辑</button>`;
  return `<section class="pane doc-pane">
    <div class="docbar">
      <a href="#" class="back" data-act="back">${icon('chevronLeft')}笔记库</a>
      <span class="crumb">笔记库 <i>/</i> ${esc(n.title)}</span>
      <div class="tools">${tools}</div>
    </div>
    <article class="doc-content">
      <header class="doc-head">
        <h1>${esc(n.title)}</h1>
        <div class="byline">${icon('clock')}<span>${esc(n.when)} · ${n.words} 字</span><span class="ok">· 已同步</span></div>
        <div class="doc-tags">${n.tags.map(t => `<button class="tag" data-act="filter" data-value="#${esc(t)}">#${esc(t)}</button>`).join('')}</div>
      </header>
      ${n.id === 0 ? `<figure class="cover"><img src="creek.jpg" alt="苏州河与钢桁架桥"><figcaption>苏州河，清晨的第一处收音点。</figcaption></figure>` : ''}
      <div class="prose">${prose(n)}</div>
      <footer class="docfoot">${icon('note')}<span>Markdown</span><span>${n.images} 张图片 · ${n.words} 字 · ${n.tasks ? `${n.doneTasks}/${n.tasks} 待办` : '无待办'}</span></footer>
    </article>
  </section>`;
}
function notesOutline() {
  const n = NOTES[noteId] || NOTES[0];
  return `<aside class="pane outline">
    <h2>本文大纲</h2>
    <a href="#">现场记录</a>
    <a href="#">回去要做</a>
    <div class="facts"><div><span>字数</span><b>${n.words}</b></div><div><span>图片</span><b>${n.images}</b></div><div><span>待办</span><b>${n.doneTasks} / ${n.tasks}</b></div><div><span>上次同步</span><b>09:41</b></div></div>
  </aside>`;
}

/* ————— todos ————— */
function inScope(t) {
  if (scope === '全部') return true;
  if (scope === '今天' || scope === '已计划') return !!t.time;
  if (scope === '收件箱') return t.project === '收件箱';
  return t.project === scope;
}
function nextTask() { return TASKS.find(t => !t.done && inScope(t)); }
function taskRowA(t) {
  const doneSubs = t.subs.filter(s => s[1]).length;
  return `<li class="task">
    <button class="tick" data-act="toggle-task" data-value="${t.id}" aria-label="${t.done ? '重新打开' : '标记完成'}：${esc(t.title)}"><span class="ring ${t.done ? 'done' : ''}">${t.done ? icon('check') : ''}</span></button>
    <button class="body" data-act="task" data-value="${t.id}">
      <span class="topt"><strong>${esc(t.title)}</strong><time>${esc(t.time)}</time></span>
      <span class="meta2">
        <span class="flag ${t.prio === '高' ? 'high' : ''}">${icon('flag')}${t.prio}优先级</span>
        <span class="proj"><i class="projdot"></i>${esc(t.project)}</span>
        ${t.subs.length ? `<span class="subs">${icon('tasks')}${doneSubs}/${t.subs.length} 子任务</span>` : ''}
      </span>
      ${t.subs.length ? `<span class="bar"><i style="width:${Math.round(doneSubs / t.subs.length * 100)}%"></i></span>` : ''}
    </button>
  </li>`;
}
function taskRowB(t) {
  return `<div class="tl ${t.done ? 'done' : ''} ${t.prio === '高' && !t.done ? 'high' : ''}">
    <time>${esc(t.time)}</time>
    <div class="body">
      <button class="sq" data-act="toggle-task" data-value="${t.id}" aria-label="${t.done ? '重新打开' : '标记完成'}：${esc(t.title)}">${t.done ? icon('check') : ''}</button>
      <a href="#" class="tlmain" data-act="task" data-value="${t.id}">
        <h3>${esc(t.title)}</h3>
        <p>${esc(t.project)}${t.prio === '高' ? ' · 高优先级' : ''}${t.subs.length ? ` · ${t.subs.filter(s => s[1]).length}/${t.subs.length} 子任务` : ''}${t.done ? ' · 已完成' : ''}</p>
      </a>
    </div>
  </div>`;
}
function todosList() {
  const open = TASKS.filter(t => !t.done && inScope(t));
  const done = TASKS.filter(t => t.done && inScope(t));
  const next = nextTask();
  if (isB) {
    const all = TASKS.filter(inScope);
    return `<section class="pane list-pane">
      <header class="dayhead">
        <p class="kicker">星期一 · ${esc(scope)}</p>
        <h1>十一月三十</h1>
        <p class="sub">${open.length} 件待办 · ${next ? `下一项 ${next.time}` : '今天已经清空'}</p>
      </header>
      ${next ? `<div class="nextline"><span>下一项</span><b>${next.time}</b><span>${esc(next.title)}</span></div>` : ''}
      <div class="timeline">${all.map(taskRowB).join('')}</div>
      <button class="composer" data-act="sheet" data-value="compose">${icon('plus')}添加待办</button>
    </section>`;
  }
  return `<section class="pane list-pane">
    <div class="screen-head">
      <div><h1>待办</h1><p class="sub">${open.length} 项未完成 · ${esc(scope)}</p></div>
      <button class="iconbtn" data-act="sheet" data-value="view" aria-label="选择视图或项目">${icon('filter')}</button>
    </div>
    <div class="daycard">
      <div class="cal"><small>十一月</small><b>30</b></div>
      <div><h1>${esc(scope)}</h1><p class="sub">星期一 · ${open.length} 项待办</p></div>
    </div>
    ${next ? `<div class="nextup"><span class="nb"><span>${icon('bell')}下一项提醒</span><strong>${esc(next.title)}</strong></span><b>${next.time}</b></div>` : ''}
    <div class="section-label"><span>未完成</span><span>${open.length} 项</span></div>
    <ul class="tasks">${open.map(taskRowA).join('')}</ul>
    ${done.length ? `<button class="done-toggle" data-act="toggle-done">${icon('chevronDown')}${showDone ? '收起已完成' : `已完成（${done.length}）`}</button>` : ''}
    ${showDone ? `<ul class="tasks">${done.map(taskRowA).join('')}</ul>` : ''}
    <button class="composer" data-act="sheet" data-value="compose">${icon('plus')}添加待办</button>
  </section>`;
}
function inspector() {
  const t = TASKS[taskId] || TASKS[2];
  const subDone = t.subs.filter(s => s[1]).length;
  return `<section class="pane inspector">
    <div class="backrow"><a href="#" class="back" data-act="back">${icon('chevronLeft')}待办</a><button class="iconbtn" aria-label="更多">${icon('more')}</button></div>
    <p class="kicker">${isB ? '任务' : '任务详情'}</p>
    <h1>${esc(t.title)}</h1>
    <div class="projline"><i class="projdot"></i>${esc(t.project)}</div>
    <div class="fields">
      <div class="field"><span class="k">${icon('flag')}优先级</span><b class="${t.prio === '高' ? 'high' : ''}">${t.prio}</b></div>
      <div class="field"><span class="k">${icon('bell')}提醒</span><b>${t.done ? '已完成' : `今天 ${t.time}`}</b></div>
      <div class="field"><span class="k">${icon('timer')}预计番茄</span><b>${t.estimate} 个</b></div>
    </div>
    <div class="subhead">备注</div>
    <p class="notes">${esc(t.notes || '暂无备注')}</p>
    <div class="subhead"><span>子任务</span><span>${subDone} / ${t.subs.length}</span></div>
    ${t.subs.map(([x, on], i) => `<button class="taskline ${on ? 'done' : ''}" data-act="toggle-sub" data-value="${i}"><span class="check">${on ? icon('check') : ''}</span><span>${esc(x)}</span></button>`).join('')}
    <button class="focusbtn">${icon('focus')}开始专注 · 25:00</button>
  </section>`;
}
function todosRail() {
  return `<aside class="pane rail">
    <h2>智能视图</h2>
    ${SCOPES.map((s, i) => `<button class="railrow ${scope === s ? 'on' : ''}" data-act="scope" data-value="${s}">${icon(['inbox', 'calendar', 'clock', 'tasks'][i])}${s}</button>`).join('')}
    <h2>项目</h2>
    ${PROJECTS.map(([p, c]) => `<button class="railrow ${scope === p ? 'on' : ''}" data-act="scope" data-value="${p}"><i class="projdot" style="background:${c}"></i>${p}</button>`).join('')}
  </aside>`;
}

/* ————— bottom bars ————— */
function tabbar() {
  if (isB) {
    return `<nav class="tabbar" aria-label="工作区">
      <button class="tab ${view === 'notes' ? 'on' : ''}" data-act="view" data-value="notes">${icon('note')}笔记</button>
      <button class="tab ${view === 'todos' ? 'on' : ''}" data-act="view" data-value="todos">${icon('tasks')}待办</button>
      <button class="capture" data-act="sheet" data-value="compose" aria-label="新建">${icon('edit')}</button>
    </nav>`;
  }
  return `<nav class="tabbar" aria-label="工作区">
    <button class="tab ${view === 'notes' ? 'on' : ''}" data-act="view" data-value="notes">${icon('note')}笔记</button>
    <button class="capture" data-act="sheet" data-value="compose" aria-label="新建">${icon('plus')}</button>
    <button class="tab ${view === 'todos' ? 'on' : ''}" data-act="view" data-value="todos">${icon('tasks')}待办</button>
  </nav>`;
}
function dock() {
  return `<div class="dockbar"><div class="dock">
    <button aria-label="加粗">B</button><button aria-label="斜体">I</button>
    <button aria-label="行内代码">&lt;/&gt;</button><span class="sep"></span>
    <button aria-label="待办清单">${icon('tasks')}</button><button aria-label="插入图片">${icon('image')}</button>
    <button aria-label="更多格式">${icon('more')}</button>
  </div></div>`;
}
function pageFoot(left, right) {
  return `<div class="pagefoot"><span class="meta">${left}</span><button class="textbtn">${right}</button></div>`;
}
function actionBar() {
  return `<div class="actionbar"><button class="focusbtn">${icon('focus')}开始专注 · 25:00</button><button class="iconbtn" aria-label="更多">${icon('more')}</button></div>`;
}
function bottom() {
  if (!isPhone) return '';
  if (detail) {
    if (view === 'notes') return isB ? pageFoot(`Markdown · ${(NOTES[noteId] || NOTES[0]).words} 字 · 已保存 09:41`, '编辑') : dock();
    const t = TASKS[taskId] || TASKS[2];
    return isB ? pageFoot(`${t.time} · 已同步`, '标记完成') : actionBar();
  }
  return tabbar();
}

/* ————— sheets ————— */
function sheetHead(title) {
  return `<div class="sheet-head"><h2>${title}</h2><button class="closebtn" data-act="close" aria-label="关闭">${icon('x')}</button></div>`;
}
function syncSheet() {
  const m = syncMeta();
  const offline = sync === 'offline' || sync === 'error';
  const devices = [
    ['phone', os === 'android' ? '这台 Pixel' : '这台 iPhone', '刚刚', true],
    ['laptop', 'MacBook Pro', sync === 'synced' ? '2 分钟前' : '昨天 22:10', sync === 'synced'],
    ['tablet', 'iPad', '昨天 22:10', sync === 'synced']
  ];
  return `${sheetHead('同步账本')}
    <div class="herostat"><span class="badge ${m.tone}">${icon(m.badge)}</span><div><h3>${esc(m.title)}</h3><p>${esc(m.body)}</p></div></div>
    <div class="listlabel"><span>设备</span><span>3 台</span></div>
    ${devices.map(([ic, name, when, ok]) => `<div class="device"><span class="dicon">${icon(ic)}</span><span class="dmain"><b>${name}</b><span>${when}</span></span>${ok ? `<span class="ok">${icon('check')}一致</span>` : `<span class="ok" style="color:var(--faint)">未同步</span>`}</div>`).join('')}
    ${offline ? `<div class="listlabel"><span>等待上传</span><span>3 处</span></div>
      <div class="queue"><span class="qkind">笔记</span><span class="qmain">苏州河声音散步 · 补录雨后的屋檐声</span><time>09:38</time></div>
      <div class="queue"><span class="qkind">待办</span><span class="qmain">剪出桥下的环境声 · 勾选子任务</span><time>09:37</time></div>
      <div class="queue"><span class="qkind">待办</span><span class="qmain">新建：归还便携录音机</span><time>09:35</time></div>` : ''}
    <p class="sheetnote">离线修改先写在本机，恢复网络后按顺序上传。同步按笔记与待办各自记录的版本号比对，不覆盖另一端更新的内容。</p>
    <div class="btnrow"><button class="btn primary">${offline ? '重新连接' : '立即同步'}</button><button class="btn ghost">同步设置</button></div>`;
}
function conflictSheet() {
  return `${sheetHead('两个版本')}
    <p class="sheetnote" style="margin-top:2px">《苏州河声音散步》在本机和另一台设备上都被修改。请选择要保留的版本。</p>
    <div class="versions">
      <div class="version sel"><div class="vhead"><b>本机</b><span>09:38</span></div><p>……把录音机放在栏杆内侧，让防风罩避开正对桥洞的风。补录雨后的屋檐声。</p><div class="vmeta">412 字 · 3 处修改</div></div>
      <div class="version"><div class="vhead"><span>云端</span><span>09:31</span></div><p>……桥下偶尔有驳船经过，引擎声从水面反弹回来，比在岸上听起来更近。</p><div class="vmeta">386 字 · 1 处修改</div></div>
    </div>
    <div class="btnrow"><button class="btn primary">保留本机版本</button><button class="btn ghost">采用云端版本</button></div>
    <p class="sheetnote">选择后会覆盖另一份修改。同步前不会再自动合并这篇笔记。</p>`;
}
function installSheet() {
  return `${sheetHead('添加到主屏幕')}
    <div class="appicon">${bolt}</div>
    <p class="sheetnote" style="margin-top:0;font-size:13px;color:var(--muted)">像 App 一样打开，离线也能记录，联网后自动同步。</p>
    <ol class="installsteps">
      <li><span class="num">1</span><div>点 Safari 底部的 <b>分享</b> 按钮 ${icon('share')}</div></li>
      <li><span class="num">2</span><div>向上滑，选择 <b>添加到主屏幕</b></div></li>
      <li><span class="num">3</span><div>点 <b>添加</b>，以后从主屏幕直接打开</div></li>
    </ol>
    <p class="sheetnote">安卓：Chrome 右上角菜单 → 安装应用。</p>
    <div class="btnrow"><button class="btn primary">知道了</button></div>`;
}
function outlineSheet() {
  return `${sheetHead('笔记目录')}
    <a href="#" class="sheetrow">现场记录</a><a href="#" class="sheetrow">回去要做</a>
    <div class="btnrow"><button class="btn ghost" data-act="close">关闭</button></div>`;
}
function filtersSheet() {
  const tags = ['声音采集', '城市散步', '器材', '阅读', '访谈计划'];
  return `${sheetHead('按标签筛选')}
    <div class="taglist">${tags.map(t => `<button class="chip ${filter === '#' + t ? 'on' : ''}" data-act="filter" data-value="#${t}">#${t}</button>`).join('')}</div>
    <div class="btnrow"><button class="btn ghost" data-act="filter" data-value="全部">清除筛选</button></div>`;
}
function viewSheet() {
  return `${sheetHead('视图与项目')}
    <div class="listlabel"><span>智能视图</span><span></span></div>
    ${SCOPES.map(s => `<button class="sheetrow ${scope === s ? 'on' : ''}" data-act="scope" data-value="${s}">${s}</button>`).join('')}
    <div class="listlabel"><span>项目</span><span></span></div>
    ${PROJECTS.map(([p]) => `<button class="sheetrow ${scope === p ? 'on' : ''}" data-act="scope" data-value="${p}"><i class="projdot"></i>${p}</button>`).join('')}`;
}
function composeSheet() {
  return `${sheetHead('新建')}
    <div class="segmented"><button class="on">笔记</button><button>待办</button></div>
    <input class="sheetinput" placeholder="标题" aria-label="标题">
    <textarea class="sheetinput" rows="3" placeholder="写点什么，或者只留一个标题。" aria-label="正文"></textarea>
    <div class="btnrow"><button class="btn primary">保存到本机</button></div>
    <p class="sheetnote">先保存在本机，恢复网络后自动同步。</p>`;
}
function sheetMarkup() {
  if (!sheet) return '';
  let inner = '';
  if (sheet === 'sync') inner = syncSheet();
  else if (sheet === 'conflict') inner = conflictSheet();
  else if (sheet === 'install') inner = installSheet();
  else if (sheet === 'outline') inner = outlineSheet();
  else if (sheet === 'filters') inner = filtersSheet();
  else if (sheet === 'view') inner = viewSheet();
  else if (sheet === 'compose') inner = composeSheet();
  if (!inner) return '';
  return `<div class="scrim" data-act="close"></div><section class="sheet" role="dialog" aria-modal="true"><div class="grabber"></div>${inner}</section>`;
}

/* ————— compose + render ————— */
function shell() {
  if (view === 'notes') return `${notesLibrary()}${notesDoc()}${isPhone ? '' : notesOutline()}`;
  return `${todosRail()}${todosList()}${inspector()}`;
}
function render() {
  document.body.className = `${STYLE} os-${os}`;
  document.body.dataset.view = view;
  document.body.dataset.detail = detail ? '1' : '0';
  document.getElementById('app').innerHTML = `${statusbar()}${appbar()}${ribbon()}<div class="shell">${shell()}</div>${bottom()}${homebar()}${sheetMarkup()}`;
  const input = document.getElementById('search');
  if (input && query) input.value = query;
}

document.addEventListener('click', e => {
  const el = e.target.closest('[data-act]');
  if (!el) return;
  e.preventDefault();
  const act = el.dataset.act;
  const val = el.dataset.value;
  if (act === 'view') { view = val; detail = false; sheet = ''; }
  else if (act === 'note') { noteId = Number(val); view = 'notes'; detail = true; sheet = ''; }
  else if (act === 'task') { taskId = Number(val); view = 'todos'; detail = true; sheet = ''; }
  else if (act === 'back') { detail = false; sheet = ''; }
  else if (act === 'sheet') { sheet = val; }
  else if (act === 'close') { sheet = ''; }
  else if (act === 'filter') { filter = val; sheet = ''; detail = false; }
  else if (act === 'scope') { scope = val; detail = false; sheet = ''; }
  else if (act === 'toggle-done') { showDone = !showDone; }
  else if (act === 'toggle-task') {
    const t = TASKS[Number(val)];
    t.done = !t.done;
    if (t.done) t.subs.forEach(s => { s[1] = true; });
  }
  else if (act === 'toggle-sub') {
    const t = TASKS[taskId]; const i = Number(val);
    t.subs[i][1] = !t.subs[i][1];
    if (!t.subs[i][1]) t.done = false;
  }
  else if (act === 'check-note') {
    const i = Number(val);
    noteChecks[i] = !noteChecks[i];
    el.classList.toggle('done', noteChecks[i]);
    el.querySelector('.check').innerHTML = noteChecks[i] ? icon('check') : '';
    return;
  }
  render();
});

document.addEventListener('input', e => {
  if (e.target.id !== 'search') return;
  query = e.target.value;
  const body = document.getElementById('notes-body');
  if (body) body.innerHTML = isB ? notesBodyB() : notesBodyA();
});

render();
