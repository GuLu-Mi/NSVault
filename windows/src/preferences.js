import {t} from './desktop-locale.js';
import {language} from '../../android/src/main/assets/locale.js';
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
export function preferences(){
  for(const [id,symbol] of Object.entries({export:'exportFile',import:'importFile',exportDiagnostics:'exportFile'})){
    get(id).prepend(mediaIcon(symbol));
    get(id).append(mediaIcon('forward'));
  }
  const names={'zh-Hans':'简体中文','zh-Hant':'繁體中文',en:'English',ja:'日本語',ko:'한국어'};
  const settings=get('settings'),title=get('settingsTitle'),back=get('settingsBack');
  const home=get('settingsHome'),languagePage=get('settingsLanguage'),soundPage=get('settingsSounds');
  const returnToSettings=()=>{
    languagePage.hidden=soundPage.hidden=back.hidden=true;home.hidden=false;
    title.textContent=t('设置');
  };
  function showSettingsPage(page,heading){
    home.hidden=true;page.hidden=back.hidden=false;page.scrollTop=0;
    title.textContent=t(heading);back.focus({preventScroll:true});
  }
  back.append(mediaIcon('back'));
  back.onclick=()=>{
    const origin=languagePage.hidden?get('soundChoices'):get('language');
    returnToSettings();origin.focus({preventScroll:true});
  };
  settings.addEventListener('cancel',event=>{
    if(back.hidden)return;
    event.preventDefault();
    back.click();
  });
  settings.addEventListener('close',returnToSettings);
  get('language').querySelector('small').textContent=names[language];
  for(const [id,symbol] of Object.entries({language:'globe',soundChoices:'waveform'})){
    get(id).prepend(mediaIcon(symbol));get(id).append(mediaIcon('forward'));
  }
  get('language').onclick=()=>showSettingsPage(languagePage,'语言');
  for(const [value,label] of Object.entries(names)){
    const option=document.createElement('button');
    option.type='button';option.textContent=label;option.className='setting-row';
    option.setAttribute('aria-pressed',String(value===language));
    option.onclick=()=>{
      if(value===language){back.click();return}
      localStorage.setItem('vault-language',value);
      sessionStorage.setItem('reopen-settings','1');location.reload();
    };
    get('languageChoices').append(option);
  }
  if(sessionStorage.getItem('reopen-settings')){sessionStorage.removeItem('reopen-settings');get('settings').showModal();const control=get('language');control.scrollIntoView({block:'nearest'});control.focus({preventScroll:true})}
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
    let hasCustomFiles=false;
    for(const row of rows.children){
      const file=await soundTransaction('readonly',store=>store.get(row.value));
      hasCustomFiles||=!!file;
      const label=file ? file.name||t('自选音效') : t('内置音效');
      const filename=row.querySelector('small');
      filename.textContent=label;
      filename.title=label;
    }
    get('restoreCues').disabled=!hasCustomFiles;
  }
  function showSoundError(){
    error.textContent=t('无法使用这个音频文件。');
    error.hidden=false;
  }
  for(const [key,name] of Object.entries(cues)){
    const row=document.createElement('div'), labels=document.createElement('div'), value=document.createElement('small');
    row.value=key;row.className='sound-row';
    const text=t(name).replace(/(?:…|\.{3})$/, '');
    labels.append(document.createTextNode(text),value);
    const preview=document.createElement('button'), choose=document.createElement('button');
    preview.type=choose.type='button';preview.append(mediaIcon('play'));
    preview.setAttribute('aria-label',t('试听')+' · '+text);preview.title=t('试听');
    preview.onclick=()=>play(key);
    choose.textContent=t('选择文件…');choose.setAttribute('aria-label',choose.textContent+' · '+text);
    choose.onclick=()=>{cue=key;fileInput.click()};
    row.append(labels,preview,choose);
    rows.append(row);
  }
  get('soundChoices').onclick=()=>{
    showSettingsPage(soundPage,'自选音效');refreshFiles().catch(showSoundError);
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
