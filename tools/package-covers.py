"""Stage the original offline artwork and index byte-identical covers once."""
import hashlib
import json
from pathlib import Path
from tempfile import NamedTemporaryFile

root = Path(__file__).resolve().parents[1]
catalog = root / 'catalog'
fallback = root / '.build/covers/catalog'
destination = root / '.build/packaged-covers'


def identical(path, data):
    return path.is_file() and path.stat().st_size == len(data) and path.read_bytes() == data


def replace(path, data):
    if identical(path, data):
        return
    with NamedTemporaryFile(dir=path.parent, delete=False) as temp:
        staged = Path(temp.name)
        try:
            temp.write(data)
            temp.close()
            staged.chmod(0o644)
            staged.replace(path)
        finally:
            staged.unlink(missing_ok=True)


def stage():
    aliases = {}
    bundled = (catalog/'art').is_dir() and (catalog/'fan-art').is_dir()
    for folder in ('art', 'fan-art'):
        sources = {}
        for directory in ([catalog] if bundled else [fallback, catalog]):
            sources.update({p.name: p for p in (directory/folder).glob('*.webp')})
        if not sources:
            raise SystemExit(f'Missing catalog artwork: {folder}')
        output = destination / folder
        output.mkdir(parents=True, exist_ok=True)
        canonical = {}
        keep = set()
        for name, source in sorted(sources.items()):
            data = source.read_bytes()
            digest = hashlib.sha256(data).digest()
            if digest in canonical:
                aliases[f'{folder}/{name}'] = f'{folder}/{canonical[digest]}'
            else:
                canonical[digest] = name
                keep.add(name)
                replace(output/name, data)
        for stale in output.glob('*.webp'):
            if stale.name not in keep:
                stale.unlink(missing_ok=True)
    replace(destination/'aliases.json', json.dumps(aliases, separators=(',', ':')).encode())


if __name__ == '__main__':
    stage()
