"""Check the release timeline through the built Windows app's normal entry points."""
from functools import partial
from http.server import ThreadingHTTPServer
from pathlib import Path
from threading import Thread

from playwright.sync_api import expect, sync_playwright
from test_shelf import StaticFiles


def axis_y(page):
    # Locate the horizontal ink line, allowing for the dashed upcoming segment.
    return page.locator(".time-lines").evaluate("""canvas => {
      const ctx = canvas.getContext('2d'), w = canvas.width, h = canvas.height;
      const pixels = ctx.getImageData(0, 0, w, h).data;
      let best = 0, axis = 0;
      for (let y = 0; y < h; y++) {
        let colored = 0;
        for (let x = 0; x < w; x += 3) {
          const i = (y*w+x)*4;
          if (pixels[i+3] > 170 && Math.abs(pixels[i]-pixels[i+1]) > 35) colored++;
        }
        if (colored > best) { best = colored; axis = y; }
      }
      return Math.round(canvas.getBoundingClientRect().top + axis * canvas.clientHeight/h);
    }""")


def check_timeline(page):
    page.set_viewport_size({"width": 1100, "height": 740})
    page.locator("#timelineOpen").click()
    expect(page.locator("#timeline")).to_be_visible()
    expect(page.locator("main")).to_be_hidden()
    expect(page.locator(".time-summary")).to_contain_text("4600 张卡带")
    page.locator("#allTime").click()
    expect(page.locator("#zoomOut")).to_be_disabled()
    groups = page.locator('.time-node[data-grouped=true]')
    assert 3 < groups.count() < 20, groups.count()
    overview_axis = axis_y(page)
    groups.first.click()
    expect(page.locator("#zoomOut")).to_be_enabled()

    search = page.locator("#releaseSearch")
    search.fill("a")
    options = page.locator("#releaseResults [role=option]")
    count = int(options.first.get_attribute("aria-setsize"))
    assert count > 1500 and options.count() < 16, (count, options.count())
    page.locator("#releaseResults").evaluate("box => box.scrollTop = box.scrollHeight")
    expect(options.last).to_have_attribute("aria-posinset", str(count))

    for query, title in [
        ("薩爾達傳說 曠野之息", "旷野之息"),
        ("la h aaaaa jpn", "旷野之息"),
        ("Fangamer Deluxe Edition", "蔚蓝"),
        ("LRG", "蔚蓝"),
    ]:
        search.fill(query)
        expect(options.filter(has_text=title).first).to_be_visible()

    # Select one of the many editions from the Switch 2 launch day, then open
    # the exact-date group. Its selection must not be lost to the nearest date.
    search.fill("Mario Kart World")
    search.press("Enter")
    expect(page.locator("#timeSelection")).to_contain_text("2025-06-05")
    expect(page.locator("#timeSelection")).to_contain_text("日版")
    target = groups.locator("small").filter(has_text="06-05").first
    target.click()
    expect(page.locator("#dateGroup")).to_be_visible()
    options = page.locator("#groupItems button")
    assert options.count() >= 20
    title = options.last.locator("b").inner_text()
    options.last.click()
    expect(page.locator("#timeSelection strong")).to_have_text(title)
    assert abs(overview_axis - axis_y(page)) <= 2

    old_range = page.locator("#timeRange").inner_text()
    page.locator("#track").focus()
    page.keyboard.press("ArrowRight")
    expect(page.locator("#timeRange")).not_to_have_text(old_range)
    old_range = page.locator("#timeRange").inner_text()
    bounds = page.locator("#track").bounding_box()
    x, y = bounds["x"] + bounds["width"] * .6, bounds["y"] + 16
    page.mouse.move(x, y); page.mouse.down(); page.mouse.move(x - 180, y, steps=6); page.mouse.up()
    expect(page.locator("#timeRange")).not_to_have_text(old_range)
    old_range = page.locator("#timeRange").inner_text()
    page.mouse.wheel(0, -240)
    expect(page.locator("#timeRange")).not_to_have_text(old_range)
    page.locator("#today").click()
    today = page.evaluate("""() => {
      const d = new Date(); return [d.getFullYear(), String(d.getMonth()+1).padStart(2,'0'),
        String(d.getDate()).padStart(2,'0')].join('-');
    }""")
    page.wait_for_function("""today => {
      const [a,b] = document.querySelector('#timeRange').textContent.split(' — ');
      return a <= today && today <= b;
    }""", arg=today)

    page.locator("#timelineMarket").click()
    page.locator("#timeChoices").get_by_role("option", name="港台版").click()
    page.locator('#timelineGen [data-gen="1"]').click()
    search.fill("LA-H-AAAAA-CHT")
    search.press("Enter")
    expect(page.locator("#timeSelection")).to_contain_text("NS1 · 港台版 · 2018-02-01")
    cover_canvas = page.locator("#timelineCover canvas")
    expect(cover_canvas).to_be_visible()
    original = cover_canvas.evaluate("c => c.toDataURL()")
    page.locator("label.toggle").click()
    page.wait_for_function("""before => {
      const canvas = document.querySelector('#timelineCover canvas');
      return canvas && canvas.toDataURL() !== before;
    }""", arg=original)
    page.locator("#settingsOpen").click()
    page.locator('#appearanceChoices button[value="dark"]').click()
    page.locator("#settings .dismiss").click()
    assert page.locator("#timeline").evaluate("p => getComputedStyle(p).getPropertyValue('--time-past').trim()") == "#72d3ac"
    page.locator("#timelineCover").click()
    expect(page.locator("#cartridge")).to_be_visible()
    expect(page.locator("#detail-title")).to_contain_text("旷野之息")
    expect(page.locator("#detailFields")).to_contain_text("2017-03-03")
    expect(page.locator("#viewer > canvas")).to_be_visible(timeout=15000)
    expect(page.locator("#status")).to_have_text("", timeout=15000)
    page.locator("#close").click()
    page.locator("#timelineAdd").click()
    expect(page.locator("#editor")).to_be_visible()
    expect(page.locator("#gameName")).to_contain_text("旷野之息")
    expect(page.locator("#market")).to_have_text("港台版")
    page.locator("#cancel").click()
    wish = page.locator("#timelineWish")
    for code in ["港版", "台版"]:
        wish.click()
        if code == "台版":
            expect(page.locator("#groupItems button").filter(has_text="港版")).to_be_disabled()
        page.locator("#groupItems button").filter(has_text=code).click()
    expect(wish).to_be_disabled()
    copies = page.evaluate("""() => JSON.parse(localStorage.getItem('vault-library-v1'))
      .filter(r => r.wish && r.release === 'breath.1').map(r => r.region).sort()""")
    assert copies == ["HK", "TW"]
    page.set_viewport_size({"width":720, "height":520})
    expect(page.locator("#timelineCover")).to_be_in_viewport()
    expect(page.locator("#timelineWish")).to_be_in_viewport()
    assert page.locator("#timeline").evaluate("p => p.scrollWidth <= p.clientWidth")
    page.locator("#timelineBack").click()
    expect(page.locator("main")).to_be_visible()
    page.locator("#wishTab").click()
    expect(page.locator("#wishList button").filter(has_text="旷野之息")).to_have_count(2)
    print(f"Verified 4,600 dated editions, {count} virtual search matches, grouped launch day, stable axis, gestures, region filters, 3D entry and HK/TW wishes.")


if __name__ == "__main__":
    dist = Path(__file__).resolve().parents[1] / "dist"
    with ThreadingHTTPServer(("127.0.0.1", 0), partial(StaticFiles, directory=dist)) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            with sync_playwright() as pw:
                browser = pw.chromium.launch()
                page = browser.new_page(color_scheme="light")
                page.goto(f"http://127.0.0.1:{server.server_port}")
                check_timeline(page)
                browser.close()
        finally:
            server.shutdown()
