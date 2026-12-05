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
    const nativeWidth=Math.min(image.naturalWidth,Math.floor(image.naturalHeight*576/718));
    const preferred=Math.min(1152,Math.max(1,nativeWidth));
    for(const width of (preferred>768?[preferred,768]:[preferred])){
      const canvas=document.createElement('canvas');canvas.width=width;canvas.height=Math.max(1,Math.round(width*718/576));
      const ctx=canvas.getContext('2d');ctx.imageSmoothingQuality='high';ctx.fillStyle='#292c2b';ctx.fillRect(0,0,canvas.width,canvas.height);
      const scale=Math.max(canvas.width/image.naturalWidth,canvas.height/image.naturalHeight);
      const w=image.naturalWidth*scale,h=image.naturalHeight*scale;
      ctx.drawImage(image,(canvas.width-w)/2,(canvas.height-h)/2,w,h);
      for(const quality of [.93,.86,.8]){
        const data=canvas.toDataURL('image/jpeg',quality).split(',')[1];
        if(data&&data.length<=900000)return data;
      }
    }
    throw Error('cover');
  }finally{URL.revokeObjectURL(url)}
}
export function enterCustomCard(t,name,gen,onChoose,pickCover){
  const dialog=document.createElement('dialog');dialog.className='custom-card-form';
  const form=document.createElement('form');dialog.append(form);
  function element(tag,text){const n=document.createElement(tag);n.textContent=t(text);return n}
  const heading=element('h2','自定义卡带');form.append(heading);
  function field(label,input){const wrap=element('label',label);wrap.append(input);form.append(wrap)}
  const title=document.createElement('input');title.value=name;title.required=true;field('游戏名称',title);
  const generations=document.createElement('div');generations.className='custom-generations';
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
  const show=data=>{cover=data;image.src='data:image/jpeg;base64,'+cover;image.hidden=false};
  select.onclick=async()=>{
    if(!pickCover){picker.click();return}
    next.disabled=select.disabled=true;error.textContent='';
    try{
      const result=await pickCover();
      const prefix='data:image/jpeg;base64,';
      if(!result?.dataURL?.startsWith(prefix))throw Error('cover');
      const data=result.dataURL.slice(prefix.length);
      if(!validCustom({name:'cover',cover:data}))throw Error('cover');
      show(data);
    }catch(err){if(err.code!=='cancelled')error.textContent=t('无法读取封面图片')}
    finally{next.disabled=select.disabled=false}
  };
  picker.onchange=async()=>{
    const file=picker.files[0];if(!file)return;next.disabled=select.disabled=true;error.textContent='';
    try{show(await coverData(file))}
    catch{error.textContent=t('无法读取封面图片')}
    finally{next.disabled=select.disabled=false}
  };
  form.onsubmit=e=>{
    e.preventDefault();const name=title.value.trim();if(!name){title.focus();return}
    const release=customRelease('custom-'+crypto.randomUUID(),Number(choices.find(r=>r.checked).value),cover?{name,cover}:{name});
    dialog.close();onChoose(release);
  };
  dialog.onclose=()=>dialog.remove();document.body.append(dialog);dialog.showModal();title.focus();
}
