import {diagnostic} from './diagnostics.js';

// Geometry in the Mac card template's 672 × 992 coordinate space.
const images=new Map();
function readImage(url){
 return new Promise((resolve,reject)=>{
  const image=new Image();
  image.onload=()=>resolve(image);
  image.onerror=()=>reject(new Error('Card image failed to load'));
  image.src=url;
 });
}
const offlineAsset=window.VaultLibrary?.bundledAsset||
 (window.frameElement?.id==='calendar'?window.parent.VaultLibrary?.bundledAsset:null);
async function coverURL(url){
 if(!offlineAsset||url.startsWith('data:'))return url;
 const data=await offlineAsset(url);
 if(typeof data!=='string'||!data)throw Error('Bundled cover is missing');
 return 'data:image/webp;base64,'+data;
}
function load(url){
 let ready=images.get(url);
 if(ready)images.delete(url);
 else{
  // A cold or resumed WebView can interrupt a local asset request. All faces
  // waiting for the same shell share the retry as well as the first request.
  ready=coverURL(url).then(readImage).catch(async error=>{
   if(url.startsWith('data:'))throw error;
   // Try the local WebView URL if the asset bridge itself is unavailable.
   await new Promise(resolve=>setTimeout(resolve,160));
   return readImage(url);
  }).catch(error=>{
   if(images.get(url)===ready)images.delete(url);
   throw error;
  });
 }
 images.set(url,ready);
 if(images.size>28)images.delete(images.keys().next().value);
 return ready;
}
// Apply a small edge correction only to low-resolution print artwork, before the text layer.
function coverDetailFilter() {
 const id='vault-cover-detail';
 if(!document.getElementById(id)){
  const svg=document.createElementNS('http://www.w3.org/2000/svg','svg');
  svg.setAttribute('width','0');svg.setAttribute('height','0');
  svg.style.position='absolute';svg.style.pointerEvents='none';svg.setAttribute('aria-hidden','true');
  svg.innerHTML='<defs><filter id="vault-cover-detail" color-interpolation-filters="sRGB"><feConvolveMatrix order="3" kernelMatrix="0 -0.10 0 -0.10 1.40 -0.10 0 -0.10 0" preserveAlpha="true"/></filter></defs>';
  document.body.append(svg);
 }
 return 'url(#'+id+')';
}
export function cardLabel(release,region){
 const market=['HK','TW'].includes(region)?'CHT':region;
 const variants=release.variants[market]||[];
 const codes=[...new Set(variants.map(v=>v.code).filter(Boolean))];
 if(codes.length===1)return codes[0];
 const kinds=[...new Set((variants.length?variants:Object.values(release.variants).flat()).map(v=>v.format))];
 const kind=release.custom?(release.gen===1?'original':'switch2'):kinds.length===1?kinds[0]:'varies';
 return kind==='original'?'LA-H-XXXXX-'+(market||'XXX'):({switch2:'LB',enhanced:'LN',gameKey:'LP',varies:'LX'}[kind]+'-XXXXX-'+(market||'XXX')+'-X');
}
function writeCaption(ctx,text,size,bottom,weight){
 ctx.fillStyle='#fff7e6';ctx.textBaseline='bottom';
 const font=()=>(ctx.font=weight+' '+size+'px system-ui, sans-serif');
 font();
 const width=ctx.measureText(text).width;
 if(width>524)size=Math.max(size*.67,size*524/width);
 font();
 const lines=[''];
 for(const token of text.match(/[^\s\u3000-\u9fff\uac00-\ud7af]+\s*|./gu)||[]){
  const last=lines.length-1;
  if(lines.length===1 && lines[last] && ctx.measureText(lines[last]+token).width>524)lines.push(token.trimStart());
  else lines[last]+=token;
 }
 for(const line of lines.reverse()){ctx.fillText(line.trim(),74,bottom,524);bottom-=size*1.12}
 return bottom;
}
export function faceArt(release,region){
 const key=['TW','HK'].includes(region)?'CHT':region;
 const regional=release.regional[key];
 return regional?.original||regional?.fan ? regional : release;
}
function coverSources(release,region,fan,crop){
 const regional=faceArt(release,region);
 const art=regional===release?[release]:[regional,release];
 return [...(fan?art.map(source=>[source,source.fan,true]):[]),
  ...art.flatMap(source=>[
   ...(crop?[[source,source.cropped,false]]:[]),[source,source.original,false]
  ])].filter(([,path],index,options)=>path&&options.findIndex(([,candidate])=>candidate===path)===index);
}
// Imported covers keep their source aspect ratio. A small background raster gives
// consistent soft edges on WebViews that do not implement the canvas blur filter.
function drawCustomCover(ctx,image,crop){
 const w=image.naturalWidth,h=image.naturalHeight;
 const fill=Math.max(576/w,718/h),fit=Math.min(576/w,718/h);
 if(!crop && fill>fit*1.005){
  const soft=document.createElement('canvas');soft.width=12;soft.height=15;
  const bg=soft.getContext('2d');
  bg.drawImage(image,(576-w*fill)/2*12/576,(718-h*fill)/2*15/718,w*fill*12/576,h*fill*15/718);
  ctx.drawImage(soft,48,71,576,718);
  ctx.fillStyle='rgba(0,0,0,.32)';ctx.fillRect(48,71,576,718);
 }
 const scale=crop?fill:fit;
 ctx.drawImage(image,336-w*scale/2,430-h*scale/2,w*scale,h*scale);
}
export async function paintFace({release,region,code,fan,crop,language,base=''},small=false,width=672,retainSourcePixels=true,reflect=false){
 let art=release,parody=false,image;
 const sources=coverSources(release,region,fan,crop);
 const customCover=release.custom?.cover;
 const shellImage=load(base+'shell'+release.gen+'.webp').catch(()=>null);
 if(customCover){
  image=await load('data:image/jpeg;base64,'+customCover).catch(()=>null);
 }else for(const [source,path,isParody] of sources){
  const thumbnail=small&&width<=192&&!(crop&&!isParody&&source.bounds);
  image=await (thumbnail?load(base+'thumbs/'+path).catch(()=>load(base+path)):load(base+path)).catch(()=>null);
  if(image){art=source;parody=isParody;break}
 }
 const shell=art.whole&&image?null:await shellImage;
 const canvas=document.createElement('canvas');
 // Preserve the native sticker resolution through subsequent 3D transforms.
 if(image&&!small&&retainSourcePixels)width=Math.min(1344,Math.max(width,Math.ceil(image.naturalWidth*(art.whole?1:672/576))));
 const height=Math.round(width*992/672);
 const reflectionHeight=reflect?Math.round(height*.28):0;
 const gap=reflect?Math.max(1,Math.round(width/160)):0;
 canvas.width=width;canvas.height=height+gap+reflectionHeight;
 const ctx=canvas.getContext('2d');
 if(!ctx){
  diagnostic('cover.art',{result:'failed',phase:'cover-canvas',generation:release.gen});
  throw Error('Card canvas is unavailable');
 }
 canvas.missingArtwork=!image&&(!!customCover||sources.length>0);
 if(canvas.missingArtwork)diagnostic('cover.art',{result:'missing',phase:'cover-source',generation:release.gen});
 ctx.imageSmoothingQuality='high';
 ctx.scale(width/672,height/992);
 if(shell)ctx.drawImage(shell,0,0,672,992);
 else if(!image||!art.whole){
  ctx.fillStyle=release.gen===2?'#bc1634':'#302f32';
  ctx.beginPath();ctx.roundRect(4,4,664,984,76);ctx.fill();
  ctx.fillStyle='#1a191a';
  ctx.beginPath();ctx.roundRect(48,71,576,804,27);ctx.fill();
 }
 if(!small && image && image.naturalWidth<=720)ctx.filter=coverDetailFilter();
 if(image && art.whole)ctx.drawImage(image,0,0,672,992);
 if(image && !art.whole){
  ctx.save();ctx.beginPath();ctx.roundRect(48,71,576,804,27);ctx.clip();
  ctx.beginPath();ctx.rect(48,71,576,718);ctx.clip();
  if(release.custom){
   drawCustomCover(ctx,image,crop);
  }else if(crop&&!parody&&art.bounds){
   const [left,top,right,bottom]=art.bounds;
   const w=image.width*(right-left),h=image.height*(bottom-top);
   const scale=Math.max(576/w,718/h);
   ctx.drawImage(image,image.width*left,image.height*top,w,h,
    336-w*scale/2,430-h*scale/2,w*scale,h*scale);
  }else ctx.drawImage(image,48,71,576,718);
  ctx.restore();
 }
 ctx.filter='none';
 if(!image)writeCaption(ctx,release.custom?.name || release.titles?.[language] || release.name || release.english || '',52,530,600);
 if(parody){
  const name=lang=>((lang==='ja'||lang==='ko')&&release.titles[lang])||release.fanTitles?.[lang]||release.titles[lang]||release.english;
  const y=writeCaption(ctx,name(language),64,769,600);
  writeCaption(ctx,language==='en'?name('ja'):release.english.toUpperCase(),23,y-8,500);
 }
 ctx.font='500 35px monospace';ctx.textBaseline='middle';ctx.textAlign='center';ctx.fillStyle='#f0f0f0';
 ctx.fillText(code||cardLabel(release,region),336,832,552);
 if(reflect){
  // The mirror is static artwork. Rasterize its visible strip once with its face.
  const strip=document.createElement('canvas');
  strip.width=width;strip.height=reflectionHeight;
  const mirror=strip.getContext('2d');
  if(!mirror)return canvas;
  mirror.translate(0,reflectionHeight);mirror.scale(1,-1);
  mirror.drawImage(canvas,0,height-reflectionHeight,width,reflectionHeight,0,0,width,reflectionHeight);
  ctx.resetTransform();ctx.drawImage(strip,0,height+gap);
  strip.width=strip.height=0;
  const top=height+gap,mask=ctx.createLinearGradient(0,top,0,canvas.height);
  mask.addColorStop(0,'rgba(0,0,0,.81)');mask.addColorStop(1,'black');
  ctx.globalCompositeOperation='destination-out';ctx.fillStyle=mask;ctx.fillRect(0,top,width,reflectionHeight);
 }
 return canvas;
}
const visible=new IntersectionObserver(entries=>{
 for(const {target,isIntersecting} of entries){
  target.visible=isIntersecting;
  if(isIntersecting)target.draw();
  else if(!target.shelfFace&&!target.retainWhenHidden?.())target.releaseRaster();
 }
},{rootMargin:'100px'});
const sizes=new ResizeObserver(entries=>{
 for(const {target} of entries)if(target.visible)target.draw();
});
class VaultFace extends HTMLElement{
 token=0;
 retries=0;
 connectedCallback(){visible.observe(this);sizes.observe(this)}
 disconnectedCallback(){
  visible.unobserve(this);sizes.unobserve(this);this.visible=false;
  if(!this.shelfFace||!(this.firstChild instanceof HTMLCanvasElement)||this.firstChild.missingArtwork)this.releaseRaster();
 }
 releaseRaster(){
  clearTimeout(this.retry);
  this.retries=this.pixelWidth=0;this.token++;
  this.replaceChildren();
 }
 setFace(spec,small=false){this.releaseRaster();this.spec=spec;this.small=small;if(this.visible)this.draw()}
 retryDraw(token){
  if(this.retries>=2)return;
  this.retry=setTimeout(()=>{
   if(token===this.token&&this.isConnected&&this.visible){this.pixelWidth=0;this.draw()}
  },300*++this.retries);
 }
 async draw(){
  if(!this.spec||!this.clientWidth)return;
  // Keep a full label for tilted faces. Tiny list thumbnails only need display resolution.
  const pixels = Math.ceil(this.clientWidth * devicePixelRatio);
  const width = Math.min(1344, this.small ? pixels : Math.ceil(pixels * 1.25));
  if(width===this.pixelWidth)return;
  this.pixelWidth=width;
  const token=++this.token;
  try{
   const canvas=await paintFace(this.spec,this.small,width,false,this.reflect);
   if(token!==this.token)return;
   this.replaceChildren(canvas);
   if(canvas.missingArtwork)this.retryDraw(token);
   else this.retries=0;
  }catch(error){
   if(token!==this.token)return;
   if(!this.firstChild){
    const {release,region,fan,crop,base=''}=this.spec;
    const [art,path]=coverSources(release,region,fan,crop)[0]||[];
    const fallback=document.createElement('span');fallback.className='cover-fallback';
    fallback.style.backgroundImage='url("'+base+'shell'+release.gen+'.webp")';
    const picture=document.createElement('img');picture.alt='';
    picture.classList.toggle('whole',!!art?.whole);
    picture.style.objectFit=crop&&!art?.whole?'cover':'fill';
    const url=release.custom?.cover?'data:image/jpeg;base64,'+release.custom.cover:path?base+path:'';
    if(url){
     coverURL(url).catch(()=>url).then(source=>{picture.src=source});
     picture.onerror=()=>picture.remove();
     fallback.append(picture);
    }
    this.replaceChildren(fallback);
   }
   this.retryDraw(token);
   console.warn('Unable to draw cartridge face',error);
  }
 }
}
customElements.define('vault-face',VaultFace);
export function faceElement(spec,small=false){
 const element=document.createElement('vault-face');element.setAttribute('aria-hidden','true');element.setFace(spec,small);return element;
}
