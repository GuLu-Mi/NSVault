import {CanvasTexture, DataArrayTexture, LinearFilter, Matrix4, RedFormat, RepeatWrapping, Vector2} from 'three';

const GOLD_MATERIALS = new Set(['material7', 'material8', 'material10', 'material11']);
const SHELL_MATERIAL = 'material2';
const SCRATCH_CHANNELS = ['#f00', '#0f0', '#00f'];
const GOLD_INTERVALS = 24;

let goldTexture, shellTexture;

function randomSource(seed) {
  return () => {
    seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
    return seed / 4294967296;
  };
}

function paintScratch(context, x, y, length, drift, width, strength, channel) {
  const ink = context.createLinearGradient(0, y, 0, y + length);
  const color = SCRATCH_CHANNELS[channel];
  ink.addColorStop(0, color + '0');
  ink.addColorStop(.19, color + strength);
  ink.addColorStop(.67, color + strength);
  ink.addColorStop(1, color + '0');
  context.strokeStyle = ink;
  context.lineWidth = width;
  context.beginPath();
  context.moveTo(x, y);
  context.quadraticCurveTo(x + drift * .24, y + length * .43, x + drift, y + length);
  context.stroke();
}

function wearTexture(width, height, paint) {
  const canvas = document.createElement('canvas');
  canvas.width = width;
  canvas.height = height;
  const context = canvas.getContext('2d', {alpha:false});
  context.fillStyle = '#000';
  context.fillRect(0, 0, width, height);
  context.globalCompositeOperation = 'lighter';
  context.lineCap = 'round';
  paint(context, width, height);
  return new CanvasTexture(canvas);
}

function goldScratchTexture() {
  const width = 512, height = 448;
  const canvas = document.createElement('canvas');
  canvas.width = width;
  canvas.height = height;
  const context = canvas.getContext('2d', {alpha:false, willReadFrequently:true});
  context.fillStyle = '#000';
  context.fillRect(0, 0, width, height);
  context.lineCap = 'round';
  const random = randomSource(4217);
  const plane = width * height;
  const layers = new Uint8Array(plane * (GOLD_INTERVALS + 1));

  // Keep the existing strokes in each new layer and add individual marks.
  // Their positions, paths, widths, and depths stay fixed once they appear.
  let drawn = 0;
  for (let layer = 1; layer <= GOLD_INTERVALS; layer++) {
    const level = layer / GOLD_INTERVALS;
    // Light use already leaves individual scores. Later layers add more in
    // small steps while retaining the same number of marks at maximum wear.
    const total = Math.round(760 * level + 1200 * level ** 2 + 3480 * level ** 4);
    for (; drawn < total; drawn++) {
      const x = random() * width;
      const y = random() * height;
      const length = 15 + random() ** 1.5 * (102 + 66 * level);
      const drift = (random() - .5) * (5 + 5 * random());
      const lineWidth = 1.3 + (random() ** 2) * (1.65 + level * 1.1);
      const opacity = .27 + (.32 + level * .20) * Math.sqrt(random());
      const xOffsets = x < 8 ? [0, width] : x > width - 8 ? [0, -width] : [0];
      const yOffsets = y + length + 2 > height ? [0, -height] : [0];
      for (const dx of xOffsets) {
        for (const dy of yOffsets) {
          const startY = y + dy;
          const ink = context.createLinearGradient(0, startY, 0, startY + length);
          ink.addColorStop(0, 'rgba(255,255,255,0)');
          ink.addColorStop(.15, `rgba(255,255,255,${opacity})`);
          ink.addColorStop(.74, `rgba(255,255,255,${opacity * .80})`);
          ink.addColorStop(1, 'rgba(255,255,255,0)');
          context.strokeStyle = ink;
          context.lineWidth = lineWidth;
          context.beginPath();
          context.moveTo(x + dx, startY);
          context.quadraticCurveTo(x + dx + drift * .18, startY + length * .53,
            x + dx + drift, startY + length);
          context.stroke();
        }
      }
    }
    const {data} = context.getImageData(0, 0, width, height);
    for (let i = 0; i < plane; i++) layers[layer * plane + i] = data[i * 4];
  }
  const texture = new DataArrayTexture(layers, width, height, GOLD_INTERVALS + 1);
  texture.format = RedFormat;
  texture.minFilter = texture.magFilter = LinearFilter;
  texture.wrapS = texture.wrapT = RepeatWrapping;
  texture.needsUpdate = true;
  return texture;
}

