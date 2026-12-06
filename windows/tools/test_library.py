"""Use the built desktop UI to exercise a physical edition from search through backup."""
import json
from datetime import datetime
from functools import partial
from http.server import ThreadingHTTPServer
from pathlib import Path
from tempfile import TemporaryDirectory
from threading import Thread
from playwright.sync_api import expect, sync_playwright
from test_shelf import StaticFiles

def pick(page, field, label):
    page.locator('#'+field).click()
    page.get_by_role('option', name=label, exact=True).click()

def add_wish(page, edition, price):
    page.locator('#addCard').click()
    page.locator('#find').fill('蔚藍 Limited Run')
    first=page.locator('#gameResults button').first
    expect(first).to_contain_text('蔚蓝')
    first.click()
    pick(page,'market','美版')
    pick(page,'editionPreset',edition)
    page.locator('#amount').fill(price)
    page.locator('#saveCard').click()
    expect(page.locator('#editor')).to_be_hidden()

def check_add_flow(page):
    page.locator('#addCard').click()
    expect(page.locator('#editorTitle')).to_have_text('选择游戏')
    expect(page.locator('#gameCount')).to_contain_text('按名称排序')
    page.locator('#find').fill('The Rogue Prince of Persia')
    first=page.locator('#gameResults button').first
    expect(first.locator('.editor-game-badge')).to_have_text(['NS1','NS2'])
    first.click()
    expect(page.locator('#editorTitle')).to_have_text('添加卡带')
    expect(page.locator('#saveCard')).to_be_disabled()
    expect(page.locator('#market')).to_be_hidden()
    page.locator('#gen span').get_by_text('NS1',exact=True).click()
    expect(page.locator('#market')).to_be_visible()
    expect(page.locator('#printed')).to_be_hidden()
    expect(page.locator('#targetReference')).to_be_hidden()
    page.locator('#printedCorrection summary').click()
    expect(page.locator('#printed')).to_be_visible()
    page.locator('#pickGame').click()
    expect(page.locator('#find')).to_have_value('The Rogue Prince of Persia')
    expect(page.locator('#gameResults button[aria-current=true]')).to_contain_text('The Rogue Prince of Persia')
    page.locator('#find').fill('')
    page.locator('#customAdd').click()
    custom=page.get_by_role('dialog',name='自定义卡带')
    expect(custom.get_by_role('button',name='下一步')).to_be_disabled()
    custom.get_by_role('textbox',name='游戏名称').fill('Private QA cartridge')
    custom.get_by_text('NS2',exact=True).click()
    custom.get_by_role('button',name='下一步').click()
    expect(page.locator('#gameName')).to_have_text('Private QA cartridge')
    expect(page.locator('#gen span').first).to_have_text('NS2')
    page.locator('#cancel').click()

