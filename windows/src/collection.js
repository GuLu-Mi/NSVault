import {compareCopies} from '../../android/src/main/assets/collection-sort.js';
import {generationFilter as createGenerationFilter} from '../../android/src/main/assets/generation-filter.js';
import {enterCustomCard,savedCustomReleases} from '../../android/src/main/assets/custom-card.js';
import {t} from './desktop-locale.js';
import {ranked,searchEntry} from '../../android/src/main/assets/catalog-search.js';
import {createPicker} from './picker.js';
import {language,defaultCurrency,gameTitle} from '../../android/src/main/assets/locale.js';
import {cardLabel,faceElement} from '../../android/src/main/assets/card-face.js';
import {editAddedTime,importBackup,mergeBackup,exportBackup,money,currencies,physicalEditionKey} from '../../android/src/main/assets/library.js';

import {readLibrary,writeLibrary} from './library-storage.js';
const get=id=>document.getElementById(id);
export const regions={'':'地区未记录',JPN:'日版',USA:'美版',EUR:'欧版',ASI:'亚洲版',CHT:'港台版',TW:'台版',HK:'港版',KOR:'韩版',AUS:'澳版',CHN:'国行版'};
export const releases=await fetch('./library/releases.json').then(r=>r.json());
export const catalog=new Map(releases.map(r=>[r.id,r]));
// Keep the same initial IDs as macOS so transferring a sample backup does not duplicate it.
const samples = [['metroid.1',219],['animal.1',259],['kong.2',378],['tears.2',399],['odyssey.1',239],['kart.2',428],['breath.1',269]];
const saved = await readLibrary();
export const records = saved === null ? samples.filter(([id])=>catalog.has(id)).map(([release,price],i)=>({
  id:'00000000-0000-4000-8000-'+String(i+1).padStart(12,'0'), release, region:'', currency:'CNY', paid:money(String(price),'CNY')
})) : saved;
for(const release of savedCustomReleases(records))catalog.set(release.id,release);
export const wish=new URL(location.href).searchParams.get('tab')==='wish';
const integerFormat=new Intl.NumberFormat(language);
const decimalFormat=new Intl.NumberFormat(language,{minimumFractionDigits:2,maximumFractionDigits:2});
function formatPrice(currency, amount) {
  return currency+' '+(Number.isInteger(amount)?integerFormat:decimalFormat).format(amount);
}
export function priceText(row, labeled=false) {
  const value=row.wish?row.target:row.paid;
  if (!value) return labeled?'—':t(row.wish?'目标价未记录':'入手价未记录');
  const [currency,amount]=value.split(' ');
  return formatPrice(currency,Number(amount));
}