function paintShell(context, width, height) {
  const random = randomSource(190);
  for (let i = 0; i < 19; i++) {
    const group = i < 6 ? 0 : i < 13 ? 1 : 2;
    const length = height * (.08 + random() * .31);
    paintScratch(context, width * (.12 + .73 * random()), height * (.08 + .50 * random()),
      length, (random() - .5) * 6,
      2.5 + random() ** 2 * 4.0,
      (6 + Math.floor(random() * 10)).toString(16), group);
  }
}

const goldWear = `
  if (wearLevel > 0.0) {
    vec2 uv = (wearPoint.xy - vec2(-0.88, -1.38)) / vec2(1.76, 1.21) + wearOffset;
    float groove = scoreAt(uv);
    float lip = max(0.0, scoreAt(uv + vec2(0.0024, 0.0)) - groove);
    diffuseColor.rgb *= 1.0 - groove * 0.63 + lip * 0.29;
    // Only overlapping or deep scores reveal the board, at every slider value.
    float intact = 1.0 - smoothstep(0.49, 0.92, groove);
    diffuseColor.a *= intact;
    if (diffuseColor.a < 0.003) discard;
  }
`;

const shellWear = `
  if (wearLevel > 0.0) {
    // SceneKit smooths the exported normals across the shell bevel. Use the
    // actual plane so the scores stay on the wall and off the rear and ledges.
    vec3 plane = normalize(cross(dFdx(wearPoint), dFdy(wearPoint)));
    float side = smoothstep(0.976, 0.997, abs(plane.x));
    if (side > 0.0 && wearPoint.x > 0.907 && wearPoint.z < -0.062 &&
        wearPoint.z > -0.157 && wearPoint.y > -1.29 && wearPoint.y < -0.61) {
      vec2 uv = (wearPoint.zy - vec2(-0.153, -1.29)) / vec2(0.092, 0.68);
      float groove = scoreAt(uv);
      float lip = max(0.0, scoreAt(uv + vec2(0.031, 0.0)) - groove);
      diffuseColor.rgb *= 1.0 - groove * side * 0.48;
      diffuseColor.rgb += vec3(0.14, 0.133, 0.127) * lip * side;
    }
  }
`;

const goldSampler = `
uniform highp sampler2DArray wearTexture;

float scoreAt(vec2 uv) {
  float stage = wearLevel * ${GOLD_INTERVALS.toFixed(1)};
  float layer = floor(stage);
  float current = texture(wearTexture, vec3(uv, layer)).r;
  float next = texture(wearTexture, vec3(uv, min(layer + 1.0, ${GOLD_INTERVALS.toFixed(1)}))).r;
  return mix(current, next, fract(stage));
}
`;

const shellSampler = `
uniform sampler2D wearTexture;

float scoreAt(vec2 uv) {
  vec3 marks = texture2D(wearTexture, uv).rgb;
  float early = wearLevel * (1.85 - 0.85 * wearLevel);
  vec3 strength = vec3(early,
                       smoothstep(0.02, 0.81, wearLevel),
                       smoothstep(0.10, 0.98, wearLevel));
  return min(1.0, dot(marks, strength));
}
`;

