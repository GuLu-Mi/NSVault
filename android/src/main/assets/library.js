import {isCustomID,validCustom} from './custom-card.js';
const uuid = /^[\da-f]{8}-[\da-f]{4}-[\da-f]{4}-[\da-f]{4}-[\da-f]{12}$/i;
export const currencies = ['CNY','HKD','USD','JPY','KRW'];
const markets = ['','JPN','USA','EUR','TW','HK','KOR','ASI','AUS','CHN','CHT'];
const cocoaEpoch = Date.UTC(2001,0,1);
export const physicalEditionKey = value => (value || '').normalize('NFKC').trim().replace(/\s+/gu,' ').toLowerCase();
const wishKey = item => JSON.stringify([item.release,item.region||'',physicalEditionKey(item.physicalEdition)]);
function check(ok) {
  if (!ok) throw new Error('文件中有无法识别的收藏记录，请检查备份文件。');
}
const distributionOrder = ['JPN','USA','EUR','CHT','KOR','ASI','AUS','CHN'];
export function packagingNames(release,original,region) {
  const market=['HK','TW'].includes(region)?'CHT':region;
  const names=(release.physicalEditions || []).filter(edition=>!region || edition.markets?.includes(market)).map(edition=>edition.name);
  const presentations=region?[release.regional?.[region]]:Object.values(release.regional||{});
  for(const entry of presentations){
    if(entry?.package && !names.includes(entry.package))names.push(entry.package);
  }
  if(original?.physicalEdition && original.release===release.id && (!region || original.region===region)
     && !names.includes(original.physicalEdition))names.push(original.physicalEdition);
  return names;
}
export function releaseMarkets(edition, savedRegion) {
  const available = distributionOrder.filter(market => edition.custom ||
    Object.hasOwn(edition.variants,market) || Object.hasOwn(edition.dates,market) ||
    edition.physicalEditions?.some(item=>item.markets?.includes(market)));
  if (savedRegion && !available.includes(savedRegion)) available.push(savedRegion);
  return available;
}
export function releaseTimestamp(edition, region) {
  const dates = edition.dates;
  const day = region ? dates[region] : distributionOrder.map(market => dates[market]).find(Boolean);
  return day ? Date.parse(day) : null;
}
// New dates use UTC midnight. Older records keep their original local calendar day and instant.
function storedDay(value) {
  if (value == null) return '';
  const date = new Date(value);
  if (value % 86400000) date.setTime(value - date.getTimezoneOffset()*60000);
  return date.toISOString().slice(0,10);
}
export function editAddedTime(input, initial) {
  const day = storedDay(initial);
  input.value = day;
  return () => input.value === day ? initial ?? null : input.value ? Date.parse(input.value) : null;
}
export function displayAddedTime(value,language) {
  return value == null ? '' : new Date(storedDay(value)).toLocaleDateString(language,{dateStyle:'medium',timeZone:'UTC'});
}
export function money(value, currency) {
  if (!currencies.includes(currency)) throw new Error('请选择币种');
  if (value === '') return null;
  if (!/^\d{1,7}(\.\d{1,2})?$/.test(value) || (['JPY','KRW'].includes(currency) && !Number.isInteger(Number(value)))) throw new Error('请输入有效金额');
  return currency+' '+Number(value);
}
function amount(value,fallback) {
  if (!value) return {cents:0,currency:fallback};
  const [currency,n] = value.split(' ');
  money(n,currency);
  return {currency,cents:Math.round(Number(n)*100)};
}
export function copyWear(value) {
  return Number.isInteger(value) && value >= 0 && value <= 100 ? value : 0;
}

