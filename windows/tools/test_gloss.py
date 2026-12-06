"""Check the rendered highlight with the mouse, including a tilted neighbour and a wishlist card."""
import os
from functools import partial
from http.server import ThreadingHTTPServer
from io import BytesIO
from pathlib import Path
from threading import Thread

from PIL import Image, ImageChops
from playwright.sync_api import sync_playwright
from test_shelf import StaticFiles


def highlight(page, face, x, y):
    face_box = face.bounding_box()
    px = face_box['x'] + face_box['width'] * x
    py = face_box['y'] + face_box['height'] * y
    page.mouse.move(px, py)
    face.evaluate("""async f => {
      for(let i=0;i<90;i++){await new Promise(requestAnimationFrame);
        if(Number(getComputedStyle(f,'::after').opacity)>.99 && i>28)return}
      throw Error('Missing hover highlight')
    }""")
    def capture():
        return Image.open(BytesIO(page.screenshot())).convert('RGB')
    lit = capture()
    # Keep the exact same pose while measuring just the sheen.
    hide = page.add_style_tag(content='.gloss-face::after{visibility:hidden!important}')
    base = capture()
    hide.evaluate('e=>e.remove()')
    diff = ImageChops.difference(lit, base).convert('L').point(lambda n: 255 if n>10 else 0)
    bounds = diff.getbbox()
    assert bounds and bounds[0]<px<bounds[2] and bounds[1]<py<bounds[3],(bounds,px,py)
    assert diff.histogram()[255] > face_box['width']*face_box['height']*.008
    return bounds


def exercise(page, url):
    page.set_viewport_size({'width':1100,'height':740})
    page.goto(url)
    page.locator('#list .row').nth(3).click()
    center=page.locator('.cart[data-index="3"] vault-face')
    center.locator('canvas').wait_for()
    for theme in ['light','dark']:
        page.emulate_media(color_scheme=theme)
        for fan in [False,True]:
            if page.locator('#fan').is_checked() != fan:
                page.locator('label:has(#fan)').click()
            left=highlight(page,center,.28,.41)
            right=highlight(page,center,.72,.60)
            assert right[0]>left[0]+20 and right[1]>left[1]+9
        neighbor=page.locator('.cart[data-index="4"] vault-face')
        highlight(page,neighbor,.48,.52)
        page.mouse.move(1,1)
        page.wait_for_function("![...document.querySelectorAll('.gloss-face')].some(f=>Number(getComputedStyle(f,'::after').opacity)>.001)")
    page.emulate_media(reduced_motion='reduce')
    highlight(page,center,.54,.49)
    page.evaluate("""() => {
      const rows=JSON.parse(localStorage.getItem('vault-library-v1')||'[]');
      rows.push({id:'59A53F8C-E790-41D6-80AF-F08C48554CB8',release:'tears.2',region:'JPN',wish:true});
      localStorage.setItem('vault-library-v1',JSON.stringify(rows))
    }""")
    page.reload()
    page.locator('#wishTab').click()
    wish=page.locator('.wish-preview vault-face')
    wish.locator('canvas').wait_for()
    highlight(page,wish,.48,.53)
    page.locator('.wish-hero h2').hover()
    assert not page.locator('.gloss-lit').count()
    print('PASS mouse sheen pixels track on center, side and wishlist, official/fan, dark/light and reduced motion.')


if __name__=='__main__':
    dist=Path(__file__).resolve().parents[1]/'dist'
    with ThreadingHTTPServer(('127.0.0.1',0),partial(StaticFiles,directory=dist)) as server:
        Thread(target=server.serve_forever,daemon=True).start()
        try:
            with sync_playwright() as pw:
                cdp=os.environ.get('NSVAULT_TEST_CDP')
                browser=pw.chromium.connect_over_cdp(cdp) if cdp else pw.chromium.launch()
                page=browser.contexts[0].pages[0] if cdp else browser.new_page()
                exercise(page,f'http://127.0.0.1:{server.server_port}')
                if not cdp: browser.close()
        finally: server.shutdown()
