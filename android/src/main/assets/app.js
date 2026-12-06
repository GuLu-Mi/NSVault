import {compareCopies} from './collection-sort.js';
import {diagnostic,diagnosticsJSON} from './diagnostics.js';
import {generationFilter} from './generation-filter.js';
import {enterCustomCard,savedCustomReleases} from './custom-card.js';
import {showAlbum, closeAlbum, dismissAlbumLayer} from './album.js';
import {ranked,searchEntry,searchRecordEntry} from './catalog-search.js';
import {styleSelect,choose as showChoices,dismissChoices} from './choices.js';
import {styleDate} from './date-field.js';
import {cardLabel,faceArt,paintFace,faceElement} from './card-face.js';
import {bindCardGloss} from './card-gloss.js';
import { packagingNames, releaseMarkets, releaseTimestamp, editAddedTime, displayAddedTime, currencies, money, exportBackup, importBackup, mergeBackup, physicalEditionKey } from './library.js';
import {language, defaultCurrency, t, gameTitle, localize} from './locale.js';
import {localJSON} from './local-json.js';
localize();
const el = id => document.getElementById(id);
const glyphs = {
  sort:'<path d="M8 19V5m-4 4 4-4 4 4m4-4v14m-4-4 4 4 4-4"/>',
  settings:'<path d="M10 3h4l.8 2.6 1.8 1 2.5-.6 2 3.5-1.7 1.7v1.6l1.7 1.7-2 3.5-2.5-.6-1.8 1L14 21h-4l-.8-2.6-1.8-1-2.5.6-2-3.5 1.7-1.7v-1.6L2.9 9.5l2-3.5 2.5.6 1.8-1L10 3Z"/><circle cx="12" cy="12" r="2.8"/>',
  more:'<circle cx="5" cy="12" r="1" fill="currentColor"/><circle cx="12" cy="12" r="1" fill="currentColor"/><circle cx="19" cy="12" r="1" fill="currentColor"/>',
  globe:'<circle cx="12" cy="12" r="9"/><ellipse cx="12" cy="12" rx="4" ry="9"/><path d="M3 12h18"/>',
  sound:'<path d="M4 9h4l5-4v14l-5-4H4zM17 8a6 6 0 0 1 0 8m3-11a10 10 0 0 1 0 14"/>',
  export:'<path d="M12 15V3m-4 4 4-4 4 4M4 14v6h16v-6"/>',
  import:'<path d="M12 3v12m-4-4 4 4 4-4M4 16v4h16v-4"/>',
  close:'<path d="m6 6 12 12M18 6 6 18"/>',
  check:'<path d="m5 12 4 4L19 6"/>',
  cards:'<rect x="7" y="3" width="12" height="17" rx="3"/><path d="M4 7v12a4 4 0 0 0 4 4M10 6h6M11 16h4"/>',
  palette:'<path d="M21 11c0 3-2 4-4 4h-2c-1 0-2 1-1 2 1 2 0 4-3 4a9 9 0 1 1 10-10Z"/><path d="M7 9h.1M11 6h.1M16 8h.1" stroke-width="3"/>',
  search:'<circle cx="10" cy="10" r="6.5"/><path d="m15 15 5 5"/>',
  arrow:'<path d="m9 5 7 7-7 7"/>',back:'<path d="m14 5-7 7 7 7"/>',
  heart:'<path d="M20 5c-3-2-6-1-8 2-2-3-5-4-8-2-4 4-1 8 8 15 9-7 12-11 8-15Z"/>',
  date:'<rect x="3" y="5" width="18" height="16" rx="3"/><path d="M7 3v5m10-5v5M3 11h18m-14 4h2m4 0h2"/>'
};
function icon(k){return '<svg aria-hidden="true" viewBox="0 0 24 24">'+glyphs[k]+'</svg>'}
document.querySelectorAll('[data-icon]').forEach(n=>n.innerHTML=icon(n.dataset.icon));
document.addEventListener('keydown',e=>{if(e.key==='Tab')document.documentElement.dataset.keyboard='true'},true);
document.addEventListener('pointerdown',()=>{delete document.documentElement.dataset.keyboard},true);
const regions={HK:'港版',TW:'台版',ASI:'亚洲版',AUS:'澳版',CHN:'国行版',CHT:'港台版',EUR:'欧版',JPN:'日版',KOR:'韩版',USA:'美版'};
const releases=await localJSON('releases.json');
window.timelineCatalog=releases;
const catalog=new Map(releases.map(r=>[r.id,r]));

