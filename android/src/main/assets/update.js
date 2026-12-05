import {t} from './locale.js';
import {platform} from './platform.js';
const get=id=>document.getElementById(id);
const button=get('checkUpdate'),note=get('updateNote'),prompt=get('updatePrompt');
const statuses={checking:'正在检测更新…',unpublished:'尚未发布 Android 正式安装包',current:'已是最新版本',checkFailed:'无法检测更新，请检查网络后重试。',downloading:'正在下载安装包…',verifying:'正在验证安装包…',downloadFailed:'下载或验证失败，请重试。',ready:'安装包已就绪'};
let state='idle';
if(platform.native){
 const {version,build}=platform.initial;
 get('appVersion').textContent='NS Vault '+version+(build?' ('+build+')':'');
 const releases=document.createElement('button');
 releases.type='button';releases.textContent=t('打开发布页');releases.hidden=true;
 releases.onclick=()=>platform.request('version.releases').catch(()=>{note.textContent=t('无法打开链接。')});
 button.parentElement.append(releases);
 button.onclick=async()=>{
  button.disabled=true;note.textContent=t(statuses.checking);releases.hidden=true;
  try{
   const result=await platform.request('version.check');
   if(result.status==='available'){
    note.textContent=t('发现新版本')+' '+result.version+' · '+t('下载后请沿用原账号重新签名安装。');
    releases.hidden=false;
   }else if(result.status==='unpublished'){
    note.textContent=t('尚无 iOS 正式安装包。测试构件可从 GitHub Actions 下载。');
   }else if(result.status==='current')note.textContent=t(statuses.current);
   else note.textContent=t(statuses.checkFailed);
  }catch{note.textContent=t(statuses.checkFailed)}
  finally{button.disabled=false}
 };
}else{
get('appVersion').textContent='NS Vault '+VaultLibrary.version();
window.updateStatus=json=>{
 const data=JSON.parse(json);state=data.state;
 note.textContent=state==='available'?t('发现新版本')+' '+data.version:t(statuses[state]||'');
 button.textContent=['ready','available','downloadFailed'].includes(state)?t('更新至 %@').replace('%@',data.version):t('检测更新');
 button.disabled=['checking','downloading','verifying'].includes(state);
 if(data.prompt && !prompt.open){
  get('promptVersion').textContent='NS Vault '+data.version;
  prompt.showModal();
 }
};
button.onclick=()=>['ready','available','downloadFailed'].includes(state)?VaultLibrary.installUpdate():VaultLibrary.checkUpdate(false);
get('installUpdate').onclick=()=>{
 prompt.close(); if(!get('options').open)get('settingsBtn').click();button.scrollIntoView({block:'center'});VaultLibrary.installUpdate();
};
VaultLibrary.checkUpdate(true);
}
