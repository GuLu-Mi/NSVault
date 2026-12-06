import {CartridgeWear} from './wear.js';
import * as THREE from 'three';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';
import { MeshoptDecoder } from 'three/addons/libs/meshopt_decoder.module.js';

const models = new Map();
const loader = new GLTFLoader().setMeshoptDecoder(MeshoptDecoder);
function modelFor(name, url) {
  if (!models.has(name)) {
    const pending = loader.loadAsync(url).then(({scene}) => {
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
    }).catch(error => { models.delete(name); throw error; });
    models.set(name,pending);
  }
  return models.get(name);
}

export class Viewer {
  constructor(stage, {animateReset = false, mouseDragOnly = false, report = () => {}, onWearChange = () => true, modelURL = name => './models/' + name + '.glb'} = {}) {
    this.animateReset = animateReset;
    this.report = report;
    this.reduceMotion = matchMedia("(prefers-reduced-motion: reduce)");
    this.stage = stage;
    this.modelURL = modelURL;
    this.scene = new THREE.Scene();
    this.pitch = new THREE.Group();
    this.yaw = new THREE.Group();
    this.pitch.add(this.yaw);
    this.wear = new CartridgeWear(this.yaw);
    this.wear.slider?.addEventListener('input', () => {
      this.wear.set(this.wear.slider.valueAsNumber);
      this.render();
    });
    this.wear.slider?.addEventListener('change', async () => {
      const {copyID, savedLevel} = this.wear;
      if (!copyID) return;
      const level = this.wear.slider.valueAsNumber;
      if (await onWearChange(copyID,level)) {
        if (this.wear.copyID===copyID) this.wear.savedLevel=level;
      } else if (this.wear.copyID===copyID && this.wear.slider.valueAsNumber===level) {
        this.wear.set(savedLevel);
        this.render();
      }
    });
    this.scene.add(this.pitch);
    this.modelFieldOfView = 2 * Math.atan(2.22 / 20) * 180 / Math.PI;
    this.camera = new THREE.PerspectiveCamera(this.modelFieldOfView,1,.1,30);
    this.camera.position.z = 20.165;
    this.scene.add(new THREE.HemisphereLight(0xffffff,0xbabecc,1.35));
    for (const [x,y,z,power] of [[-2,3,4,2],[4,1,2,.9],[-1,2,-3,1.8]]) {
      const light = new THREE.DirectionalLight(0xfff6eb,power);
      light.position.set(x,y,z); this.scene.add(light);
    }
    this.renderer = new THREE.WebGLRenderer({alpha:true,antialias:true});
    this.renderer.domElement.addEventListener('webglcontextlost', () => this.report('detail.model',{result:'failed',phase:'context-lost',generation:this.generation}));
    this.renderer.domElement.addEventListener('webglcontextrestored', () => {
      this.render();
      this.report('detail.model',{result:'ok',phase:'context-restored',generation:this.generation});
    });
    stage.append(this.renderer.domElement);
    this.version = 0;
    this.resize();
    new ResizeObserver(() => this.resize()).observe(stage);
    const tracksPointer = e => e.pointerType !== 'mouse' || mouseDragOnly;
    let mouseReportsButtons = false;
    stage.addEventListener('pointermove', e => {
      if (tracksPointer(e) ? e.pointerId !== this.activePointer : this.activePointer != null) return;
      if (mouseDragOnly && e.pointerType === 'mouse' && mouseReportsButtons && !(e.buttons & 1)) {
        this.activePointer = this.last = null;
        return;
      }
      if (this.tapStart && Math.hypot(e.clientX-this.tapStart.x,e.clientY-this.tapStart.y)>10) {
        this.tapStart = this.lastTap = null;
      }
      const last = this.last; this.last = {x:e.clientX,y:e.clientY};
      if (!last) return;
      const sensitivity = Math.PI / (stage.clientWidth*.48);
      this.rotate((e.clientX-last.x)*sensitivity,(e.clientY-last.y)*sensitivity*.52,e.pointerType);
    });
    stage.addEventListener('pointerdown', e => {
      if (tracksPointer(e)) {
        if (!e.isPrimary) return;
        if (e.pointerType === 'mouse' && (e.button !== 0 || this.activePointer != null)) return;
        this.activePointer = e.pointerId;
        // Some remote input streams report zero even on a primary pointerdown.
        if (e.pointerType === 'mouse') mouseReportsButtons = Boolean(e.buttons & 1);
        // Release desktop drags at the edge so the controls beside the model keep their own gestures.
        if (e.pointerType !== 'mouse') stage.setPointerCapture(e.pointerId);
      }
      this.returnMotion = null;
      if (this.animateReset && e.pointerType==='touch') {
        this.tapStart = {x:e.clientX,y:e.clientY,time:e.timeStamp};
      }
      if (e.pointerType === 'mouse') stage.focus({preventScroll:true});
      this.last = {x:e.clientX,y:e.clientY};
    });
    stage.addEventListener('pointerleave', e => {
      if (mouseDragOnly && e.pointerType === 'mouse' && e.pointerId === this.activePointer) this.activePointer = null;
      if (this.activePointer == null) this.last = null;
    });
    const cancelPointer = e => {
      if (e.pointerId !== this.activePointer) return;
      this.activePointer = this.last = this.tapStart = this.lastTap = null;
    };
    stage.addEventListener('pointercancel', cancelPointer);
    stage.addEventListener('lostpointercapture', cancelPointer);
    if (mouseDragOnly) {
      stage.ownerDocument.defaultView.addEventListener('blur', () => {
        this.activePointer = this.last = null;
      });
    }
    stage.addEventListener('pointerup', e => {
      if (e.pointerId !== this.activePointer) return;
      this.activePointer = this.last = null;
      if (!this.animateReset || e.pointerType!=='touch') return;
      const start=this.tapStart, previous=this.lastTap;
      this.last = this.tapStart = this.lastTap = null;
      if (!start || e.timeStamp-start.time>350 || Math.hypot(e.clientX-start.x,e.clientY-start.y)>10) return;
      if (previous && e.timeStamp-previous.time<=400 && Math.hypot(e.clientX-previous.x,e.clientY-previous.y)<=26) {
        this.doubleTapTime=e.timeStamp;
        this.reset(true);
      } else this.lastTap={x:e.clientX,y:e.clientY,time:e.timeStamp};
    });
    stage.addEventListener('dblclick', e => {
      // Some WebViews synthesize a mouse double-click after the two touch releases.
      if (this.animateReset && this.doubleTapTime!=null && e.timeStamp-this.doubleTapTime<450) return;
      this.reset(this.animateReset);
    });
    stage.addEventListener('keydown', e => {
      const delta = {ArrowLeft:[-Math.PI/8,0],ArrowRight:[Math.PI/8,0],ArrowUp:[0,-Math.PI/12],ArrowDown:[0,Math.PI/12]}[e.key];
      if (delta) { e.preventDefault(); this.rotate(...delta,'keyboard'); }
    });
  }
  rotate(yaw,pitch,input) {
    if (input && !this.didRotate && (yaw || pitch) && this.yaw.children.length && !this.renderer.getContext().isContextLost()) {
      this.didRotate = true;
      this.report('detail.rotate',{result:'ok',phase:input,generation:this.generation});
    }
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
    this.camera.aspect = w/h;
    // Leave space to rotate while filling the usable panel on both wide and narrow windows.
    if (this.stage.id === 'viewer') {
      const visibleHeight = Math.max(3.12 / .84, 2.14 / (.80 * this.camera.aspect));
      this.camera.fov = 2 * Math.atan(visibleHeight / (2 * this.camera.position.z)) * 180 / Math.PI;
    }
    if (this.stage.id === 'model') {
      const scale = parseFloat(getComputedStyle(this.stage).getPropertyValue('--portrait-card-scale'));
      this.camera.fov = this.modelFieldOfView;
      if (scale > 0) {
        const distance = this.camera.position.z;
        const defaultHeight = 2 * distance * Math.tan(this.modelFieldOfView * Math.PI / 360);
        const visibleHeight = Math.max(defaultHeight, 2.14 / this.camera.aspect) / scale;
        this.camera.fov = 2 * Math.atan(visibleHeight / (2 * distance)) * 180 / Math.PI;
      }
    }
    this.camera.updateProjectionMatrix();
    this.render();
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
      this.wear.updateTransform();
      this.renderer.render(this.scene,this.camera);
      if (this.returnMotion) this.render();
    });
  }
  close() {
    this.version++; this.activePointer = this.last = this.returnMotion = null;
    this.tapStart = this.lastTap = this.doubleTapTime = null;
    this.wear.close();
    this.yaw.clear();
    this.texture?.dispose(); this.texture = null;
  }
  async show(card, img, greenPCB = false) {
    this.close();
    const version = this.version;
    this.generation = card.generation;
    this.didRotate = false;
    this.reset(); this.resize();
    const name = 'ns'+card.generation;
    const variant = greenPCB && card.generation === 1 ? 'ns1-green' : name;
    const loadModel = name => modelFor(name, this.modelURL(name));
    const model = await loadModel(variant).catch(()=>loadModel(variant)).catch(error=>{
      if (variant === name) throw error;
      if (version === this.version) this.report('detail.model',{result:'failed',phase:'geometry',generation:card.generation});
      return loadModel(name);
    });
    if (version !== this.version) return;
    const material = model.getObjectByName('Sticker').material;
    material.map = null;
    material.color.setHex(0x292929);
    material.needsUpdate = true;
    this.wear.attach(model, card);
    this.yaw.add(model); this.render();
    const image = await Promise.resolve(img).catch(()=>null);
    if (version !== this.version) return;
    if (image) {
      try { if (this.applyFace(material,image)) return; } catch {}
    }
    this.report('detail.model',{result:'failed',phase:'texture',generation:this.generation});
  }
  applyFace(material,img) {
    const label = document.createElement('canvas');
    label.width=Math.round(576*img.width/672);label.height=Math.round(804*img.height/992);
    const context=label.getContext('2d');
    if (!context) return false;
    context.drawImage(img,48*img.width/672,71*img.height/992,label.width,label.height,0,0,label.width,label.height);
    this.texture = new THREE.CanvasTexture(label);
    this.texture.colorSpace = THREE.SRGBColorSpace;
    this.texture.anisotropy = Math.min(8,this.renderer.capabilities.getMaxAnisotropy());
    material.map = this.texture;
    material.color.setHex(0xffffff);
    material.needsUpdate = true;
    this.render();
    return true;
  }
}
