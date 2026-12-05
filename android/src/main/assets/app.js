import {compareCopies} from './collection-sort.js';
import {generationFilter} from './generation-filter.js';
import {enterCustomCard,savedCustomReleases} from './custom-card.js';
import {showAlbum, closeAlbum, dismissAlbumLayer} from './album.js';
import {ranked,searchEntry,searchRecordEntry} from './catalog-search.js';
import {styleSelect,choose as showChoices,dismissChoices} from './choices.js';
import {cardLabel,faceArt,paintFace,faceElement} from './card-face.js';
import {bindCardGloss} from './card-gloss.js';
import { editAddedTime, displayAddedTime, currencies, money, exportBackup, importBackup, mergeBackup, physicalEditionKey } from './library.js';
import {language, defaultCurrency, t, gameTitle, localize} from './locale.js';
import {platform, preference} from './platform.js';
localize();
const el = id => document.getElementById(id);
const glyphs = {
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
const regions={HK:'港版',TW:'台版',ASI:'亚洲版',AUS:'澳版',CHN:'国行版',CHT:'港台版',EUR:'欧版',JPN:'日版',KOR:'韩版',USA:'美版'};
const releases=await fetch('releases.json').then(r=>r.json());
window.timelineCatalog=releases;
const catalog=new Map(releases.map(r=>[r.id,r]));

const storageKey='vault-library-v1';
const saved=platform.native ? '' : VaultLibrary.read() || localStorage.getItem(storageKey);
let records=platform.native ? platform.initial.records : saved?JSON.parse(saved):[];
if(!Array.isArray(records))throw new Error('Invalid library');
const migrated=records.some(r=>!r.id);
for(const record of records){
 record.id??=crypto.randomUUID().toUpperCase();
}
const writeLibrary=next=>platform.native ? platform.replace(next) : VaultLibrary.write(JSON.stringify(next));
if(migrated && !await writeLibrary(records))throw new Error('Migration failed');
let writes=Promise.resolve(),saving=0;
function setRecords(next){
 records=next;
 syncLibrary();document.dispatchEvent(new Event('vault-sync-dirty'));
}
function persist(update, {replay=true}={}){
 saving++;
 const task=writes.then(async()=>{
  try{
   let next=update(records);
   try{
    if(!await writeLibrary(next))throw Error('storage');
   }catch(error){
    if(!platform.native || error.code!=='stale-revision')throw error;
    setRecords(await platform.refresh());render();
    if(!replay)return false;
    next=update(records);
    await writeLibrary(next);
   }
   setRecords(next);return true;
  }catch(error){
   const messages={'missing-copy':'这份卡带已被移除。','duplicate-wish':'这个版本已在心愿单中。'};
   notice(t(error.code==='busy'?'收藏正在更新，请重试。':messages[error.message]||'保存失败，请检查设备剩余空间后重试。'));
   return false;
  }finally{saving--}
 });
 writes=task;
 return task;
}
async function savePreference(key,value){
 try{await platform.setPreference(key,value);return true}
 catch{notice(t('保存失败，请检查设备剩余空间后重试。'));return false}
}
async function nativeAction(op,payload,errorMessage){
 try{return await platform.request(op,payload)}
 catch(error){if(error.code!=='cancelled')notice(t(errorMessage))}
}
const dataMarket=region=>['HK','TW'].includes(region)?'CHT':region;
function makeCard(release,region=''){
 const r=catalog.get(release);
 return {id:release+'-'+region,release,region,title:gameTitle(r),english:r.english,code:cardLabel(r,region),
  aliases:r.terms,generation:r.gen,date:r.dates[dataMarket(region)]||'—'};
}
const sortKeys={added:'添加时间',price:'价格（按币种）',purchased:'购买时间',name:'名称'};
let sort=preference('sort-key')||'added',dir=Number(preference('sort-dir'))||1;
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
let directory=[...games.values()].sort((a,b)=>collator.compare(gameTitle(a.editions[0]),gameTitle(b.editions[0])));
const personalDirectory=new Map();
const cards=[],owned=[],wishes=[];
function syncLibrary(){
 cards.length=owned.length=wishes.length=0;
 personalDirectory.clear();
 for(const [id,game] of games)if(game.editions[0].custom){games.delete(id);catalog.delete(game.editions[0].id)}
 directory=directory.filter(g=>!g.editions[0].custom);
 for(const release of savedCustomReleases(records)){
  catalog.set(release.id,release);
  const lookup=searchEntry(release,release.name),game={editions:[release],terms:[release.name],lookup,byGeneration:new Map([[release.gen,lookup]])};
  games.set(release.game,game);directory.push(game);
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
 owned.sort((a,b)=>compareCopies(a,b,sort,dir,collator));
}
syncLibrary();
const names={shelf:'陈列架',wish:'心愿单',timeline:'发售时间线'};
const state={tab:'shelf',gen:0,selected:owned[0]?.id,fan:preference('vault-fan')==='true',search:false,query:'',detail:null};
let wide=false,viewer,modelCard,version=0,returnFocus,scrollBeforeSearch=0;
let crop=preference('vault-cover-layout')==='crop';
const faceSpec=c=>({release:catalog.get(c.release),region:c.region,code:c.code,crop,fan:state.fan,language});
window.timelineFaceSpec=(release,region)=>faceSpec(makeCard(release,region));
const norm=s=>s.normalize('NFKC').toLowerCase().trim();
const cardBy=id=>cards.find(c=>c.id===id);
const market=c=>t(regions[c.region]||'地区未记录');
const pool=()=>state.tab==='shelf'?owned:state.tab==='wish'?wishes:cards;
const filtered=()=>pool().filter(c=>!state.gen||state.gen===c.generation);
function btn(cls,html,fn){const b=document.createElement('button');b.className=cls;b.innerHTML=html;b.onclick=fn;return b}
function row(c,grid,action,detailArrow=false){
 const selected=c.id===state.selected;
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
let indexCards,indexFan;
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
 if(index!==shown)play('shelf-step');
 updateCaption(index);
 scrollToCard(index,false);
 paintStack(index);
 if(!wide)el('pages').scrollTo({top:0,behavior:'auto'});
}
function updateCaption(index){
 const card=shelfCards[index];if(!card)return;
 const previous=el('items').children[shown];
 if(previous){previous.classList.remove('on');previous.setAttribute('aria-current','false')}
 shown=index;state.selected=card.id;
 const row=el('items').children[index];
 if(row?.dataset.card===card.id){row.classList.add('on');row.setAttribute('aria-current','true')}
 el('meta').textContent='NS'+card.generation+'　·　'+market(card)+'　　'+(index+1)+' / '+shelfCards.length;
 el('featured').textContent=card.title;
 el('showDetail').onclick=()=>openDetail(card);
}
const stack=el('stack'),faces=new Map();
let faceWidth=0,visibleRadius=0,paintFrame=0;
function paintStack(position){
 if(!faceWidth||!shelfCards.length)return;
 const start=Math.max(0,Math.ceil(position-visibleRadius)),end=Math.min(shelfCards.length-1,Math.floor(position+visibleRadius));
 for(const [i,face] of faces){
  if(i<start||i>end){face.remove();faces.delete(i)}
 }
 for(let i=start;i<=end;i++){
  const d=i-position,dist=Math.abs(d),near=Math.min(dist,1),turn=near*near*(3-2*near);
  const side=Math.sign(d),angle=-side*55*turn,scale=1-turn*.086;
  const dx=side*faceWidth*(near*.93+Math.max(0,dist-1)*.34);
  let face=faces.get(i);
  if(!face){
   const img=faceElement(faceSpec(shelfCards[i]));
   face=document.createElement('span');face.className='face';face.dataset.index=i;
   if(shelfCards[i].generation===2)face.style.setProperty('--shell','#951829');
   face.append(img);stack.append(face);faces.set(i,face);
  }
  face.style.zIndex=1000-Math.round(dist*10);
  face.style.setProperty('--lip',(-Math.tan(angle*Math.PI/180)*faceWidth*.058).toFixed(2)+'px');
  face.style.transform='translate(-50%,-50%) translateX('+dx+'px) perspective('+faceWidth*4.2+'px) rotateY('+angle+'deg) scale('+scale+')';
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
 step=Math.max(1,Math.round(faceWidth*.82));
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
bindCardGloss(rail,e=>faces.get(hitShelfCard(e.clientX,e.clientY))?.querySelector('vault-face'),{touch:true});
bindCardGloss(el('other'),e=>e.target.closest('.gridcard vault-face'),{touch:true});
rail.addEventListener('click',event=>{
 const i=event.detail===0 ? event.target.closest('.tile')?.dataset.index : hitShelfCard(event.clientX,event.clientY);
 if(i===undefined)return;
 if(Number(i)===shown)openDetail(shelfCards[i]);else scrollToCard(Number(i),true);
});
function shelf(items,c){
 const index=items.indexOf(c);
 if(shelfFan!==state.fan||items.length!==shelfCards.length||items.some((card,i)=>card!==shelfCards[i])){
  shelfFan=state.fan;shelfCards=items;faces.clear();stack.replaceChildren();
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
function render(){
 const cal=state.tab==='timeline';el('calendar').hidden=!cal;el('pages').hidden=cal;
 if(cal&&!el('calendar').hasAttribute('src'))el('calendar').src='calendar.html';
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
  el('fields').append(textButton(t('查看发售来源'),()=>platform.native
   ? nativeAction('links.openSource',{url:source},'无法打开链接。') : VaultLibrary.openSource(source),'back'));
 }
 const albumAvailable=!c.wish&&(!platform.native||platform.initial.capabilities?.media!==false);
 el('gameAlbum').hidden=!albumAvailable;
 if(albumAvailable)showAlbum(el('gameAlbum'),currentRelease.game,t);else closeAlbum(el('gameAlbum'));
 detailActions(c);
 await showDetailModel(c,v);
}
function releaseDetailModel(){
 if(!platform.native){viewer?.close();return}
 const previous=viewer;viewer=null;
 previous?.dispose();
 el('model').classList.remove('model-ready');
}
async function showDetailModel(c,v){
 modelCard=c;
 const stage=el('model'), poster=el('flat'), spec=faceSpec(c);
 releaseDetailModel();
 stage.classList.remove('model-ready');
 poster.replaceChildren();
 const selectedFace=shelfCards[shown]?.id===c.id ? faces.get(shown)?.querySelector('vault-face') : null;
 const source=selectedFace || document.querySelector('[data-card="'+CSS.escape(c.id)+'"] vault-face')
  || el('calendar').contentDocument?.querySelector('#items [data-id="'+CSS.escape(c.release)+'"] vault-face');
 if(source?.spec?.code===spec.code && source.spec.crop===spec.crop && source.spec.fan===spec.fan){
  const image=source.querySelector('canvas');
  if(image){
   const preview=document.createElement('canvas');
   preview.width=image.width;preview.height=image.height;
   preview.getContext('2d').drawImage(image,0,0);poster.append(preview);
  }
 }
 el('hint').textContent=t('正在载入模型…');
 const width=Math.min(1344,Math.max(672,Math.ceil(stage.clientHeight*devicePixelRatio*672/992)));
 const face=paintFace(spec,false,width).then(image=>{
  if(version===v)poster.replaceChildren(image);
  return image;
 });
 try{
  const [texture]=await Promise.all([face,loadViewer()]);
  if(version!==v || (platform.native&&document.hidden))return;
  if(!viewer){
   viewer=new AndroidViewer.Viewer(stage, {animateReset:true});
   if(platform.native){
    const current=viewer;
    current.renderer.domElement.addEventListener('webglcontextlost',()=>{
     if(viewer!==current || version!==v)return;
     releaseDetailModel();el('hint').textContent=t('当前设备显示卡带正面');
    },{once:true});
   }
  }
  await viewer.show(c,texture);
  // The viewer schedules its first draw with requestAnimationFrame. Swap layers in
  // the same paint cycle, after that draw and only for the still-open cartridge.
  requestAnimationFrame(()=>{
   if(version!==v)return;
   if(!viewer)return;
   stage.classList.add('model-ready');if(!platform.native)poster.replaceChildren();
   el('hint').textContent=t('单指拖动看背面 · 双击回正');
  });
 }catch{
  if(version===v)el('hint').textContent=t('当前设备显示卡带正面');
 }
}
function closeDetail(){
 closeAlbum(el('gameAlbum'));play('close-card');++version;releaseDetailModel();state.detail=null;el('app').inert=false;el('detail').hidden=true;
 const scroll=el('pages').scrollTop;
 if(!state.search&&state.tab==='shelf')render();
 else if(state.search)showSearchResults();else if(state.tab==='wish')render();
 el('pages').scrollTop=scroll;
 if(returnFocus?.isConnected)returnFocus.focus({preventScroll:true});else el('pages').querySelector('[data-card="'+state.selected+'"]')?.focus({preventScroll:true})
}
if(platform.native)document.addEventListener('visibilitychange',()=>{
 if(!state.detail)return;
 if(document.hidden){++version;releaseDetailModel();return}
 if(modelCard)showDetailModel(modelCard,++version);
});
window.onpopstate=()=>{if(state.detail)closeDetail();else if(state.search){state.search=false;state.query='';render();el('pages').scrollTop=scrollBeforeSearch;el('searchOpen').focus()}};
el('close').onclick=()=>history.back();
document.onkeydown=e=>{if(e.key==='Escape'&&closeDetailMenu(true)){e.preventDefault();return}if(e.key==='Escape'&&!document.querySelector('dialog[open]')&&(state.search||state.detail)){e.preventDefault();history.back()}};
el('searchOpen').onclick=openSearch;
el('fan').onclick=async()=>{
 const next=!state.fan;
 if(await savePreference('vault-fan',next)){state.fan=next;render();el('calendar').contentWindow?.refreshCovers?.()}
};
for(const [k,g] of Object.entries({shelf:'cards',wish:'heart',timeline:'date'})){
 const b=btn('','<span>'+icon(g)+'</span>'+t(names[k]),()=>{state.tab=k;el('pages').scrollTop=0;render()});
 b.dataset.tab=k;el('nav').append(b)
}

let viewerLoad;
function loadViewer(){
 if(!viewerLoad) viewerLoad=new Promise((resolve,reject)=>{
  const script=document.createElement('script');script.src='viewer.js';script.onload=resolve;script.onerror=()=>{viewerLoad=null;reject()};document.head.append(script)
 });return viewerLoad
}
const sounds=new Map();
function play(name){
 if(preference('vault-sounds')!=='true')return;
 const source=(platform.native?platform.soundURL(name):VaultLibrary.soundURL(name))||'sounds/'+name+'.wav';
 const cached=sounds.get(name);
 if(cached?.getAttribute('src')!==source){cached?.pause();sounds.set(name,new Audio(source))}
 const sound=sounds.get(name);sound.currentTime=0;sound.play().catch(()=>{});
}
if(platform.native){
 const renewSounds=()=>{if(!document.hidden)platform.refreshSounds()?.catch(()=>{})};
 document.addEventListener('visibilitychange',renewSounds);
 // The loopback resource server keeps registered URLs alive for 30 minutes.
 setInterval(renewSounds,20*60*1000);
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
},platform.native?()=>platform.request('documents.pickCover'):null);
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
  el('removeYes').onclick=async()=>{
   const button=el('removeYes');button.disabled=true;
   try{if(await persist(rows=>rows.filter(r=>r.id!==c.id))){el('removeForm').close();history.back()}}
   finally{button.disabled=false}
  };
 }));
}
el('currency').replaceChildren(...currencies.map(currency=>new Option(currency,currency)));
const syncEdition=styleSelect(el('edition'),t('卡带世代'));
const syncMarket=styleSelect(el('market'),t('卡带地区'));
const syncCurrency=styleSelect(el('currency'),t('币种'));
el('pickCode').onclick=()=>showChoices(t('卡带编号'),Array.from(el('codes').options,o=>({value:o.value,label:o.value})),el('printed').value,
 code=>{el('printed').value=code},el('pickCode'));
