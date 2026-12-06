"""Package shared card art, models, and the catalog for offline Android use."""
import sys
import json
import re
import shutil
import subprocess
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from PIL import Image

root = Path(__file__).resolve().parents[2]
desktop = '--windows' in sys.argv
out = root / ('windows/public/library' if desktop else 'android/build/generated/vaultAssets')
media = root if (root/'assets/catalog-shell1.webp').exists() else root/'.build/covers'
out.mkdir(parents=True, exist_ok=True)
shutil.copyfile(root/'sync/vendor/github.com/skip2/go-qrcode/LICENSE',out/'QR-LICENSE.txt')
win = root / 'windows'
if not desktop:
    for group in ['models']:
        shutil.copytree(win / 'public' / group, out / group, dirs_exist_ok=True)

    subprocess.run(['node', '-e', """require('esbuild').buildSync({
        entryPoints:['src/viewer.js'], bundle:true, minify:true, format:'iife',
        globalName:'AndroidViewer', outfile:process.argv[1]
    })""", str(out / 'viewer.js')], cwd=win, check=True)
def read(path):
    return json.loads((root / path).read_text())
def write(name, data):
    (out / name).write_text(json.dumps(data, ensure_ascii=False, separators=(',', ':')))
if not desktop:
    shutil.copytree(root / 'assets/sounds', out / 'sounds', dirs_exist_ok=True)
translations = {}
for path in (root / 'macOS').glob('*.lproj/Localizable.strings'):
    translations[path.parent.stem] = dict(
        (json.loads(key), json.loads(value))
        for key, value in re.findall(r'^("(?:\\.|[^"\\])*") = ("(?:\\.|[^"\\])*");', path.read_text(), re.MULTILINE)
    )
write('locales.json', translations)
games = {g['id']: g for g in read('catalog/games.json')}
entries = {}

artwork = set()
featured = read('catalog/featured-covers.json')
fan_titles = read('catalog/fan-titles.json')
subprocess.run([sys.executable, str(root / 'catalog/check_editions.py')], check=True)
physical_editions = read('catalog/physical-editions.json')
packed = root / '.build/packaged-covers'
subprocess.run([sys.executable, str(root / 'tools/package-covers.py')], check=True)
cover_aliases = json.loads((packed/'aliases.json').read_text())
bounds = json.loads((packed/'content-bounds.json').read_text())
green_boards = read('catalog/green-pcb.json')
green_codes = {sample['front'] for sample in green_boards}
catalog_codes = {variant.get('code') for game in games.values()
                 for variants in game['editions'].get('1', {}).get('regions', {}).values()
                 for variant in variants}
if not green_codes <= catalog_codes:
    raise ValueError(f'Green PCB samples have unrecognized front codes: {green_codes - catalog_codes}')

def cover_art(cover):
    result = {}
    if not cover.startswith(('c1-', 'c2-')):
        result['whole'] = True
        for field, prefix in [('original','overlay-'),('cropped',''),('fan','parody-')]:
            src = root/'assets'/(prefix+cover+'.webp')
            if not src.exists():
                src = media/'assets'/src.name
            if not src.exists() and field == 'original':
                src = media/'assets'/(cover+'.webp')
            if src.exists():
                relative = 'templates/'+src.name
                result[field] = relative
                artwork.add((src,out/relative))
        return result
    for field, folder in [('original', 'art'), ('fan', 'fan-art')]:
        relative = folder + '/' + cover + '.webp'
        relative = cover_aliases.get(relative, relative)
        source = packed / relative
        if source.exists():
            result[field] = relative
            artwork.add((source, out / relative))
            if field == 'original' and cover in bounds:
                with Image.open(source) as image:
                    edges = bounds[cover]
                    if len(edges) == 2:
                        left, top, right, bottom = 0, edges[0], image.width, edges[1]
                    else:
                        left, top, right, bottom = edges
                    if not (0 <= left < right <= image.width and 0 <= top < bottom <= image.height):
                        raise ValueError(f'Invalid cover bounds for {cover}: {edges}')
                    result['bounds'] = [left / image.width, top / image.height,
                                        right / image.width, bottom / image.height]
    return result

