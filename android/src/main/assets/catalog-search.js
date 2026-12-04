import {traditional,simplified} from './search-fold.js';
const han=new Map(Array.from(traditional,(c,i)=>[c,simplified[i]]));
function fold(text) {
  // Restore composed kana and Hangul after folding Latin accents.
  return String(text||'').normalize('NFKC').toLowerCase().normalize('NFD')
    .replace(/(\p{Script=Latin})\p{M}+/gu,'$1').normalize('NFC')
    .replace(/[\u3400-\u9fff]/g,c=>han.get(c)||c).trim();
}
const compact=s=>s.replace(/[^\p{L}\p{N}]/gu,'');
export function searchQuery(raw){
  const term=fold(raw);
  return {term,tokens:term.split(/\s+/).filter(Boolean).map(s=>[s,compact(s)])};
}
export function searchEntry(release,display,extra=[]){
  const titles=[...new Set([display,release.name,release.english,...Object.values(release.titles||{})].filter(Boolean).map(fold))];
  const aliases=(release.searchNames||[]).map(fold);
  const fields=[...new Set([...titles,...aliases,...(release.terms||[]).map(fold),...extra.map(fold)])];
  return {display:fold(display),titles,aliases,text:fields.join('\n'),compact:fields.map(compact)};
}
export function searchRank(entry,{term,tokens}){
  if(!term||entry.display===term)return 0;
  if(entry.titles.includes(term))return 1;
  if(entry.aliases.includes(term))return 2;
  if(entry.display.startsWith(term))return 3;
  if(entry.titles.some(title=>title.startsWith(term)))return 4;
  if(entry.display.includes(term))return 5;
  if(entry.titles.some(title=>title.includes(term)))return 6;
  return tokens.every(([word,key])=>entry.text.includes(word)||(key&&entry.compact.some(text=>text.includes(key))))?7:-1;
}
export function ranked(items,raw,index){
  const query=searchQuery(raw), buckets=Array.from({length:8},()=>[]);
  for(const item of items){const rank=searchRank(index(item),query);if(rank>=0)buckets[rank].push(item)}
  return buckets.flat();
}

// A game in the catalog can be found by any pressing. A personal copy should
// only match the pressing actually recorded for that copy.
export function searchRecordEntry(release,title,record){
  const editions=release.physicalEditions||[];
  const terms=new Set(editions.flatMap(p=>[p.name,...(p.aliases||[])]));
  const packages=Object.values(release.regional||{}).map(p=>p.package).filter(Boolean);
  for(const name of packages)terms.add(name);
  const physical=record.physicalEdition||'';
  const choice=editions.find(p=>fold(p.name)===fold(physical));
  const market=['HK','TW'].includes(record.region)?'CHT':record.region;
  const own=[record.code||record.printedCode,physical,...(choice?.aliases||[]),release.regional?.[market]?.package].filter(Boolean);
  const base={...release,terms:(release.terms||[]).filter(term=>!terms.has(term))};
  return searchEntry(base,title,own);
}