function configureMaterial(material, wear, texture, mode) {
  const contacts = mode === 'gold';
  material.customProgramCacheKey = () => 'private-wear-r9-' + mode;
  if (contacts) {
    // Groove coverage blends over the opaque PCB behind the contacts.
    material.transparent = true;
    material.depthWrite = false;
  }
  material.onBeforeCompile = shader => {
    shader.uniforms.wearLevel = wear.amount;
    shader.uniforms.wearRootInverse = wear.rootInverse;
    shader.uniforms.wearOffset = wear.offset;
    shader.uniforms.wearTexture = {value:texture};
    shader.vertexShader = `
uniform mat4 wearRootInverse;
varying vec3 wearPoint;
` + shader.vertexShader.replace('#include <begin_vertex>', `
#include <begin_vertex>
wearPoint = (wearRootInverse * modelMatrix * vec4(position, 1.0)).xyz;
`);
    shader.fragmentShader = `
uniform float wearLevel;
uniform vec2 wearOffset;
varying vec3 wearPoint;
` + (contacts ? goldSampler : shellSampler) +
      shader.fragmentShader.replace('#include <map_fragment>', '#include <map_fragment>\n' +
        (contacts ? goldWear : shellWear));
  };
  material.needsUpdate = true;
}

export class CartridgeWear {
  constructor(root) {
    this.root = root;
    this.amount = {value:0};
    this.rootInverse = {value:new Matrix4()};
    this.offset = {value:new Vector2()};
    this.preparedModels = new WeakSet();
    this.hasWearModel = false;
    this.slider = document.getElementById('wearLevel');
    this.output = document.getElementById('wearPercent');
    this.percent = new Intl.NumberFormat(document.documentElement.lang, {style:'percent'});
  }

  attach(model, card) {
    if (!this.preparedModels.has(model)) {
      const pinMaterials = new Set(), shellMaterials = new Set();
      model.traverse(node => {
        if (!node.isMesh || !node.material) return;
        const material = node.material;
        // Exported material numbers vary by model. The contacts have a texture;
        // the green solder mask can share a material number but has no texture.
        if (material.map && GOLD_MATERIALS.has(material.name)) {
          pinMaterials.add(material);
        } else if (material.name === SHELL_MATERIAL) {
          shellMaterials.add(material);
        }
      });
      if (pinMaterials.size && shellMaterials.size) {
        goldTexture ??= goldScratchTexture();
        shellTexture ??= wearTexture(128, 384, paintShell);
        for (const material of pinMaterials) {
          configureMaterial(material, this, goldTexture, 'gold');
        }
        for (const material of shellMaterials) {
          configureMaterial(material, this, shellTexture, 'shell');
        }
        this.preparedModels.add(model);
      }
    }
    this.hasWearModel = this.preparedModels.has(model);
    // Give each physical copy its own pattern. Catalog previews have no copy ID.
    let seed = 2166136261;
    const identity = card.id ?? [card.edition?.id, card.region, card.code].join(':');
    for (const character of identity) seed = Math.imul(seed ^ character.charCodeAt(0), 16777619);
    const random = randomSource(seed);
    this.offset.value.set(random(), random());
    this.copyID = card.wearCopyID;
    this.savedLevel = Number.isInteger(card.wear) && card.wear >= 0 && card.wear <= 100 ? card.wear : 0;
    this.set(this.savedLevel);
  }

  set(value) {
    const level = Math.min(100, Math.max(0, value));
    this.amount.value = level / 100;
    if (!this.slider || !this.output) return;
    this.slider.value = level;
    this.output.value = this.percent.format(this.amount.value);
    this.slider.setAttribute('aria-valuetext', this.output.value);
  }

  updateTransform() {
    if (!this.hasWearModel) return;
    this.root.updateWorldMatrix(true, false);
    this.rootInverse.value.copy(this.root.matrixWorld).invert();
  }

  setReady(ready) {
    if (this.slider) this.slider.disabled = !(ready && this.hasWearModel);
  }

  close() {
    this.setReady(false);
    this.set(0);
    this.copyID = null;
    this.savedLevel = 0;
    this.hasWearModel = false;
  }
}