export function exportBackup(records) {
  const rows=[], wishes=[];
  for (const entry of records) {
    const sep=entry.release.lastIndexOf('.');
    const base={id:entry.id,game:entry.release.slice(0,sep),gen:Number(entry.release.slice(sep+1))};
    if(entry.custom)base.custom=entry.custom;
    if(entry.region==='CHT')base.catalogMarket='CHT';
    else if(entry.region)base.region=entry.region;
    if(entry.printedCode)base.printedCode=entry.printedCode;
    if(entry.physicalEdition?.trim())base.physicalEdition=entry.physicalEdition.trim();
    if(entry.wish){
      const target=amount(entry.target,entry.currency||'CNY');
      wishes.push({...base,currency:target.currency,targetCents:entry.target?target.cents:null});
    }else{
      rows.push({...base,...amount(entry.paid,entry.currency||'CNY'),paidUnrecorded:!entry.paid,
        targetPrice:entry.target?amount(entry.target):null,printedCode:entry.printedCode||null,
        addedAt:entry.addedAt==null?null:(entry.addedAt-cocoaEpoch)/1000,
        ...(entry.createdAt==null?{}:{createdAt:(entry.createdAt-cocoaEpoch)/1000}),
        ...(entry.wear==null?{}:{wear:copyWear(entry.wear)}),
        note:entry.note||'',source:entry.source||'',acquired:entry.acquired||''});
    }
  }
  const hasEdition=rows.some(r=>r.physicalEdition)||wishes.some(r=>r.physicalEdition);
  return {version:records.some(r=>r.custom)?6:hasEdition?5:rows.some(r=>r.targetPrice)?4:3,rows,wishes};
}
export function importBackup(doc,catalog){
  check(doc&&[1,2,3,4,5,6].includes(doc.version)&&Array.isArray(doc.rows)&&(doc.version<3||Array.isArray(doc.wishes)));
  const ids=new Set(),wishVersions=new Set();
  const aliases=new Map();
  for(const release of catalog.values()) for(const old of release.legacyIDs||[]) aliases.set(old,release.game);
  function readMoney(cents,currency){
    check(Number.isSafeInteger(cents)&&cents>=0&&cents<=999999999&&currencies.includes(currency));
    return money(String(cents/100),currency);
  }
  function convert(value,wish){
    check(value && uuid.test(value.id) && typeof value.game==='string' && [1,2].includes(value.gen));
    let game=aliases.get(value.game)||value.game;
    if(!wish&&game==='g-a000c07708943d1c'&&value.gen===1&&/^LA-H-A724A-JPN[0-9]?$/i.test(value.printedCode||''))game='g-4a15a008974b83ca';
    const id=value.id.toUpperCase(),release=game+'.'+value.gen,region=value.region??(value.catalogMarket==='CHT'?'CHT':'');
    check(!ids.has(id)&&markets.includes(region));
    check(isCustomID(game)?validCustom(value.custom):catalog.has(release)&&value.custom==null);ids.add(id);
    const currency=value.currency??'CNY';check(currencies.includes(currency));
    const record={id,release,region,wish,currency};
    if(value.custom)record.custom=value.custom;
    check(value.physicalEdition==null||typeof value.physicalEdition==='string');
    if(value.physicalEdition?.trim())record.physicalEdition=value.physicalEdition.trim();
    if(wish){
      if(value.printedCode){check(typeof value.printedCode==='string');record.printedCode=value.printedCode}
      check(!wishVersions.has(wishKey(record)));wishVersions.add(wishKey(record));
      if(value.targetCents!=null) record.target=readMoney(value.targetCents,currency);
    }else{
      record.paid=readMoney(value.cents,currency);
      if(value.wear!=null)record.wear=copyWear(value.wear);
      if(value.paidUnrecorded===true&&value.cents===0) record.paid=null;
      for(const key of ['acquired','source','note','printedCode']){
        check(value[key]==null||typeof value[key]==='string');record[key]=value[key]||'';
      }
      if(value.addedAt!=null){check(Number.isFinite(value.addedAt));record.addedAt=cocoaEpoch+1000*value.addedAt}
      if(value.createdAt!=null){check(Number.isFinite(value.createdAt));record.createdAt=cocoaEpoch+1000*value.createdAt}
      if(value.targetPrice!=null) record.target=readMoney(value.targetPrice.cents,value.targetPrice.currency);
    }
    return record;
  }
  return [...doc.rows.map(r=>convert(r,false)),...(doc.version<3?[]:doc.wishes.map(r=>convert(r,true)))];
}
export function mergeBackup(current,incoming){
  const owned=new Set(current.filter(r=>!r.wish).map(r=>r.id));
  const copies=incoming.filter(r=>!r.wish&&!owned.has(r.id));
  copies.forEach(r=>owned.add(r.id));
  const retained=current.filter(r=>!r.wish||!owned.has(r.id));
  const ids=new Set(retained.map(r=>r.id)), versions=new Set(retained.filter(r=>r.wish).map(wishKey));
  const wishes=incoming.filter(r=>r.wish&&!owned.has(r.id)&&!ids.has(r.id)&&!versions.has(wishKey(r)));
  return {records:[...retained,...copies,...wishes],added:copies.length+wishes.length};
}