for r in read('catalog/release-dates.json'):
    game = games[r['game']]
    edition = game['editions'].get(str(r['gen']))
    if not edition:
        continue
    key = game['id'] + '.' + str(r['gen'])
    if key not in entries:
        codes = {k:next((v['code'] for v in vs if v.get('code')), '') for k,vs in edition['regions'].items()}
        cover = edition.get('cover', 'c' + str(r['gen']) + '-' + game['id'])
        art = cover_art(featured.get(game['id'],{}).get(str(r['gen']),cover))
        regional = {}
        for market, presentation in edition.get('presentation', {}).items():
            regional_art = cover_art(presentation['cover']) if presentation.get('cover') else {}
            if presentation.get('package'):
                regional_art['package'] = presentation['package']
            if regional_art:
                regional[market] = regional_art
        physical = physical_editions.get(game['id'], {}).get(str(r['gen']), [])
        entries[key] = dict(id=key,game=game['id'],gen=r['gen'],name=game.get('titles',{}).get('zh-Hans') or game.get('zh') or game['name'],
                            english=game['name'],searchNames=game.get('searchNames',[]),terms=[game.get('zh') or '',game.get('aliases',''),*game.get('searchNames',[]),*game.get('titles',{}).values(),*(v["code"] for vs in edition["regions"].values() for v in vs if v.get("code"))],
                            fanTitles=fan_titles.get(game['id'],{}), codes=codes, regional=regional, physicalEditions=physical, variants=edition['regions'], titles=game.get('titles',{}), legacyIDs=game.get('legacyIDs',[]), dates={}, **art)
        terms = entries[key]['terms']
        terms.extend(details['package'] for details in regional.values() if 'package' in details)
        board_codes = sorted(green_codes.intersection(
            variant.get('code') for variants in edition['regions'].values() for variant in variants))
        if r['gen'] == 1 and board_codes:
            entries[key]['greenBoards'] = board_codes
        for item in physical:
            terms.extend([item['name'], *item.get('aliases', [])])
    dates=entries[key]['dates']
    if r['date'] < dates.get(r['market'],'9999'):
        dates[r['market']]=r['date']
        if r.get('source'):
            entries[key].setdefault('sources',{})[r['market']]=r['source']
for entry in entries.values():
    entry['first']=min(entry['dates'].values())
write('releases.json', list(entries.values()))
# Only generated assets from the old, precomposited cover pipeline.
for obsolete in ['crop', 'covers', 'thumbs/crop', 'thumbs/covers']:
    path = out/obsolete
    if path.is_dir():
        shutil.rmtree(path)
for gen in (1,2):
    shutil.copy2(media/f'assets/catalog-shell{gen}.webp',out/f'shell{gen}.webp')

def prepare_face(job):
    src,dst = job
    thumb = out/'thumbs'/dst.relative_to(out)
    stamp = max(src.stat().st_mtime,Path(__file__).stat().st_mtime)
    if all(p.exists() and p.stat().st_mtime >= stamp for p in (dst,thumb)):
        return
    dst.parent.mkdir(exist_ok=True)
    thumb.parent.mkdir(parents=True,exist_ok=True)
    with Image.open(src) as original:
        image=original.copy()
    if dst.parent.name!='templates' and image.size==(672,419):
        image=image.crop((0,0,336,419))
        image.save(dst,lossless=True,method=3)
    else:
        # The catalog and templates are already WebP. Keep the original artwork for display and zoom.
        shutil.copyfile(src,dst)
    image.thumbnail((192,284),Image.Resampling.LANCZOS)
    image.save(thumb,quality=90,method=2)

with ThreadPoolExecutor(max_workers=8) as workers:
    list(workers.map(prepare_face,artwork))

# Drop orphaned outputs after a catalog change or the introduction of an alias.
current = {dst.relative_to(out) for _,dst in artwork}
for folder in ('art', 'fan-art', 'templates'):
    for prefix in [out, out/'thumbs']:
        for old in (prefix/folder).glob('*.webp'):
            if old.relative_to(prefix) not in current:
                old.unlink()