const storageKey='vault-library-v1';
const saved=VaultLibrary.read() || localStorage.getItem(storageKey);
function persist(next){
 const ok=VaultLibrary.write(JSON.stringify(next));
 diagnostic('library.write',{result:ok?'ok':'failed',count:next.length});
 if(!ok){notice(t('保存失败，请检查设备剩余空间后重试。'));return false}
 records.splice(0,records.length,...next);syncLibrary();document.dispatchEvent(new Event('vault-sync-dirty'));return true
}
const records=saved?JSON.parse(saved):[];
if(!Array.isArray(records))throw new Error('Invalid library');
const migrated=records.some(r=>!r.id);
for(const record of records){
 record.id??=crypto.randomUUID().toUpperCase();
}
if(migrated&&!VaultLibrary.write(JSON.stringify(records)))throw new Error('Migration failed');
const dataMarket=region=>['HK','TW'].includes(region)?'CHT':region;
function makeCard(release,region=''){
 const r=catalog.get(release);
 return {id:release+'-'+region,release,region,title:gameTitle(r),english:r.english,code:cardLabel(r,region),
  aliases:r.terms,generation:r.gen,date:r.dates[region]||'—'};
}
const sortKeys={added:'添加时间',price:'价格（按币种）',purchased:'购买时间',name:'名称'};
let sort=localStorage.getItem('sort-key')||'added',dir=Number(localStorage.getItem('sort-dir'))||1;
const collator=new Intl.Collator(language,{numeric:true,sensitivity:'base'});
const games=new Map();
for(const release of releases){
 if(!games.has(release.game))games.set(release.game,{editions:[],terms:[]});
 const game=games.get(release.game);game.editions.push(release);game.terms.push(release.name,release.english,...release.terms);
}
for(const game of games.values()){
 game.lookup=searchEntry(game.editions[0],gameTitle(game.editions[0]),game.terms);
 game.byGeneration=new Map(game.editions.map(r=>[r.gen,game.editions.length===1?game.lookup:searchEntry(r,gameTitle(r))]));
}
const directory=[...games.values()].sort((a,b)=>collator.compare(gameTitle(a.editions[0]),gameTitle(b.editions[0])));
const personalDirectory=new Map();
const cards=[],owned=[],wishes=[];
function syncLibrary(){
 cards.length=owned.length=wishes.length=0;
 personalDirectory.clear();
 for(const [id,game] of games)if(game.editions[0].custom){games.delete(id);catalog.delete(game.editions[0].id)}
 for(const release of savedCustomReleases(records)){
  catalog.set(release.id,release);
  const lookup=searchEntry(release,release.name),game={editions:[release],terms:[release.name],lookup,byGeneration:new Map([[release.gen,lookup]])};
  games.set(release.game,game);
 }
 const physicalNames=new Map();
 for(const record of records){
  if(!catalog.has(record.release))continue;
  const c=Object.assign(makeCard(record.release,record.region),record);
  if(record.printedCode)c.code=record.printedCode;
  c.lookup=searchRecordEntry(catalog.get(c.release),c.title,c);
  cards.push(c);(c.wish?wishes:owned).push(c);
  if(c.physicalEdition){
   const game=catalog.get(c.release).game;
   if(!physicalNames.has(game))physicalNames.set(game,new Map());
   const byGen=physicalNames.get(game);
   if(!byGen.has(c.generation))byGen.set(c.generation,new Set());
   byGen.get(c.generation).add(c.physicalEdition);
  }
 }
 for(const [id,names] of physicalNames){
  const game=games.get(id),first=game.editions[0],byGen=new Map(),all=new Set();
  for(const release of game.editions){
   const recorded=names.get(release.gen);
   if(!recorded)continue;
   byGen.set(release.gen,searchEntry(release,gameTitle(release),[...recorded]));
   for(const name of recorded)all.add(name);
  }
  byGen.set(0,searchEntry(first,gameTitle(first),[...game.terms,...all]));
  personalDirectory.set(game,byGen);
 }
 const legacyOrder=new Map(owned.map(({id},index)=>[id,index]));
 owned.sort((a,b)=>compareCopies(a,b,sort,dir,collator,legacyOrder));
 diagnostic('shelf.ready',{mode:'shelf',count:owned.length});
}
syncLibrary();
const names={shelf:'陈列架',wish:'心愿单',timeline:'发售时间线'};
const state={tab:'shelf',gen:0,selected:owned[0]?.id,fan:localStorage.getItem('vault-fan')==='true',search:false,query:'',detail:null};
let wide=false,viewer,version=0,returnFocus,scrollBeforeSearch=0;
let crop=localStorage.getItem('vault-cover-layout')==='crop';
const faceSpec=c=>({release:catalog.get(c.release),region:c.region,code:c.code,crop,fan:state.fan,language});
window.timelineFaceSpec=(release,region)=>faceSpec(makeCard(release,region));
const norm=s=>s.normalize('NFKC').toLowerCase().trim();
const cardBy=id=>cards.find(c=>c.id===id);
const market=c=>t(regions[c.region]||'地区未记录');
const pool=()=>state.tab==='shelf'?owned:state.tab==='wish'?wishes:cards;
const filtered=()=>pool().filter(c=>!state.gen||state.gen===c.generation);
function btn(cls,html,fn){const b=document.createElement('button');b.className=cls;b.innerHTML=html;b.onclick=fn;return b}
function row(c,grid,action,detailArrow=false){
 const selected=c.id===(detailArrow?listSelectedID:state.selected);
 const b=btn(detailArrow?'row-select':grid?'gridcard':'row','',()=>action(c));
 const entry=detailArrow?document.createElement('div'):b;
 if(detailArrow){entry.className='row shelf-row';entry.append(b)}
 entry.classList.toggle('on',selected);entry.setAttribute('aria-current',String(selected));entry.dataset.card=c.id;
 const img=faceElement(faceSpec(c),!grid);
 if(grid){const art=document.createElement('span');art.className='well';art.style.setProperty('--well',c.color);art.append(img);b.append(art)}else b.append(img);
 const copy=document.createElement('span');copy.className='copy';
 const title=document.createElement('b');title.textContent=c.title;
 const line=document.createElement('small');line.textContent=['NS'+c.generation,market(c),c.physicalEdition].filter(Boolean).join(' · ');
 copy.append(title,line);b.append(copy);
 if(detailArrow){
  const detail=btn('end row-detail',icon('arrow'),()=>openDetail(c));
  detail.type='button';detail.setAttribute('aria-label',t('查看卡带详情')+' · '+c.title);entry.append(detail);
 }else if(!grid){
  const end=document.createElement('span');end.className='end';end.innerHTML=icon('arrow');b.append(end);
 }
 return entry
}
const rail = el('rail');
let indexCards,indexFan,listSelectedID=state.selected;
let shelfCards = [], step = 0, shown = -1, shelfFan;
const reducedMotion = matchMedia('(prefers-reduced-motion: reduce)');
function scrollToCard(index, animate) {
 if(index<0 || !step)return;
 if(!animate && Math.abs(rail.scrollLeft-index*step)<0.5)return;
 rail.scrollTo({left:index*step, behavior:animate&&!reducedMotion.matches?'smooth':'instant'});
}
function choose(c){
 if(state.search||state.tab!=='shelf'){state.selected=c.id;openDetail(c);return}
 const index=shelfCards.indexOf(c);
 if(index<0)return;
 const previous=el('items').querySelector('.on');
 if(previous){previous.classList.remove('on');previous.setAttribute('aria-current','false')}
 listSelectedID=c.id;
 const row=el('items').children[index];
 if(row?.dataset.card===c.id){row.classList.add('on');row.setAttribute('aria-current','true')}
 if(index!==shown)play('shelf-step');
 updateCaption(index);
 scrollToCard(index,false);
 paintStack(index);
 if(!wide)el('pages').scrollTo({top:0,behavior:'auto'});
}
function updateCaption(index){
 const card=shelfCards[index];if(!card)return;
 shown=index;state.selected=card.id;
 el('meta').textContent='NS'+card.generation+'　·　'+market(card)+'　　'+(index+1)+' / '+shelfCards.length;
 el('featured').textContent=card.title;
 el('showDetail').onclick=()=>openDetail(card);
}
const stack=el('stack'),track=document.createElement('div'),faces=new Map(),recentFaces=new Map();
track.className='face-track';stack.append(track);
let faceWidth=0,visibleRadius=0,paintFrame=0;
const androidShelf=/Android/i.test(navigator.userAgent);
let nativeRail=androidShelf && localStorage.getItem('vault-light-shelf')==='true';
rail.classList.toggle('native-rail',nativeRail);
let mountedStart=-1,mountedEnd=-1;
function clearShelfFaces(){
 for(const face of [...faces.values(),...recentFaces.values()]){
  for(const animation of face.motion||[])animation.cancel();
  face.remove();
 }
 faces.clear();recentFaces.clear();mountedStart=mountedEnd=-1;
}
function paintNativeRail(index){
 const radius=Math.ceil(rail.clientWidth/(2*step))+2;
 const start=Math.max(0,index-radius),end=Math.min(shelfCards.length-1,index+radius);
 if(start===mountedStart && end===mountedEnd)return;
 mountedStart=start;mountedEnd=end;
 for(const [i,face] of faces){
  if(i<start || i>end){face.remove();faces.delete(i)}
 }
 for(let i=start;i<=end;i++){
  if(faces.has(i))continue;
  const face=faceElement(faceSpec(shelfCards[i]));
  face.shelfFace=true;rail.children[i].append(face);faces.set(i,face);
 }
}
el('lightShelfRow').hidden=!androidShelf;
el('lightShelf').checked=nativeRail;
el('lightShelf').onchange=event=>{
 nativeRail=event.target.checked;
 localStorage.setItem('vault-light-shelf',String(nativeRail));
 clearShelfFaces();
 rail.classList.toggle('native-rail',nativeRail);
 measureRail();
};
// Bind the original 3D poses to the scroll offset. Chromium can advance these
// transforms on the compositor even while a newly visible cover is decoding.
const shelfTimeline=androidShelf && typeof ScrollTimeline==='function' ?
 new ScrollTimeline({source:rail,axis:'x'}) : null;