function updateCurrency(){
 syncCurrency();
 el('amount').step=['JPY','KRW'].includes(el('currency').value)?'1':'0.01';
}
el('currency').onchange=updateCurrency;
function editRecord(c,wish){
 const existing=records.find(r=>r.id===c.id),converting=existing?.wish&&!wish;
 const readAddedAt=editAddedTime(el('addedAt'),!existing||converting?Date.now():existing.addedAt);
 const selectedRelease=catalog.get(c.release);
 const editions=selectedRelease.custom?[selectedRelease]:games.get(selectedRelease.game).editions;
 const dlg=el('saveForm'),field=wish?'target':'paid';
 const [currency,amount]=(existing?.[field]||((existing?.currency||defaultCurrency)+' ')).split(' ');
 el('saveTitle').textContent=t(existing?(converting?'转入收藏':'编辑'):(wish?'加入心愿单':'记录收藏'));
 el('saveGame').textContent=c.title;el('amountLabel').textContent=t(wish?'目标价':'入手价');
 el('amount').value=amount||'';el('currency').value=currency;updateCurrency();
 el('purchase').hidden=wish;el('saveError').textContent='';
 el('physicalEdition').value=existing?.physicalEdition||'';
 for(const key of ['acquired','source','note'])el(key).value=existing?.[key]||'';
 el('edition').replaceChildren(...editions.map(r=>new Option('NS'+r.gen,r.id)));el('edition').value=c.release;
 function pickRegion(){
  const edition=catalog.get(el('edition').value);
  const codes=[...new Set((edition.variants[dataMarket(el('market').value)]||[]).map(v=>v.code).filter(Boolean))];
  syncEdition();syncMarket();el('pickCode').hidden=!codes.length;
  el('codes').replaceChildren(...codes.map(code=>new Option(code,code)));
  el('printed').value=new Set(codes).size===1?codes[0]:'';
  const region=el('market').value,packaging=edition.regional[dataMarket(region)]?.package;
  el('regionalPackage').textContent=packaging?t(packaging):'';
  el('regionalPackage').hidden=!packaging;
  el('previewFan').hidden=!faceArt(edition,region).fan;
  el('previewFan').onclick=()=>{
   const sample=makeCard(edition.id,region),spec=faceSpec(sample);
   spec.code=el('printed').value.trim()||spec.code;
   for(const [id,fan] of [['originalFace',false],['fanFace',true]])el(id).replaceChildren(faceElement({...spec,fan}));
   el('fanPreview').showModal();
  };
 }
 function pickEdition(region){
  el('market').replaceChildren(new Option(t('地区未记录'),''),...Object.keys(regions).map(m=>new Option(t(regions[m]),m)));
  el('market').value=region;pickRegion();
  const presets=catalog.get(el('edition').value).physicalEditions||[];
  el('pickPhysical').hidden=!presets.length;
  el('pickPhysical').onclick=()=>showChoices(t('实体版本'),presets.map(p=>({value:p.name,label:p.name})),
   el('physicalEdition').value,name=>{el('physicalEdition').value=name},el('pickPhysical'));
 }
 el('edition').onchange=()=>{el('physicalEdition').value='';pickEdition(el('market').value)};el('market').onchange=pickRegion;
 pickEdition(c.region);
 if(existing?.printedCode)el('printed').value=existing.printedCode;
 dlg.showModal();dlg.scrollTop=0;
 dlg.querySelector('form').onsubmit=async e=>{
  e.preventDefault();
  const release=el('edition').value,region=el('market').value;
  const physicalEdition=el('physicalEdition').value.trim();
  const duplicateWish=rows=>wish&&rows.some(r=>r.id!==existing?.id&&r.wish&&r.release===release&&(r.region||'')===region&&physicalEditionKey(r.physicalEdition)===physicalEditionKey(physicalEdition));
  if(duplicateWish(records)){
   el('saveError').textContent=t('这个版本已在心愿单中。');return;
  }
  const entry={...existing,id:existing?.id||crypto.randomUUID().toUpperCase(),release,region,wish,
   currency:el('currency').value,printedCode:el('printed').value.trim().toUpperCase()};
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
  }
  const submit=dlg.querySelector('button[type=submit]');
  if(saving)return;
  if(submit)submit.disabled=true;
  let saved;
  try{
   saved=await persist(rows=>{
    if(duplicateWish(rows))throw Error('duplicate-wish');
    if(!existing)return [...rows,entry];
    if(!rows.some(r=>r.id===existing.id))throw Error('missing-copy');
    // Reapply only the fields changed in the form if the native revision advanced.
    const changes=new Set([...Object.keys(existing),...Object.keys(entry)].filter(key=>existing[key]!==entry[key]));
    return rows.map(row=>{
     if(row.id!==existing.id)return row;
     const next={...row};
     for(const key of changes){if(Object.hasOwn(entry,key))next[key]=entry[key];else delete next[key]}
     return next;
    });
   });
  }finally{if(submit)submit.disabled=false}
  if(!saved)return;
  dlg.close();el('directory').close();
  state.selected=entry.id;state.gen=0;
  if(state.detail){openDetail(cardBy(entry.id),false);return}
  state.tab=wish?'wish':'shelf';render();el('pages').scrollTop=0;
 };
}
window.showRelease=(release,region)=>{if(catalog.has(release))openDetail(makeCard(release,region))};
el('calendar').title=t('发售时间线');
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
   const b=textButton(text,async()=>{
    if(!await savePreference('sort-key',key) || !await savePreference('sort-dir',sign))return;
    sort=key;dir=sign;
    syncLibrary();el('ordering').close();render();
   });
   b.classList.toggle('on',key===sort&&(text===t(label)||dir===sign));
   b.setAttribute('aria-label',t(label)+' '+t(sign===1?'升序':'降序'));row.append(b);
  }
  return row;
 });
 el('sortChoices').replaceChildren(...rows);el('ordering').showModal();
}
el('sortBtn').textContent=t('排序')+' ↕';el('sortBtn').onclick=showSort;
const languages = {'zh-Hans':'简体中文','zh-Hant':'繁體中文',en:'English',ja:'日本語',ko:'한국어'};
el('currentLanguage').textContent=languages[language];
function showPreferences(languagePage=false) {
 el('prefsHome').hidden=languagePage;
 el('languagePage').hidden=!languagePage;
 el('prefsBack').hidden=!languagePage;
 el('prefsTitle').textContent=t(languagePage?'语言':'设置');
}
function openPreferences(){
 showPreferences();
 el('options').showModal();
 el('prefsTitle').focus();
}
function backToPreferences(){
 showPreferences();
 el('chooseLanguage').focus();
}
el('settingsBtn').onclick=openPreferences;
el('chooseLanguage').onclick=()=>{
 showPreferences(true);
 el('languageChoices').querySelector('[aria-pressed=true]').focus();
};
el('prefsBack').onclick=backToPreferences;
el('options').addEventListener('cancel',event=>{
 if(!el('languagePage').hidden){event.preventDefault();backToPreferences()}
});
for(const [code,name] of Object.entries(languages)){
 const option=textButton(name,async()=>{
  if(code===language){backToPreferences();return}
  if(!await savePreference('vault-language',code))return;
  sessionStorage.setItem('reopen-preferences','1');
  location.reload();
 });
 option.className='prefs-row language-choice';
 option.lang=code;
 option.setAttribute('aria-pressed',String(code===language));
 if(code===language)option.insertAdjacentHTML('beforeend',icon('check'));
 el('languageChoices').append(option);
}
if(sessionStorage.getItem('reopen-preferences')){
 sessionStorage.removeItem('reopen-preferences');
 openPreferences();
}
el('sounds').checked=preference('vault-sounds')==='true';
el('coverMode').textContent=t(crop?'平铺':'蒙层');
el('coverLayout').onclick=async()=>{
 const next=!crop;
 if(!await savePreference('vault-cover-layout',next?'crop':'overlay'))return;
 crop=next;el('coverMode').textContent=t(crop?'平铺':'蒙层');
 shelfFan=null;indexCards=null;render();el('calendar').contentWindow?.refreshCovers?.();
};
el('customSounds').hidden=!el('sounds').checked;
el('sounds').onchange=async e=>{
 const input=e.target,checked=input.checked;input.disabled=true;
 try{
  if(!await savePreference('vault-sounds',checked)){input.checked=!checked;return}
  el('customSounds').hidden=!checked;
  if(!checked)for(const sound of sounds.values())sound.pause();
 }finally{input.disabled=false}
};
window.soundChanged=()=>{for(const sound of sounds.values())sound.pause();sounds.clear()};
async function soundSetting(action){
 try{await action();window.soundChanged()}
 catch(error){if(error.code!=='cancelled')notice(t('无法读取所选音效。'))}
}
for(const item of el('customSounds').querySelectorAll('[data-sound]'))item.onclick=()=>platform.native
 ? soundSetting(()=>platform.chooseSound(item.dataset.sound)) : VaultLibrary.chooseSound(item.dataset.sound);
