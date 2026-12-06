"""Run after npm run build with Playwright Chromium and Pillow installed."""
import base64
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from io import BytesIO
from pathlib import Path
from threading import Thread

from PIL import Image, ImageChops, ImageStat
from playwright.sync_api import expect, sync_playwright


class StaticFiles(SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass


def label_area(image, x, y, width, height):
    # Sample the center of the printed label, away from rounded edges and the serial.
    box = (x + width * .25, y + height * .22, x + width * .75, y + height * .68)
    return image.crop(tuple(round(n) for n in box)).convert("RGB").resize((32, 32))


def check_shelf(page):
    # Use an interior cartridge so both neighbouring shell edges are visible.
    page.locator("#list .row").nth(3).click()
    selected = page.locator("#list [aria-current=true]")
    expect(selected).to_be_visible()
    index = selected.evaluate("e => [...e.parentElement.children].indexOf(e)")
    card = page.locator(f'.cart[data-index="{index}"]')
    for scheme, width, height in [("light", 1100, 740), ("dark", 1100, 740), ("light", 720, 520)]:
        page.emulate_media(color_scheme=scheme)
        page.set_viewport_size({"width": width, "height": height})
        selected.click()
        page.mouse.move(0, 0)
        face = card.locator("canvas")
        expect(face).to_be_visible()
        pixels = face.evaluate("e => e.toDataURL().split(',')[1]")
        original = Image.open(BytesIO(base64.b64decode(pixels)))
        expected = label_area(original, 0, 0, original.width, original.height)
        # A populated canvas alone cannot detect a solid layer covering the face.
        screen = Image.open(BytesIO(page.screenshot()))
        actual = label_area(screen, **card.bounding_box())
        assert min(ImageStat.Stat(actual).stddev) > 19
        assert max(ImageStat.Stat(ImageChops.difference(actual, expected)).mean) < 10
        # Hide just the shell temporarily. Both outer edges must change on screen.
        edges = page.add_style_tag(content=".cart::before,.cart::after{visibility:hidden}")
        without_edges = Image.open(BytesIO(page.screenshot())).convert("RGB")
        edges.evaluate("e => e.remove()")
        difference = ImageChops.difference(screen.convert("RGB"), without_edges)
        for offset in (-1, 1):
            neighbor = page.locator(f'.cart[data-index="{index + offset}"]').bounding_box()
            edge_x = neighbor["x"] if offset < 0 else neighbor["x"] + neighbor["width"]
            y = round(neighbor["y"] + neighbor["height"] / 2)
            radius = round(neighbor["width"] * .12)
            strip = difference.crop((round(edge_x)-radius, y-1, round(edge_x)+radius, y+1))
            assert sum(value > 8 for value in strip.convert("L").getdata()) >= 4
        expect(selected).to_have_css("outline-style", "none")
        page.locator("#open").click()
        viewer = page.locator("#viewer")
        expect(viewer).to_have_css("outline-style", "none")
        page.keyboard.press("Tab")
        expect(viewer).to_be_focused()
        expect(viewer).to_have_css("outline-style", "solid")
        viewer.click()
        expect(viewer).to_have_css("outline-style", "none")
        page.keyboard.press("Escape")
        expect(page.locator("#cartridge")).to_be_hidden()
        page.locator("#open").click()
        close = page.locator("#cartridge .dismiss")
        info = page.locator("#cartridge .info")
        # Model a long note so even the large test window needs to scroll.
        page.locator("#detailNote").evaluate("e => { e.hidden = false; e.querySelector('p').textContent = 'A long collection note. '.repeat(250); }")
        before = close.bounding_box()
        assert info.evaluate("e => { e.scrollTop = e.scrollHeight; return e.scrollTop > 0 }")
        assert close.bounding_box() == before
        assert before["y"] + before["height"] <= info.bounding_box()["y"]
        close.click(position={"x": 3, "y": 3})
        expect(page.locator("#cartridge")).to_be_hidden()


def check_entry_prices(page):
    rows = page.locator("#list .row")
    expect(rows.filter(has_text="超级马力欧 奥德赛")).to_contain_text("NS1 · CNY 239")
    expect(rows).to_have_count(7)  # The same editable initial collection as macOS.
    for amount, expected in [("12.5", "USD 12.50"), ("0", "USD 0"), ("", "入手价未记录")]:
        page.locator("#addCard").click()
        page.locator("#find").fill("剑星")
        page.locator("#gameResults button").first.click()
        page.locator("#unit").click()
        page.get_by_role("option", name="USD · ").click()
        page.locator("#market").click()
        page.keyboard.press("Escape")
        expect(page.locator("#editor")).to_be_visible()
        expect(page.locator("#pickerMenu")).to_be_hidden()
        page.locator("#amount").fill(amount)
        page.locator("#saveCard").click()
        expect(rows.last).to_contain_text("NS2 · " + expected)


if __name__ == "__main__":
    dist = Path(__file__).resolve().parents[1] / "dist"
    with ThreadingHTTPServer(("127.0.0.1", 0), partial(StaticFiles, directory=dist)) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            with sync_playwright() as pw:
                browser = pw.chromium.launch()
                page = browser.new_page()
                page.goto(f"http://127.0.0.1:{server.server_port}")
                check_shelf(page)
                check_entry_prices(page)
                browser.close()
        finally:
            server.shutdown()
    print("Shelf face, shell edges, focus, pickers and purchase prices passed.")
