"""Stage the offline iOS Web bundle and publish it as a checked unit."""

import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile


ROOT = Path(__file__).resolve().parents[2]
OUTPUT = ROOT / '.build/ios/Web'
LANGUAGES = {'en', 'ja', 'ko', 'zh-Hans', 'zh-Hant'}
REQUIRED = (
    'index.html', 'calendar.html', 'calendar.js', 'app.js', 'locale.js', 'releases.json', 'locales.json',
    'viewer.js', 'models/ns1.glb', 'models/ns2.glb', 'shell1.webp', 'shell2.webp', 'card-gloss.png',
    'sounds/shelf-step.wav', 'sounds/open-card.wav', 'sounds/close-card.wav',
    'ios-entry.js', 'ios-platform.js', 'ios.css', 'probe.html', 'probe.js', 'THREE-LICENSE.txt', 'QR-LICENSE.txt',
)


def read(path):
    return path.read_text(encoding='utf-8')


def write(path, text):
    path.write_text(text, encoding='utf-8')


def manifest(directory):
    for name in REQUIRED:
        path = directory / name
        if not path.is_file() or not path.stat().st_size:
            raise ValueError(f'Missing iOS Web resource: {name}')
    locales = json.loads(read(directory / 'locales.json'))
    if set(locales) != LANGUAGES or not all(locales.values()):
        raise ValueError('iOS Web bundle requires all five locales')
    releases = json.loads(read(directory / 'releases.json'))
    if not releases or {entry['gen'] for entry in releases} != {1, 2}:
        raise ValueError('Missing generations in the iOS release catalog')
    for entry in releases:
        for artwork in [entry, *entry.get('regional', {}).values()]:
            for key in ('original', 'cropped', 'fan'):
                name = artwork.get(key)
                if name and not all((directory / prefix / name).is_file() for prefix in ('', 'thumbs')):
                    raise ValueError(f'Missing iOS artwork or thumbnail: {name}')
    for generation in (1, 2):
        with (directory / f'models/ns{generation}.glb').open('rb') as model:
            if model.read(4) != b'glTF':
                raise ValueError(f'Invalid model: ns{generation}.glb')
    for name, magic in [('shell1.webp', b'WEBP'), ('shell2.webp', b'WEBP'), ('sounds/shelf-step.wav', b'WAVE')]:
        with (directory / name).open('rb') as media:
            signature = media.read(12)
            if signature[:4] != b'RIFF' or signature[8:] != magic:
                raise ValueError(f'Invalid Web resource format: {name}')
    return {'files': {p.relative_to(directory).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest()
                      for p in sorted(directory.rglob('*')) if p.is_file() and p.name != 'manifest.json'}}


def configure(directory):
    # Leave the shared Android files untouched. The iOS page makes its platform explicit before module evaluation.
    index = directory / 'index.html'
    document = read(index).replace('<html lang=', '<html data-platform="ios" lang=', 1)
    document = document.replace(', viewport-fit=cover', '', 1)
    document = document.replace('src="app.js"', 'src="ios-entry.js"', 1)
    document = document.replace('</title>', '</title><link rel="stylesheet" href="ios.css">', 1)
    write(index, document)
    calendar = directory / 'calendar.html'
    document = read(calendar).replace('<html lang=', '<html data-platform="ios" lang=', 1)
    scripts = list(re.finditer(r'<script type="module">(.*?)</script>', document, re.S))
    if len(scripts) != 1:
        raise ValueError('Could not identify the shared calendar module')
    script = scripts[0]
    write(directory / 'calendar.js', script.group(1))
    write(calendar, document[:script.start()] + '<script type="module" src="calendar.js"></script>' + document[script.end():])


def main():
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='web-', dir=OUTPUT.parent) as workspace:
        stage = Path(workspace) / 'new'
        previous = Path(workspace) / 'previous'
        shutil.copytree(ROOT / 'android/src/main/assets', stage)
        shutil.copytree(ROOT / 'ios/Web', stage, dirs_exist_ok=True)
        subprocess.run([sys.executable, str(ROOT / 'android/tools/assets.py'), '--ios', '--out', str(stage)], check=True)
        configure(stage)
        write(stage / 'manifest.json', json.dumps(manifest(stage), indent=2) + '\n')
        if OUTPUT.exists():
            OUTPUT.rename(previous)
        try:
            stage.rename(OUTPUT)
        except OSError:
            if previous.exists():
                previous.rename(OUTPUT)
            raise
    print(OUTPUT)


if __name__ == '__main__':
    main()
