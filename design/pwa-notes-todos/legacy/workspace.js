const params = new URLSearchParams(location.search);
const light = params.get('style') === 'B';
const notes = [
  ['苏州河声音散步','外白渡桥边的第一段录音，留下了清晨的水声。','声音采集','今天 09:26',true],
  ['随身录音装备','出门前再听一遍底噪，把备用电池放在侧袋。','器材','昨天',false],
  ['十一月阅读摘记','读到一段关于听觉记忆的描述，先抄在这里。','阅读','11 月 28 日',false],
  ['访谈提纲','从哪一种声音开始，你会意识到自己到家了？','声音采集','11 月 26 日',false]
];
const tasks = [
  {title:'剪出桥下的环境声',project:'声音采集',time:'11:30',priority:'高',estimate:2,notes:'从清晨的素材里选出一段连续的水声，保留桥面上第一辆自行车经过的瞬间。',subs:[['备份原始录音',true],['标记干净的水声片段',false]]},
  {title:'归还便携录音机',project:'收件箱',time:'14:00',priority:'中',estimate:1,notes:'检查存储卡和防风罩，一起放回器材包。',subs:[]},
  {title:'整理本月读书摘录',project:'阅读计划',time:'20:30',priority:'低',estimate:1,notes:'把手写的两段摘录录入笔记。',subs:[]},
  {title:'给录音机充电',project:'声音采集',time:'08:00',priority:'低',estimate:0,notes:'',subs:[],done:true}
];
const states = {
  '已同步':['本机与云端版本一致','最近一次同步为今天 09:41。'],
  '离线待同步':['修改已保存在本机','恢复连接后，将继续上传本机的修改。'],
  '同步中':['正在传输修改','本机草稿已保存，正在等待云端确认。'],
  '同步失败':['暂时无法连接','本机仍保留修改，可以稍后重试。'],
  '版本冲突':['这篇笔记有两个版本','本机和另一台设备都修改了同一篇笔记，请选择要保留的版本。']
};
let screen=params.get('view')==='todos'?'todos':'notes';
let detail=params.has('detail')?params.get('detail')==='1':(light && screen==='notes');
let status=params.get('sync') in states?params.get('sync'):'已同步';
const editedBodies=new Map();
let note=0, task=0, filter='全部', query='', scope='今天', completed=false;
const icons={
 note:'<path d="M5 3h12l3 3v15H5z M14 3v5h6 M8 12h8 M8 16h6"/>',
 tasks:'<rect x="3" y="4" width="18" height="17" rx="4"/><path d="m7 12 3 3 7-7"/>',
 cloud:'<path d="M6 17a5 5 0 0 1-.5-10A7 7 0 0 1 18 7a5 5 0 0 1 0 10"/><path d="m8 15 3 3 5-6"/>',
 offline:'<path d="m3 3 18 18M7 17a5 5 0 0 1-2-9m4-3a7 7 0 0 1 9 2 5 5 0 0 1 3 8"/>',
 plus:'<path d="M12 5v14M5 12h14"/>', search:'<circle cx="10" cy="10" r="6.5"/><path d="m15 15 5 5"/>',
 pin:'<path d="m14 3 7 7-4 1-3 5-3-3-6 6 6-6-3-3 5-3z"/>',
 back:'<path d="m14 5-7 7 7 7"/>', down:'<path d="m6 9 6 6 6-6"/>',
 list:'<path d="M9 6h12M9 12h12M9 18h12M3 6h1M3 12h1M3 18h1"/>',
 clock:'<circle cx="12" cy="12" r="9"/><path d="M12 6v6l4 2"/>',
 check:'<path d="m4 12 5 5L20 6"/>', bell:'<path d="M5 16h14l-2-3V9a5 5 0 0 0-10 0v4z M10 20h4"/>',
 inbox:'<path d="m3 14 4-9h10l4 9v5H3z M3 14h5l2 2h4l2-2h5"/>',
 calendar:'<rect x="3" y="5" width="18" height="16" rx="3"/><path d="M7 3v5m10-5v5M3 10h18"/>',
 flag:'<path d="M5 21V4c4-4 9 4 14 0v10c-5 4-10-4-14 0"/>',
 timer:'<circle cx="12" cy="14" r="7"/><path d="M10 3h4m-2 4V4m0 9 3-2"/>',
 filter:'<path d="M3 6h18M6 12h12M9 18h6"/>', laptop:'<rect x="4" y="4" width="16" height="12" rx="2"/><path d="M2 19h20"/>',
 edit:'<path d="m4 16-1 5 5-1L20 8l-4-4z M13 7l4 4"/>',
 sync:'<path d="M4 9a8 8 0 0 1 14-4l2 3m0-5v5h-5M20 15a8 8 0 0 1-14 4l-2-3m0 5v-5h5"/>'
};
const I = k => '<svg class="i" aria-hidden="true" viewBox="0 0 24 24">'+icons[k]+'</svg>';
const esc=s=>String(s).replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;').replaceAll('"','&quot;');
const btn=(action,label,body,cls='')=>'<button class="'+cls+'" data-act="'+action+'" aria-label="'+esc(label)+'">'+body+'</button>';
const check=x=>'<span class="check '+(x?'checked':'')+'">'+(x?I('check'):'')+'</span>';
const label=(left,right='')=>'<div class="sectionhead"><span>'+left+'</span><span>'+right+'</span></div>';
const tag=s=>'<span class="tag">#'+esc(s)+'</span>';
function nav(){return '<nav aria-label="工作区">'+['notes','todos'].map((s,i)=>btn(s,i?'待办':'笔记',I(i?'tasks':'note')+(i?'待办':'笔记'),s===screen?'on':'')).join('')+'</nav>'}
function visibleNotes(){return notes.map((n,i)=>({n,i})).filter(({n,i})=>(filter==='全部'||filter==='置顶'&&n[4]||filter==='待勾选'&&i===0&&!noteChecks.every(Boolean)||(filter==='#'+n[2]||filter==='#城市散步'&&i===0))&&[...n.slice(0,3),editedBodies.get(i)||'',...(i===0?[bodyText,'现场记录','回去要做','截取桥洞下的水声','记录收音位置']:[])].join(' ').includes(query))}
function rows(){const matches=visibleNotes(), pins=matches.filter(x=>x.n[4]),recent=matches.filter(x=>!x.n[4]);
return (pins.length?label(I('pin')+'置顶',pins.length+' 篇')+pins.map(({n,i})=>btn('note-'+i,n[0],'<img src="creek.jpg" alt=""><div class="pincopy"><div class="pin-title">'+esc(n[0])+'</div><div class="meta">'+tag(n[2])+'<span>'+n[3]+'</span></div></div>','pincard')).join(''):'')+(recent.length?label('最近编辑',recent.length+' 篇')+recent.map(({n,i})=>btn('note-'+i,n[0],'<div class="spread"><strong>'+esc(n[0])+'</strong><span class="small">'+n[3]+'</span></div><p>'+esc(n[1])+'</p>','row')).join(''):'')||'<p class="empty">没有匹配的笔记</p>'}
function library(){return '<aside><div class="spread"><h1>笔记库</h1>'+btn('newnote','新建笔记',I('plus'),'iconbtn create')+'</div><label class="search">'+I('search')+'<input id="search" placeholder="搜索笔记标题或正文" aria-label="搜索笔记" value="'+esc(query)+'"></label><div class="filters">'+['全部','置顶','待勾选'].map(x=>btn('filter-'+x,x,x,'filter '+(filter===x?'on':''))).join('')+btn('filters','标签筛选',I('filter'),'iconbtn')+'</div><div id="noterows">'+rows()+'</div></aside>'}
const bodyText='从外白渡桥往西走。桥面上先传来自行车的铃声，等红灯的人群散去以后，才听见水拍在桥墩上的声音。';
let noteChecks=[true,false];
function source(){
 if(editedBodies.has(note))return editedBodies.get(note);
 if(note!==0)return notes[note][1];
 return '#声音采集 #城市散步\n\n![苏州河，清晨的第一处收音点。](creek.jpg)\n\n## 现场记录\n'+bodyText+'\n\n## 回去要做\n'+['记录收音位置','截取桥洞下的水声'].map((v,i)=>'- ['+(noteChecks[i]?'x':' ')+'] '+v).join('\n');
}
function formatted(text){return text.split('\n').map(line=>{
 if(line.startsWith('![苏州河')&&line.endsWith('(creek.jpg)'))return '<figure class="photo"><img src="creek.jpg" alt="苏州河与钢桁架桥"></figure>';
 if(/^#{1,3} /.test(line))return '<h3>'+esc(line.replace(/^#{1,3} /,''))+'</h3>';
 if(/^- \[[ x]\] /.test(line))return '<div class="checkline">'+check(line[3]==='x')+esc(line.slice(6))+'</div>';
 return line?'<p>'+esc(line)+'</p>':'';
 }).join('')}
function article(){const n=notes[note];return '<article><div class="doc"><div class="doc-top">'+btn('library','笔记库',I('back')+'笔记库','back')+'<div>'+btn('editnote','编辑 Markdown',I('edit')+'编辑','mode')+btn('outline','笔记大纲',I('list')+'大纲','mode')+'</div>'+'</div><h1 class="article-title">'+esc(n[0])+'</h1><div class="byline">'+I('clock')+n[3]+' 编辑</div><div class="tags">'+btn('filter-#'+n[2],n[2],tag(n[2]))+(note===0?btn('filter-#城市散步','城市散步','# 城市散步'):'')+'</div>'+(editedBodies.has(note)?'<div class="docbody">'+formatted(source())+'</div>':note===0?'<figure class="photo"><img src="creek.jpg" alt="清晨的苏州河与钢桁架桥"><figcaption>苏州河，清晨的第一处收音点。</figcaption></figure><div class="docbody"><h3 id="record">现场记录</h3><p>'+bodyText+'</p><h3 id="after">回去要做</h3>'+['记录收音位置','截取桥洞下的水声'].map((x,i)=>btn('notecheck-'+i,x,check(noteChecks[i])+x,'checkline')).join('')+'</div>':'<p class="docbody">'+esc(n[1])+'</p>')+'<div class="tools">'+I('note')+' Markdown <span>'+(note===0?'1 张图片':'纯文本')+'</span></div></div></article>'}
const scopes=['收件箱','今天','已计划','全部','声音采集','阅读计划'];
const scopeIcon=(i)=>i<4?I(['inbox','calendar','clock','tasks'][i]):'<i class="dot '+(i===5?'other':'')+'"></i>';
function scopeBtn(x,i){return btn('scope-'+x,x,scopeIcon(i)+x,'navrow '+(scope===x?'on':''))}
function taskrail(){return '<aside><h2>待办</h2>'+label('智能视图')+scopes.slice(0,4).map(scopeBtn).join('')+label('项目')+scopes.slice(4).map((x,i)=>scopeBtn(x,i+4)).join('')+'</aside>'}
function matches(t){return scope==='全部'||(scope==='今天'||scope==='已计划')&&!!t.time||scope===t.project}
function taskRow(t,i){let p='<span class="'+(t.priority==='高'?'urgent':'')+'">'+I('flag')+' '+t.priority+'优先级</span>';
return '<div class="task '+(i===task?'active':'')+'">'+btn('tick-'+i,t.done?'重新打开':'标记完成',check(t.done),'tick')+btn('task-'+i,t.title,(light&&t.time?'<div class="slot">'+t.time+'</div>':'')+'<strong>'+esc(t.title)+'</strong><div class="meta">'+(!light&&t.time?'<span>'+I('bell')+' '+t.time+'</span>':'')+p+'<span>'+esc(t.project)+'</span></div>'+(t.subs.length?'<div class="sub">'+t.subs.filter(x=>x[1]).length+' / '+t.subs.length+' 子任务</div>':''),'taskopen')+'</div>'}
function tasklist(){const open=tasks.filter(t=>matches(t)&&!t.done),done=tasks.filter(t=>matches(t)&&t.done);return '<section class="tasklist"><div class="spread"><span class="subtitle">待办清单</span>'+btn('scopes','选择视图或项目',I('filter')+'视图','mode scope')+'</div><div class="day"><div class="cal"><small>十一月</small><b>30</b></div><div><div class="daybig">'+scope+'</div><div class="small">星期一 · '+open.length+' 项待办</div></div></div>'+(!light&&open.find(t=>t.time)?'<div class="next"><span>'+I('bell')+' 下一项提醒</span><b>'+open.find(t=>t.time).time+'</b></div>':'')+label(light?'按提醒时间':'未完成',open.length+' 项')+tasks.map((t,i)=>matches(t)&&!t.done?taskRow(t,i):'').join('')+(done.length?btn('completed','展开或收起已完成',I('down')+' 已完成（'+done.length+'）','back'):'')+(completed?tasks.map((t,i)=>matches(t)&&t.done?taskRow(t,i):'').join(''):'')+btn('newtask','添加待办',I('plus')+'添加待办','compose')+'</section>'}
function inspector(){const t=tasks[task];return '<section class="inspector"><div class="spread"><span class="subtitle">任务详情</span>'+btn('tasklist','返回清单',I('back')+'清单','back mobile-only')+'</div><h2>'+esc(t.title)+'</h2><div class="meta"><i class="dot"></i>'+esc(t.project)+'</div>'+[['flag','优先级',t.priority],['bell','提醒',t.time?'今天 '+t.time:'无'],['timer','预计番茄',t.estimate+' 个']].map(x=>'<div class="field"><span>'+I(x[0])+x[1]+'</span><b>'+x[2]+'</b></div>').join('')+label('备注')+'<p>'+esc(t.notes||'暂无备注')+'</p>'+label('子任务',t.subs.filter(x=>x[1]).length+' / '+t.subs.length)+t.subs.map(([x,on],i)=>btn('sub-'+i,x,check(on)+esc(x),'checkline')).join('')+'</section>'}
function render(){document.body.className=light?'light':'dark';document.body.dataset.detail=detail?'1':'0';document.getElementById('app').innerHTML='<header><div class="brand"><i class="logo"><svg aria-hidden="true" viewBox="0 0 24 24"><path d="M18.82 9.18A2 2 0 0 0 17 8h-1.81l1.33-3.26a2 2 0 0 0-.19-1.84 2.06 2.06 0 0 0-1.71-.9h-4.34a2 2 0 0 0-1.91 1.27l-3.23 8a2 2 0 0 0 .2 1.83 2.06 2.06 0 0 0 1.71.9h2.76L8 20.74a1 1 0 0 0 .5 1.15A1.1 1.1 0 0 0 9 22a1 1 0 0 0 .76-.35l8.8-10.37a2 2 0 0 0 .26-2.1"/></svg></i>Tinycast</div>'+nav()+btn('sync','查看同步状态',I(status==='已同步'?'cloud':status==='离线待同步'?'offline':'sync')+status,'sync')+'</header><main class="'+screen+'">'+(screen==='notes'?library()+article():taskrail()+tasklist()+inspector())+'</main><div class="phonebar">'+nav()+'</div>'}
const sheet=document.getElementById('sheet');
function modal(title,body){sheet.innerHTML='<h2>'+title+'</h2>'+body+btn('close','关闭','关闭');if(!sheet.open)sheet.showModal()}
function act(a){
 if(a==='close'){sheet.close();return}
 if(a==='editnote'){modal('编辑 Markdown','<label class="small" for="source">'+esc(notes[note][0])+'</label><textarea id="source">'+esc(source())+'</textarea>'+btn('savenote','保存草稿','保存草稿'));return}
 if(a==='savenote'){editedBodies.set(note,document.getElementById('source').value);notes[note][3]='刚刚';sheet.close();render();return}
 if(a==='sync'){modal('同步状态','<p>原型演示 · '+status+'</p><h3>'+states[status][0]+'</h3><p>'+states[status][1]+'</p>'+(status==='同步失败'?btn('state-同步中','重试同步',I('sync')+'重试同步'):status==='版本冲突'?btn('state-已同步','保留本机草稿','保留本机草稿')+btn('state-已同步','采用云端版本','采用云端版本'):'')+'<div class="sectionhead">预览其他状态</div>'+Object.keys(states).filter(s=>s!==status).map(s=>btn('state-'+s,'预览'+s,s)).join(''));return}
 if(a.startsWith('state-')){status=a.slice(6);render();act('sync');return}
 if(a==='scopes'||a==='filters'||a==='outline'){modal(a==='scopes'?'视图与项目':a==='filters'?'按标签筛选':'笔记大纲',a==='scopes'?scopes.map(scopeBtn).join(''):a==='filters'?[...new Set(notes.map(n=>n[2]))].map(s=>btn('filter-#'+s,s,'# '+esc(s))).join(''):note===0?['现场记录','回去要做'].map((x,i)=>btn('jump-'+i,x,x)).join(''):'<p>这篇笔记没有小标题。</p>');return}
 if(a==='newnote'||a==='newtask'){modal(a==='newnote'?'新建笔记':'添加待办','<p>输入标题即可预览新条目。</p><input id="draft" aria-label="标题" placeholder="标题">'+btn('save-'+a,'添加','添加'));return}
 if(a.startsWith('save-')){const title=document.getElementById('draft').value.trim();if(!title)return;if(a==='save-newnote'){notes.push([title,'','未分类','刚刚',false]);note=notes.length-1;filter='全部';query=''}else{tasks.push({title,project:scopes.indexOf(scope)>=4?scope:'收件箱',priority:'无',time:'',estimate:0,notes:'',subs:[]});task=tasks.length-1;scope=tasks[task].project}detail=true}
 if(sheet.open)sheet.close();
 if(a.startsWith('jump-')){document.getElementById(a.endsWith('0')?'record':'after')?.scrollIntoView();return}
 if(a==='notes'||a==='todos'){screen=a;detail=light&&screen==='notes'}
 if(a.startsWith('note-')){note=Number(a.slice(5));detail=true}
 if(a.startsWith('task-')){task=Number(a.slice(5));detail=true}
 if(a==='library'||a==='tasklist')detail=false;
 if(a.startsWith('scope-')){scope=a.slice(6);detail=false;const i=tasks.findIndex(t=>matches(t)&&!t.done);if(i>=0)task=i}
 if(a.startsWith('filter-')){filter=a.slice(7);detail=false}
 if(a.startsWith('notecheck-')){const i=Number(a.slice(10));noteChecks[i]=!noteChecks[i]}
 if(a.startsWith('tick-')){const t=tasks[Number(a.slice(5))];t.done=!t.done;if(t.done)t.subs.forEach(s=>s[1]=true)}
 if(a.startsWith('sub-')){const t=tasks[task],s=t.subs[Number(a.slice(4))];s[1]=!s[1];if(!s[1])t.done=false}
 if(a==='completed')completed=!completed;
 render();if(a==='library'&&innerWidth>720)document.getElementById('search')?.focus()
}
document.addEventListener('click',e=>{const button=e.target.closest('[data-act]');if(button)act(button.dataset.act)});
document.addEventListener('input',e=>{if(e.target.id==='search'){query=e.target.value;document.getElementById('noterows').innerHTML=rows()}});
render();
