"""Run with python3 android/tools/test_interactions.py [path-to-apk] and Playwright Chromium."""
import json
import mimetypes
import sys
import zipfile
from pathlib import Path
from urllib.parse import urlsplit

from playwright.sync_api import expect, sync_playwright


def check_interactions(apk):
    with zipfile.ZipFile(apk) as archive, sync_playwright() as pw:
        browser = pw.chromium.launch()
        page = browser.new_page(viewport={"width": 410, "height": 820}, device_scale_factor=3, has_touch=True, is_mobile=True)

        def serve_asset(route):
            path = urlsplit(route.request.url).path.lstrip("/")
            try:
                data = archive.read("assets/" + path)
            except KeyError:
                route.fulfill(status=404)
                return
            mime = mimetypes.guess_type(path)[0] or "application/octet-stream"
            route.fulfill(body=data, content_type=mime)

        page.route("https://vault.invalid/**", serve_asset)
        rows = [{"id": str(index), "release": game, "region": "JPN"} for index, game in enumerate(
            ["tears.1", "odyssey.1", "kart.2", "kong.2", "breath.1", "animal.1", "metroid.1", "tears.2"]
        )]
        page.add_init_script("window.VaultLibrary={read:()=>" + json.dumps(json.dumps(rows))
                             + ",version:()=>'test',checkUpdate:()=>{}}")
        page.goto("https://vault.invalid/index.html")
        buttons = page.locator("#items .row")
        expect(buttons).to_have_count(len(rows))
        expect(page.locator("#showDetail")).to_have_text("Cartridge details" if page.locator("html").get_attribute("lang") == "en" else "卡带详情")
        thumb = buttons.first.locator("canvas")
        expect(thumb).to_be_visible()
        assert thumb.evaluate("e => e.width >= e.clientWidth * devicePixelRatio")
        buttons.last.tap()
        expect(buttons.last).to_have_attribute("aria-current", "true")
        page.evaluate("""() => {
            window.selectedRows = [];
            new MutationObserver(() => {
                const id = document.querySelector('#items .on')?.dataset.card;
                if (selectedRows.at(-1) !== id) selectedRows.push(id);
            }).observe(document.querySelector('#items'), {subtree:true, attributes:true, attributeFilter:['aria-current']});
        }""")
        buttons.first.tap()
        expect(buttons.first).to_have_attribute("aria-current", "true")
        # Observe the full period in which a smooth scroll used to highlight intermediate rows.
        page.wait_for_timeout(700)
        assert page.evaluate("selectedRows") == [rows[0]["id"]]
        for selector in ["#showDetail", "#rail .tile", "#nav button", "#model"]:
            color = page.locator(selector).first.evaluate("e => getComputedStyle(e).webkitTapHighlightColor")
            assert color == "rgba(0, 0, 0, 0)", selector

        # Rotating the live page must preserve the selection while moving the index beside the shelf.
        for width, height in [(740, 360), (900, 410), (1100, 800), (410, 820)]:
            page.set_viewport_size({"width": width, "height": height})
            landscape = width > height
            page.wait_for_function("""side => {
                const index = library.getBoundingClientRect(), shelf = showcase.getBoundingClientRect();
                return side ? index.right <= shelf.left : index.top >= shelf.bottom;
            }""", arg=landscape)
            expect(buttons.first).to_have_attribute("aria-current", "true")
            assert page.evaluate("document.documentElement.scrollWidth <= innerWidth")
            if landscape:
                assert page.locator("#showDetail").bounding_box()["y"] < height - 40
                buttons.last.tap()
                expect(buttons.last).to_have_attribute("aria-current", "true")
                page.locator("#showDetail").tap()
                expect(page.locator("#detail")).to_be_visible()
                assert page.locator(".details").bounding_box()["x"] > page.locator("#model").bounding_box()["x"]
                page.locator("#close").tap()
                buttons.first.tap()

        page.locator("#add").tap()
        query = page.locator("#gameQuery")
        query.fill("王国之泪")
        assert query.evaluate("""e => parseFloat(getComputedStyle(e.parentElement).borderWidth) > 0
            && parseFloat(getComputedStyle(e).borderWidth) === 0 && getComputedStyle(e).outlineStyle === 'none'""")
        page.keyboard.press("Tab")
        assert page.evaluate("document.activeElement.matches('button:focus-visible')")
        page.locator("#gameList button").first.tap()
        for key in ["edition", "market", "currency"]:
            expect(page.locator("#" + key)).to_be_hidden()
            page.locator("#" + key + "Choice").tap()
            expect(page.locator(".choice-sheet")).to_be_visible()
            page.keyboard.press("Escape")
            expect(page.locator("#saveForm")).to_be_visible()
        page.locator("#currencyChoice").tap()
        page.locator(".choice-option", has_text="JPY").tap()
        expect(page.locator("#amount")).to_have_attribute("step", "1")
        page.locator("#cancelSave").tap()
        page.locator("#directory [data-close]").tap()
        page.locator("[data-tab=timeline]").tap()
        calendar = page.frame_locator("#calendar")
        for theme in ["light", "dark"]:
            page.locator("#settingsBtn").tap()
            page.locator(f"#options [data-theme={theme}]").tap()
            link = page.locator("#options a.project-link")
            address = "https://github.com/GuLu-Mi/NSVault"
            expect(link).to_have_attribute("href", address)
            expect(link.get_by_text(address, exact=True)).to_be_visible()
            page.locator("#options [data-close]").tap()
            calendar.locator("#todayBtn").tap()
            today = calendar.locator("#days [aria-current=date]")
            expect(today).to_have_attribute("aria-pressed", "true")
            expect(today).to_have_css("color", "rgb(255, 255, 255)" if theme=="light" else "rgb(21, 45, 32)")
            calendar.locator("#days button:not([aria-current])").first.tap()
            expect(today).to_have_attribute("aria-pressed", "false")
            assert today.evaluate("e => getComputedStyle(e).boxShadow !== 'none'")
        for key in ["gen", "region"]:
            expect(calendar.locator("#" + key)).to_be_hidden()
            calendar.locator("#" + key + "Choice").tap()
            expect(calendar.locator(".choice-sheet")).to_be_visible()
            page.keyboard.press("Escape")
            expect(calendar.locator(".choice-sheet")).to_be_hidden()
        browser.close()


if __name__ == "__main__":
    default = Path(__file__).resolve().parents[1] / "build/outputs/apk/debug/NSVaultAndroid-debug.apk"
    check_interactions(Path(sys.argv[1]) if len(sys.argv) > 1 else default)
    print("Passed shelf selection, touch feedback, keyboard focus, search field and form/calendar choices.")
