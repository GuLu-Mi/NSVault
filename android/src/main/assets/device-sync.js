import {syncCall as call,hasSync} from './sync-bridge.js';
import {finishAlbumImports} from './album.js';
import {mediaIcon} from './media-icons.js';
import {platform} from './platform.js';
const messages={
  waiting:'请打开对端应用，并确认两端都已更新。','old-peer':'请打开对端应用，并确认两端都已更新。',
  offline:'设备未连接，请确认两端已打开且在同一局域网。',
  address:'请输入对方显示的局域网地址。',
  code:'请检查配对码。',refused:'配对码已过期或设备已取消配对。',
  'address-required':'请输入对方显示的局域网地址。',
  'local-network':'请在系统设置中允许 NS Vault 使用本地网络，并确认两端在同一 Wi-Fi。',
  'peer-identity':'设备身份无法确认，请核对地址或重新配对。',
  'identity':'设备身份无法确认，请核对地址或重新配对。',
};
export function deviceSync({host,t,read,apply,blocked,titleFor}){
  if(!hasSync()){host.hidden=true;return}
  const node=(tag,text)=>{const n=document.createElement(tag);if(text)n.textContent=text;return n};
  const button=(key,action)=>{const b=node('button',t(key));b.type='button';b.onclick=action;return b};
  const heading=node('h3',t('设备同步')),group=node('div'),auto=node('input');
  group.className='prefs-group settings-group sync-group';
  const row=(element,key,icon)=>{
    element.className='prefs-row setting-row sync-row';
    element.replaceChildren(mediaIcon(icon),node('span',t(key)));
    return element;
  };
  const label=row(node('label'),'自动同步','sync');
  auto.type='checkbox';auto.className='prefs-switch';auto.setAttribute('role','switch');label.append(auto);
  const manual=row(button('立即同步',()=>action({Op:'manual'})),'立即同步','device');
  manual.append(mediaIcon('forward'));
  const pairing=node('details'),summary=row(node('summary'),'配对设备','pair');
  summary.append(mediaIcon('forward'));
  const panel=node('div'), choices=node('div'), display=node('div'), entry=node('form');
  panel.className='pair-panel';choices.className='pair-choices';display.className='pair-code';entry.className='pair-entry';
  const qr=node('img'),invitation=node('output');
  qr.alt=t('配对码');qr.width=qr.height=128;qr.hidden=true;
  display.append(qr,invitation);display.hidden=entry.hidden=true;
  const invite=button('显示配对码',()=>{selectMode('show');action({Op:'invite'})});
  const enter=button('输入配对码',()=>{selectMode('enter');code.focus()});
  function selectMode(mode){
    display.hidden=mode!=='show';entry.hidden=mode!=='enter';
    invite.setAttribute('aria-pressed',String(!display.hidden));enter.setAttribute('aria-pressed',String(!entry.hidden));
  }
  choices.append(invite,enter);
  const code=node('input'),addr=node('input');
  for(const [input,key] of [[code,'配对码'],[addr,platform.native?'局域网地址（必填）':'局域网地址（选填）']]){
    const field=node('label',t(key));field.append(input);entry.append(field);
    input.autocomplete='off';input.spellcheck=false;
  }
  if(platform.native){addr.placeholder='192.168.1.100:47381';addr.required=true;addr.maxLength=64;code.maxLength=32}
  const join=node('button',t('连接设备'));join.type='submit';join.disabled=true;
  code.oninput=addr.oninput=()=>{join.disabled=!code.value.trim() || (platform.native&&!addr.value.trim())};
  entry.onsubmit=e=>{e.preventDefault();if(!join.disabled)action({Op:'pair',Code:code.value.trim(),Address:addr.value.trim()})};
  entry.append(join);panel.append(choices,display,entry);pairing.append(summary,panel);
  pairing.ontoggle=()=>{if(pairing.open)action({Op:platform.native?'wake':'nearby'});else selectMode('')};
  const peers=node('div'),status=node('small'),conflicts=node('div');
  status.className='sync-status';conflicts.className='sync-conflicts';status.setAttribute('role','status');
  const progress=node('div'),caption=node('small'),bar=node('progress');
  progress.hidden=true;progress.className='album-transfer';bar.setAttribute('aria-label',t('正在同步…'));
  progress.append(caption,bar);
  const addressDialog=node('dialog'),addressForm=node('form'),editAddress=node('input');
  if(platform.native){
    const addressTitle=node('h2',t('更新设备地址')),field=node('label',t('局域网地址（必填）')),actions=node('div');
    const save=node('button',t('保存')),cancel=button('取消',()=>addressDialog.close());
    addressTitle.id='sync-address-title';addressDialog.className='sheet';addressDialog.setAttribute('aria-labelledby',addressTitle.id);
    editAddress.required=true;editAddress.maxLength=64;editAddress.autocomplete='off';editAddress.spellcheck=false;
    editAddress.placeholder='192.168.1.100:47381';field.append(editAddress);actions.className='actions';actions.append(cancel,save);
    addressForm.append(addressTitle,field,actions);addressDialog.append(addressForm);
  }
  group.append(label,manual,progress,peers,pairing,status,conflicts);host.replaceChildren(heading,group);
  if(platform.native)host.append(addressDialog);
  host.addEventListener('vault-pair-invitation',event=>{
    pairing.open=true;selectMode('enter');code.value=event.detail.code;addr.value=event.detail.address;code.oninput();
    (join.disabled?addr:join).focus();
  });
  auto.onchange=()=>action({Op:'auto',Enabled:auto.checked});
  let albumRevision=-1,generation=-1, localDirty=true, edits=0;
  document.addEventListener('vault-sync-dirty',()=>{localDirty=true;edits++});
  let chain=Promise.resolve(),queued=false,notice='',lastView='';
  const syncMessage=key=>t(platform.native&&key==='offline'?messages['local-network']:messages[key]||'设备同步失败');
  function enqueue(fn){chain=chain.then(fn).catch(error=>{status.textContent=syncMessage(error.code)});return chain}
  function render(result,op){
    const error=result.error;
    if(error){notice=syncMessage(error);status.textContent=notice;return}
    if(op==='pair'){code.value='';addr.value='';join.disabled=true;pairing.open=false;notice=''}
    if(op==='manual'){notice=t('正在同步…')}
    const transfer=result.Transfer;
    progress.hidden=!transfer;
    if(transfer){bar.max=transfer.Total;bar.value=transfer.Done;caption.textContent=transfer.Peer+' · '+transfer.Name+' · '+Math.floor(100*transfer.Done/transfer.Total)+'%'}
    auto.checked=result.auto;manual.disabled=!result.peers?.length || !!result.Busy;
    qr.hidden=!result.QR;if(result.QR)qr.src='data:image/png;base64,'+result.QR;else qr.removeAttribute('src');
    invitation.textContent=[result.Code,result.Address].filter(Boolean).join('\n');
    peers.replaceChildren(...(result.peers||[]).map(peer=>{
      const line=node('div'),name=node('span',peer.Name),forget=button('取消配对',()=>action({Op:'forget',ID:peer.ID}));
      if(peer.Last)name.append(node('small',t('上次同步')+' · '+new Date(peer.Last*1000).toLocaleString()));
      line.className='sync-peer';line.append(mediaIcon('device'),name);
      if(platform.native)line.append(button('更新设备地址',()=>{
        editAddress.value=peer.Address||'';
        addressForm.onsubmit=event=>{
          event.preventDefault();addressDialog.close();action({Op:'updateAddress',ID:peer.ID,Address:editAddress.value.trim()});
        };
        addressDialog.showModal();editAddress.focus();
      }));
      line.append(forget);return line;
    }));
    if(result.Status)notice=syncMessage(result.Status);
    else if(result.peers?.some(p=>p.Last && Date.now()-p.Last*1000<15000))notice='';
    status.textContent=result.Busy?t('正在同步…'):notice;
    if(op==='view')conflicts.replaceChildren(...(result.conflicts||[]).map(c=>{
      const row=node('div'), label={note:'备注',source:'购买渠道',acquired:'购买日期',wishPrice:'目标价',copyPrice:'入手价',targetPrice:'目标价',printedCode:'卡面编号',physicalEdition:'实体版本',market:'地区',game:'游戏'}[c.Field];
      const title=node('strong',[titleFor(c.Game),t(label||'选择要保留的更改')].filter(Boolean).join(' · '));
      row.append(title);
      for(const option of c.Options){
        const parsed=JSON.parse(option), b=node('button',Object.values(parsed).join(' · ')||'—');
        b.onclick=()=>action({Op:'resolve',ID:c.ID,Field:c.Field,Choice:option});row.append(b);
      }return row;
    }));
  }
  async function update(){
    if(document.hidden)return;
    const ping=await call({Op:'status'});
    if(albumRevision!==ping.AlbumRevision){
      albumRevision=ping.AlbumRevision;document.dispatchEvent(new Event('vault-album-changed'));
    }
    if(blocked()){drawIfChanged(ping,'status');return}
    if(!localDirty && !ping.error && generation===ping.Revision){
      drawIfChanged(ping,'status');return;
    }
    const original=read(), view=JSON.stringify(original);
    const result=await call({Op:'view',Doc:original});
    if(result.doc && (blocked() || view!==JSON.stringify(read()))){localDirty=true;return}
    let expected=edits;
    if(result.doc){
      await apply(result.doc);expected=edits;
      const ack=await call({Op:'ack',Doc:read()});if(ack.error)throw Error(ack.error);
    }
    if(!result.error && expected===edits && (!result.doc || !blocked()) && (!result.doc ? view===JSON.stringify(read()) : true)){
      generation=result.Revision;localDirty=false;
    }
    drawIfChanged(result,'view');
  }
  function drawIfChanged(result,op){
    const signature=JSON.stringify([result.Transfer,result.auto,result.peers,result.Busy,result.Status,result.Code,result.Address,result.conflicts,result.error,notice]);
    if(signature!==lastView){render(result,op);lastView=signature}
  }
  function action(q){return enqueue(async()=>{
    notice='';
    if(q.Op==='manual'){manual.disabled=true;status.textContent=t('正在同步…');await finishAlbumImports();await update()}
    render(await call(q),q.Op);lastView='';
    if(q.Op==='pair'||q.Op==='resolve')await update();
  })}
  function tick(){if(!queued&&!document.hidden){queued=true;enqueue(update).finally(()=>{queued=false})}}
  document.addEventListener('visibilitychange',()=>{
    if(document.hidden){if(!platform.native)enqueue(()=>call({Op:'sleep'}))}
    else tick();
  });
  window.addEventListener('focus',tick);setInterval(()=>{if(!progress.hidden||manual.disabled&&auto.checked||host.getClientRects().length)tick()},700);
  setInterval(tick,3500);tick();
}
