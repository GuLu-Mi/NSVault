import {albumPlayer} from './album-player.js';
import {albumCall,hasSync} from './sync-bridge.js';
import {mediaIcon} from './media-icons.js';
// Keep full-size captures out of the collection and out of thumbnail queries.
let database;
const sessions = new WeakMap();
function openAlbum() {
  if (!database) database = new Promise((resolve,reject) => {
    const request = indexedDB.open('nsvault-game-albums',1);
    request.onupgradeneeded = () => {
      request.result.createObjectStore('items',{keyPath:'id'}).createIndex('game','game');
      request.result.createObjectStore('originals');
    };
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => {database=null;reject(request.error)};
  });
  return database;
}
async function transaction(stores,mode,work) {
  const db=await openAlbum();
  return new Promise((resolve,reject)=>{
    const tx=db.transaction(stores,mode), request=work(tx);
    tx.oncomplete=()=>resolve(request?.result);
    tx.onabort=()=>reject(tx.error || Error('album'));
  });
}
const digest=async data=>Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',data)),v=>v.toString(16).padStart(2,'0')).join('');
const gameKey=game=>digest(new TextEncoder().encode(game));
const block=256*1024;
function encodeChunk(blob){
  return new Promise((resolve,reject)=>{
    const reader=new FileReader();reader.onload=()=>resolve(reader.result.split(',')[1]);reader.onerror=()=>reject(reader.error);reader.readAsDataURL(blob);
  });
}
async function importFile(game,file,name,date){
  const token=await gameKey(crypto.randomUUID()),meta={Game:await gameKey(game),Name:name,Size:file.size,Mime:file.type,Date:date};
  try{
    for(let pos=0;pos<file.size;pos+=block){
      const data=await encodeChunk(file.slice(pos,pos+block));
      const ack=await albumCall({Op:'stage',Token:token,Offset:pos,Data:data});
      if(ack.Offset!==Math.min(file.size,pos+block))throw Error('offset');
    }
    return (await albumCall({Op:'finish',Token:token,Item:meta})).Item;
  }catch(error){await albumCall({Op:'cancel',Token:token}).catch(()=>{});throw error}
}
const getOriginal=id=>transaction(['originals'],'readonly',tx=>tx.objectStore('originals').get(id));
const removeLegacy=id=>transaction(['items','originals'],'readwrite',tx=>{tx.objectStore('originals').delete(id);return tx.objectStore('items').delete(id)});
const cacheThumb=(id,thumb)=>transaction(['originals'],'readwrite',tx=>tx.objectStore('originals').put(thumb,'thumb:'+id));
let migration;
function migrateAlbums(){
  if(!migration)migration=(async()=>{
    const items=await transaction(['items'],'readonly',tx=>tx.objectStore('items').getAll());
    for(const item of items){
      const original=await getOriginal(item.id);if(!original)throw Error('missing original');
      const stored=await importFile(item.game,original,item.name,item.date);
      if(item.thumb)await cacheThumb(stored.Hash,item.thumb);
      await removeLegacy(item.id);
    }
  })().catch(error=>{migration=null;throw error});
  return migration;
}
const imports=new Set();
export async function finishAlbumImports(){
  if(!hasSync())return;
  await migrateAlbums();
  await Promise.all([...imports]);
}
if(hasSync())migrateAlbums().catch(()=>{});
async function loadOriginal(item,current=()=>true){
  if(!item.native)return getOriginal(item.id);
  const parts=[];
  // Large previews use a disk-backed Blob when the web view provides private file storage.
  const root=item.native.Size>8*1024*1024 && typeof FileSystemFileHandle!=='undefined' && FileSystemFileHandle.prototype.createWritable && await navigator.storage?.getDirectory?.().catch(()=>null);
  const name='album-preview-'+crypto.randomUUID();
  const handle=root&&await root.getFileHandle(name,{create:true});
  const writer=handle&&await handle.createWritable();
  try{
    for(let pos=0;pos<item.native.Size;){
      if(!current())throw Error('closed');
      const r=await albumCall({Op:'read',Item:item.native,Offset:pos});
      const data=Uint8Array.from(atob(r.Data),c=>c.charCodeAt(0));
      if(!data.length||r.Offset!==pos+data.length)throw Error('offset');
      if(writer)await writer.write(data);else parts.push(data);pos=r.Offset;
    }
    if(writer){
      await writer.close();
      const file=await handle.getFile();return {blob:file.slice(0,file.size,item.native.Mime),dispose:()=>root.removeEntry(name).catch(()=>{})};
    }
    return new Blob(parts,{type:item.native.Mime});
  }catch(error){if(writer)await writer.abort().catch(()=>{});if(root)await root.removeEntry(name).catch(()=>{});throw error}
}

