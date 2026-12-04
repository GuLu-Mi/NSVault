// Android replies on one callback shared by settings and album operations.
let queue=Promise.resolve(), pending;
export const hasSync=()=>!!(window.VaultSync||window.__TAURI_INTERNALS__);
window.vaultSyncReply=raw=>{const finish=pending;pending=null;finish?.(raw)};
export function syncCall(command){
  const task=queue.then(async()=>{
    const payload=JSON.stringify(command);
    if(!window.VaultSync)return JSON.parse(await window.__TAURI_INTERNALS__.invoke('local_sync',{payload}));
    return JSON.parse(await new Promise((resolve,reject)=>{
      pending=resolve;
      try{window.VaultSync.request(payload)}catch(err){pending=null;reject(err)}
    }));
  });
  queue=task.catch(()=>{});return task;
}
export async function albumCall(media){
  const result=await syncCall({Op:'album',Media:media});
  if(result.error||!result.Media)throw Error(result.error||'album');
  return result.Media;
}
