import * as THREE from 'three';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';
import { MeshoptDecoder } from 'three/addons/libs/meshopt_decoder.module.js';

const models = new Map();
const loader = new GLTFLoader().setMeshoptDecoder(MeshoptDecoder);
function modelFor(generation) {
  if (!models.has(generation)) {
    const pending = loader.loadAsync('./models/ns'+generation+'.glb').then(({scene}) => {
      // SceneKit exports its resin color swatches in sRGB. glTF expects linear values.
      const seen = new Set();
      scene.traverse(node => {
        if (!node.isMesh) return;
        for (const m of [].concat(node.material)) {
          if (seen.has(m)) continue;
          seen.add(m);
          if (!m.map) m.color.convertSRGBToLinear();
          else { m.roughness = .42; m.metalness = .18; }
        }
      });
      const sticker = scene.getObjectByName('Sticker');
      const pos = sticker.geometry.getAttribute('position');
      const uv = [];
      for (let i=0; i<pos.count; i++) uv.push(pos.getX(i)/1.80+.5, pos.getY(i)/2.5125+.5);
      sticker.geometry.setAttribute('uv', new THREE.Float32BufferAttribute(uv,2));
      sticker.material = new THREE.MeshBasicMaterial();
      return scene;
    }).catch(error => { models.delete(generation); throw error; });
    models.set(generation,pending);
  }
  return models.get(generation);
}