export function describe(item) {
  const r=catalog.get(item.release);
  return {...item,edition:r,title:gameTitle(r),english:r.english,aliases:r.terms,code:item.printedCode||cardLabel(r,item.region),generation:r.gen,marketName:t(regions[item.region]||'地区未记录')};
}
export const rows=records.filter(item=>catalog.has(item.release)&&Boolean(item.wish)===wish).map(describe);
export const heading=t(wish?'心愿单':'我的陈列架');
function sidebarSummary(current=rows) {
  if(wish)return t('%d 个心愿').replace('%d',current.length);
  const count=String(current.length);
  const totals=new Map();
  for(const row of current){
    if(!row.paid)continue;
    const [currency,amount]=row.paid.split(' ');
    totals.set(currency,(totals.get(currency)||0)+Math.round(Number(amount)*100));
  }
  const prices=currencies.filter(c=>totals.has(c)).map(c=>formatPrice(c,totals.get(c)/100));
  return t('%d 张 · 合计 %@').replace('%d',count).replace('%@',prices.join(' / ')||'—');
}
export {sidebarSummary};
get(wish?'wishTab':'shelfTab').setAttribute('aria-current','page');
get('search').placeholder=t(wish?'搜索心愿单':'搜索我的收藏');
async function save(next,tab=wish,id='',fromSync=false){
  try {await writeLibrary(next)}
  catch {alert(t('保存失败，请检查设备剩余空间后重试。'));return}
  document.dispatchEvent(new Event('vault-sync-dirty'));
  if(id)sessionStorage.setItem(tab?'selected-wish':'selected-copy',id);
  if(tab!==wish){location.search=tab?'?tab=wish':'';return}
  records.splice(0,records.length,...next);
  updateCustomGames();indexPersonalEditions();
  rows.splice(0,rows.length,...records.filter(item=>catalog.has(item.release)&&Boolean(item.wish)===wish).map(describe));
  if(!fromSync)for(const dialog of document.querySelectorAll('dialog[open]'))dialog.close();
  get('export').disabled=!records.length;
  document.dispatchEvent(new CustomEvent('vault-library-change',{detail:{selected:id}}));
  return true;
}
get('import').onclick=()=>get('backupFile').click();
get('backupFile').onchange=async e=>{
  const file=e.target.files[0];if(!file)return;
  try {
    const incoming=importBackup(JSON.parse(await file.text()),catalog);
    const merged=mergeBackup(records,incoming);
    if(!merged.added){alert(t('备份中的记录已全部在收藏或心愿单中。'));return}
    if(await confirmAction(t("合并导入"),t("可新增 %d 张，已有 %d 张将保留。").replace("%d",merged.added).replace("%d",records.length),t("合并")))save(merged.records,merged.records.every(r=>r.wish));
  }catch{alert(t('无法读取这份收藏备份。'))}
  finally{e.target.value=''}
};
get('export').disabled=!records.length;
get('export').onclick=()=>{
  const url=URL.createObjectURL(new Blob([JSON.stringify(exportBackup(records),null,2)],{type:'application/json'}));
  const link=document.createElement('a');link.href=url;link.download='NSVault-collection.json';link.click();setTimeout(()=>URL.revokeObjectURL(url),30000);
};
const group=new Map();
for(const r of releases){
  if(!group.has(r.game))group.set(r.game,{name:gameTitle(r),editions:[],terms:[]});
  const game=group.get(r.game);game.editions.push(r);game.terms.push(gameTitle(r),r.name,r.english,...r.terms);
}
const norm=value=>value.normalize('NFKC').toLowerCase().trim();
const collator=new Intl.Collator(language,{numeric:true,sensitivity:"base"});
const games=[...group.values()].sort((a,b)=>collator.compare(a.name,b.name));
const personalEditions=new Map();
export function editionNames(release){return personalEditions.get(release.id)||[]}
function indexPersonalEditions(){
  const changed=new Set(personalEditions.keys());
  personalEditions.clear();
  for(const record of records){
    if(!record.physicalEdition||!catalog.has(record.release))continue;
    if(!personalEditions.has(record.release))personalEditions.set(record.release,new Set());
    personalEditions.get(record.release).add(record.physicalEdition);
    changed.add(record.release);
  }
  for(const id of changed){
    const release=catalog.get(id);
    if(!release)continue;
    const game=group.get(release.game);
    game.lookup=searchEntry(game.editions[0],game.name,[...game.terms,...game.editions.flatMap(item=>Array.from(editionNames(item)))]);
  }
}
for(const game of games)game.lookup=searchEntry(game.editions[0],game.name,game.terms);
function updateCustomGames(){
  for(let i=games.length-1;i>=0;i--){
    const release=games[i].editions[0];
    if(release.custom){catalog.delete(release.id);group.delete(release.game);games.splice(i,1)}
  }
  for(const release of savedCustomReleases(records)){
    const g={name:release.name,editions:[release],terms:[release.name],lookup:searchEntry(release,release.name)};
    catalog.set(release.id,release);group.set(release.game,g);games.push(g);
  }
}
updateCustomGames();indexPersonalEditions();
let game, edition, region, currency, targetCurrency, editing, toWish;
let hits=[], visibleGames=0;
const generationFilter=createGenerationFilter(get('addGen'),filter);
const currencyNames=new Intl.DisplayNames([language],{type:'currency'});
const picker=createPicker(get('pickerMenu'));
function setRegion(value){
  region=value;
  get('market').textContent=t(regions[value]);
  const codes=(edition?.variants[value==='TW'||value==='HK'?'CHT':value]||[]).map(v=>v.code).filter(Boolean);
  get('knownCodes').replaceChildren(...[...new Set(codes)].map(code=>new Option(code,code)));
  get('printed').value=codes.length ? codes[0] : '';
}
function setCurrency(value){
  currency=value;
  get('unit').textContent=value;
  get('amount').step=['JPY','KRW'].includes(value)?'1':'0.01';
}
picker('market',()=>Object.keys(regions).map(value=>({value,label:t(regions[value])})),()=>region,setRegion);
picker('unit',()=>currencies.map(value=>({value,label:value+' · '+currencyNames.of(value)})),()=>currency,setCurrency);

