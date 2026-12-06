"""Render the offline catalog after assets.py and review its packaging-edge candidates."""
import argparse
import json
import mimetypes
import zipfile
from concurrent.futures import ThreadPoolExecutor
from contextlib import nullcontext
from io import BytesIO
from pathlib import Path
from urllib.parse import urlsplit

from PIL import Image
from playwright.sync_api import sync_playwright


ROOT = Path(__file__).resolve().parents[2]
ASSETS = ROOT / 'android/src/main/assets'
GENERATED = ROOT / 'android/build/generated/vaultAssets'
REGRESSION_CASES = {
    'g-131258b142db5f7b.1', 'g-131258b142db5f7b.2',  # Sonic Racing Year One Edition
    'g-04edba488c71c0aa.2', 'g-85d795130ea7e706.2',  # Pokopia and Madden NFL 27
    'g-4254e7bdfcc87100.2', 'g-60e2a171159e5316.1',  # Toy Story and Croc
    'g-6a13033efe9424c4.2', 'g-964985943ce8c8f4.2',  # Another generation uses the same print
    'g-9d7774a532fcc73c.1', 'g-dac2e8059c49fbc6.1', 'g-70c75272f1e8c805.1',
    'tears.1', 'tears.2', 'g-ee9290078aa3e808.2',
}

# Only scan the sticker window. The NS2 shell and its antialiased boundary are red by design.
SCAN = '''async ({jobs, crops, sizes}) => {
    const {paintFace} = await import('./card-face.js');
    const red = (r, g, b) => r >= 106 && r - g >= 58 && r - b >= 34 && Math.max(g,b) < r * .67;
    function sideStripes(canvas) {
        const scale = canvas.width / 672;
        const inset = Math.max(1, Math.round(3 * scale));
        const span = Math.max(7, Math.round(56 * scale));
        const top = Math.round(119 * scale), height = Math.round(622 * scale);
        const ctx = canvas.getContext('2d');
        return ['left', 'right'].filter(side => {
            const left = side === 'left' ? Math.ceil(48 * scale) + inset : Math.floor(624 * scale) - inset - span;
            const pixels = ctx.getImageData(left, top, span, height).data;
            const scores = Array.from({length: span}, (_, column) => {
                const x = side === 'left' ? column : span - column - 1;
                let count = 0;
                for (let y = 0; y < height; y++) {
                    const i = 4 * (y * span + x);
                    if (red(pixels[i], pixels[i + 1], pixels[i + 2])) count++;
                }
                return count / height;
            });
            const width = scores.findIndex(score => score < .67);
            if (width < 1 || width > span * .8 || scores[0] < .82) return false;
            const inside = scores.slice(width + 1, width + 1 + Math.max(2, Math.round(15 * scale)));
            return scores.slice(0, width).reduce((sum, score) => sum + score, 0) / width
                - inside.reduce((sum, score) => sum + score, 0) / inside.length > .42;
        });
    }
    const results = [];
    for (const job of jobs) {
        for (const crop of crops) {
            for (const width of sizes) {
                const face = await paintFace({...job, crop, language: 'zh-Hans'}, width <= 192, width, false);
                const stripes = job.fan ? [] : sideStripes(face);
                if (face.missingArtwork || stripes.length) {
                    results.push({id:job.release.id, name:job.release.name, region:job.region,
                        fan:job.fan, crop, width, missing:face.missingArtwork, stripes});
                }
                face.width = face.height = 0;
            }
        }
    }
    return results;
}'''


def check_artwork(assets, releases):
    paths = {'shell1.webp', 'shell2.webp'}
    for release in releases:
        assert release.get('original') or release.get('cropped'), release['id']
        for art in [release, *release['regional'].values()]:
            for field in ('original', 'cropped', 'fan'):
                if path := art.get(field):
                    paths.update((path, 'thumbs/' + path))

    def decode(path):
        try:
            with Image.open(BytesIO(assets(path))) as image:
                image.load()
                assert image.format == 'WEBP' and min(image.size) > 0
        except (OSError, KeyError, AssertionError) as error:
            raise ValueError(f'Invalid offline artwork {path}') from error

    with ThreadPoolExecutor(max_workers=6) as workers:
        list(workers.map(decode, sorted(paths)))
    return len(paths)


def audit(path, focused, report):
    archive_context = zipfile.ZipFile(path) if path.is_file() else nullcontext()
    with archive_context as archive, sync_playwright() as playwright:
        def asset(name):
            if archive:
                return archive.read('assets/' + name)
            file = path / name
            return (file if file.is_file() else ASSETS / name).read_bytes()

        def serve(route):
            name = urlsplit(route.request.url).path.removeprefix('/')
            if name == 'cover-audit.html':
                route.fulfill(content_type='text/html', body='<!doctype html><title>Cover audit</title>')
                return
            try:
                data = asset(name)
            except (FileNotFoundError, KeyError):
                route.fulfill(status=404)
                return
            route.fulfill(body=data, content_type=mimetypes.guess_type(name)[0] or 'application/octet-stream')

        releases = json.loads(asset('releases.json'))
        known = {release['id'] for release in releases}
        assert REGRESSION_CASES <= known, REGRESSION_CASES - known
        decoded = 0 if focused else check_artwork(asset, releases)
        jobs = []
        for release in releases:
            if focused and release['id'] not in REGRESSION_CASES:
                continue
            for region, art in [('', release), *release['regional'].items()]:
                if art.get('original') or art.get('cropped'):
                    jobs.append(dict(release=release, region=region, fan=False))
                if not focused and art.get('fan'):
                    jobs.append(dict(release=release, region=region, fan=True))

        browser = playwright.chromium.launch()
        page = browser.new_page()
        page.route('https://vault.invalid/**', serve)
        page.goto('https://vault.invalid/cover-audit.html')
        results = []
        sizes = [144, 336]
        for start in range(0, len(jobs), 32):
            batch = jobs[start:start + 32]
            results.extend(page.evaluate(SCAN, dict(jobs=batch, crops=[False, True], sizes=sizes)))
        browser.close()
    counts = dict(releases=len(releases), inputs=len(jobs), renders=len(jobs) * 2 * len(sizes), decoded=decoded)
    print(json.dumps(counts), flush=True)
    if report:
        report.write_text(json.dumps(dict(counts=counts, candidates=results), ensure_ascii=False, indent=2))
    regressions = [case for case in results if case['missing'] or case['id'] in REGRESSION_CASES]
    if regressions:
        raise SystemExit(json.dumps(regressions, ensure_ascii=False, indent=2))
    print(f'{len(results)} renderings flagged for visual review')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('assets', type=Path, nargs='?', default=GENERATED, help='generated asset directory or APK')
    parser.add_argument('--focused', action='store_true', help='only render the recurring regression examples')
    parser.add_argument('--report', type=Path, help='save all candidates for visual review')
    args = parser.parse_args()
    audit(args.assets, args.focused, args.report)
