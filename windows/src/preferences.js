import {t} from './desktop-locale.js';
import {language} from '../../android/src/main/assets/locale.js';
import {createPicker} from './picker.js';
import {mediaIcon} from '../../android/src/main/assets/media-icons.js';
const get=id=>document.getElementById(id);
const cues={'shelf-step':'切换卡带…','open-card':'打开详情…','close-card':'关闭详情…'};
const sounds=new Map();
let db, lastStep=0;
function soundStore(){
  if(!db)db=new Promise((resolve,reject)=>{
    const open=indexedDB.open('vault-audio',1);
    open.onupgradeneeded=()=>open.result.createObjectStore('sounds');
    open.onsuccess=()=>resolve(open.result);open.onerror=()=>reject(open.error);
  });
  return db;
}
async function soundTransaction(mode,work){
  const database=await soundStore();
  return new Promise((resolve,reject)=>{
    const tx=database.transaction('sounds',mode), request=work(tx.objectStore('sounds'));
    tx.oncomplete=()=>resolve(request.result);tx.onerror=()=>reject(tx.error);
  });
}
function clearSounds(){
  for(const sound of sounds.values()){sound.pause();if(sound.src.startsWith('blob:'))URL.revokeObjectURL(sound.src)}
  sounds.clear();
}
export async function play(cue){
  if(!get('sounds').checked)return;
  if(cue==='shelf-step'){
    if(performance.now()-lastStep<65)return;
    lastStep=performance.now();
  }
  if(!sounds.has(cue)){
    const file=await soundTransaction('readonly',store=>store.get(cue)).catch(()=>null);
    if(!sounds.has(cue))sounds.set(cue,new Audio(file?URL.createObjectURL(file):'./library/sounds/'+cue+'.wav'));
  }
  if(!get('sounds').checked)return;
  for(const audio of sounds.values())audio.pause();
  const sound=sounds.get(cue);sound.currentTime=0;sound.play().catch(()=>{});
}
function settingsNavigation() {
  const dialog = get('settings');
  const panel = dialog.querySelector('.settings-body');
  const sections = [...panel.querySelectorAll(':scope > section:not([hidden])')];
  const nav = get('settingsNav');
  let requested;

  function select(section) {
    for (const button of nav.children) {
      if (button.dataset.section === section.id) button.setAttribute('aria-current', 'location');
      else button.removeAttribute('aria-current');
    }
  }
  function jump(section) {
    requested = section;
    const heading = section.querySelector('h3');
    heading.focus({preventScroll:true});
    heading.scrollIntoView({block:'start'});
    select(section);
  }
  for (const section of sections) {
    const heading = section.querySelector('h3');
    heading.tabIndex = -1;
    const button = document.createElement('button');
    button.type = 'button';
    button.textContent = heading.textContent;
    button.dataset.section = section.id;
    button.onclick = () => jump(section);
    nav.append(button);
  }
  select(sections[0]);
  panel.onscroll = () => {
    const top = panel.getBoundingClientRect().top + 26;
    const atBottom = panel.scrollTop + panel.clientHeight >= panel.scrollHeight - 1;
    if (requested) {
      const rect = requested.getBoundingClientRect();
      if (rect.bottom > top && (rect.top <= top || atBottom)) return;
      requested = null;
    }
    const active = atBottom ? sections.at(-1) : sections.findLast(section => section.getBoundingClientRect().top <= top);
    select(active || sections[0]);
  };
  get('import').prepend(mediaIcon('importFile'));
  get('export').prepend(mediaIcon('exportFile'));
  return jump;
}

export function preferences(){
  const jump=settingsNavigation();
  const names={'zh-Hans':'简体中文','zh-Hant':'繁體中文',en:'English',ja:'日本語',ko:'한국어'};
  const displayNames=new Intl.DisplayNames([language],{type:'language'});
  get('language').textContent=names[language];
  createPicker(get('settingsChoices'))('language',()=>Object.entries(names).map(([value,label])=>({value,label,detail:displayNames.of(value)})),()=>language,value=>{
    localStorage.setItem('vault-language',value);
    sessionStorage.setItem('reopen-settings','1');location.reload();
  });
  if(sessionStorage.getItem('reopen-settings')){sessionStorage.removeItem('reopen-settings');get('settings').showModal();jump(get('settingsLanguage'));get('language').focus({preventScroll:true})}
  const theme=localStorage.getItem('vault-theme')||'system', options={system:'跟随系统',light:'浅色',dark:'深色'};
  function applyTheme(value){
    document.documentElement.dataset.theme=value;
    for(const button of get('appearanceChoices').children)button.setAttribute('aria-pressed',String(button.value===value));
  }
  for(const [value,name] of Object.entries(options)){
    const b=document.createElement('button');b.type='button';b.value=value;
    const preview=document.createElement('span');preview.className='theme-preview';preview.setAttribute('aria-hidden','true');
    b.append(preview,document.createTextNode(t(name)));
    b.onclick=()=>{localStorage.setItem('vault-theme',value);applyTheme(value)};get('appearanceChoices').append(b);
  }
  applyTheme(theme);
  get('sounds').checked=localStorage.getItem('vault-sounds')==='true';
  get('soundChoices').hidden=!get('sounds').checked;
  get('sounds').onchange=e=>{
    get('soundError').hidden=true;get('soundChoices').hidden=!e.target.checked;localStorage.setItem('vault-sounds',e.target.checked);clearSounds();
  };
  const fileInput=get('soundFile');
  const rows=get('cueRows'), error=get('soundError');
  let cue;
  async function refreshFiles(){
    for(const row of rows.children){
      const file=await soundTransaction('readonly',store=>store.get(row.value));
      const label=file ? file.name||t('自选音效') : t('内置音效');
      row.lastElementChild.textContent=label;
      row.lastElementChild.title=label;
    }
  }
  function showSoundError(){
    error.textContent=t('无法使用这个音频文件。');
    error.hidden=false;
  }
  for(const [key,name] of Object.entries(cues)){
    const row=document.createElement('button'), value=document.createElement('small');
    row.type='button';row.value=key;
    row.append(document.createTextNode(t(name).replace(/(?:…|\.{3})$/, '')),value);
    row.onclick=()=>{cue=key;fileInput.click()};
    rows.append(row);
  }
  get('soundChoices').ontoggle=()=>{
    if(get('soundChoices').open)refreshFiles().catch(showSoundError);
  };
  get('restoreCues').onclick=async()=>{
    try{
      await soundTransaction('readwrite',store=>store.clear());
      clearSounds();error.hidden=true;await refreshFiles();
    }catch{showSoundError()}
  };
  fileInput.onchange=async()=>{
    const file=fileInput.files[0];if(!file)return;
    const url=URL.createObjectURL(file), preview=new Audio(url), selected=cue;
    try {
      await new Promise((resolve,reject)=>{preview.onloadeddata=resolve;preview.onerror=reject;preview.load()});
      await soundTransaction('readwrite',store=>store.put(file,selected));
      clearSounds();play(selected);error.hidden=true;await refreshFiles();
    } catch {showSoundError()}
    finally{URL.revokeObjectURL(url);fileInput.value=''}
  };
}