function cardPose(distance,width,shift=0){
 const side=Math.sign(distance),dist=Math.abs(distance),near=Math.min(dist,1);
 const turn=near*near*(3-2*near),angle=-side*55*turn;
 const x=side*width*(near*.93+Math.max(0,dist-1)*.34)+shift;
 return {
  transform:'translate(-50%,-50%) translateX('+x+'px) perspective('+width*4.2+'px) rotateY('+angle+'deg) scale('+(1-turn*.086)+')',
  edge:'translateX('+(-Math.tan(angle*Math.PI/180)*width*.058)+'px)'
 };
}
function bindShelfMotion(face,index,last){
 if(face.motionWidth===faceWidth && face.motionLast===last)return;
 for(const animation of face.motion||[])animation.cancel();
 const stops=new Set([0,last]);
 for(let eighth=-8;eighth<=8;eighth++){
  const position=index+eighth/8;
  if(position>0 && position<last)stops.add(position);
 }
 const transform=[],edge=[];
 for(const position of [...stops].sort((a,b)=>a-b)){
  const pose=cardPose(index-position,faceWidth),offset=position/last;
  transform.push({offset,transform:pose.transform});
  edge.push({offset,transform:pose.edge});
 }
 const options={timeline:shelfTimeline,fill:'both'};
 face.motion=[face.animate(transform,options),face.edge.animate(edge,options)];
 face.motionWidth=faceWidth;face.motionLast=last;
}
function paintStack(position){
 if(!faceWidth||!shelfCards.length)return;
 if(nativeRail){paintNativeRail(Math.round(position));return}
 const start=Math.max(0,Math.ceil(position-visibleRadius)),end=Math.min(shelfCards.length-1,Math.floor(position+visibleRadius));
 // Outside the two front positions, every card slides the same distance.
 // Move their parent on the compositor instead of rewriting each 3D transform.
 const anchor=Math.floor(position),shift=(position-anchor)*faceWidth*.34;
 const last=shelfCards.length-1,driven=shelfTimeline && last>0;
 if(!driven)track.style.transform='translate3d('+(-shift)+'px,0,0)';
 else if(track.style.transform)track.style.transform='';
 for(const [i,face] of faces){
  if(i<start||i>end){
   face.remove();faces.delete(i);recentFaces.set(i,face);
   // Keep a short reverse swipe warm without retaining the full collection.
   if(recentFaces.size>4){
    const oldest=recentFaces.keys().next().value;
    const evicted=recentFaces.get(oldest);
    for(const animation of evicted.motion||[])animation.cancel();
    evicted.querySelector('vault-face').releaseRaster();
    recentFaces.delete(oldest);
   }
  }
 }
 for(let i=start;i<=end;i++){
  const d=i-position,dist=Math.abs(d);
  let face=faces.get(i);
  if(!face && recentFaces.has(i)){
   face=recentFaces.get(i);recentFaces.delete(i);faces.set(i,face);track.append(face);
  }
  if(!face){
   const img=faceElement(faceSpec(shelfCards[i]));img.shelfFace=true;img.reflect=true;
   face=document.createElement('span');face.className='face';face.dataset.index=i;
   if(shelfCards[i].generation===2)face.style.setProperty('--shell','#951829');
   face.edge=document.createElement('i');face.edge.className='face-edge';
   face.append(face.edge,img);track.append(face);faces.set(i,face);
  }
  if(dist>=1 && face.anchor===anchor && face.renderWidth===faceWidth)continue;
  face.anchor=dist>=1?anchor:null;face.renderWidth=faceWidth;
  const depth=dist<1?1001-Math.round(dist):999-Math.abs(i-anchor);
  if(face.depth!==depth){face.depth=depth;face.style.zIndex=depth}
  if(driven){bindShelfMotion(face,i,last);continue}
  const pose=cardPose(d,faceWidth,shift);
  face.edge.style.transform=pose.edge;face.style.transform=pose.transform;
 }
}
rail.addEventListener('scroll',()=>{
 if(!step||state.tab!=='shelf'||state.search||paintFrame)return;
 paintFrame=requestAnimationFrame(()=>{
  paintFrame=0;const position=rail.scrollLeft/step,index=Math.round(position);
  paintStack(position);
  if(index!==shown&&shelfCards[index]){updateCaption(index);play('shelf-step')}
 });
},{passive:true});
function measureRail(){
 const w=rail.clientWidth,h=rail.clientHeight;if(!w||!h)return;
 faceWidth=Math.min(w*.30,h*.51,240);
 visibleRadius=Math.max(2,1+(w/2/faceWidth+.4-.93)/.34);
 step=Math.max(1,Math.round(faceWidth*(nativeRail?1.08:.82)));
 rail.style.setProperty('--face',faceWidth+'px');
 stack.style.setProperty('--face',faceWidth+'px');rail.style.setProperty('--step',step+'px');
 scrollToCard(shown,false);paintStack(Math.max(0,shown));
}
let railWidth=0,railHeight=0;
new ResizeObserver(()=>{
 const w=rail.clientWidth,h=rail.clientHeight;
 if(w===railWidth && h===railHeight)return;
 railWidth=w;railHeight=h;measureRail();
}).observe(rail);
function hitShelfCard(x,y){
 const position=rail.scrollLeft/step;
 const frontFirst=[...faces.keys()].sort((a,b)=>Math.abs(a-position)-Math.abs(b-position));
 return frontFirst.find(index=>{
  const r=faces.get(index).getBoundingClientRect();
  return x>=r.left&&x<=r.right&&y>=r.top&&y<=r.bottom;
 });
}
bindCardGloss(rail,e=>nativeRail ? e.target.closest('.tile')?.querySelector('vault-face')
 : faces.get(hitShelfCard(e.clientX,e.clientY))?.querySelector('vault-face'),{touch:true});
