import {t} from './locale.js';

const sheet=document.createElement('dialog');
sheet.className='choice-sheet';
sheet.setAttribute('aria-labelledby','choiceHeading');
sheet.innerHTML='<div class="prefs-header"><h2 id="choiceHeading"></h2><button type="button" class="prefs-icon">×</button></div><div class="choice-list"></div>';
document.body.append(sheet);
const heading=sheet.querySelector('h2'),list=sheet.querySelector('.choice-list'),close=sheet.querySelector('button');
close.setAttribute('aria-label',t('关闭'));
close.onclick=()=>sheet.close();
let opener;
sheet.onclose=()=>opener?.focus({preventScroll:true});
export const dismissChoices=()=>{if(!sheet.open)return false;sheet.close();return true};
export function choose(title,options,current,apply,trigger){
 opener=trigger;
 heading.textContent=title;
 list.replaceChildren(...options.map(({value,label})=>{
  const b=document.createElement('button');b.type='button';b.className='choice-option';
  b.setAttribute('aria-pressed',String(value===current));b.textContent=label;
  b.onclick=()=>{sheet.close();apply(value)};
  return b;
 }));
 sheet.showModal();(list.querySelector('[aria-pressed=true]')||close).focus();
}
export function styleSelect(select,title){
 const button=document.createElement('button');button.type='button';button.className='choice-trigger';button.id=select.id+'Choice';
 button.setAttribute('aria-haspopup','dialog');
 select.hidden=true;select.after(button);
 function sync(){
  const label=select.selectedOptions[0]?.textContent||'—';
  button.textContent=label;button.setAttribute('aria-label',title+' · '+label);
  button.disabled=select.disabled||!select.options.length;
 }
 button.onclick=()=>choose(title,Array.from(select.options,o=>({value:o.value,label:o.text})),select.value,value=>{
  if(select.value!==value){select.value=value;select.dispatchEvent(new Event('change',{bubbles:true}))}
  sync();
 },button);
 sync();return sync;
}
