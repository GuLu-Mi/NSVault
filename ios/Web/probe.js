import {request} from './ios-platform.js';

const get = id => document.getElementById(id);
const status = get('probe-status');
const results = get('probe-checks');
const repeat = get('probe-repeat');
const sample = 'sounds/shelf-step.wav';
let running = false;

function assert(condition, message) {
  if (!condition) throw new Error(message);
}

async function checkedFetch(path, type) {
  const response = await fetch(path);
  assert(response.ok, `${path}: HTTP ${response.status}`);
  assert(response.headers.get('content-type')?.startsWith(type), `${path}: wrong content type`);
  return response;
}

async function calendar() {
  window.vaultPlatform = {getPreference: () => null};
  const catalog = new Map((window.timelineCatalog || []).map(release => [release.id, release]));
  window.timelineFaceSpec = (id, region) => ({release:catalog.get(id), region, code:'', crop:false, fan:false, language:'en'});
  const frame = get('probe-calendar');
  frame.src = 'calendar.html';
  for (let attempt = 0; attempt < 80; attempt++) {
    if (frame.contentDocument?.querySelectorAll('#days button').length) return;
    await new Promise(resolve => setTimeout(resolve, 100));
  }
  throw new Error('Calendar iframe did not initialize');
}

async function renderModels() {
  const stage = get('probe-stage');
  const viewer = new window.AndroidViewer.Viewer(stage);
  try {
    assert(viewer.renderer.getContext() instanceof WebGL2RenderingContext, 'WebGL 2 unavailable');
    const image = document.createElement('canvas');
    image.width = 672;
    image.height = 992;
    const art = new Image();
    art.src = 'shell1.webp';
    await art.decode();
    image.getContext('2d').drawImage(art, 0, 0, image.width, image.height);
    for (const generation of [1, 2]) {
      await checkedFetch(`models/ns${generation}.glb`, 'model/gltf-binary');
      await viewer.show({generation}, image);
      await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
      assert(viewer.renderer.info.render.calls > 0, `No draw for generation ${generation}`);
    }
  } finally {
    viewer.dispose();
  }
}

async function run() {
  if (running || document.hidden) return;
  running = repeat.disabled = true;
  status.textContent = 'Running WKWebView probe';
  results.replaceChildren();
  const checks = {};
  async function check(name, operation) {
    try { await operation(); checks[name] = 'pass'; }
    catch (error) { checks[name] = error?.message || 'failed'; }
    const row = document.createElement('li');
    row.textContent = `${name}: ${checks[name]}`;
    results.append(row);
  }
  try {
    await check('ES modules', async () => {
      const {exportBackup} = await import('./library.js');
      assert(exportBackup([]).version === 3, 'Could not run shared library module');
    });
    await check('Native Go ping', async () => {
      history.replaceState(null, '', '#probe');
      const result = await request('probe.ping');
      assert(result === 'pong' || result?.pong === true || result?.message === 'pong', 'Go did not return pong');
    });
    await check('Catalog fetch', async () => {
      window.timelineCatalog = await (await checkedFetch('releases.json', 'application/json')).json();
      assert(window.timelineCatalog.some(entry => entry.gen === 2), 'Catalog missing generation 2');
    });
    await check('Same-origin calendar iframe', calendar);
    await check('WebP', async () => {
      await checkedFetch('shell1.webp', 'image/webp');
      const image = new Image(); image.src = 'shell1.webp'; await image.decode();
      assert(image.naturalWidth > 0, 'WebP failed to decode');
    });
    await check('WAV decode', async () => {
      const data = await (await checkedFetch(sample, 'audio/wav')).arrayBuffer();
      const context = new OfflineAudioContext(1, 44100, 44100);
      assert((await context.decodeAudioData(data)).length > 0, 'Sample sound failed to decode');
    });
    await check('Secure context and Crypto', async () => {
      assert(isSecureContext, 'Loopback origin is not secure');
      assert(/^[\da-f-]{36}$/.test(crypto.randomUUID()), 'randomUUID failed');
      const bytes = await crypto.subtle.digest('SHA-256', new Uint8Array());
      assert(new Uint8Array(bytes)[0] === 0xe3, 'SHA-256 failed');
    });
    await check('WebGL 2 and both GLB models', renderModels);
    const passed = Object.values(checks).every(result => result === 'pass');
    await request('probe.report', {passed, checks});
    status.textContent = passed ? 'WKWebView checks passed' : 'WKWebView checks failed';
  } catch (error) {
    status.textContent = `WKWebView checks failed: ${error?.message || 'could not report'}`;
  } finally {
    running = repeat.disabled = false;
  }
}

repeat.onclick = run;
get('probe-audio').onclick = async () => {
  const output = get('probe-audio-status');
  try { await new Audio(sample).play(); output.textContent = 'Sample sound playing'; }
  catch { output.textContent = 'Sample sound failed'; }
};
document.addEventListener('visibilitychange', () => { if (!document.hidden) run(); });
run();