bindCardGloss(el('other'),e=>e.target.closest('.gridcard vault-face'),{touch:true});
rail.addEventListener('click',event=>{
 const i=nativeRail || event.detail===0 ? event.target.closest('.tile')?.dataset.index : hitShelfCard(event.clientX,event.clientY);
 if(i===undefined)return;
 if(Number(i)===shown)openDetail(shelfCards[i]);else scrollToCard(Number(i),true);
});
function shelf(items,c){
 const index=items.indexOf(c);
 if(shelfFan!==state.fan||items.length!==shelfCards.length||items.some((card,i)=>card!==shelfCards[i])){
  shelfFan=state.fan;shelfCards=items;clearShelfFaces();
  rail.replaceChildren(...items.map((card,i)=>{
   const button=document.createElement('button');button.className='tile';button.dataset.index=i;
   button.setAttribute('aria-label',card.title);return button;
  }));
 }
 updateCaption(index);measureRail();
}
function pageRows(list,values,makeRow){
 list.replaceChildren();let count=0;
 function append(){
  const end=Math.min(count+80,values.length),fragment=document.createDocumentFragment();
  for(;count<end;count++)fragment.append(makeRow(values[count]));
  list.append(fragment);
  if(count<values.length){
   const more=textButton(t('显示更多'),()=>{more.remove();append()},'more');list.append(more);
  }
 }
 append();
}
function showSearchResults(){
 const q=norm(state.query);
 const results=ranked(pool(),q,c=>c.lookup);
 const list=el('results');pageRows(list,results,c=>row(c,false,choose));
 if(!results.length){
  const empty=document.createElement('p');empty.textContent=t('无匹配结果');list.append(empty);
  if(q)list.append(textButton(t('在全部游戏中搜索'),()=>openDirectory(state.query),'more'));
 }
 el('count').textContent=t('记录数')+' · '+results.length
}
function openSearch(){
 scrollBeforeSearch=el('pages').scrollTop;
 state.search=true;state.query='';history.pushState({screen:'search'},'','#search');render();el('query').focus()
}
function searchPage(){
 el('other').innerHTML='<button class="back" id="exitSearch">'+icon('back')+t('返回')+' '+t(names[state.tab])+'</button><label class="searchbar">'+icon('search')+'<input id="query" type="search" placeholder="名称、别名或卡号" aria-label="搜索词"></label><div id="results"></div>';
 el('query').setAttribute('aria-label',t('搜索卡带'));el('query').placeholder=t('搜索游戏、别名或卡号');el('query').value=state.query;el('query').oninput=e=>{state.query=e.target.value;showSearchResults()};el('exitSearch').onclick=()=>history.back();showSearchResults()
}
const calendar=el('calendar'),calendarPane=el('calendarPane');
let timelineStatus, timelineTimer, timelineAttempt=0;
async function openTimeline(){
 const attempt=++timelineAttempt;
 timelineStatus='loading';
 clearTimeout(timelineTimer);
 el('calendarMessage').textContent=t('正在载入发售时间线…');
 el('calendarRetry').hidden=true;
 const fail=phase=>{
  if(attempt!==timelineAttempt||timelineStatus!=='loading')return;
  timelineStatus='failed';
  el('calendarMessage').textContent=t('发售时间线载入失败');
  el('calendarRetry').hidden=false;
  diagnostic('timeline.load',{result:'failed',phase});
 };
 timelineTimer=setTimeout(()=>fail('page-init'),7000);
 if(VaultLibrary.bundledAsset){
  try{
   const html=await VaultLibrary.bundledAsset('calendar.html');
   if(typeof html!=='string'||!html)throw Error('Missing bundle calendar');
   if(attempt===timelineAttempt&&timelineStatus==='loading')calendar.srcdoc=html+'\n<!-- load '+attempt+' -->';
  }catch{
   if(attempt===timelineAttempt&&timelineStatus==='loading')fail('bundled-page');
  }
 }else calendar.src='calendar.html#load-'+attempt;
}
el('calendarRetry').onclick=openTimeline;
window.timelineReady=doc=>{
 if(doc!==calendar.contentDocument||timelineStatus==='ready')return;
 clearTimeout(timelineTimer);
 timelineStatus='ready';
 calendarPane.dataset.ready='';
 diagnostic('timeline.load',{result:'ok',phase:'page-init'});
};
function render(){
 const cal=state.tab==='timeline';calendarPane.hidden=!cal;el('pages').hidden=cal;
 if(cal&&!timelineStatus)openTimeline();
 el('fan').setAttribute('aria-pressed',state.fan);el('nav').hidden=state.search;el('searchOpen').hidden=state.search||cal;
 for(const n of el('nav').children){n.classList.toggle('on',n.dataset.tab===state.tab);n.setAttribute('aria-current',n.dataset.tab===state.tab?'page':'false')}
 el('heading').textContent=state.search?t('搜索')+' · '+t(names[state.tab]):t(state.tab==='shelf'?'我的陈列架':names[state.tab]);
 el('count').textContent=t('记录数')+' · '+pool().length;
 if(state.tab==='shelf'){
  const amounts=new Map();
  for(const c of filtered()){if(c.paid){const [unit,n]=c.paid.split(' ');amounts.set(unit,(amounts.get(unit)||0)+Math.round(Number(n)*100))}}
  el('count').textContent=[String(filtered().length),...Array.from(amounts,([unit,cents])=>unit+' '+(cents/100).toLocaleString(language))].join(' · ');
 }
 const isShelf=!state.search&&state.tab==='shelf';
 el('columns').hidden=!isShelf;el('other').hidden=isShelf;
 el('other').toggleAttribute('data-empty-shelf',isShelf&&!owned.length);
 if(state.search){searchPage();return}
 if(cal)return
 if(state.tab==='wish'){el('other').innerHTML='<div class="cardgrid" style="margin-top:14px"></div>';pageRows(el('other').firstChild,wishes,c=>row(c,true,choose));if(!wishes.length)el('other').textContent=t('点击＋添加卡带');return}
 const items=filtered(),c=items.find(c=>c.id===state.selected)||items[0];
 if(!owned.length){el('columns').hidden=true;el('other').hidden=false;el('other').textContent=t('点击＋添加卡带');return}
 el('showcase').hidden=!c;
 if(c){state.selected=c.id;shelf(items,c)}
 else{el('items').textContent=t('无匹配结果');indexCards=null}

 el('indexTitle').textContent=t('收藏索引');
 el('filters').replaceChildren(...['全部','NS1','NS2'].map((label,i)=>{
  const b=btn(i===state.gen?'on':'',t(label),()=>{state.gen=i;render()});b.setAttribute('aria-pressed',i===state.gen);return b
 }));
 if(c&&(indexCards!==shelfCards||indexFan!==state.fan)){
  indexCards=shelfCards;indexFan=state.fan;
  if(!items.some(item=>item.id===listSelectedID))listSelectedID=c.id;
  el('items').className='rows';pageRows(el('items'),items,c=>row(c,false,choose,true));
 }

}
async function openDetail(c,push=true){
 const v=++version;if(push){returnFocus=document.activeElement;play('open-card')}state.detail=c.id;
 if(push)history.pushState({screen:'detail'},'','#card-'+c.id);
 el('app').inert=true;el('detail').hidden=false;el('detail').scrollTop=0;el('fields').parentElement.scrollTop=0;el('close').focus();
 el('detailTitle').textContent=c.title;el('english').textContent=c.english===c.title?'':c.english;
 el('detailGen').textContent='Nintendo Switch'+(c.generation===2?' 2':'')+' · '+market(c);
 const variants=catalog.get(c.release).variants,marketVariants=variants[dataMarket(c.region)]||[];
 const possibilities=new Set((marketVariants.length?marketVariants:Object.values(variants).flat()).map(item=>item.format));
 const format=catalog.get(c.release).custom?'original':marketVariants.find(v=>v.code===c.code)?.format||(possibilities.size===1?[...possibilities][0]:'varies');
 const kind={original:'实体游戏卡',switch2:'实体游戏卡',enhanced:'实体游戏卡（含二代升级内容）',gameKey:'游戏钥匙卡',varies:'卡带类型因发行版而异'};
 const rows=[['卡面编号',c.code],['卡带类型',t(kind[format])],['发售日期',c.date]];
 const currentRelease=catalog.get(c.release),packaging=currentRelease.regional[dataMarket(c.region)]?.package;
 if(packaging)rows.push(['地区包装',t(packaging)]);
 const record=cardBy(c.id);
 if(record){
  if(c.physicalEdition)rows.push(['实体版本',c.physicalEdition]);
  if(!c.wish)rows.push(['入手价',c.paid],['上架时间',displayAddedTime(c.addedAt,language)],['购买日期',c.acquired],['购买渠道',c.source],['备注',c.note]);
  rows.push(['目标价',c.target]);
 }
 if(!record || c.wish) for(const [region,date] of Object.entries(catalog.get(c.release).dates))rows.push([regions[region]||region,date]);
 el('fields').replaceChildren(...rows.map(([key,value])=>{
  const pair=document.createElement('div'),dt=document.createElement('dt'),dd=document.createElement('dd');
  dt.textContent=t(key);dd.textContent=value||'—';pair.append(dt,dd);return pair;
 }));
 if((!record || c.wish)&&!currentRelease.custom){
  const sheets=['1FNyvbbU64Pb9lheg28gC_5fMalIYJ0aD763T7M1QqF0','1LEIJUOanvkKq9kv1fSOnD40GdE1Jt5LzSYsg8yAPmb8'];
  const source=catalog.get(c.release).sources?.[dataMarket(c.region)] || 'https://docs.google.com/spreadsheets/d/'+sheets[c.generation-1]+'/edit';
  el('fields').append(textButton(t('查看发售来源'),()=>VaultLibrary.openSource(source),'back'));
 }
 el('gameAlbum').hidden=!!c.wish;
 if(c.wish)closeAlbum(el('gameAlbum'));else showAlbum(el('gameAlbum'),currentRelease.game,t);
 detailActions(c);
 const stage=el('model'), poster=el('flat'), spec=faceSpec(c);
 viewer?.close();
 stage.classList.remove('model-ready');
 poster.replaceChildren();
 const selectedFace=shelfCards[shown]?.id===c.id ? faces.get(shown)?.querySelector('vault-face') : null;
 const source=selectedFace || document.querySelector('[data-card="'+CSS.escape(c.id)+'"] vault-face')
  || calendar.contentDocument?.querySelector('#items [data-id="'+CSS.escape(c.release)+'"] vault-face');
 if(source?.spec?.release.id===spec.release.id && source.spec.region===spec.region && source.spec.code===spec.code && source.spec.crop===spec.crop && source.spec.fan===spec.fan){
  const image=source.querySelector('canvas');
  if(image&&!image.missingArtwork){
   const preview=document.createElement('canvas');
   preview.width=image.width;
   preview.height=source.reflect?Math.round(image.width*992/672):image.height;
   const context=preview.getContext('2d');
   if(context){context.drawImage(image,0,0);poster.append(preview)}
  }
 }
 el('hint').textContent=t('正在载入模型…');
 const width=Math.min(1344,Math.max(672,Math.ceil(stage.clientHeight*devicePixelRatio*672/992)));
 const face=paintFace(spec,false,width).then(image=>{
  if(version===v)poster.replaceChildren(image);
  return image;
 }).catch(()=>{
  if(version===v)poster.replaceChildren(faceElement(spec));
  return null;
 });
 let phase='viewer-script';
 const started=performance.now();
 try{
  await loadViewer();
  if(version!==v)return;
  phase='webgl-init';
  if(!viewer){
   viewer=new AndroidViewer.Viewer(stage, {animateReset:true,report:diagnostic,onWearChange:(id,wear)=>{
    const row=records.find(item=>item.id===id&&!item.wish);
    if(!row)return false;
    if((row.wear??0)===wear)return true;
    return persist(records.map(item=>item===row?{...row,wear}:item));
   }});
   const surface=viewer.renderer.domElement;
   surface.addEventListener('webglcontextlost',()=>{
    viewer.wear.setReady(false);
    stage.classList.remove('model-ready');
    el('hint').textContent=t('当前设备显示卡带正面');
   });
   surface.addEventListener('webglcontextrestored',()=>{
    if(!state.detail||!viewer.yaw.children.length)return;
    viewer.render();
    showRenderedModel(version);
   });
  }
  phase='geometry';
  const copy=records.find(item=>item.id===c.id&&!item.wish);
  el('wearLabel').textContent=t(copy?'磨损度':'磨损度预览');
  await viewer.show({...c,wear:copy?.wear,wearCopyID:copy?.id},face,catalog.get(c.release).greenBoards?.includes(c.code));
  if(version!==v)return;
  diagnostic('detail.model',{result:'ok',phase,generation:c.generation,elapsedMs:performance.now()-started});
  showRenderedModel(v);
 }catch{
  if(version!==v)return;
  diagnostic('detail.model',{result:'failed',phase,generation:c.generation,elapsedMs:performance.now()-started});
  el('hint').textContent=t('当前设备显示卡带正面');
 }
}
function showRenderedModel(detailVersion){
 // Keep the flat face available while WebKit restores a suspended GPU context.
 requestAnimationFrame(()=>{
  if(version!==detailVersion||viewer.renderer.getContext().isContextLost())return;
  el('model').classList.add('model-ready');
  viewer.wear.setReady(true);
  el('hint').textContent=t('单指拖动看背面 · 双击回正');
 });
}
function closeDetail(){
 closeAlbum(el('gameAlbum'));play('close-card');++version;viewer?.close();state.detail=null;el('app').inert=false;el('detail').hidden=true;
 el('flat').replaceChildren();
 const scroll=el('pages').scrollTop;
 if(!state.search&&state.tab==='shelf')render();
 else if(state.search)showSearchResults();else if(state.tab==='wish')render();
 el('pages').scrollTop=scroll;
 if(returnFocus?.isConnected)returnFocus.focus({preventScroll:true});else el('pages').querySelector('[data-card="'+state.selected+'"]')?.focus({preventScroll:true})
}
window.onpopstate=()=>{if(state.detail)closeDetail();else if(state.search){state.search=false;state.query='';render();el('pages').scrollTop=scrollBeforeSearch;el('searchOpen').focus()}};
el('close').onclick=()=>history.back();
document.onkeydown=e=>{if(e.key==='Escape'&&closeDetailMenu(true)){e.preventDefault();return}if(e.key==='Escape'&&!document.querySelector('dialog[open]')&&(state.search||state.detail)){e.preventDefault();history.back()}};
el('searchOpen').onclick=openSearch;
el('fan').onclick=()=>{state.fan=!state.fan;localStorage.setItem('vault-fan',state.fan);render();calendar.contentDocument?.defaultView?.refreshCovers?.()};
for(const [k,g] of Object.entries({shelf:'cards',wish:'heart',timeline:'date'})){
 const b=btn('','<span>'+icon(g)+'</span>'+t(names[k]),()=>{state.tab=k;el('pages').scrollTop=0;render()});
 b.dataset.tab=k;el('nav').append(b)
}

