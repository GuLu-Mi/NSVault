// The portable record contains the display image so offline restores need no external files.
export const isCustomID = id => /^custom-[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(id);
export function validCustom(card){
  return typeof card?.name==='string' && !!card.name.trim() &&
    (card.cover==null || (typeof card.cover==='string' && card.cover.length<=900000 &&
     card.cover.startsWith('/9j/') && /^[A-Za-z0-9+/]+={0,2}$/.test(card.cover) && card.cover.length%4===0));
}
export function customRelease(id,gen,custom){
  return {id:id+'.'+gen,game:id,gen,custom,name:custom.name,english:custom.name,titles:{},terms:[custom.name],
    regional:{},dates:{},variants:{},physicalEditions:[],original:'',fan:'',sources:{}};
}
export function savedCustomReleases(records){
  const result=new Map();
  for(const record of records){
    if(!record.custom||result.has(record.release))continue;
    const [id,gen]=record.release.split('.');
    if(isCustomID(id)&&validCustom(record.custom))result.set(record.release,customRelease(id,Number(gen),record.custom));
  }
  return [...result.values()];
}
async function coverData(file){
  const url=URL.createObjectURL(file);
  try {
    const image=new Image();image.src=url;await image.decode();
    // Save one image at its original aspect ratio. Framing belongs to the display preference.
    const longest=Math.max(image.naturalWidth,image.naturalHeight);
    const preferred=Math.min(1440,longest);
    for(const size of (preferred>960?[preferred,960]:[preferred])){
      const canvas=document.createElement('canvas');
      canvas.width=Math.max(1,Math.round(image.naturalWidth*size/longest));
      canvas.height=Math.max(1,Math.round(image.naturalHeight*size/longest));
      const ctx=canvas.getContext('2d');ctx.imageSmoothingQuality='high';
      ctx.fillStyle='#292c2b';ctx.fillRect(0,0,canvas.width,canvas.height);
      ctx.drawImage(image,0,0,canvas.width,canvas.height);
      for(const quality of [.93,.86,.8]){
        const data=canvas.toDataURL('image/jpeg',quality).split(',')[1];
        if(data&&data.length<=900000)return data;
      }
    }
    throw Error('cover');
  }finally{URL.revokeObjectURL(url)}
}
export function enterCustomCard(t,name,gen,onChoose,{desktop=false}={}){
  const dialog=document.createElement('dialog');dialog.className='custom-card-form';
  dialog.toggleAttribute('data-desktop',desktop);
  dialog.setAttribute('aria-label',t('自定义卡带'));
  const form=document.createElement('form');dialog.append(form);
  function element(tag,text){const n=document.createElement(tag);n.textContent=t(text);return n}
  const heading=element('h2','自定义卡带');form.append(heading);
  function field(label,input){const wrap=element('label',label);wrap.append(input);form.append(wrap)}
  const title=document.createElement('input');title.value=name;title.required=true;
  if(desktop){title.placeholder=t('游戏名称');title.setAttribute('aria-label',title.placeholder);form.append(title)}
  else field('游戏名称',title);
  const generations=document.createElement('div');generations.className='custom-generations';
  if(desktop)generations.append(element('span','卡带世代'));
  const choices=[1,2].map(n=>{
    const label=document.createElement('label'),radio=document.createElement('input');radio.type='radio';radio.name='customGen';radio.value=n;radio.checked=n===(gen||1);
    label.append(radio,document.createTextNode('NS'+n));generations.append(label);return radio;
  });
  form.append(generations);
  const image=document.createElement('img');image.hidden=true;image.alt='';
  const picker=document.createElement('input');picker.type='file';picker.accept='image/*';picker.hidden=true;
  const select=element('button','选择封面');select.type='button';
  const art=document.createElement('div');art.className='custom-art';art.append(image,select,picker);form.append(art);
  const error=document.createElement('small');error.setAttribute('role','alert');form.append(error);
  const actions=document.createElement('div');actions.className='custom-actions';
  const cancel=element('button','取消'),next=element('button','下一步');cancel.type='button';cancel.onclick=()=>dialog.close();
  actions.append(cancel,next);form.append(actions);
  let cover;
  let loading=false;
  const updateNext=()=>{next.disabled=loading||(desktop&&!title.value.trim())};
  title.addEventListener('input',updateNext);updateNext();
  async function setCover(file){
    if(!file)return;loading=select.disabled=true;updateNext();error.textContent='';
    try{cover=await coverData(file);image.src='data:image/jpeg;base64,'+cover;image.hidden=false}
    catch{error.textContent=t('无法读取封面图片')}
    finally{loading=select.disabled=false;updateNext()}
  }
  picker.onchange=()=>setCover(picker.files[0]);
  select.onclick=async()=>{
    if(!window.VaultLibrary?.pickMedia){picker.click();return}
    // Import lazily because the picker and backup library also use custom card validation.
    const {chooseMedia}=await import('./media-picker.js');
    const result=await chooseMedia(select);
    if(result?.failed){error.textContent=t('无法读取封面图片');return}
    if(result?.cover)await setCover(await fetch('data:image/jpeg;base64,'+result.cover).then(r=>r.blob()));
  };
  form.onsubmit=e=>{
    e.preventDefault();const name=title.value.trim();if(!name){title.focus();return}
    const release=customRelease('custom-'+crypto.randomUUID(),Number(choices.find(r=>r.checked).value),cover?{name,cover}:{name});
    dialog.close();onChoose(release);
  };
  dialog.onclose=()=>dialog.remove();document.body.append(dialog);dialog.showModal();title.focus();
}
