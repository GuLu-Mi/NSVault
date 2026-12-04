import {t,localize} from './desktop-locale.js';
import './styles.css';
import '../../android/src/main/assets/generation-filter.css';
import '../../android/src/main/assets/album.css';
import './settings.css';
import '../../android/src/main/assets/card-gloss.css';
import {bindCardGloss} from '../../android/src/main/assets/card-gloss.js';
import {paintFace,faceElement} from '../../android/src/main/assets/card-face.js';
import {searchRecordEntry,searchRank,searchQuery} from '../../android/src/main/assets/catalog-search.js';
import {displayAddedTime} from '../../android/src/main/assets/library.js';
import {mediaIcon} from '../../android/src/main/assets/media-icons.js';
import {language} from '../../android/src/main/assets/locale.js';
import {catalog,rows,wish,heading,regions,ordered,openEditor,removeRecord,priceText,sidebarSummary} from './collection.js';
import {preferences,play} from './preferences.js';
import {Shelf} from './shelf.js';
import {version} from '../package.json';
import {setupUpdates} from './updates.js';
import {setupTimeline} from './timeline.js';

const $ = id => document.getElementById(id);
const dialog=$('cartridge'),mode=$('fan'),main=document.querySelector('main');
let shelf,selected,viewer,request=0,timeline;
let visible=[],entries=[],elements=[],gen=0,scrollTimer;
let field=localStorage.getItem('vault-sort')||'added', ascending=localStorage.getItem('vault-ascending')!=='false';
let layout=localStorage.getItem('vault-cover-layout')==='crop'?'crop':'overlay';
const keys={added:'添加时间',price:'价格（按币种）',purchased:'购买时间',name:'名称'};
const lookup=new Map();
const selectedKey=wish?'selected-wish':'selected-copy';
const spec=row=>({release:row.edition,region:row.region,code:row.code,crop:layout==='crop',fan:mode.checked,language,base:'./library/'});
function button(label,action){
  const b=document.createElement('button');b.type='button';b.textContent=t(label);b.onclick=action;return b;
}
function tag(name,value){const n=document.createElement(name);n.textContent=value;return n}
function metadata(fields){
  const dl=document.createElement('dl');
  for(const [label,value] of fields)dl.append(tag('dt',t(label)),tag('dd',value||'—'));
  return dl;
}
function typeOf(row){
  const r=row.edition,market=['HK','TW'].includes(row.region)?'CHT':row.region;
  const pressings=r.variants[market]||Object.values(r.variants).flat();
  const types=new Set(pressings.map(v=>v.format));
  if(r.custom)return t('实体游戏卡');
  const kind=pressings.find(v=>v.code===row.code)?.format||(types.size===1?[...types][0]:'varies');
  return t(({original:'实体游戏卡',switch2:'实体游戏卡',enhanced:'实体游戏卡（含二代升级内容）',gameKey:'游戏钥匙卡'})[kind]||'卡带类型因发行版而异');
}
function releaseInfo(row){
  const section=document.createElement('section');section.append(tag('h3',t('各地区发售日期')));
  const dates=Object.entries(row.edition.dates).sort((a,b)=>a[1].localeCompare(b[1]));
  const now=new Date(), today=new Date(now-now.getTimezoneOffset()*60000).toISOString().slice(0,10);
  section.append(metadata(dates.map(([code,date])=>[regions[code]||code,date+(date>today?' · '+t('预计发售'):'')])));
  const other=catalog.get(row.edition.game+'.'+(row.generation===1?2:1));
  if(other?.first)section.append(metadata([['其他世代最早发售','NS'+other.gen+' · '+other.first]]));
  const sheets=['1FNyvbbU64Pb9lheg28gC_5fMalIYJ0aD763T7M1QqF0','1LEIJUOanvkKq9kv1fSOnD40GdE1Jt5LzSYsg8yAPmb8'];
  const region=['HK','TW'].includes(row.region)?'CHT':row.region;
  const link=tag('a',t('查看发售来源'));link.href=row.edition.sources?.[region]||'https://docs.google.com/spreadsheets/d/'+sheets[row.generation-1]+'/edit';
  section.append(link);return section;
}
localize();preferences();
$('shelfTitle').textContent=heading;$('appVersion').textContent=version;setupUpdates();
$('settingsOpen').onclick=()=>$('settings').showModal();
for (const close of document.querySelectorAll('button.dismiss')) {
  close.append(mediaIcon('close'));
  close.title = close.getAttribute('aria-label');
  close.onclick = () => close.closest('dialog').close();
}
document.addEventListener('keydown',e=>{if(e.key==='Tab'||e.key.startsWith('Arrow'))document.documentElement.dataset.keyboard='true'},true);
document.addEventListener('pointerdown',()=>{delete document.documentElement.dataset.keyboard},true);
mode.checked=localStorage.getItem('preview-illustrations')==='true';