let viewerLoad;
function loadViewer(){
 if(!viewerLoad) viewerLoad=new Promise((resolve,reject)=>{
  const script=document.createElement('script');script.src='viewer.js';script.onload=resolve;script.onerror=()=>{script.remove();viewerLoad=null;reject(Error('Card viewer failed to load'))};document.head.append(script)
 });return viewerLoad
}
const sounds=new Map();
function play(name){
 if(localStorage.getItem('vault-sounds')!=='true')return;
 if(!sounds.has(name))sounds.set(name,new Audio(VaultLibrary.soundURL(name)||'sounds/'+name+'.wav'));
 const sound=sounds.get(name);sound.currentTime=0;sound.play().catch(()=>{});
}
function textButton(label,action,cls=''){
 const button=btn(cls,'',action);button.textContent=label;return button;
}
let directoryResults=[],directoryCount=0;
const directoryGen=generationFilter(el('directoryGen'),findGames);
function moreGames(){
 const list=el('gameList'),page=directoryResults.slice(directoryCount,directoryCount+40);
 list.querySelector('.more')?.remove();
 for(const game of page){
  const gen=directoryGen.value,editions=game.editions.filter(r=>!gen||r.gen===gen),release=editions[0];
  list.append(textButton(gameTitle(release)+' · '+editions.map(r=>'NS'+r.gen).join(' / '),()=>{
   editRecord(makeCard(release.id),state.tab==='wish');
  }));
 }
 directoryCount+=page.length;
 if(directoryCount<directoryResults.length)list.append(textButton(t('显示更多'),moreGames,'more'));
 if(!directoryResults.length)list.textContent=t('无匹配结果');
}
function findGames(){
 const term=norm(el('gameQuery').value),gen=directoryGen.value;
 directoryResults=ranked(gen?directory.filter(game=>game.byGeneration.has(gen)):directory,term,
  game=>personalDirectory.get(game)?.get(gen) || (gen?game.byGeneration.get(gen):game.lookup));
 directoryCount=0;el('gameList').replaceChildren();el('gameList').scrollTop=0;moreGames();
}
function openDirectory(query=''){
 el('gameQuery').value=query;directoryGen.reset();findGames();el('directory').showModal();
}
el('add').onclick=()=>openDirectory(state.search?state.query:'');
el('customAdd').onclick=()=>enterCustomCard(t,el('gameQuery').value,directoryGen.value,release=>{
  catalog.set(release.id,release);editRecord(makeCard(release.id),state.tab==='wish');
  el('saveForm').addEventListener('close',()=>{if(!games.has(release.game))catalog.delete(release.id)},{once:true});
});
el('gameQuery').oninput=findGames;
function closeDetailMenu(restoreFocus=false){
 if(el('detailMenu').hidden)return false;
 el('detailMore').setAttribute('aria-expanded','false');
 el('detailMenu').hidden=true;
 if(restoreFocus)el('detailMore').focus();
 return true;
}
el('detailMore').onclick=()=>{
 if(closeDetailMenu())return;
 el('detailMenu').hidden=false;
 el('detailMore').setAttribute('aria-expanded','true');
 el('detailMenu').firstElementChild?.focus({preventScroll:true});
};
document.addEventListener('pointerdown',e=>{
 if(!el('detailTools').contains(e.target))closeDetailMenu();
});
function detailActions(c){
 const saved=cardBy(c.id),actions=el('actions'),menu=el('detailMenu');
 closeDetailMenu();menu.replaceChildren();actions.replaceChildren();
 el('detailTools').hidden=!saved;
 const acquire=el('acquireWish');acquire.hidden=!saved?.wish;acquire.textContent=t('转入收藏');
 acquire.onclick=saved?.wish?()=>editRecord(c,false):null;
 if(!saved)actions.append(textButton(t('添加到收藏'),()=>editRecord(c,false)));
 if(!saved)actions.append(textButton(t('加入心愿单'),()=>editRecord(c,true)));
 if(!saved)return;
 menu.append(textButton(t('编辑'),()=>{
  closeDetailMenu(true);editRecord(c,saved.wish);
 }),textButton(t('移除'),()=>{
  closeDetailMenu(true);
  el('removeTitle').textContent=t(saved.wish?'从心愿单移除？':'从收藏中移除？');
  el('removeName').textContent=c.title;
  el('removeForm').showModal();
  el('removeYes').onclick=()=>{
   if(!persist(records.filter(r=>r.id!==c.id)))return;
   el('removeForm').close();history.back();
  };
 }));
}
el('currency').replaceChildren(...currencies.map(currency=>new Option(currency,currency)));
const syncEdition=styleSelect(el('edition'),t('卡带世代'));
const syncPackaging=styleSelect(el('physicalEdition'),t('包装版本'));
const syncMarket=styleSelect(el('market'),t('卡带地区'));
const syncCurrency=styleSelect(el('currency'),t('币种'));
const syncAddedDate=styleDate(el('addedAt'),t('上架时间'));
const syncAcquiredDate=styleDate(el('acquired'),t('购买日期'));
el('pickCode').onclick=()=>showChoices(t('卡带编号'),Array.from(el('codes').options,o=>({value:o.value,label:o.value})),el('printed').value,
 code=>{el('printed').value=code},el('pickCode'));