export class Viewer {
  constructor(stage, {animateReset = false} = {}) {
    this.animateReset = animateReset;
    this.reduceMotion = matchMedia("(prefers-reduced-motion: reduce)");
    this.stage = stage;
    this.scene = new THREE.Scene();
    this.pitch = new THREE.Group();
    this.yaw = new THREE.Group();
    this.pitch.add(this.yaw);
    this.scene.add(this.pitch);
    this.camera = new THREE.PerspectiveCamera(2*Math.atan(2.22/20)*180/Math.PI,1,.1,30);
    this.camera.position.z = 20.165;
    this.scene.add(new THREE.HemisphereLight(0xffffff,0xbabecc,1.35));
    for (const [x,y,z,power] of [[-2,3,4,2],[4,1,2,.9],[-1,2,-3,1.8]]) {
      const light = new THREE.DirectionalLight(0xfff6eb,power);
      light.position.set(x,y,z); this.scene.add(light);
    }
    this.renderer = new THREE.WebGLRenderer({alpha:true,antialias:true});
    stage.append(this.renderer.domElement);
    this.version = 0;
    this.resize();
    this.resizeObserver = new ResizeObserver(() => this.resize());
    this.resizeObserver.observe(stage);
    this.listeners = new AbortController();
    const events = {signal:this.listeners.signal};
    stage.addEventListener('pointermove', e => {
      if (e.pointerType !== 'mouse' && !e.buttons) return;
      if (this.tapStart && Math.hypot(e.clientX-this.tapStart.x,e.clientY-this.tapStart.y)>10) {
        this.tapStart = this.lastTap = null;
      }
      const last = this.last; this.last = {x:e.clientX,y:e.clientY};
      if (!last) return;
      const sensitivity = Math.PI / (stage.clientWidth*.48);
      this.rotate((e.clientX-last.x)*sensitivity,(e.clientY-last.y)*sensitivity*.52);
    },events);
    stage.addEventListener('pointerdown', e => {
      this.returnMotion = null;
      if (this.animateReset && e.pointerType==='touch') {
        this.tapStart = e.isPrimary ? {x:e.clientX,y:e.clientY,time:e.timeStamp} : null;
        if (!e.isPrimary) this.lastTap = null;
      }
      stage.focus(); this.last = {x:e.clientX,y:e.clientY};
      if (e.pointerType !== 'mouse') stage.setPointerCapture(e.pointerId);
    },events);
    stage.addEventListener('pointerleave', () => { this.last = null; },events);
    stage.addEventListener('pointercancel', () => { this.last = this.tapStart = this.lastTap = null; },events);
    stage.addEventListener('pointerup', e => {
      if (!this.animateReset || e.pointerType!=='touch') return;
      const start=this.tapStart, previous=this.lastTap;
      this.last = this.tapStart = this.lastTap = null;
      if (!start || e.timeStamp-start.time>350 || Math.hypot(e.clientX-start.x,e.clientY-start.y)>10) return;
      if (previous && e.timeStamp-previous.time<=400 && Math.hypot(e.clientX-previous.x,e.clientY-previous.y)<=26) {
        this.doubleTapTime=e.timeStamp;
        this.reset(true);
      } else this.lastTap={x:e.clientX,y:e.clientY,time:e.timeStamp};
    },events);
    stage.addEventListener('dblclick', e => {
      // Some WebViews synthesize a mouse double-click after the two touch releases.
      if (this.animateReset && this.doubleTapTime!=null && e.timeStamp-this.doubleTapTime<450) return;
      this.reset(this.animateReset);
    },events);
    stage.addEventListener('keydown', e => {
      const delta = {ArrowLeft:[-Math.PI/8,0],ArrowRight:[Math.PI/8,0],ArrowUp:[0,-Math.PI/12],ArrowDown:[0,Math.PI/12]}[e.key];
      if (delta) { e.preventDefault(); this.rotate(...delta); }
    },events);
  }
  rotate(yaw,pitch) {
    this.returnMotion = null;
    this.yaw.rotation.y = (this.yaw.rotation.y+yaw)%(2*Math.PI);
    this.pitch.rotation.x = Math.max(-1.32,Math.min(1.32,this.pitch.rotation.x+pitch));
    this.render();
  }
  reset(animate = false) {
    this.last = null;
    const yaw = Math.atan2(Math.sin(this.yaw.rotation.y), Math.cos(this.yaw.rotation.y));
    const pitch = this.pitch.rotation.x;
    const distance = Math.max(Math.abs(yaw), Math.abs(pitch));
    if (animate && !this.reduceMotion.matches && distance > .005) {
      this.returnMotion = {yaw, pitch, start:performance.now(), duration:200 + 170 * distance / Math.PI};
    } else {
      this.returnMotion = null;
      this.yaw.rotation.y = this.pitch.rotation.x = 0;
    }
    this.render();
  }
  resize() {
    const {clientWidth:w,clientHeight:h} = this.stage;
    if (!w || !h) return;
    // Match the screen density on phones, but bound the GPU work on large displays.
    const density = Math.min(devicePixelRatio, 3.5, Math.sqrt(2200000 / (w*h)));
    this.renderer.setDrawingBufferSize(w,h,density);
    this.camera.aspect = w/h; this.camera.updateProjectionMatrix(); this.render();
  }
  get facePixels() {
    return Math.min(1344, Math.max(672, Math.ceil(this.renderer.domElement.height * 672 / 992)));
  }
  render() {
    if (this.frame || !this.stage.clientWidth) return;
    this.frame = requestAnimationFrame(time => {
      this.frame = 0;
      const motion = this.returnMotion;
      if (motion) {
        const t = Math.min(1, Math.max(0, (time - motion.start) / motion.duration));
        const remaining = (1 - t) ** 3;
        this.yaw.rotation.y = motion.yaw * remaining;
        this.pitch.rotation.x = motion.pitch * remaining;
        if (t === 1) this.returnMotion = null;
      }
      this.renderer.render(this.scene,this.camera);
      if (this.returnMotion) this.render();
    });
  }
  close() {
    this.version++; this.last = null; this.returnMotion = null;
    this.tapStart = this.lastTap = this.doubleTapTime = null;
    this.yaw.clear();
    this.texture?.dispose(); this.texture = null;
  }
  dispose() {
    this.close();
    this.listeners.abort();
    this.resizeObserver.disconnect();
    cancelAnimationFrame(this.frame);
    this.frame = 0;
    this.renderer.dispose();
    this.renderer.domElement.remove();
    this.renderer.forceContextLoss();
  }
  async show(card, img) {
    this.close();
    const version = this.version;
    this.reset(); this.resize();
    const model = await modelFor(card.generation);
    if (version !== this.version) return;
    const label = document.createElement('canvas');
    label.width=Math.round(576*img.width/672);label.height=Math.round(804*img.height/992);
    label.getContext('2d').drawImage(img,48*img.width/672,71*img.height/992,label.width,label.height,0,0,label.width,label.height);
    this.texture = new THREE.CanvasTexture(label);
    this.texture.colorSpace = THREE.SRGBColorSpace;
    this.texture.anisotropy = Math.min(8,this.renderer.capabilities.getMaxAnisotropy());
    const material = model.getObjectByName('Sticker').material;
    material.map = this.texture; material.needsUpdate = true;
    this.yaw.add(model); this.render();
  }
}
