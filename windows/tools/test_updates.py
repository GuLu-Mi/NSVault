"""Exercise the packaged settings page with a deterministic Tauri update bridge."""
import json
from functools import partial
from http.server import ThreadingHTTPServer
from pathlib import Path
from threading import Thread
from playwright.sync_api import expect, sync_playwright
from test_shelf import StaticFiles

def check(browser, url, scheme, version):
    page = browser.new_page(color_scheme=scheme, viewport={'width': 720, 'height': 520})
    page.add_init_script("""window.calls = [];
      window.response = {state:'unpublished'};
      window.failInstall = true;
      window.__TAURI_INTERNALS__ = {invoke: async (cmd, args) => {
        if (cmd === 'local_sync') return JSON.stringify({Revision:0, AlbumRevision:0, peers:[]});
        window.calls.push([cmd, args]);
        if (cmd === 'install_update') {
          if (window.failInstall) throw Error('download');
          return;
        }
        return window.response;
      }};""")
    page.goto(url)
    page.locator('#settingsOpen').click()
    expect(page.locator('#appVersion')).to_have_text(version)
    address = 'https://github.com/GuLu-Mi/NSVault'
    link = page.get_by_role('link', name='项目主页 ' + address, exact=True)
    expect(link).to_have_attribute('href', address)
    expect(link.get_by_text(address, exact=True)).to_be_visible()
    action, status = page.locator('#checkUpdate'), page.locator('#updateNote')
    expect(status).to_have_text('尚未发布 Windows 正式安装包')
    assert link.bounding_box()['y'] > action.bounding_box()['y'] + action.bounding_box()['height']
    page.evaluate("window.response = {state:'current'}")
    action.click()
    expect(status).to_have_text('已是最新版本')
    page.evaluate("window.response = {state:'available',version:'0.3.1'}")
    action.click()
    expect(action).to_have_text('更新至 0.3.1')
    expect(page.locator('#updatePrompt')).to_be_hidden()
    action.click()
    expect(status).to_have_text('下载或验证失败，请重试。')
    page.evaluate("window.failInstall = false")
    action.click()
    expect(status).to_have_text('正在启动安装程序…')
    assert page.evaluate("window.calls.filter(c=>c[0]==='install_update').every(c=>c[1].version==='0.3.1')")
    page.reload()
    expect(page.locator('#updatePrompt')).to_be_hidden()
    assert page.evaluate("window.calls.length === 0")
    page.evaluate("sessionStorage.clear()")
    page.add_init_script("""Object.defineProperty(window,'response',{get(){return {state:'available',version:'0.3.1'}},set(_){}})""")
    page.reload()
    prompt = page.locator('#updatePrompt')
    expect(prompt).to_be_visible()
    prompt.get_by_text('稍后').click()
    expect(prompt).to_be_hidden()
    assert page.evaluate("!window.calls.some(c=>c[0]==='install_update')")
    page.evaluate("sessionStorage.clear()")
    page.reload()
    page.locator('#installUpdate').click()
    expect(page.locator('#settings')).to_be_visible()
    expect(status).to_have_text('下载或验证失败，请重试。')
    page.close()

if __name__ == '__main__':
    windows = Path(__file__).resolve().parents[1]
    version = json.loads((windows/'package.json').read_text())['version']
    with ThreadingHTTPServer(('127.0.0.1', 0), partial(StaticFiles, directory=windows/'dist')) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            with sync_playwright() as pw:
                browser = pw.chromium.launch()
                for scheme in ['light','dark']:
                    check(browser, f'http://127.0.0.1:{server.server_port}', scheme, version)
                browser.close()
        finally:
            server.shutdown()
    print('Passed settings layout, cold prompt, manual check, install request, failure and retry in both themes.')