function updateCurrency(){
 syncCurrency();
 el('amount').step=['JPY','KRW'].includes(el('currency').value)?'1':'0.01';
}
el('currency').onchange=updateCurrency;
function editRecord(c,wish){
 const existing=records.find(r=>r.id===c.id),converting=existing?.wish&&!wish;
 let readAddedAt;
 const selectedRelease=catalog.get(c.release);
 const editions=selectedRelease.custom?[selectedRelease]:games.get(selectedRelease.game).editions;
 const dlg=el('saveForm'),field=wish?'target':'paid';
 const [currency,amount]=(existing?.[field]||((existing?.currency||defaultCurrency)+' ')).split(' ');
 el('saveTitle').textContent=t(existing?(converting?'转入收藏':'编辑'):(wish?'加入心愿单':'记录收藏'));
 el('saveGame').textContent=c.title;el('amountLabel').textContent=t(wish?'目标价':'入手价');
 el('amount').value=amount||'';el('currency').value=currency;updateCurrency();
 el('purchase').hidden=wish;el('saveError').textContent='';
 for(const key of ['acquired','source','note'])el(key).value=existing?.[key]||'';
 el('edition').replaceChildren(...editions.map(r=>new Option('NS'+r.gen,r.id)));el('edition').value=c.release;
 function pickRegion(){
  const edition=catalog.get(el('edition').value);
  readAddedAt=editAddedTime(el('addedAt'),releaseTimestamp(edition,el('market').value));
  syncAddedDate();
  const codes=[...new Set((edition.variants[dataMarket(el('market').value)]||[]).map(v=>v.code).filter(Boolean))];
  syncEdition();syncMarket();el('pickCode').hidden=!codes.length;
  el('codes').replaceChildren(...codes.map(code=>new Option(code,code)));
  el('printed').value=new Set(codes).size===1?codes[0]:'';
  const region=el('market').value;
  const names=packagingNames(edition,existing,region),field=el('physicalEdition'),previous=field.value;
  el('packagingField').hidden=!names.length;
  field.replaceChildren(new Option(t('未选择'),''),...names.map(name=>new Option(t(name),name)));
  field.value=names.includes(previous)?previous:'';
  syncPackaging();
  el('previewFan').hidden=!faceArt(edition,region).fan;
  el('previewFan').onclick=()=>{
   const sample=makeCard(edition.id,region),spec=faceSpec(sample);
   spec.code=el('printed').value.trim()||spec.code;
   for(const [id,fan] of [['originalFace',false],['fanFace',true]])el(id).replaceChildren(faceElement({...spec,fan}));
   el('fanPreview').showModal();
  };
 }
 function pickEdition(region){
  const release=catalog.get(el('edition').value),original=existing?.release===release.id?existing:null;
  const known=releaseMarkets(release,original?.region);
  const others=Object.keys(regions).filter(m=>!known.includes(m));
  const options=[...known,...others].map(m=>{
   const option=new Option(t(regions[m]),m);
   if(!known.includes(m))option.dataset.detail=t('暂无发行资料');
   return option;
  });
  el('market').replaceChildren(new Option(t('地区未记录'),''),...options);
  el('market').value=region||'';
  el('physicalEdition').replaceChildren();
  pickRegion();
  if(original?.physicalEdition){el('physicalEdition').value=original.physicalEdition;syncPackaging()}
 }
 el('edition').onchange=()=>pickEdition('');el('market').onchange=pickRegion;
 pickEdition(c.region);
 if(existing&&!converting)readAddedAt=editAddedTime(el('addedAt'),existing.addedAt);
 syncAddedDate();syncAcquiredDate();
 if(existing)el('printed').value=existing.printedCode||'';
 dlg.showModal();dlg.scrollTop=0;
 dlg.querySelector('form').onsubmit=e=>{
  e.preventDefault();
  const release=el('edition').value,region=el('market').value;
  const physicalEdition=el('physicalEdition').value.trim();
  if(wish&&records.some(r=>r.id!==existing?.id&&r.wish&&r.release===release&&(r.region||'')===region&&physicalEditionKey(r.physicalEdition)===physicalEditionKey(physicalEdition))){
   el('saveError').textContent=t('这个版本已在心愿单中。');return;
  }
  const entry={...existing,id:existing?.id||crypto.randomUUID().toUpperCase(),release,region,wish,
   currency:el('currency').value,printedCode:el('printed').value.trim().toUpperCase()};
  delete entry.pcb;
  if(selectedRelease.custom)entry.custom=selectedRelease.custom;
  if(physicalEdition)entry.physicalEdition=physicalEdition;else delete entry.physicalEdition;
  const pattern=catalog.get(release).gen===1?/^L[A-D]-[A-Z0-9]-[A-Z0-9]{5}-[A-Z0-9]{3,4}$/:/^L[BNP]-[A-Z0-9]{5}-[A-Z0-9]{3,4}-[A-Z0-9]$/;
  if(entry.printedCode&&!pattern.test(entry.printedCode)&&!Array.from(el('codes').options).some(o=>o.value===entry.printedCode)){
   el('saveError').textContent=t('请按卡面格式填写完整编号。');return;
  }
  try{entry[field]=money(el('amount').value,entry.currency)}catch(error){el('saveError').textContent=t(error.message);return}
  if(!wish){
   for(const key of ['acquired','source','note'])entry[key]=el(key).value.trim();
   entry.addedAt=readAddedAt();
   if(!existing||converting)entry.createdAt=Date.now();
  }
  if(!persist(existing?records.map(r=>r.id===existing.id?entry:r):[...records,entry]))return;
  dlg.close();el('directory').close();
  state.selected=entry.id;state.gen=0;
  if(state.detail){openDetail(cardBy(entry.id),false);return}
  state.tab=wish?'wish':'shelf';render();el('pages').scrollTop=0;
 };
}
window.showRelease=(release,region)=>{if(catalog.has(release))openDetail(makeCard(release,region))};
calendar.title=t('发售时间线');
document.querySelectorAll('[data-close]').forEach(b=>{
 b.setAttribute('aria-label',t('关闭'));b.onclick=()=>b.closest('dialog').close();
});
el('removeNo').onclick=()=>el('removeForm').close();el('cancelSave').onclick=()=>el('saveForm').close();
let pendingEntryLink=null,activeEntryLink=null;
window.receiveEntryLink=raw=>{
 let url;try{url=new URL(raw)}catch{return}
 if(url.protocol==='nsvault:' && url.host==='sync' && url.pathname==='/pair'){
  const code=url.searchParams.get('code')||'',address=url.searchParams.get('address')||'';
  if(!/^[A-Z2-7]{10}-[0-9]{6}$/.test(code) || address.length>64)return;
  if(document.querySelector('dialog[open]:not(#options)')){notice(t('请先关闭当前窗口'));return}
  if(!el('options').open)openPreferences();
  el('deviceSync').dispatchEvent(new CustomEvent('vault-pair-invitation',{detail:{code,address}}));return;
 }
 if(url.protocol!=='nsvault:'||url.host!=='collection' ||url.pathname!=='/add')return;
 const fields=url.searchParams;
 if(['game','gen','region'].some(key=>fields.getAll(key).length!==1))return;
 const release=fields.get('game')+'.'+fields.get('gen'),region=fields.get('region');
 if(!catalog.has(release)||!Object.hasOwn(regions,region))return;
 const key=release+'-'+region;
 if(el('saveForm').open){
  if(key!==activeEntryLink)pendingEntryLink=raw;
  return;
 }
 activeEntryLink=key;editRecord(makeCard(release,region),false);
};
el('saveForm').addEventListener('close',()=>{
 activeEntryLink=null;
 const next=pendingEntryLink;pendingEntryLink=null;
 if(next)window.receiveEntryLink(next);
});
function showSort(){
 const rows=Object.entries(sortKeys).map(([key,label])=>{
  const row=document.createElement('div');
  for(const [text,sign] of [[t(label),1],['↑',1],['↓',-1]]){
   const b=textButton(text,()=>{
    sort=key;dir=sign;localStorage.setItem('sort-key',key);localStorage.setItem('sort-dir',String(sign));
    syncLibrary();el('ordering').close();render();
   });
   b.classList.toggle('on',key===sort&&(text===t(label)||dir===sign));
   b.setAttribute('aria-label',t(label)+' '+t(sign===1?'升序':'降序'));row.append(b);
  }
  return row;
 });
 el('sortChoices').replaceChildren(...rows);el('ordering').showModal();
}
el('sortBtn').textContent=t('排序');el('sortBtn').insertAdjacentHTML('beforeend',icon('sort'));el('sortBtn').onclick=showSort;
const languages = {'zh-Hans':'简体中文','zh-Hant':'繁體中文',en:'English',ja:'日本語',ko:'한국어'};
el('currentLanguage').textContent=languages[language];
function openPreferences(){
 el('options').showModal();
}
el('settingsBtn').onclick=openPreferences;
el('chooseLanguage').onclick=()=>{
 const options=Object.entries(languages).map(([value,label])=>({value,label,lang:value}));
 showChoices(t('语言'),options,language,code=>{
  if(code===language)return;
  localStorage.setItem('vault-language',code);
  sessionStorage.setItem('reopen-preferences','1');
  location.reload();
 },el('chooseLanguage'));
};
if(sessionStorage.getItem('reopen-preferences')){
 sessionStorage.removeItem('reopen-preferences');
 openPreferences();
}
el('sounds').checked=localStorage.getItem('vault-sounds')==='true';
el('coverMode').textContent=t(crop?'平铺':'蒙层');
el('coverLayout').onclick=()=>{
 crop=!crop;localStorage.setItem('vault-cover-layout',crop?'crop':'overlay');el('coverMode').textContent=t(crop?'平铺':'蒙层');
 shelfFan=null;indexCards=null;render();calendar.contentDocument?.defaultView?.refreshCovers?.();
};
el('customSounds').hidden=!el('sounds').checked;
el('sounds').onchange=e=>{
 localStorage.setItem('vault-sounds',e.target.checked);el('customSounds').hidden=!e.target.checked;
 if(!e.target.checked)for(const sound of sounds.values())sound.pause();
};
for(const item of el('customSounds').querySelectorAll('[data-sound]'))item.onclick=()=>VaultLibrary.chooseSound(item.dataset.sound);
window.soundChanged=()=>{for(const sound of sounds.values())sound.pause();sounds.clear()};
el('resetSound').onclick=()=>{VaultLibrary.resetSounds();soundChanged()};
const systemDark=matchMedia('(prefers-color-scheme:dark)');
let theme=localStorage.getItem('vault-theme')||'system';
const themeChoices=document.querySelectorAll('#options [data-theme]');
function setTheme(){
 const dark=theme==='dark'||(theme==='system'&&(VaultLibrary.systemDark?.()??systemDark.matches));
 VaultLibrary.setAppearance?.(dark);document.documentElement.classList.toggle('dark',dark);calendar.contentDocument?.documentElement?.classList.toggle('dark',dark);
 for(const button of themeChoices)button.setAttribute('aria-pressed',String(button.dataset.theme===theme));
}
for(const button of themeChoices)button.onclick=()=>{
 theme=button.dataset.theme;localStorage.setItem('vault-theme',theme);setTheme();
};
window.refreshAppearance=setTheme;
systemDark.addEventListener('change',setTheme);calendar.addEventListener('load',setTheme);setTheme();
function notice(text,accept){
 el('noticeText').textContent=text;
 el('noticeCancel').hidden=!accept;el('noticeCancel').onclick=()=>el('notice').close();
 el('noticeOK').textContent=t(accept?'合并导入':'关闭');
 el('noticeOK').onclick=()=>{el('notice').close();accept?.()};
 if(!el('notice').open)el('notice').showModal();
}
window.backupNotice=msg=>notice(t(msg));
el('exportBtn').onclick=()=>{
 try{VaultLibrary.exportFile(JSON.stringify(exportBackup(records),null,2));diagnostic('backup.export',{result:'started',count:records.length})}
 catch(e){diagnostic('backup.export',{result:'failed'});backupNotice(e.message)}
};
el('exportDiagnostics').onclick=()=>{
 try{
  const content=diagnosticsJSON(VaultLibrary.version());
  if(VaultLibrary.exportDiagnostics)VaultLibrary.exportDiagnostics(content);
  else {
   const url=URL.createObjectURL(new Blob([content],{type:'application/json'}));
   const link=document.createElement('a');link.href=url;link.download='NSVault-diagnostics.json';link.click();
   setTimeout(()=>URL.revokeObjectURL(url),1000);
  }
 }catch{backupNotice('无法导出诊断日志')}
};
el('importBtn').onclick=()=>VaultLibrary.importFile();
window.receiveBackup=text=>{
 try{
  const merged=mergeBackup(records,importBackup(JSON.parse(text),catalog));
  diagnostic('backup.import',{result:'ok',count:merged.added});
  if(!merged.added){backupNotice(t('新增记录')+' · 0');return}
  notice(t('合并导入')+'？ '+t('新增记录')+' · '+merged.added,()=>{if(persist(merged.records))render()});
 }catch{diagnostic('backup.import',{result:'failed'});backupNotice('文件中有无法识别的收藏记录，请检查备份文件。')}
};
window.vaultBack=()=>{
 if(dismissAlbumLayer())return true;
 const customForm=document.querySelector('.custom-card-form[open]');if(customForm){customForm.close();return true}
 if(closeDetailMenu(true))return true;
 if(dismissChoices())return true;
 if(el('notice').open){el('notice').close();return true}
 for(const id of ['datePicker','updatePrompt','removeForm','fanPreview','saveForm','directory','ordering','options'])if(el(id).open){el(id).close();return true}
 if(state.detail||state.search){history.back();return true}
 if(state.tab==='timeline'&&calendar.contentDocument?.defaultView?.calendarBack?.())return true;
 if(state.tab!=='shelf'){state.tab='shelf';render();return true}return false;
};

function layout(){
 const next=innerWidth>=720 || (innerWidth>=480 && innerWidth>innerHeight);
 wide=next;
}
window.addEventListener('resize',layout);render();layout();

import('./update.js');

import {deviceSync} from './device-sync.js';
deviceSync({host:el('deviceSync'),t,read:()=>exportBackup(records),titleFor:id=>{const r=catalog.get(id+'.1')||catalog.get(id+'.2');return r?gameTitle(r):id},
 blocked:()=>el('saveForm').open || el('removeForm').open || !!document.querySelector('.album-preview[open]'),
 apply:doc=>{
  const next=importBackup(doc,catalog);
  if(!persist(next))throw Error('storage');
  render();
  if(state.detail){const card=cardBy(state.detail);if(card)openDetail(card,false);else history.back()}
 }});

VaultLibrary.entryReady?.();