function refreshImages(){
  visible.forEach((row,i)=>{
    entries[i].querySelector('vault-face').setFace(spec(row),true);
    elements[i]?.querySelector('vault-face')?.setFace(spec(row));
  });
  if(wish&&selected)showWish(selected);
  timeline?.refresh();
}
mode.onchange=()=>{localStorage.setItem('preview-illustrations',String(mode.checked));refreshImages()};
for(const input of document.querySelectorAll('input[name=layout]')){
  input.checked=input.value===layout;
  input.onchange=()=>{layout=input.value;localStorage.setItem('vault-cover-layout',layout);refreshImages()};
}
bindCardGloss($('wishContent'), e => e.target.closest('.wish-preview vault-face'));
function showWish(row){
  const panel=$('wishContent'),hero=document.createElement('article'),preview=button('卡带详情',()=>detail(row));
  hero.className='wish-hero';preview.className='wish-preview';
  const face=faceElement(spec(row));preview.replaceChildren(face);
  const steady=matchMedia('(prefers-reduced-motion: reduce)');
  face.onpointermove=e=>{
    if(steady.matches||e.pointerType!=='mouse')return;
    const r=face.getBoundingClientRect(),x=(e.clientX-r.left)/r.width-.5,y=(e.clientY-r.top)/r.height-.5;
    face.style.transform='perspective(720px) rotateY('+x*22+'deg) rotateX('+(-y*18)+'deg)';
  };
  face.onpointerleave=()=>{face.style.transform=''};
  const summary=document.createElement('div');
  const titleRow=document.createElement('div');titleRow.className='wish-title';
  titleRow.append(tag('h2',row.title),button('已入手，转入收藏',()=>openEditor({row,wishlist:false})));
  summary.append(tag('small','NS'+row.generation+' · '+row.marketName),titleRow);
  if(row.english!==row.title)summary.append(tag('p',row.english));
  summary.append(metadata([['卡带类型',typeOf(row)],['卡面编号',row.code],...(row.physicalEdition?[['实体版本',row.physicalEdition]]:[]),['目标价',priceText(row,true)]]));
  const actions=document.createElement('div');actions.className='actions';
  actions.append(button('编辑心愿',()=>openEditor({row})),button('移除心愿',()=>removeRecord(row)));
  summary.append(actions);hero.append(preview,summary);panel.replaceChildren(hero,releaseInfo(row));
}
function select(index){
  const row=visible[index];if(!row)return;
  if(selected&&selected.id!==row.id)play('shelf-step');
  const previous=selected;selected=row;sessionStorage.setItem(selectedKey,row.id);
  const oldIndex=visible.indexOf(previous);
  if(oldIndex>=0)entries[oldIndex].setAttribute('aria-current','false');
  entries[index].setAttribute('aria-current','true');
  if(wish)showWish(row);
  else{
    $('title').textContent=row.title;$('english').textContent=row.english!==row.title?row.english:'';
    $('counter').textContent=(index+1)+' / '+visible.length+'　·　NS'+row.generation+'　·　'+[row.marketName,row.physicalEdition].filter(Boolean).join(' · ');
    $('pricePanel').hidden=false;$('priceLabel').textContent=t('入手价');$('price').textContent=priceText(row,true);
    $('prev').disabled=index===0;$('next').disabled=index===visible.length-1;
  }
  clearTimeout(scrollTimer);scrollTimer=setTimeout(()=>entries[index]?.scrollIntoView({block:'nearest'}),110);
}
function rebuild(){
  const remembered=sessionStorage.getItem(selectedKey),query=searchQuery($('search').value);
  const filtered=rows.filter(row=>{
    if(gen&&!wish&&row.generation!==gen)return false;
    if(!lookup.has(row.id))lookup.set(row.id,searchRecordEntry(row.edition,row.title,row));
    return searchRank(lookup.get(row.id),query)>=0;
  });
  visible=wish?filtered:ordered(filtered,field,ascending);
  entries=[];elements=[];selected=null;clearTimeout(scrollTimer);
  const indexFragment=document.createDocumentFragment(),shelfFragment=document.createDocumentFragment();
  visible.forEach((row,i)=>{
    if(!wish){
      const card=document.createElement('div');card.className='cart';card.dataset.index=i;card.dataset.generation=row.generation;card.hidden=true;
      card.append(faceElement(spec(row)));elements.push(card);shelfFragment.append(card);
    }
    const entry=button('',()=>wish?select(i):shelf.select(i,false));entry.className='row';
    const label=document.createElement('span');
    const info=['NS'+row.generation,...(wish?[row.marketName]:[]),priceText(row),row.physicalEdition].filter(Boolean).join(' · ');
    label.append(tag('b',row.title),tag('small',info));entry.append(faceElement(spec(row),true),label);
    indexFragment.append(entry);entries.push(entry);entry.ondblclick=()=>detail(row);
  });
  $('list').replaceChildren(indexFragment);$('cards').replaceChildren(shelfFragment);
  $('collectionSummary').textContent=sidebarSummary(visible);
  $('empty').hidden=visible.length>0;$('catalogSearch').hidden=!query.term||visible.length>0;
  $('catalogSearch').onclick=()=>openEditor({query:$('search').value});
  for(const id of ['open','editRow','removeRow','prev','next'])$(id).disabled=!visible.length;
  const idx=visible.findIndex(r=>r.id===remembered),initial=idx>=0?idx:(!wish&&!remembered&&visible.length===7?3:0);
  if(!wish){
    if(!shelf)shelf=new Shelf($('shelf'),elements,select,i=>detail(visible[i]),initial);
    else shelf.replaceCards(elements,initial);
  }
  if(visible.length)select(initial);
  else{
    $('wishContent').replaceChildren(tag('p',t(query.term?'没有匹配的心愿':'心愿单为空')));
    $('title').textContent=t('收藏中没有匹配的卡带');$('counter').textContent=$('english').textContent='';$('pricePanel').hidden=true;
  }
}
import {showAlbum,closeAlbum,dismissAlbumLayer} from '../../android/src/main/assets/album.js';
function setAlbumPreviewOpen(open) {
  window.__TAURI_INTERNALS__?.invoke('set_album_preview_open', {open}).catch(console.error);
}
window.vaultAlbumBack = () => {
  if (!dismissAlbumLayer()) setAlbumPreviewOpen(false);
};
async function detail(row){
  if(!row)return;
  const id=++request;
  $('detail-title').textContent=row.title;$('detail-english').textContent=row.english===row.title?'':row.english;
  $('generation').textContent='NS'+row.generation;$('region').textContent=row.marketName;
  $('serial').textContent=$('modelCode').textContent=row.code;$('moneyLabel').hidden=$('moneyValue').hidden=!!row.timeline;
  $('moneyLabel').textContent=t(row.wish?'目标价':'入手价');$('moneyValue').textContent=priceText(row,true);
  const fields=[['卡带类型',typeOf(row)]];
  const market=['HK','TW'].includes(row.region)?'CHT':row.region;
  const physical=row.physicalEdition||row.edition.regional[market]?.package;if(physical)fields.push(['实体版本',t(physical)]);
  if(!row.timeline&&!row.wish)fields.push(['目标价',row.target],['上架时间',displayAddedTime(row.addedAt,language)],['购买日期',row.acquired],['购买渠道',row.source],['备注',row.note]);
  $('detailFields').replaceChildren(metadata(fields));
  if((row.timeline||row.wish)&&!row.edition.custom)$('detailFields').append(releaseInfo(row));
  $('detailAcquire').hidden=!row.wish;
  $('detailAcquire').onclick=row.wish?()=>openEditor({row,wishlist:false}):null;
  $('gameAlbum').hidden=!!row.wish;
  if(row.wish)closeAlbum($('gameAlbum'));else showAlbum($('gameAlbum'),row.edition.game,t,setAlbumPreviewOpen);
  $('viewer').querySelector('.flat-preview')?.remove();$('status').textContent=t('正在载入模型…');
  dialog.showModal();dialog.querySelector('.info').scrollTop=0;play('open-card');
  if(document.documentElement.dataset.keyboard)$('viewer').focus({preventScroll:true});
  try{
    const {Viewer}=await import('./viewer.js');if(id!==request)return;
    viewer??=new Viewer($('viewer'));const texture=await paintFace(spec(row),false,viewer.facePixels);
    if(id!==request)return;await viewer.show(row,texture);if(id===request)$('status').textContent='';
  }catch{
    if(id!==request)return;
    const face=faceElement(spec(row));face.className='flat-preview';$('viewer').append(face);$('status').textContent=t('当前设备显示卡带正面');
  }
}
dialog.addEventListener('close',()=>{closeAlbum($('gameAlbum'));request++;viewer?.close();play('close-card')});
$('open').onclick=()=>detail(selected);$('editRow').onclick=()=>openEditor({row:selected});$('removeRow').onclick=()=>removeRecord(selected);
$('prev').onclick=()=>shelf.select(shelf.target-1);$('next').onclick=()=>shelf.select(shelf.target+1);
$('search').oninput=rebuild;
$('indexTools').hidden=wish;$('wishPage').hidden=!wish;document.querySelector('.shelf-column').hidden=wish;
for(const [i,name] of ['全部','一代','二代'].entries()){
  const b=button(name,()=>{gen=i;for(const item of $('genFilter').children)item.setAttribute('aria-pressed',String(item===b));rebuild()});
  b.setAttribute('aria-pressed',String(i===gen));$('genFilter').append(b);
}
function showSort(){
  $('sortMenu').replaceChildren(...Object.entries(keys).map(([key,label])=>{
    const group=document.createElement('div');
    for(const [text,up] of [[label,true],['↑',true],['↓',false]]){
      const b=button(text,()=>{field=key;ascending=up;localStorage.setItem('vault-sort',key);localStorage.setItem('vault-ascending',String(up));$('sortMenu').hidePopover();rebuild()});
      b.setAttribute('aria-label',t(label)+' '+t(up?'升序':'降序'));b.setAttribute('aria-pressed',String(key===field&&up===ascending&&text!==label));group.append(b);
    }
    return group;
  }));
  const rect=$('sortToggle').getBoundingClientRect();$('sortMenu').style.left=Math.max(4,rect.right-230)+'px';$('sortMenu').style.top=rect.bottom+4+'px';
}
$('sortToggle').addEventListener('click',showSort);
document.addEventListener('vault-library-change',e=>{
  lookup.clear();
  if(e.detail.selected || $('settings').open || !$('search').value){$('search').value='';gen=0}
  for(const [i,button] of Array.from($('genFilter').children).entries())button.setAttribute('aria-pressed',String(i===gen));
  rebuild();timeline?.refresh();
});
rebuild();
timeline=setupTimeline({detail,spec,onToggle:open=>{main.hidden=open;$('addCard').disabled=open;if(!open)rebuild()}});

// Pull the latest protocol request after startup and after a running instance receives a link.
if(location.hostname==='tauri.localhost' && window.__TAURI_INTERNALS__){
  let pending,active;
  function showEntry(){
    if(!pending || document.querySelector('dialog[open]'))return;
    active=pending;pending=null;
    openEditor({...active,wishlist:false});
  }
  async function receive(){
    const raw=await window.__TAURI_INTERNALS__.invoke('take_entry_link');
    if(!raw)return;
    let url;try{url=new URL(raw)}catch{return}
    if(url.protocol!=='nsvault:'||url.host!=='collection'||url.pathname!=='/add')return;
    const fields=url.searchParams;
    if(['game','gen','region'].some(key=>fields.getAll(key).length!==1))return;
    const release=fields.get('game')+'.'+fields.get('gen'),market=fields.get('region');
    if(!catalog.has(release)||!Object.hasOwn(regions,market))return;
    if(active?.release===release && active.market===market && $('editor').open)return;
    pending={release,market};showEntry();
  }
  window.addEventListener('nsvault-entry',receive);
  document.addEventListener('close',event=>{
    if(event.target===$('editor'))active=null;
    queueMicrotask(showEntry);
  },true);
  receive();
}
