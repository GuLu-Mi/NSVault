import {t} from './desktop-locale.js';
import {language} from '../../android/src/main/assets/locale.js';
import {createPicker} from './picker.js';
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
export function preferences(){
  const names={'zh-Hans':'简体中文','zh-Hant':'繁體中文',en:'English',ja:'日本語',ko:'한국어'};
  get('language').textContent=names[language];
  createPicker(get('settingsChoices'))('language',()=>Object.entries(names).map(([value,label])=>({value,label})),()=>language,value=>{
    localStorage.setItem('vault-language',value);
    sessionStorage.setItem('reopen-settings','1');location.reload();
  });
  if(sessionStorage.getItem('reopen-settings')){sessionStorage.removeItem('reopen-settings');get('settings').showModal()}
  const theme=localStorage.getItem('vault-theme')||'system', options={system:'跟随系统',light:'浅色',dark:'深色'};
  function applyTheme(value){
    document.documentElement.dataset.theme=value;
    for(const button of get('appearanceChoices').children)button.setAttribute('aria-pressed',String(button.value===value));
  }
  for(const [value,name] of Object.entries(options)){
    const b=document.createElement('button');b.value=value;b.textContent=t(name);
    b.onclick=()=>{localStorage.setItem('vault-theme',value);applyTheme(value)};get('appearanceChoices').append(b);
  }
  applyTheme(theme);
  get('sounds').checked=localStorage.getItem('vault-sounds')==='true';
  get('soundChoices').hidden=!get('sounds').checked;
  get('sounds').onchange=e=>{
    get('soundChoices').hidden=!e.target.checked;localStorage.setItem('vault-sounds',e.target.checked);clearSounds();
  };
  const fileInput=get('soundFile');
  let cue;
  for(const [key,name] of Object.entries(cues)){
    const b=document.createElement('button');b.textContent=t(name);b.onclick=()=>{cue=key;fileInput.click()};get('soundChoices').append(b);
  }
  const restore=document.createElement('button');restore.textContent=t('恢复内置音效');
  restore.onclick=async()=>{await soundTransaction('readwrite',store=>store.clear());clearSounds()};
  get('soundChoices').append(restore);
  fileInput.onchange=async()=>{
    const file=fileInput.files[0];if(!file)return;
    const url=URL.createObjectURL(file), preview=new Audio(url), selected=cue;
    try {
      await new Promise((resolve,reject)=>{preview.onloadeddata=resolve;preview.onerror=reject;preview.load()});
      await soundTransaction('readwrite',store=>store.put(file,selected));
      clearSounds();play(selected);
    } catch {alert(t('无法使用这个音频文件。'))}
    finally{URL.revokeObjectURL(url);fileInput.value=''}
  };
}
