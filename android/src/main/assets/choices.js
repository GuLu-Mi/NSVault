import {t} from './locale.js';

const sheet=document.createElement('dialog');
sheet.className='choice-sheet';
sheet.setAttribute('aria-labelledby','choiceHeading');
sheet.innerHTML='<div class="prefs-header"><h2 id="choiceHeading" tabindex="-1" autofocus></h2><button type="button" class="prefs-icon sheet-close"><svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round"><path d="m6 6 12 12M18 6 6 18"/></svg></button></div><div class="choice-list"></div>';
document.body.append(sheet);
const heading=sheet.querySelector('h2'),list=sheet.querySelector('.choice-list'),close=sheet.querySelector('button');
close.setAttribute('aria-label',t('关闭'));
close.onclick=()=>sheet.close();
function onBackdrop(event){
 const {left,right,top,bottom}=sheet.getBoundingClientRect();
 return event.target===sheet && (event.clientX<left||event.clientX>right||event.clientY<top||event.clientY>bottom);
}
let startedOutside=false;
sheet.addEventListener('pointerdown',event=>{startedOutside=onBackdrop(event)});
sheet.addEventListener('pointercancel',()=>{startedOutside=false});
sheet.addEventListener('click',event=>{
 if(startedOutside&&onBackdrop(event))sheet.close();
 startedOutside=false;
});
let opener,onCancel,selectedOption;
sheet.onclose=()=>{
 if(!selectedOption)onCancel?.();
 opener?.focus({preventScroll:true});
};
export const dismissChoices=()=>{if(!sheet.open)return false;sheet.close();return true};
export function choose(title,options,current,apply,trigger,cancel){
 startedOutside=false;
 opener=trigger;
 onCancel=cancel;
 selectedOption=false;
 heading.textContent=title;
 list.replaceChildren(...options.map(({value,label,detail,lang})=>{
  const b=document.createElement('button');b.type='button';b.className='choice-option';
  if(lang)b.lang=lang;
  b.setAttribute('aria-pressed',String(value===current));b.textContent=label;
  if(detail){const note=document.createElement('small');note.textContent=detail;b.append(note)}
  b.onclick=()=>{selectedOption=true;sheet.close();apply(value)};
  return b;
 }));
 sheet.showModal();
 const selected=list.querySelector('[aria-pressed=true]');
 if(document.documentElement.dataset.keyboard)selected?.focus({preventScroll:true});
 selected?.scrollIntoView({block:'nearest'});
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
 button.onclick=()=>choose(title,Array.from(select.options,o=>({value:o.value,label:o.text,detail:o.dataset.detail})),select.value,value=>{
  if(select.value!==value){select.value=value;select.dispatchEvent(new Event('change',{bubbles:true}))}
  sync();
 },button);
 sync();return sync;
}