function setTargetCurrency(value){
  targetCurrency=value;get('targetUnit').textContent=value;
  get('targetAmount').step=['JPY','KRW'].includes(value)?'1':'0.01';
}
picker('targetUnit',()=>currencies.map(value=>({value,label:value+' · '+currencyNames.of(value)})),()=>targetCurrency,setTargetCurrency);
picker('editionPreset',()=>edition.physicalEditions.map(p=>({value:p.name,label:p.name})),()=>get('physicalEdition').value,value=>{get('physicalEdition').value=value});
function selectEdition(item){
  edition=item;get('physicalEdition').value='';
  get('editionPreset').hidden=!item.physicalEditions?.length;
  get('editionPreset').textContent=t('选择');
  get('fanPreview').hidden=!item.fan && !Object.values(item.regional).some(r=>r.fan);
  setRegion('');
  for(const input of get('gen').querySelectorAll('input'))input.checked=input.value===item.id;
}
function showPicker(show){
  get('gamePicker').hidden=!show;
  get('recordFields').hidden=show;
  get('saveCard').hidden=show;
  if(show)get('find').focus();
}
function chooseGame(choice){
  const changed=choice!==game;
  game=choice;
  if(changed){
    get('gameName').textContent=game.name;
    get('gen').replaceChildren(...game.editions.map(item=>{
      const label=document.createElement('label'),input=document.createElement('input'),span=document.createElement('span');
      input.type='radio';input.name='generation';input.value=item.id;
      input.onchange=()=>selectEdition(item);
      span.textContent='NS'+item.gen;label.append(input,span);return label;
    }));
    selectEdition(game.editions.find(r=>r.gen===generationFilter.value)||game.editions[0]);
  }
  showPicker(false);get('market').focus();
}
function moreGames(){
  const page=hits.slice(visibleGames,visibleGames+80);
  const batch=document.createDocumentFragment();
  for(const item of page){
    const button=document.createElement('button'),title=document.createElement('b'),meta=document.createElement('small');
    button.type='button';title.textContent=item.name;
    meta.textContent=item.editions.map(r=>'NS'+r.gen).join(' / ');
    button.append(title,meta);button.onclick=()=>chooseGame(item);batch.append(button);
  }
  get('gameResults').append(batch);
  visibleGames+=page.length;get('moreGames').hidden=visibleGames>=hits.length;
}
get('moreGames').onclick=moreGames;
function filter(){
  const q=norm(get('find').value);
  hits=ranked(generationFilter.value?games.filter(g=>g.editions.some(r=>r.gen===generationFilter.value)):games,q,g=>g.lookup);
  visibleGames=0;get('gameResults').replaceChildren();moreGames();
  get('noGames').hidden=hits.length!==0;
  get('gameResults').parentElement.scrollTop=0;
}
let readAddedAt;
export function openEditor({row=null,release=null,market='',wishlist=wish,query=''}={}){
  editing=row;toWish=wishlist;generationFilter.reset();
  get('editor').querySelector('form').reset();get('formError').textContent='';
  game=null;edition=null;
  const converting=row?.wish&&!wishlist;
  readAddedAt=editAddedTime(get('addedAt'),!row||converting?Date.now():row.addedAt);
  get('editorTitle').textContent=t(row?(converting?'转入收藏':wishlist?'编辑心愿':'编辑卡带'):wishlist?'加入心愿单':'添加到收藏');
  get('amountLabel').textContent=t(wishlist?'目标价':'入手价');
  get('purchaseFields').hidden=wishlist;get('pickGame').hidden=!!row;
  const [unit,amount]=((wishlist?row?.target:row?.paid)||((row?.currency||defaultCurrency)+' ')).split(' ');
  setCurrency(unit);get('amount').value=amount;
  const [targetUnit,target]=(row?.target||(defaultCurrency+' ')).split(' ');
  setTargetCurrency(targetUnit);get('targetAmount').value=target;
  for (const field of ['acquired','source','note']) get(field).value=row?.[field]||'';
  get('editor').showModal();
  const selected=catalog.get(row?.release||release);
  if(selected){
    chooseGame(group.get(selected.game));selectEdition(selected);setRegion(row?.region||market);
    if(row?.printedCode)get('printed').value=row.printedCode;
    get('physicalEdition').value=row?.physicalEdition||'';
  }else{get('find').value=query;filter();showPicker(true);get('find').focus()}
}
get('customAdd').onclick=()=>enterCustomCard(t,get('find').value,generationFilter.value,release=>{
  chooseGame({name:release.name,editions:[release],terms:[release.name]});
});
get('addCard').onclick=()=>openEditor();
get('fanPreview').onclick=()=>{
  get('previewFace').replaceChildren(faceElement({release:edition,region,code:get('printed').value||cardLabel(edition,region),fan:true,language,base:'./library/'}));
  get('artPreview').showModal();
};
get('pickGame').onclick=()=>showPicker(true);
get('find').oninput=filter;
get('find').onkeydown=event=>{
  if(!event.isComposing && ['Enter','ArrowDown'].includes(event.key)){
    event.preventDefault();get('gameResults').querySelector('button')?.focus();
  }
};
get('cancel').onclick=()=>get('editor').close();
get('editor').querySelector('form').onsubmit=e=>{
  e.preventDefault();
  if(!edition||!get('gamePicker').hidden)return;
  const release=edition.id;
  const physicalEdition=get('physicalEdition').value.trim();
  if(toWish&&records.some(r=>r.id!==editing?.id&&r.wish&&r.release===release&&r.region===region&&physicalEditionKey(r.physicalEdition)===physicalEditionKey(physicalEdition))){get('formError').textContent=t('这个版本已在心愿单中。');return}
  try{
    const value=money(get('amount').value,currency);
    const printedCode=get('printed').value.trim().toUpperCase();
    const known=Array.from(get('knownCodes').options).some(option=>option.value===printedCode);
    const pattern=edition.gen===1?/^L[A-D]-[A-Z0-9]-[A-Z0-9]{5}-[A-Z0-9]{3,4}$/:/^L[BNP]-[A-Z0-9]{5}-[A-Z0-9]{3,4}-[A-Z0-9]$/;
    if(printedCode&&!known&&!pattern.test(printedCode)){
      get('formError').textContent=t('请按卡面格式填写完整编号。');return;
    }
    const previous=records.find(r=>r.id===editing?.id);
    const entry={...previous,id:previous?.id||crypto.randomUUID().toUpperCase(),wish:toWish,release,region,currency,printedCode};
    if(edition.custom)entry.custom=edition.custom;
    if(physicalEdition)entry.physicalEdition=physicalEdition;else delete entry.physicalEdition;
    if(toWish)entry.target=value;
    else{
      entry.paid=value;entry.target=money(get('targetAmount').value,targetCurrency);
      entry.addedAt=readAddedAt();
      for(const field of ['acquired','source','note'])entry[field]=get(field).value.trim();
    }
    const next=previous?records.map(r=>r.id===entry.id?entry:r):[...records,entry];
    save(next,toWish,entry.id);
  }catch(error){get('formError').textContent=t(error.message)}
};

