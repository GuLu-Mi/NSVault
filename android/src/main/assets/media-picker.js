import {choose} from './choices.js';
import {t} from './locale.js';

const picks=new Map();
window.vaultMediaEvent=raw=>{
 const event=JSON.parse(raw),pending=picks.get(event.id);
 if(!pending)return;
 if(event.finished){picks.delete(event.id);pending.resolve(event)}
 else pending.progress(event);
};

export function chooseMedia(trigger,{game='',progress=()=>{}}={}){
 return new Promise(resolve=>{
  const id=crypto.randomUUID(),cancel=()=>resolve(null);
  const options=[['photos','照片图库'],['camera','拍照或录像'],['files','选取文件']];
  choose(game?t('添加截图或视频'):t('选择封面'),
   options.map(([value,label])=>({value,label:t(label)})),null,source=>{
    picks.set(id,{resolve,progress});
    window.VaultLibrary.pickMedia({id,source,game});
   },trigger,cancel);
 });
}