el('resetSound').onclick=()=>platform.native ? soundSetting(platform.resetSounds) : (VaultLibrary.resetSounds(),window.soundChanged());
const systemDark=matchMedia('(prefers-color-scheme:dark)');
let theme=preference('vault-theme')||'system';
const themeChoices=document.querySelectorAll('#options [data-theme]');
function setTheme(){
 const osDark=platform.native?systemDark.matches:(VaultLibrary.systemDark?.()??systemDark.matches);
 const dark=theme==='dark'||(theme==='system'&&osDark);
 if(!platform.native)VaultLibrary.setAppearance?.(dark);
 document.documentElement.classList.toggle('dark',dark);el('calendar').contentDocument?.documentElement.classList.toggle('dark',dark);
 for(const button of themeChoices)button.setAttribute('aria-pressed',String(button.dataset.theme===theme));
}
for(const button of themeChoices)button.onclick=async()=>{
 const next=button.dataset.theme;
 if(await savePreference('vault-theme',next)){theme=next;setTheme()}
};
window.refreshAppearance=setTheme;
systemDark.addEventListener('change',setTheme);el('calendar').addEventListener('load',setTheme);setTheme();
function notice(text,accept){
 el('noticeText').textContent=text;
 el('noticeCancel').hidden=!accept;el('noticeCancel').onclick=()=>el('notice').close();
 el('noticeOK').textContent=t(accept?'合并导入':'关闭');
 el('noticeOK').onclick=()=>{el('notice').close();accept?.()};
 if(!el('notice').open)el('notice').showModal();
}
window.backupNotice=msg=>notice(t(msg));
el('exportBtn').onclick=async()=>{
 try{
  const text=JSON.stringify(exportBackup(records),null,2);
  if(platform.native){await platform.request('documents.exportBackup',{text});backupNotice('已导出收藏备份')}
  else VaultLibrary.exportFile(text);
 }catch(error){if(error.code!=='cancelled')backupNotice('读写备份失败')}
};
el('importBtn').onclick=async()=>{
 if(!platform.native){VaultLibrary.importFile();return}
 try{window.receiveBackup(await platform.request('documents.importBackup'))}
 catch(error){if(error.code!=='cancelled')backupNotice(error.code==='too-large'?'备份文件过大。':'读写备份失败')}
};
if(platform.native){
 const scope=document.createElement('small');scope.className='ios-backup-scope';
 scope.textContent=t('备份包含收藏、心愿和自定义卡带。相册原件通过设备同步迁移。');
 el('exportBtn').parentElement.after(scope);
 document.querySelector('a.project-link')?.addEventListener('click',event=>{
  event.preventDefault();nativeAction('links.openSource',{url:event.currentTarget.href},'无法打开链接。');
 });
}
window.receiveBackup=text=>{
 try{
  const backup=JSON.parse(text);
  if(platform.native&&Number.isInteger(backup?.version)&&(backup.version<1||backup.version>6)){
   backupNotice('不支持此收藏备份版本。');return;
  }
  const incoming=importBackup(backup,catalog);
  const merged=mergeBackup(records,incoming);
  if(!merged.added){backupNotice(t('新增记录')+' · 0');return}
  notice(t('合并导入')+'？ '+t('新增记录')+' · '+merged.added,async()=>{
   if(await persist(rows=>mergeBackup(rows,incoming).records))render();
  });
 }catch{backupNotice('文件中有无法识别的收藏记录，请检查备份文件。')}
};
window.vaultBack=()=>{
 if(dismissAlbumLayer())return true;
 const customForm=document.querySelector('.custom-card-form[open]');if(customForm){customForm.close();return true}
 if(closeDetailMenu(true))return true;
 if(dismissChoices())return true;
 if(el('notice').open){el('notice').close();return true}
 if(el('options').open&&!el('languagePage').hidden){backToPreferences();return true}
 for(const id of ['updatePrompt','removeForm','fanPreview','saveForm','directory','ordering','options'])if(el(id).open){el(id).close();return true}
 if(state.detail||state.search){history.back();return true}
 if(state.tab==='timeline'&&el('calendar').contentWindow.calendarBack?.())return true;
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
 blocked:()=>saving>0 || el('saveForm').open || el('removeForm').open || !!document.querySelector('.album-preview[open]'),
 apply:async doc=>{
  const next=importBackup(doc,catalog);
  if(!await persist(()=>next,{replay:false}))throw Error('storage');
  render();
  if(state.detail){const card=cardBy(state.detail);if(card)openDetail(card,false);else history.back()}
 }});

if(platform.native)platform.entryReady().catch(()=>{});else VaultLibrary.entryReady?.();
