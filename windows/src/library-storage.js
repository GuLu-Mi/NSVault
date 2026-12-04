// Small libraries retain their original storage. Once artwork is present, use a
// transactional store so covers do not consume Web Storage's string quota.
const key='vault-library-v1';
const marker='indexeddb';
let database;
function open(){
  if(!database)database=new Promise((resolve,reject)=>{
    const request=indexedDB.open('vault-collection',1);
    request.onupgradeneeded=()=>request.result.createObjectStore('library');
    request.onsuccess=()=>resolve(request.result);
    request.onerror=()=>{database=null;reject(request.error)};
  });
  return database;
}
export async function readLibrary(){
  const stored=localStorage.getItem(key);
  if(stored!==marker)return stored===null?null:JSON.parse(stored);
  const db=await open();
  return new Promise((resolve,reject)=>{
    const request=db.transaction('library').objectStore('library').get('records');
    request.onsuccess=()=>Array.isArray(request.result)?resolve(request.result):reject(new Error('Missing collection'));
    request.onerror=()=>reject(request.error);
  });
}
export async function writeLibrary(records){
  if(localStorage.getItem(key)!==marker&&!records.some(r=>r.custom?.cover)){
    localStorage.setItem(key,JSON.stringify(records));
    return;
  }
  const db=await open();
  await new Promise((resolve,reject)=>{
    const tx=db.transaction('library','readwrite');
    tx.objectStore('library').put(records,'records');
    tx.oncomplete=resolve;
    tx.onabort=()=>reject(tx.error);
  });
  localStorage.setItem(key,marker);
}