async function thumbnail(file,video) {
  const url=URL.createObjectURL(file), media=document.createElement(video?'video':'img');
  try {
    await new Promise((resolve,reject)=>{
      const timer=setTimeout(()=>reject(Error('media')),12000);
      const finish=fn=>()=>{clearTimeout(timer);fn()};
      media[video?'onloadeddata':'onload']=finish(resolve);media.onerror=finish(reject);
      if(video){media.muted=true;media.preload='auto'}
      media.src=url;
    });
    const w=media.videoWidth||media.naturalWidth, h=media.videoHeight||media.naturalHeight;
    const ratio=Math.min(1,256/Math.max(w,h)), canvas=document.createElement('canvas');
    canvas.width=Math.max(1,Math.round(w*ratio));canvas.height=Math.max(1,Math.round(h*ratio));
    canvas.getContext('2d').drawImage(media,0,0,canvas.width,canvas.height);
    return await new Promise(resolve=>canvas.toBlob(resolve,'image/jpeg',0.85));
  } finally {media.removeAttribute('src');if(video)media.load();URL.revokeObjectURL(url)}
}
export function closeAlbum(host) {
  const view=sessions.get(host);
  if(view){view.close();sessions.delete(host)}
}
export function dismissAlbumLayer() {
  const viewer = document.querySelector('.album-preview[open]');
  if (!viewer) return false;
  const confirmation = viewer.querySelector('.album-confirm[open]');
  const menu = viewer.querySelector('details[open]');
  if (confirmation) confirmation.close();
  else if (menu) {
    menu.open = false;
    menu.querySelector('summary').focus();
  } else viewer.close();
  return true;
}

