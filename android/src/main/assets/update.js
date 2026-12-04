import {t} from './locale.js';
const get=id=>document.getElementById(id);
const button=get('checkUpdate'),note=get('updateNote'),prompt=get('updatePrompt');
const statuses={checking:'正在检测更新…',unpublished:'尚未发布 Android 正式安装包',current:'已是最新版本',checkFailed:'无法检测更新，请检查网络后重试。',downloading:'正在下载安装包…',verifying:'正在验证安装包…',downloadFailed:'下载或验证失败，请重试。',ready:'安装包已就绪'};
let state='idle';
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
