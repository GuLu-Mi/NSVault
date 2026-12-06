import {bindCardGloss} from '../../android/src/main/assets/card-gloss.js';

// All distances are measured in card slots. The damping and flick projection
// match the desktop shelf and are independent of frame rate and display scale.
const clamp = (n, lo, hi) => Math.max(lo, Math.min(hi, n));

export class Shelf {
  constructor(surface, cards, changed, open, initial = 0) {
    this.surface = surface;
    this.cards = cards;
    this.changed = changed;
    this.open = open;
    this.position = this.target = initial;
    this.clearGloss = bindCardGloss(surface, e => e.target.closest('.cart')?.querySelector('vault-face'));
    this.speed = 0;
    this.damping = 19;
    this.hover = {index: -1, x: 0, y: 0};
    this.tilts = cards.map(() => ({x: 0, y: 0}));
    this.reduced = matchMedia('(prefers-reduced-motion: reduce)');
    this.frame = 0;
    this.lastShown = -1;
    this.firstVisible = 0;
    this.lastVisible = -1;
    const resize = () => {
      if (!surface.clientWidth || !surface.clientHeight) return;
      this.width = Math.max(1, Math.min(surface.clientHeight * .50, surface.clientWidth * .40, 310));
      this.visibleDistance = 1 + (surface.clientWidth / 2 / this.width + .6) / .35;
      surface.style.setProperty('--card-width', this.width + 'px');
      surface.style.setProperty('--card-height', this.width * 3.12 / 2.14 + 'px');
      this.wake();
    };
    resize();
    new ResizeObserver(resize).observe(surface);
    surface.addEventListener('wheel', e => this.wheel(e), {passive: false});
    surface.addEventListener('pointerdown', e => this.down(e));
    surface.addEventListener('pointermove', e => this.move(e));
    surface.addEventListener('pointerup', e => this.up(e));
    surface.addEventListener('pointercancel', () => this.cancel());
    surface.addEventListener('lostpointercapture', () => { if (this.pointer) this.cancel(); });
    surface.addEventListener('pointerleave', () => { this.hover.index = -1; this.wake(); });
    surface.addEventListener('keydown', e => {
      if (e.key === 'ArrowLeft' || e.key === 'ArrowRight') {
        e.preventDefault(); this.select(this.target + (e.key === 'ArrowRight' ? 1 : -1));
      } else if (e.key === 'Enter') { e.preventDefault(); this.open(Math.round(this.position)); }
    });
    this.wake();
  }
  replaceCards(cards,index){
    clearTimeout(this.wheelEnd);
    this.cards=cards;this.tilts=cards.map(()=>({x:0,y:0}));
    this.firstVisible=0;this.lastVisible=this.lastShown=-1;
    this.pointer=null;this.hover.index=-1;this.select(index,false);
  }
  bound(value) { return clamp(value, 0, this.cards.length - 1); }
  select(index, animate = true) {
    this.clearGloss();
    clearTimeout(this.wheelEnd);
    this.trackingWheel = false;
    this.target = this.bound(Math.round(index));
    if (!animate) {
      this.position = this.target;
      this.speed = 0;
    }
    // Retarget a running glide without braking at every wheel notch.
    if ((this.target - this.position) * this.speed <= 0) this.speed = 0;
    this.damping = 19;
    this.hover.index = -1;
    this.wake();
  }
  wake() {
    if (this.frame) return;
    this.lastFrame = performance.now();
    this.frame = requestAnimationFrame(t => this.draw(t));
  }
  draw(time) {
    this.frame = 0;
    if(!this.cards.length)return;
    const dt = clamp((time - this.lastFrame) / 1000, 0, .06);
    this.lastFrame = time;
    if (!this.pointer) {
      const offset = this.position - this.target;
      const v = this.speed + this.damping * offset;
      const decay = Math.exp(-this.damping * dt);
      const remain = (offset + v * dt) * decay;
      if (this.reduced.matches || remain * offset <= 0 || Math.abs(remain) < .0006 && Math.abs(this.speed) < .025) {
        this.position = this.target;
        this.speed = 0;
      } else {
        this.position = this.target + remain;
        this.speed = (this.speed - this.damping * v * dt) * decay;
      }
    }
    const shown = Math.round(this.position);
    if (shown !== this.lastShown) { this.lastShown = shown; this.changed(shown); }
    let animating = this.position !== this.target && !this.pointer;
    const first=Math.max(0,Math.ceil(this.position-this.visibleDistance));
    const last=Math.min(this.cards.length-1,Math.floor(this.position+this.visibleDistance));
    for(let i=this.firstVisible;i<=this.lastVisible;i++){
      if(i>=first && i<=last)continue;
      this.cards[i].hidden=true;
      this.tilts[i].x=this.tilts[i].y=0;
    }
    this.firstVisible=first;
    this.lastVisible=last;
    for(let index=first;index<=last;index++){
      const element=this.cards[index];
      const d=index-this.position,dist=Math.abs(d),side=Math.sign(d);
      if (element.hidden) {
        element.hidden = false;

      }
      const near = Math.min(dist, 1), turn = near * near * (3 - 2 * near);
      const hot = index === this.hover.index && !this.reduced.matches;
      const tilt = this.tilts[index], follow = 1 - Math.exp(-dt / .075);
      const x = hot ? -this.hover.y * 7.4 : 0, y = hot ? this.hover.x * 9.2 : 0;
      tilt.x += (x - tilt.x) * follow; tilt.y += (y - tilt.y) * follow;
      if (Math.abs(x-tilt.x) + Math.abs(y-tilt.y) > .025) animating = true;
      const dx = side * this.width * (.94 * near + .35 * Math.max(0, dist - 1));
      const angle = -side * 55 * turn + tilt.y;
      const scale = 1 - turn * .086;
      element.style.zIndex = 1000 - Math.round(dist);
      // Project the back shell into the front plane, as in the Mac shelf.
      const thickness = this.width * .058;
      element.style.setProperty('--depth-x', -thickness * Math.tan(angle * Math.PI / 180) + 'px');
      element.style.setProperty('--depth-y', thickness * Math.tan(tilt.x * Math.PI / 180) + this.width * .004 + 'px');
      element.style.transform = 'translate(-50%,-50%) translateX('+dx+'px) perspective('+(this.width*4.2)+'px) rotateY('+angle+'deg) rotateX('+tilt.x+'deg) scale('+scale+')';
    }
    if (animating) this.frame = requestAnimationFrame(t => this.draw(t));
  }
  wheel(e) {
    if (e.ctrlKey || this.pointer) return;
    e.preventDefault();
    const horizontal = Math.abs(e.deltaX) > Math.abs(e.deltaY);
    const delta = horizontal ? e.deltaX : e.deltaY;
    if (!delta) return;
    this.clearGloss();
    // Chromium sends wheel notches both as lines and as multiples of 100 CSS pixels.
    const unit = Math.abs(delta) % 100 === 0 ? 100 : 120;
    const notch = e.deltaMode !== 0 || (!horizontal && Math.abs(delta) >= unit && Math.abs(delta) % unit === 0);
    if (notch) {
      const steps = e.deltaMode ? 1 : Math.max(1, Math.round(Math.abs(delta)/unit));
      this.select(this.target + Math.sign(delta) * steps);
      return;
    }
    // Accumulate fractional slots. Interpolate between sparse WebView2 input events.
    const origin = this.trackingWheel ? this.target : this.position;
    this.target = this.bound(origin + delta / (this.width * .68));
    this.trackingWheel = true;
    this.hover.index = -1;
    this.damping = 38;
    if ((this.target - this.position) * this.speed < 0) this.speed = 0;
    clearTimeout(this.wheelEnd);
    this.wheelEnd = setTimeout(() => this.select(Math.round(this.target)), 130);
    this.wake();
  }
  down(e) {
    if (e.button !== 0 || this.pointer) return;
    this.select(Math.round(this.position));
    this.speed = 0;
    this.surface.focus({preventScroll:true});
    const index = e.target.closest('.cart')?.dataset.index;
    this.pointer = {id:e.pointerId, x:e.clientX, start:this.position, last:this.position,
      time:e.timeStamp, speed:0, index:index === undefined ? -1 : Number(index), dragging:false};
    this.surface.setPointerCapture(e.pointerId);
  }
  move(e) {
    const p = this.pointer;
    if (p && p.id !== e.pointerId) return;
    if (p) {
      const dx = e.clientX - p.x;
      if (!p.dragging && Math.abs(dx) <= 4) return;
      p.dragging = true;
      const dt = Math.max(1/240, (e.timeStamp-p.time)/1000);
      this.hover.index = -1;
      this.position = this.bound(p.start - dx / (this.width * .78));
      const speed = clamp((this.position-p.last)/dt,-24,24);
      if (p.speed * speed < 0) p.speed = 0;
      p.speed += (speed-p.speed)*(1-Math.exp(-dt/.036));
      p.last = this.position; p.time = e.timeStamp;
    } else {
      const el = e.target.closest('.cart');
      this.hover.index = el ? Number(el.dataset.index) : -1;
      if (el) {
        const r = el.getBoundingClientRect();
        this.hover.x = clamp((e.clientX-r.left)/r.width-.5,-.5,.5);
        this.hover.y = clamp((e.clientY-r.top)/r.height-.5,-.5,.5);
      }
    }
    this.wake();
  }
  up(e) {
    const p = this.pointer;
    if (!p || p.id !== e.pointerId) return;
    if (e.clientX !== p.x && (!p.dragging || Math.abs(this.bound(p.start-(e.clientX-p.x)/(this.width*.78))-p.last)>.001)) this.move(e);
    this.pointer = null;
    if (p.dragging) {
      const speed = this.reduced.matches ? 0 : p.speed * Math.exp(-Math.max(0,(e.timeStamp-p.time)/1000-.018)/.036);
      const fast = Math.abs(speed)>2.4;
      this.select(Math.round(this.position + speed*(fast ? .30 : .08)));
      this.damping = fast ? 8 : 19;
      this.speed = speed*(this.target-this.position)>0 ? speed : 0;
    } else if (p.index >= 0) {
      const centered = Math.round(this.position) === p.index;
      this.select(p.index);
      if (centered) this.open(p.index);
    }
    this.wake();
  }
  cancel() { this.pointer = null; this.select(Math.round(this.position)); }
}
