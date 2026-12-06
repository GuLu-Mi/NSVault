import {choose} from './choices.js';
import {language,t} from './locale.js';

const dateLabel=new Intl.DateTimeFormat(language,{dateStyle:'medium',timeZone:'UTC'});
const fullDate=new Intl.DateTimeFormat(language,{dateStyle:'full',timeZone:'UTC'});
const monthLabel=new Intl.DateTimeFormat(language,{month:'long',timeZone:'UTC'});
const weekdayLabel=new Intl.DateTimeFormat(language,{weekday:'short',timeZone:'UTC'});
const pad=n=>String(n).padStart(2,'0');
const button=(label,action)=>{
 const node=document.createElement('button');
 node.type='button';node.textContent=label;node.onclick=action;
 return node;
};
const picker=document.createElement('dialog');
picker.id='datePicker';picker.className='sheet';
picker.setAttribute('aria-labelledby','datePickerTitle');
picker.innerHTML='<div class="section"><h2 id="datePickerTitle" tabindex="-1" autofocus></h2></div><div class="date-toolbar"></div><div class="date-grid"></div><div class="actions date-actions"></div>';
document.body.append(picker);
const title=picker.querySelector('h2'),toolbar=picker.querySelector('.date-toolbar');
const grid=picker.querySelector('.date-grid'),actions=picker.querySelector('.date-actions');
let active,year,month,draft;

function commit(value){
 active.input.value=value;
 active.refresh();
 picker.close();
}
function draw(){
 toolbar.replaceChildren();
 function shift(by){
  const next=new Date(Date.UTC(year,month+by,1));
  year=next.getUTCFullYear();month=next.getUTCMonth();draw();
  toolbar.children[by<0?0:3].focus({preventScroll:true});
 }
 const previous=button('‹',()=>shift(-1)),next=button('›',()=>shift(1));
 previous.setAttribute('aria-label',t('上个月'));next.setAttribute('aria-label',t('下个月'));
 const yearButton=button(String(year),()=>{
  const now=new Date().getFullYear(),first=Math.max(100,Math.min(1900,year-30)),last=Math.max(now+30,year+30);
  const years=Array.from({length:last-first+1},(_,i)=>({value:first+i,label:String(first+i)}));
  choose(t('选择年份'),years,year,value=>{year=value;draw();toolbar.children[1].focus({preventScroll:true})},yearButton);
 });
 yearButton.setAttribute('aria-label',t('选择年份')+' · '+year);
 const months=Array.from({length:12},(_,value)=>({value,label:monthLabel.format(Date.UTC(2000,value,1))}));
 const monthButton=button(months[month].label,()=>choose(t('选择月份'),months,month,value=>{
  month=value;draw();toolbar.children[2].focus({preventScroll:true});
 },monthButton));
 monthButton.setAttribute('aria-label',t('选择月份')+' · '+months[month].label);
 toolbar.append(previous,yearButton,monthButton,next);
 grid.replaceChildren();
 for(let i=0;i<7;i++){
  const label=document.createElement('span');
  label.textContent=weekdayLabel.format(Date.UTC(2024,0,1+i));grid.append(label);
 }
 for(let i=0;i<(new Date(Date.UTC(year,month,1)).getUTCDay()+6)%7;i++)grid.append(document.createElement('span'));
 for(let day=1;day<=new Date(Date.UTC(year,month+1,0)).getUTCDate();day++){
  const value=year+'-'+pad(month+1)+'-'+pad(day);
  const cell=button(String(day),()=>{
   draft=value;
   grid.querySelector('[aria-pressed=true]')?.setAttribute('aria-pressed','false');
   cell.setAttribute('aria-pressed','true');
   actions.lastElementChild.disabled=false;
  });
  cell.setAttribute('aria-label',fullDate.format(Date.UTC(year,month,day)));
  cell.setAttribute('aria-pressed',String(value===draft));grid.append(cell);
 }
}
export function styleDate(input,label){
 input.hidden=true;
 const trigger=button('',()=>{
  draft=input.value;
  const now=new Date(),date=draft?new Date(draft+'T00:00:00Z'):new Date(Date.UTC(now.getFullYear(),now.getMonth(),now.getDate()));
  year=date.getUTCFullYear();month=date.getUTCMonth();
  active={input,refresh};
  title.textContent=label;
  const confirm=button(t('确认'),()=>commit(draft));confirm.className='date-confirm';confirm.disabled=!draft;
  actions.replaceChildren(button(t('取消'),()=>picker.close()),confirm);
  draw();picker.showModal();
 });
 trigger.id=input.id+'Choice';trigger.className='choice-trigger';
 trigger.setAttribute('aria-haspopup','dialog');
 const clear=button(t('清除日期'),()=>{input.value='';refresh();trigger.focus({preventScroll:true})});
 clear.className='date-clear';clear.setAttribute('aria-label',label+' · '+t('清除日期'));
 const controls=document.createElement('div');controls.className='date-field';
 controls.append(trigger,clear);input.after(controls);
 function refresh(){
  trigger.textContent=input.value?dateLabel.format(new Date(input.value+'T00:00:00Z')):t('选择日期');
  trigger.setAttribute('aria-label',label+' · '+trigger.textContent);
  clear.hidden=!input.value;
 }
 refresh();
 return refresh;
}
