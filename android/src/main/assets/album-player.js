import {mediaIcon} from './media-icons.js';

function timeLabel(seconds){
  const whole=Number.isFinite(seconds)?Math.max(0,Math.floor(seconds)):0;
  return Math.floor(whole/60)+':'+String(whole%60).padStart(2,'0');
}

export function albumPlayer(video,t,expand){
  const player=document.createElement('div'),bar=document.createElement('div');
  player.className='album-player';bar.className='album-player-bar';
  video.playsInline=true;video.controls=false;
  const clock=document.createElement('output'),seek=document.createElement('input');
  clock.className='album-clock';seek.className='album-seek';seek.type='range';
  seek.min='0';seek.step='0.01';seek.value='0';seek.disabled=true;
  seek.setAttribute('aria-label',t('播放进度'));
  function button(action){
    const b=document.createElement('button');b.type='button';b.onclick=action;return b;
  }
  function label(b,icon,title){
    if(b.dataset.icon===icon)return;
    b.dataset.icon=icon;b.replaceChildren(mediaIcon(icon));b.setAttribute('aria-label',t(title));b.title=t(title);
  }
  const toggle=()=>video.paused?video.play().catch(()=>{}):video.pause();
  const play=button(toggle),sound=button(()=>{video.muted=!video.muted});
  video.onclick=toggle;
  video.addEventListener('play',()=>{
    for(const other of document.querySelectorAll('.album-player video'))if(other!==video)other.pause();
  });
  function update(){
    const duration=video.duration,valid=Number.isFinite(duration)&&duration>0;
    seek.disabled=!valid;seek.max=String(valid?duration:1);seek.value=String(video.currentTime||0);
    seek.style.setProperty('--played',(valid?100*video.currentTime/duration:0)+'%');
    clock.textContent=timeLabel(video.currentTime)+' / '+(valid?timeLabel(duration):'–:––');
    seek.setAttribute('aria-valuetext',clock.textContent);
    label(play,video.paused?'play':'pause',video.paused?'播放视频':'暂停');
    label(sound,video.muted?'silent':'sound',video.muted?'开启声音':'静音');
  }
  seek.oninput=()=>{if(!seek.disabled){video.currentTime=Number(seek.value);update()}};
  for(const event of ['loadedmetadata','durationchange','timeupdate','play','pause','ended','volumechange'])video.addEventListener(event,update);
  bar.append(play,clock,seek,sound);
  if(expand){const b=button(expand);label(b,'expand','全屏播放');bar.append(b)}
  player.append(video,bar);update();return player;
}
