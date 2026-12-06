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
        interrupted_shell = False

        def serve_asset(route):
            nonlocal interrupted_shell
            path = urlsplit(route.request.url).path.lstrip("/")
            if path == "shell1.webp" and not interrupted_shell:
                interrupted_shell = True
                route.abort("connectionreset")
                return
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
        wish = {"id": "wish-2077", "release": "g-91ac5453293a534d.2", "region": "", "wish": True}
        page.add_init_script("localStorage.setItem('vault-cover-layout','crop');"
                             "window.VaultLibrary={read:()=>" + json.dumps(json.dumps(rows + [wish]))
                             + ",version:()=>'test',checkUpdate:()=>{}}")
        page.goto("https://vault.invalid/index.html")
        buttons = page.locator("#items .row")
        expect(buttons).to_have_count(len(rows))
        expect(page.locator("#showDetail")).to_have_text("Cartridge details" if page.locator("html").get_attribute("lang") == "en" else "卡带详情")
        thumb = buttons.first.locator("canvas")
        expect(thumb).to_be_visible()
        # A failed first request for the shared NS1 shell must recover in place.
        assert page.evaluate("""async () => {
            const {paintFace}=await import('./card-face.js');
            const canvas=await paintFace(window.timelineFaceSpec('g-4fbe0b478ff27b3e.1','JPN'),true,120);
            return canvas.getContext('2d').getImageData(55,65,1,1).data[3]===255;
        }""")
        assert interrupted_shell
        assert page.evaluate("""async () => {
            const {paintFace}=await import('./card-face.js');
            const original=window.timelineFaceSpec('odyssey.1','JPN');
            const release={...original.release, original:'no-such-cover.webp', regional:{}};
            const missing=await paintFace({...original,release,crop:false,fan:false},true,120);
            const alpha=missing.getContext('2d').getImageData(55,65,1,1).data[3];
            return missing.missingArtwork && alpha===255;
        }""")
        assert thumb.evaluate("e => e.width >= e.clientWidth * devicePixelRatio")
        # The mirror may be visible even when compositing has erased the whole face.
        assert page.evaluate("""async () => {
            const {paintFace} = await import('./card-face.js');
            const spec = document.querySelector('#items vault-face').spec;
            const face = await paintFace(spec, true, 192, false);
            const mirrored = await paintFace(spec, true, 192, false, true);
            const pixels = c => c.getContext('2d').getImageData(0,0,face.width,face.height).data;
            const a = pixels(face), b = pixels(mirrored);
            const strip = mirrored.getContext('2d').getImageData(0,face.height,face.width,mirrored.height-face.height).data;
            return a.every((v,i)=>v===b[i]) && a.some((v,i)=>i%4===3 && v===255)
                && strip.some((v,i)=>i%4===3 && v>0 && v<55);
        }""")
        # Check the artwork edge inside the shell. Only the NS2 shell itself is red.
        assert page.evaluate("""async () => {
            const {paintFace} = await import('./card-face.js');
            for(const id of ['tears.1','tears.2','breath.1','breath.2']){
                const release = window.timelineCatalog.find(r => r.id === id);
                for(const crop of [false,true]){
                    const face = await paintFace({release,region:'JPN',crop,fan:false}, true, 672, false);
                    const edge = face.getContext('2d').getImageData(620,165,1,535).data;
                    let red = 0;
                    for(let i=0; i<edge.length; i+=4){
                        if(edge[i]>120 && edge[i]-edge[i+1]>75 && edge[i]-edge[i+2]>60)red++;
                    }
                    if(red>edge.length/8) throw Error(id+' red packaging stripe, fill='+crop);
                }
            }
            return true;
        }""")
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
        # A swipe moves the featured copy but preserves the user's selection in the list.
        initial_position = page.locator("#meta").inner_text()
        page.locator("#rail").evaluate("rail => rail.scrollTo({left:rail.scrollWidth, behavior:'instant'})")
        expect(page.locator("#meta")).not_to_have_text(initial_position)
        expect(buttons.first).to_have_attribute("aria-current", "true")
        buttons.first.tap()
        expect(page.locator("#meta")).to_have_text(initial_position)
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
        page.select_option("#edition", "tears.2", force=True)
        expect(page.locator("#addedAt")).to_have_value("2025-06-05")
        page.select_option("#market", "USA", force=True)
        expect(page.locator("#addedAt")).to_have_value("")
        page.select_option("#market", "", force=True)
        expect(page.locator("#addedAt")).to_have_value("2025-06-05")
        assert page.locator("#market option[value=CHT]").count() == 1
        assert page.locator("#market option[value=HK][data-detail], #market option[value=TW][data-detail]").count() == 2
        expect(page.locator("#packagingField")).to_be_hidden()
        page.locator("#marketChoice").tap()
        page.locator(".choice-option").filter(has_text="港版" if page.locator("html").get_attribute("lang") != "en" else "Hong Kong").last.tap()
        expect(page.locator("#market")).to_have_value("HK")
        expect(page.locator("#addedAt")).to_have_value("")
        page.select_option("#edition", "tears.1", force=True)
        expect(page.locator("#packagingField")).to_be_visible()
        assert page.locator("#physicalEdition option").all_text_contents()[-1] == "Collector's Edition"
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
        page.locator("#settingsBtn").tap()
        page.locator("#chooseLanguage").tap()
        expect(page.locator("#options")).to_be_visible()
        expect(page.locator(".choice-sheet .choice-option[aria-pressed=true]")).to_be_visible()
        page.locator(".choice-sheet .sheet-close").tap()
        expect(page.locator(".choice-sheet")).to_be_hidden()
        expect(page.locator("#chooseLanguage")).to_be_focused()
        page.locator("#options [data-close]").tap()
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
            choices = calendar.locator(".choice-sheet")
            expect(choices).to_be_visible()
            close = choices.locator(".sheet-close")
            assert close.locator("svg").evaluate("svg => getComputedStyle(svg).stroke !== 'none'")
            close.tap()
            expect(choices).to_be_hidden()
            calendar.locator("#" + key + "Choice").tap()
            frame = page.locator("#calendar").bounding_box()
            page.touchscreen.tap(frame["x"] + 8, frame["y"] + 8)
            expect(choices).to_be_hidden()
        assert page.evaluate("""async () => {
            const {diagnostic,diagnosticsJSON}=await import('./diagnostics.js');
            const frame=document.querySelector('#calendar').contentWindow;
            const child=await frame.eval("import('./diagnostics.js')");
            const now=Date.now(),threeDays=72*60*60*1000;
            localStorage.setItem('vault-diagnostics-v1',JSON.stringify([
                {time:now-threeDays-1000,event:'library.write',count:1000},
                {time:now-threeDays+60000,event:'library.write',count:1001}
            ]));
            for(let i=0;i<200;i++)diagnostic('library.write',{result:'ok',count:i});
            child.diagnostic('cover.art',{result:'failed',phase:'cover-canvas',generation:1, url:'private'});
            diagnostic('detail.rotate',{result:'ok',phase:'touch',generation:1});
            const events=JSON.parse(diagnosticsJSON('test')).events;
            return events.length === 204 && !events.some(e=>e.count===1000)
                && events.some(e=>e.count===1001) && events.some(e=>e.count===0)
                && events.at(-3).phase==='cover-canvas' && !('url' in events.at(-3))
                && events.at(-2).phase==='touch' && events.at(-1).event==='diagnostics.export';
        }""")
        page.locator("[data-tab=wish]").tap()
        wish_face = page.locator("#other .gridcard vault-face").first
        expect(wish_face.locator("canvas")).to_be_visible()
        # Exercise the actual setting and wait for the newly painted wishlist face.
        filled = wish_face.locator("canvas").evaluate("c => c.toDataURL()")
        for cropped in (False, True):
            page.locator("#settingsBtn").tap()
            page.locator("#coverLayout").tap()
            page.locator("#options [data-close]").tap()
            expect(wish_face.locator("canvas")).to_be_visible()
            assert wish_face.evaluate("e => e.spec.crop") == cropped
            pixels = wish_face.locator("canvas").evaluate("c => c.toDataURL()")
            assert (pixels == filled) == cropped
        low = browser.new_page(viewport={"width": 390, "height": 800}, is_mobile=True, has_touch=True,
                               user_agent="Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 Chrome/125.0 Mobile Safari/537.36")
        low.route("https://vault.invalid/**", serve_asset)
        many_rows = [dict(rows[i % len(rows)], id=str(i)) for i in range(72)]
        low.add_init_script("Object.defineProperty(navigator,'hardwareConcurrency',{get:()=>2});"
                            "window.VaultLibrary={version:()=>'test',checkUpdate:()=>{},read:()=>" + json.dumps(json.dumps(many_rows)) + "}")
        low.goto("https://vault.invalid/index.html")
        expect(low.locator("#stack canvas").first).to_be_visible()
        expect(low.locator("#rail.native-rail")).to_have_count(0)
        low.locator("#settingsBtn").tap()
        low.locator("#lightShelf").check()
        low.locator("#options [data-close]").tap()
        low.reload()
        track = low.locator("#rail.native-rail")
        expect(track.locator(".tile")).to_have_count(len(many_rows))
        track.evaluate("rail => rail.scrollTo({left:rail.scrollWidth,behavior:'instant'})")
        expect(low.locator("#meta")).to_contain_text("72 / 72")
        expect(track.locator(".tile").last.locator("canvas")).to_be_visible()
        assert track.locator("vault-face").count() < 12
        expect(low.locator("#items .row").first).to_have_attribute("aria-current", "true")
        track.locator(".tile").last.tap()
        expect(low.locator("#detail")).to_be_visible()
        low.locator("#close").tap()
        low.locator("#settingsBtn").tap()
        low.locator("#lightShelf").uncheck()
        low.locator("#options [data-close]").tap()
        expect(low.locator("#rail.native-rail")).to_have_count(0)
        expect(low.locator("#rail vault-face")).to_have_count(0)
        expect(low.locator("#stack canvas").first).to_be_visible()
        expect(low.locator("#meta")).to_contain_text("72 / 72")
        # Older WebViews also keep the 3D shelf until the user chooses lightweight scrolling.
        low.add_init_script("Object.defineProperty(window,'ScrollTimeline',{value:undefined});")
        low.reload()
        rail = low.locator("#rail")
        expect(low.locator("#stack canvas").first).to_be_visible()
        rail.evaluate("r => r.scrollTo({left:r.scrollWidth,behavior:'instant'})")
        expect(low.locator("#meta")).to_contain_text("72 / 72")
        expect(low.locator("#rail.native-rail")).to_have_count(0)
        centered = low.locator("#stack .face[data-index='71']")
        assert centered.evaluate("""e => Math.abs(e.getBoundingClientRect().x + e.getBoundingClientRect().width / 2
            - (rail.getBoundingClientRect().x + rail.clientWidth / 2)) < 3""")
        low.close()
        browser.close()


if __name__ == "__main__":
    default = Path(__file__).resolve().parents[1] / "build/outputs/apk/debug/NSVaultAndroid-debug.apk"
    check_interactions(Path(sys.argv[1]) if len(sys.argv) > 1 else default)
    print("Passed shelf selection, touch feedback, keyboard focus, search field and form/calendar choices.")
