// Locate the card through the shelf's own hit test. Android scrolls a native rail
// beneath its visual stack, so the pointer's DOM target there is a scroll tile.
export function bindCardGloss(surface, hitTest, {touch = false} = {}) {
  let lit, press, holdTimer, skipClick = false;
  const holdMs = 240;
  function clear() {
    lit?.classList.remove('gloss-lit');
    lit = null;
  }
  function illuminate(face, event, finger) {
    if (lit !== face) clear();
    if (!face) return;
    if (!face.classList.contains('gloss-face')) {
      const shell = (face.spec.base || '') + 'shell' + face.spec.release.gen + '.webp';
      face.style.setProperty('--gloss-mask', 'url("' + new URL(shell, document.baseURI).href + '")');
      face.classList.add('gloss-face');
    }
    const bounds = face.getBoundingClientRect();
    if (!bounds.width || !bounds.height) return clear();
    const clamp = n => Math.max(0, Math.min(1, n));
    const u = clamp((event.clientX - bounds.left) / bounds.width);
    // Keep the brightest part visible just above a fingertip.
    const lift = finger ? Math.min(24, bounds.height * .13) : 0;
    const v = clamp((event.clientY - bounds.top - lift) / bounds.height);
    // CSS background-position percentages refer to the space left around the texture.
    face.style.setProperty('--gloss-position', ((u-.34)/.32*100).toFixed(2)+'% '+((v-.22)/.56*100).toFixed(2)+'%');
    face.classList.add('gloss-lit');
    lit = face;
  }
  function holdMove(event) {
    if (press?.inspecting && event.touches.length === 1 && event.cancelable) event.preventDefault();
  }
  function endHold() {
    clearTimeout(holdTimer);
    surface.removeEventListener('touchmove', holdMove);
  }
  function finish(event) {
    if (press && event.pointerId === press.id) {
      skipClick = press.inspecting || performance.now() - press.start >= holdMs;
      endHold();press = null;
    }
    clear();
  }
  surface.addEventListener('pointerdown', event => {
    endHold();skipClick = false;
    if (!event.isPrimary) { press = null; clear(); return; }
    if (!touch || event.pointerType === 'mouse') { clear(); return; }
    const face = hitTest(event);
    if (!face) return;
    press = {id:event.pointerId, face, start:performance.now(), x:event.clientX, y:event.clientY, inspecting:false};
    holdTimer = setTimeout(() => {
      if (!press) return;
      press.inspecting = true;
      surface.addEventListener('touchmove', holdMove, {passive:false});
      illuminate(face,event,true);
    },holdMs);
  }, {passive:true});
  surface.addEventListener('pointermove', event => {
    if (event.pointerType === 'mouse') {
      if (!event.buttons) illuminate(hitTest(event), event, false);
      return;
    }
    if (!press || press.id !== event.pointerId) return;
    const distance = Math.hypot(event.clientX - press.x, event.clientY - press.y);
    if (distance > 8 && !press.inspecting && performance.now() - press.start < holdMs) {
      endHold();press = null; clear(); return;
    }
    if(press.inspecting)illuminate(press.face, event, true);
  }, {passive:true});
  if (touch) {
    surface.addEventListener('contextmenu', event => { if (press) event.preventDefault(); });
    surface.addEventListener('click', event => {
      if (skipClick && event.detail) { skipClick=false; event.preventDefault(); event.stopImmediatePropagation(); }
    }, true);
  }
  for (const name of ['pointerup','pointercancel','lostpointercapture']) surface.addEventListener(name, finish);
  surface.addEventListener('pointerleave', () => { if (!press) clear(); });
  surface.addEventListener('scroll', clear, {passive:true});
  return clear;
}