function confirmAction(title,body,action){
  const dialog=get('confirmation');
  get('confirmTitle').textContent=title;get('confirmBody').textContent=body;get('confirmAction').textContent=action;
  dialog.returnValue='cancel';dialog.showModal();
  return new Promise(resolve=>dialog.addEventListener('close',()=>resolve(dialog.returnValue==='ok'),{once:true}));
}
export async function removeRecord(row){
  const action=t(row.wish?'移除心愿':'删除');
  if(await confirmAction(action,row.title,action))save(records.filter(r=>r.id!==row.id));
}
export function ordered(list,field,asc){
  return [...list].sort((a,b)=>compareCopies(a,b,field,asc?1:-1,collator));
}

export async function addTimelineWish(release,region){
  if(records.some(r=>r.wish&&r.release===release&&r.region===region&&!physicalEditionKey(r.physicalEdition)))return false;
  const wishRecord={id:crypto.randomUUID().toUpperCase(),wish:true,release,region,currency:defaultCurrency,addedAt:Date.now()};
  try{await writeLibrary([...records,wishRecord])}
  catch{alert(t('保存失败，请检查设备剩余空间后重试。'));return false}
  records.push(wishRecord);
  document.dispatchEvent(new Event('vault-sync-dirty'));
  if(wish)rows.push(describe(wishRecord));
  get('export').disabled=false;
  return true;
}

import {deviceSync} from '../../android/src/main/assets/device-sync.js';
deviceSync({host:get('deviceSync'),t,read:()=>exportBackup(records),titleFor:id=>{const r=catalog.get(id+'.1')||catalog.get(id+'.2');return r?gameTitle(r):id},
 blocked:()=>!!document.querySelector('dialog[open]:not(#settings)'),
 apply:async doc=>{if(!await save(importBackup(doc,catalog),wish,'',true))throw Error('storage')}});
