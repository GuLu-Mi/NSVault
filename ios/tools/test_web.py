"""Exercise the prepared mobile bundle in Chromium/WebKit with an in-page native bridge double."""

import json
import mimetypes
from pathlib import Path
import sys
import time
from urllib.parse import urlsplit

from playwright.sync_api import expect, sync_playwright


ROOT = Path(__file__).resolve().parents[2]
MIME = {'.glb': 'model/gltf-binary', '.js': 'text/javascript', '.wav': 'audio/wav', '.webp': 'image/webp'}


def wait_for(page, predicate):
    # The production CSP forbids eval. Playwright's wait_for_function runs its string through eval.
    deadline = time.monotonic() + 8
    while time.monotonic() < deadline:
        if page.evaluate(predicate):
            return
        page.wait_for_timeout(50)
    raise AssertionError(f'Condition did not become true: {predicate}')

BRIDGE = '''
if (window === window.top) {
  const load = () => JSON.parse(sessionStorage.getItem('native-state') || 'null') || {
    records: [], revision: 0, preferences: {'vault-language':'en'}, version: '0.4.0', build: '1',
  };
  window.nativeCalls = [];
  window.vaultTest = {backup: '', paired: false};
  window.webkit = {messageHandlers:{vault:{async postMessage(command) {
    window.nativeCalls.push(command);
    const {v,id,op,payload}=command;
    const state=load();
    function accept(result=null){return {id,ok:true,result}}
    function reject(code){return {id,ok:false,code}}
    if(v!==1)return reject('protocol');
    switch(op){
      case 'bootstrap': return accept(state);
      case 'library.replace':
        if (payload.baseRevision!==state.revision) return reject('stale-revision');
        state.records=payload.records;state.revision++;
        sessionStorage.setItem('native-state',JSON.stringify(state));
        return accept({revision:state.revision});
      case 'preferences.set':
        state.preferences[payload.key]=payload.value;
        sessionStorage.setItem('native-state',JSON.stringify(state));return accept();
      case 'documents.exportBackup': window.vaultTest.exported=JSON.parse(payload.text);return accept();
      case 'documents.importBackup': return accept(window.vaultTest.backup);
      case 'links.ready': return accept();
      case 'media.list': return accept(window.vaultTest.media || []);
      case 'media.pick':
        window.vaultTest.media=[{id:'capture',kind:'video',name:'Sample.mov',date:Date.now()}];return accept();
      case 'media.preview': case 'media.share': return accept();
      case 'media.thumbnail': return accept({thumbnailURL:'shell1.webp'});
      case 'media.remove': window.vaultTest.media=[];return accept();
      case 'sync.request': return accept({Revision:0,AlbumRevision:0,peers:[],auto:false});
      case 'version.check': return accept({status:'unpublished'});
      default: return reject('unexpected');
    }
  }}}};
}
'''

SCHEMA_CHECK = '''async ({fixtures}) => {
  const {importBackup, exportBackup, mergeBackup}=await import('./library.js');
  const catalog=new Map(window.timelineCatalog.map(release=>[release.id,release]));
  const check=(condition,message)=>{if(!condition)throw new Error(message)};
  for(const fixture of fixtures){
    const records=importBackup(fixture,catalog);
    const output=exportBackup(records);
    const merged=mergeBackup(records,importBackup(output,catalog));
    check(merged.added===0,`v${fixture.version} repeats on round-trip`);
    check(records.length===fixture.rows.length+(fixture.wishes?.length||0), 'record count');
    check(records.every(row=>row.id===row.id.toUpperCase()),'UUID normalization');
    if(fixture.version===1)check(output.rows[0].game==='g-1aa0c57dc3bb8b4d'&&output.rows[0].catalogMarket==='CHT','legacy ID and CHT');
    if(fixture.version===2)check(output.rows[0].region==='HK'&&output.rows[0].addedAt===760000001&&output.rows[0].acquired==='2025-06-02','dates and HK');
    if(fixture.version===3)check(output.rows[0].paidUnrecorded&&output.rows[0].region==='TW'&&output.wishes[0].targetCents===150000,'wish and TW');
    if(fixture.version===4)check(!output.rows[0].paidUnrecorded&&output.rows[0].cents===0&&output.rows[0].targetPrice.currency==='JPY'&&output.rows[0].printedCode==='LA-H-ABCDE-JPN','real zero, code and currency');
    if(fixture.version===5)check(output.rows[0].physicalEdition==='Store Exclusive'&&output.rows[1].physicalEdition==='Other Copy','physical copies');
    if(fixture.version===6)check(output.rows[0].custom.name==='Offline test card','custom card');
    let rejected=false;
    try{importBackup({...output,rows:[...output.rows,output.rows[0]]},catalog)}catch{rejected=true}
    check(rejected,'duplicate UUID accepted');
  }
}'''