export function showAlbum(host,game,t,onPreviewChange = () => {}) {
  closeAlbum(host);
  const node=(tag,text)=>{const n=document.createElement(tag);if(text)n.textContent=text;return n};
  const header=node('div'),heading=node('h3',t('游戏相册')),add=node('button'),files=node('input'),grid=node('div'),status=node('small');
  const empty=node('button'),copy=node('span',t('添加截图或视频'));
  header.className='album-header';empty.className='album-empty';add.className='album-add';
  copy.append(node('small',t('可多选')));empty.append(mediaIcon('album'),copy);
  add.append(mediaIcon('add'),node('span',t('添加截图或视频')));
  files.type='file';files.multiple=true;files.accept='image/*,video/*';files.hidden=true;
  for(const b of [add,empty]){b.type='button';b.hidden=true;b.onclick=()=>files.click()}
  grid.className='album-feed';status.setAttribute('role','status');header.append(heading,add);
  host.replaceChildren(header,empty,files,grid,status);
  let active=true, revision=0,lastContent;
  const posts=new Set();
  function clearPosts(){for(const dispose of posts)dispose();posts.clear()}
  function dayPost(day,items){
    const post=node('article');post.className='album-post';post.append(node('time',day));
    for(const item of items)post.append(mediaRow(item));
    return post;
  }
  function mediaRow(item){
    const row=node('div'),frame=node('div'),name=node('button',item.name);
    row.className='album-media-row';frame.className='album-stage';name.className='album-filename';
    name.type='button';name.onclick=()=>open(item).catch(showError);
    row.append(frame,name);
    let version=0,visible=false,disposeFile;
    function release(){
      version++;const video=frame.querySelector('video');
      if(video){video.pause();video.removeAttribute('src');video.load()}
      frame.replaceChildren();disposeFile?.();disposeFile=null;
    }
    function display(){
      release();
      const seq=version;
      if(!visible)return;
      const cover=node('button');cover.type='button';cover.className='post-cover';
      cover.setAttribute('aria-label',item.video?t('播放视频')+' · '+item.name:item.name);
      const img=node('img');img.alt='';if(item.thumb){const u=URL.createObjectURL(item.thumb);img.src=u;disposeFile=()=>URL.revokeObjectURL(u)}
      cover.append(img);frame.append(cover);
      const current=()=>active && version===seq;
      async function original(){
        const file=await loadOriginal(item,current);
        if(!current()){file.dispose?.();return}
        const url=URL.createObjectURL(file.blob||file),prior=disposeFile;
        disposeFile=()=>{URL.revokeObjectURL(url);file.dispose?.();prior?.()};return url;
      }
      if(item.video){
        cover.append(mediaIcon('play'));
        cover.onclick=async()=>{
          cover.disabled=true;
          try{
            const src=await original();if(!src)return;
            const video=node('video');video.setAttribute('aria-label',item.name);
            if(img.getAttribute('src'))video.poster=img.src;
            const expand=()=>{
              const resume=!video.paused;video.pause();open(item,video.currentTime,resume).catch(showError);
            };
            frame.replaceChildren(albumPlayer(video,t,expand));video.src=src;await video.play().catch(()=>{});
          }catch{if(current()){cover.disabled=false;showError()}}
        };
      }else{
        cover.onclick=()=>open(item).catch(showError);
        original().then(src=>{if(src&&current())img.src=src}).catch(()=>{if(current())showError()});
      }
    }
    const observer=new IntersectionObserver(entries=>{
      const on=entries[entries.length-1].isIntersecting;if(visible!==on){visible=on;display()}
    },{rootMargin:'160px'});
    display();observer.observe(frame);posts.add(()=>{observer.disconnect();release()});return row;
  }
  const showError=()=>{if(active)status.textContent=t('相册读写失败')};
  let preview,opening=false;
  const refresh=()=>{if(active)list().catch(()=>{status.textContent=t('相册读写失败')})};
  document.addEventListener('vault-album-changed',refresh);
  sessions.set(host,{close(){document.removeEventListener('vault-album-changed',refresh);active=false;clearPosts();preview?.close();host.replaceChildren()}});
  async function open(item,position=0,play=false){
    if(preview?.open || opening)return;
    opening=true;
    for(const video of host.querySelectorAll('video'))video.pause();
    let result;
    try { result=await loadOriginal(item) } finally { opening=false }
    const file=result?.blob||result;
    if(!active||!file){result?.dispose?.();return}
    const dialog=node('dialog'), media=node(item.video?'video':'img'), close=node('button'), remove=node('button');
    const url=URL.createObjectURL(file);media.src=url;media.alt=item.name;
    let posterURL;
    if(item.video){
      media.preload='auto';
      if(item.thumb){posterURL=URL.createObjectURL(item.thumb);media.poster=posterURL}
      media.addEventListener('loadedmetadata',()=>{
        if(position>0)media.currentTime=Math.min(position,media.duration||position);
        if(play)media.play().catch(()=>{});
      },{once:true});
      if(!item.thumb)media.addEventListener('loadeddata',async()=>{
        const thumb=await thumbnail(file,true).catch(()=>null);
        if(!thumb || !dialog.open)return;
        posterURL=URL.createObjectURL(thumb);media.poster=posterURL;
        if(item.native)await cacheThumb(item.id,thumb)
      },{once:true});
    }
    dialog.className='album-preview';dialog.id='albumViewer';dialog.setAttribute('aria-label',item.name);
    const toolbar=node('div'),title=node('strong',item.name),stage=node('div');
    toolbar.className='album-viewer-bar';title.title=item.name;
    close.type='button';close.className='album-return';close.append(mediaIcon('back'),node('span',t('返回')));
    const more=node('details'),trigger=node('summary');
    more.className='album-more';trigger.append(mediaIcon('more'));
    trigger.setAttribute('aria-label',t('更多操作'));trigger.title=t('更多操作');
    remove.type='button';remove.append(mediaIcon('trash'),node('span',t('移除')));
    more.append(trigger,remove);
    toolbar.append(close,title,more);
    dialog.addEventListener('pointerdown',event=>{
      if(more.open && !more.contains(event.target))more.open=false;
    });
    dialog.addEventListener('cancel',event=>{
      if(event.target===dialog && more.open){event.preventDefault();dismissAlbumLayer()}
    });
    stage.className='album-viewer-stage';stage.append(item.video?albumPlayer(media,t):media);

    const confirmation=node('dialog'),prompt=node('h3',t('从相册移除这项素材？'));
    const cancel=node('button',t('取消')),yes=node('button',t('移除')),actions=node('div'),error=node('small');
    confirmation.className='album-confirm';confirmation.id='albumRemoveConfirm';confirmation.setAttribute('aria-label',prompt.textContent);
    actions.className='album-confirm-actions';actions.append(cancel,yes);
    error.setAttribute('role','alert');confirmation.append(prompt,node('p',item.name),error,actions);
    close.onclick=()=>dialog.close();
    remove.onclick=()=>{more.open=false;if(item.video)media.pause();confirmation.showModal();cancel.focus()};
    confirmation.onclose=()=>{if(dialog.open)trigger.focus()};
    cancel.onclick=()=>confirmation.close();
    yes.onclick=async()=>{
      yes.disabled=true;
      try {
        await (item.native?albumCall({Op:'remove',Item:item.native}):removeLegacy(item.id));
        confirmation.close();dialog.close();await list();
      }catch{error.textContent=t('相册读写失败');yes.disabled=false}
    };
    dialog.onclose=()=>{
      if(confirmation.open)confirmation.close();
      onPreviewChange(false);
      media.removeAttribute('poster');if(posterURL)URL.revokeObjectURL(posterURL);
      media.removeAttribute('src');if(item.video)media.load();URL.revokeObjectURL(url);result?.dispose?.();dialog.remove();preview=null;
    };
    preview=dialog;dialog.append(toolbar,stage,confirmation);document.body.append(dialog);dialog.showModal();onPreviewChange(true);close.focus({preventScroll:true});
  }
  async function list(){
    const seq=++revision;
    let items;
    if(hasSync()){
      await migrateAlbums();
      const reply=await albumCall({Op:'list',Game:await gameKey(game)});
      items=await Promise.all((reply.Items||[]).map(async native=>({native,id:native.Hash,name:native.Name,date:native.Date,video:native.Mime.startsWith('video/'),thumb:await getOriginal('thumb:'+native.Hash)})));
    }else items=await transaction(['items'],'readonly',tx=>tx.objectStore('items').index('game').getAll(game));
    if(!active||seq!==revision)return;
    items.sort((a,b)=>b.date-a.date || (a.id<b.id?-1:a.id>b.id?1:0));
    const signature=JSON.stringify(items.map(i=>[i.id,i.date,i.name]));
    if(signature===lastContent)return;lastContent=signature;
    clearPosts();grid.replaceChildren();
    empty.hidden=items.length>0;add.hidden=!items.length;
    const byDay=new Map();
    const locale=localStorage.getItem('vault-language')||document.documentElement.lang||navigator.language;
    const format=new Intl.DateTimeFormat(locale,{year:'numeric',month:'long',day:'numeric'});
    for(const item of items){
      const day=format.format(new Date(item.date));
      if(!byDay.has(day))byDay.set(day,[]);byDay.get(day).push(item);
    }
    for(const [day,entries] of byDay)grid.append(dayPost(day,entries));
  }
  async function ingest(items) {
    if(add.disabled||!items.length)return;
    empty.disabled=add.disabled=true;status.textContent=t('正在导入…');let failed=false;
    for(const file of items){
      try{
        const video=file.type.startsWith('video/');if(!video&&!file.type.startsWith('image/'))throw Error('type');
        const thumb=await thumbnail(file,video).catch(()=>null),id=crypto.randomUUID();
        if(hasSync()){
          const stored=await importFile(game,file,file.name,file.lastModified||Date.now());
          if(thumb)await cacheThumb(stored.Hash,thumb);continue;
        }
        await transaction(['items','originals'],'readwrite',tx=>{
          tx.objectStore('originals').put(file,id);
          return tx.objectStore('items').put({id,game,video,name:file.name,date:file.lastModified||Date.now(),thumb});
        });
      }catch{failed=true}
    }
    if(active){
      try{await list();status.textContent=failed?t('部分素材无法导入，请检查格式或存储空间。'):''}
      catch{status.textContent=t('相册读写失败')}
      finally{empty.disabled=add.disabled=false}
    }
  }
  function addFiles(items){
    const task=ingest(items);imports.add(task);
    task.catch(showError).finally(()=>imports.delete(task));
  }
  files.onchange=()=>{const items=Array.from(files.files);files.value='';addFiles(items)};
  host.ondragover=e=>e.preventDefault();host.ondrop=e=>{e.preventDefault();if(!add.disabled)addFiles(Array.from(e.dataTransfer.files))};
  list().catch(()=>{status.textContent=t('相册读写失败')});
}
