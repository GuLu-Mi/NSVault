const storageKey='vault-diagnostics-v1';
const eventNames=new Set(['app.start','app.error','app.resource','app.rejection','shelf.ready','cover.art','timeline.load','detail.model','detail.rotate',
  'library.write','backup.import','backup.export','sync.action','sync.status',
  'album.import','album.preview','video.start','video.buffer','video.error','diagnostics.export']);
const outcomes=new Set(['ok','failed','missing','unsupported','offline','waiting','refused','no-lan','conflict','canceled','started']);
const modes=new Set(['shelf','wish','timeline','settings','inline','fullscreen','image','video','pair','invite','manual','auto','forget','resolve','stream','blob','ios','android','windows','web']);
const phases=new Set(['cover-source','cover-canvas','viewer-script','webgl-init','geometry','texture','context-lost','context-restored','touch','mouse','keyboard','pen','bundled-page','page-init']);
const retention=72*60*60*1000;

function safeEvent(value) {
  if(!eventNames.has(value?.event)||typeof value.time!=='number'||!(value.time>=0&&value.time<=8.64e15))return null;
  const entry={time:value.time,event:value.event};
  if(outcomes.has(value.result))entry.result=value.result;
  if(modes.has(value.mode))entry.mode=value.mode;
  if(phases.has(value.phase))entry.phase=value.phase;
  if(value.generation===1||value.generation===2)entry.generation=value.generation;
  for(const name of ['bytes','count','elapsedMs','mediaCode']){
    const n=value[name];
    if(Number.isFinite(n)&&n>=0)entry[name]=Math.round(n);
  }
  return entry;
}

function storedEntries(){
  try{return JSON.parse(localStorage.getItem(storageKey)||'[]').map(safeEvent).filter(Boolean)}catch{return null}
}
let entries=storedEntries()||[];
function keepRecent(now){
  entries=(storedEntries()||entries).filter(entry=>entry.time>=now-retention);
}
function store(){
  try{localStorage.setItem(storageKey,JSON.stringify(entries))}catch{}
}
const lastEvents=new Map();
export function diagnostic(event,details={}){
  const entry=safeEvent({...details,event,time:Date.now()});
  if(!entry)return;
  const signature=[entry.event,entry.result,entry.mode,entry.phase,entry.generation,entry.mediaCode].join(':');
  const repeat=['app.error','app.resource','app.rejection','sync.status','shelf.ready','cover.art'].includes(event);
  if(repeat&&entry.time-(lastEvents.get(signature)||0)<10000)return;
  if(repeat)lastEvents.set(signature,entry.time);
  // The timeline has its own document and shares this storage with the main window.
  keepRecent(entry.time);
  entries.push(entry);
  store();
}

export function diagnosticsJSON(version){
  diagnostic('diagnostics.export',{result:'started'});
  return JSON.stringify({
    schema:1,app:'NS Vault',version,platform,
    exportedAt:new Date().toISOString(),
    events:entries.map(({time,...entry})=>({time:new Date(time).toISOString(),...entry}))
  },null,2);
}

const platform=window.__TAURI_INTERNALS__?'windows':window.VaultLibrary?.pickMedia?'ios':
  window.VaultLibrary?.streamsAlbum?'android':'web';
if(window===window.top){
  diagnostic('app.start',{mode:platform});
  document.addEventListener('visibilitychange',()=>{
    if(document.visibilityState==='visible'){keepRecent(Date.now());store()}
  });
}
window.addEventListener('error',event=>{
  diagnostic(event.target===window?'app.error':'app.resource',{result:'failed'});
},true);
window.addEventListener('unhandledrejection',()=>diagnostic('app.rejection',{result:'failed'}));