def check(browser, directory):
    page = browser.new_page(viewport={'width': 410, 'height': 820}, locale='en-US', has_touch=True, is_mobile=True)
    errors = []
    page.on('pageerror', lambda error: errors.append(str(error)))

    def serve(route):
        url = urlsplit(route.request.url)
        path = directory / url.path.removeprefix('/session/')
        if not path.is_file() or not path.is_relative_to(directory):
            route.fulfill(status=404)
            return
        mime = MIME.get(path.suffix) or mimetypes.guess_type(path)[0] or 'application/octet-stream'
        route.fulfill(body=path.read_bytes(), content_type=mime, headers={
            'Content-Security-Policy': "default-src 'none'; script-src 'self' 'wasm-unsafe-eval'; style-src 'self' 'unsafe-inline'; "
            "img-src 'self' data: blob:; media-src 'self' data: blob:; frame-src 'self'; connect-src 'self'; worker-src 'self' blob:",
        })

    page.route('http://127.0.0.1:47380/session/**', serve)
    page.add_init_script(BRIDGE)
    page.goto('http://127.0.0.1:47380/session/index.html')
    wait_for(page, 'window.timelineCatalog?.length > 0')
    fixtures = json.loads((ROOT / 'ios/Tests/Fixtures/backup-schemas.json').read_text(encoding='utf-8'))
    page.evaluate(SCHEMA_CHECK, {'fixtures': fixtures})

    page.locator('#settingsBtn').click()
    page.locator('#options [data-theme=dark]').click()
    expect(page.locator('html')).to_have_class('dark')
    page.evaluate('(backup) => window.vaultTest.backup = JSON.stringify(backup)', fixtures[5])
    page.locator('#importBtn').click()
    page.locator('#noticeOK').click()
    wait_for(page, "JSON.parse(sessionStorage.getItem('native-state'))?.records.length===1")
    page.locator('#importBtn').click()
    expect(page.locator('#noticeText')).to_contain_text('0')
    page.locator('#noticeOK').click()
    page.locator('#exportBtn').click()
    wait_for(page, "window.vaultTest.exported?.rows[0].custom.name==='Offline test card'")
    page.locator('#noticeOK').click()

    page.reload()
    expect(page.locator('html')).to_have_class('dark')
    expect(page.locator('#items .row')).to_have_count(1)
    page.locator('#showDetail').click()
    expect(page.locator('#detailTitle')).to_have_text('Offline test card')
    page.locator('#gameAlbum .album-empty').click()
    page.locator('#gameAlbum [aria-label="Play video · Sample.mov"]').click()
    wait_for(page, "window.nativeCalls.some(call => call.op==='media.preview' && call.payload.id==='capture')")
    page.locator('#close').click()
    page.locator('[data-tab=timeline]').click()
    calendar = page.frame_locator('#calendar')
    expect(calendar.locator('#days [aria-current=date]')).to_be_visible()
    prior_month = calendar.locator('#jump').inner_text()
    calendar.locator('#prev').click()
    expect(calendar.locator('#jump')).not_to_have_text(prior_month)

    page.evaluate("window.receiveEntryLink('nsvault://sync/pair?code=ABCDEFGHJK-123456')")
    pair = page.locator('#deviceSync .pair-entry')
    expect(pair).to_be_visible()
    expect(pair.locator('button')).to_be_disabled()
    pair.locator('input').last.fill('192.168.1.20:47381')
    expect(pair.locator('button')).to_be_enabled()
    pair.locator('button').click()
    wait_for(page, "window.nativeCalls.some(call => call.op==='sync.request' && call.payload.Op==='pair' && call.payload.Address==='192.168.1.20:47381')")
    assert not errors, errors
    page.close()


if __name__ == '__main__':
    bundle = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else ROOT / '.build/ios/Web'
    engines = sys.argv[2:] or ['chromium', 'webkit']
    with sync_playwright() as playwright:
        for engine in engines:
            browser = getattr(playwright, engine).launch()
            try:
                check(browser, bundle)
            finally:
                browser.close()
            print(f'{engine}: mobile bootstrap, collection, v1–v6, calendar, native media bridge and explicit pairing passed')