def check(browser, url):
    page=browser.new_page(viewport={'width':1100,'height':740})
    errors=[]
    page.on('pageerror',lambda error:errors.append(str(error)))
    page.clock.set_fixed_time(datetime(2026,12,5,12))
    page.goto(url)
    check_add_flow(page)
    page.locator('#search').fill('蔚蓝')
    expect(page.locator('#list .row')).to_have_count(0)
    page.locator('#catalogSearch').click()
    expect(page.locator('#find')).to_have_value('蔚蓝')
    expect(page.locator('#gameResults button').first).to_contain_text('蔚蓝')
    page.locator('#cancel').click()
    page.locator('#wishTab').click()
    normal='Limited Run #23 Standard Edition'
    collector="Limited Run #23 Collector's Edition"
    add_wish(page,normal,'')
    add_wish(page,collector,'199')
    expect(page.locator('#wishList .row')).to_have_count(2)
    page.locator('#wishContent button').filter(has_text='已入手').click()
    expect(page.locator('#physicalEdition')).to_have_value(collector)
    expect(page.locator('#targetReference')).to_contain_text('CNY 199')
    expect(page.locator('#targetAmount')).to_have_count(0)
    expect(page.locator('#amount')).to_have_value('')
    page.locator('#unit').click()
    page.get_by_role('option',name='USD · ').click()
    page.locator('#amount').fill('12.5')
    page.locator('#acquiredChoice').click()
    page.locator('#datePicker .date-grid button').first.click()
    page.locator('#datePicker .date-confirm').click()
    expect(page.locator('#acquired')).to_have_value('2026-12-01')
    expect(page.locator('#storageLocation')).to_have_count(0)
    page.locator('#source').fill('Test shop')
    page.locator('#note').fill('sealed')
    page.locator('#saveCard').click()
    expect(page.locator('#shelfTab')).to_have_attribute('aria-current','page')
    page.locator('#search').fill('蔚藍 collector')
    expect(page.locator('#list .row')).to_have_count(1)
    expect(page.locator('#price')).to_have_text('USD 12.50')
    page.locator('#open').click()
    expect(page.locator('#detailEdition')).to_contain_text(collector)
    expect(page.locator('#detailNote')).to_contain_text('sealed')
    for word in ['CNY 199','2026-12-01','Test shop']:
        expect(page.locator('#detailFields')).to_contain_text(word)
    page.locator('#close').click()
    page.locator('#editRow').click()
    expect(page.locator('#physicalEdition')).to_have_value(collector)
    page.locator('#note').fill('resealed')
    page.locator('#saveCard').click()
    page.locator('#search').fill('蔚藍 collector')
    expect(page.locator('#list .row')).to_have_count(1)
    page.locator('#removeRow').click()
    page.locator('#confirmation button[value=cancel]').click()
    expect(page.locator('#list .row')).to_have_count(1)
    page.locator('#search').fill('')
    page.locator('#genFilter button').nth(2).click()
    for txt in page.locator('#list small').all_inner_texts(): assert txt.startswith('NS2')
    page.locator('#sortToggle').click()
    page.locator('#sortMenu button').filter(has_text='↓').nth(1).click()
    assert page.evaluate("localStorage.getItem('vault-sort')==='price' && localStorage.getItem('vault-ascending')==='false'")
    page.locator('#settingsOpen').click()
    with page.expect_download() as event: page.locator('#export').click()
    with TemporaryDirectory() as temp:
        path=Path(temp)/'copy.json';event.value.save_as(path)
        doc=json.loads(path.read_text())
        assert doc['version']==5
        copy=next(row for row in doc['rows'] if row.get('physicalEdition')==collector)
        assert copy['targetPrice']=={'currency':'CNY','cents':19900} and copy['cents']==1250
        assert copy['note']=='resealed'
        assert 'storageLocation' not in copy
        assert doc['wishes'][0]['physicalEdition']==normal and doc['wishes'][0]['targetCents'] is None
        doc['rows']=[dict(copy,id='12345678-1234-4321-8888-000000000045',physicalEdition='Imported edition',storageLocation='旧预览数据')]
        doc['wishes']=[];path.write_text(json.dumps(doc))
        page.locator('#backupFile').set_input_files(path)
        page.locator('#confirmAction').click()
        expect(page.locator('#settings')).to_be_hidden()
        page.wait_for_function("JSON.parse(localStorage.getItem('vault-library-v1')).some(r => r.physicalEdition === 'Imported edition')")
    page.locator('#search').fill('Imported edition')
    expect(page.locator('#list .row')).to_have_count(1)
    page.locator('#removeRow').click()
    page.locator('#confirmAction').click()
    page.locator('#search').fill('Imported edition')
    expect(page.locator('#list .row')).to_have_count(0)
    for locale,currency in [('English','USD'),('日本語','JPY'),('한국어','KRW'),('繁體中文','HKD'),('简体中文','CNY')]:
        page.locator('#settingsOpen').click()
        page.locator('#language').click()
        expect(page.locator('#settingsHome')).to_be_hidden()
        page.locator('#languageChoices').get_by_role('button',name=locale,exact=True).click()
        expect(page.locator('#language small')).to_have_text(locale)
        expect(page.locator('#settingsHome')).to_be_visible()
        page.locator('#settings .dismiss').click();page.locator('#addCard').click()
        page.locator('#find').fill('Ｃｅｌｅｓｔｅ')
        page.locator('#gameResults button').first.click()
        expect(page.locator('#unit')).to_contain_text(currency+' · ');page.locator('#cancel').click()
    assert not errors,errors
    page.close()

if __name__=='__main__':
    dist=Path(__file__).resolve().parents[1]/'dist'
    with ThreadingHTTPServer(('127.0.0.1',0),partial(StaticFiles,directory=dist)) as server:
        Thread(target=server.serve_forever,daemon=True).start()
        try:
            with sync_playwright() as pw:
                browser=pw.chromium.launch()
                check(browser,f'http://127.0.0.1:{server.server_port}');browser.close()
        finally: server.shutdown()
    print('Passed catalog search, editions, wishlist transfer, fields, sorting, backup and five languages.')
