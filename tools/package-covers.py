"""Stage the original offline artwork and index byte-identical covers once."""
import hashlib
import io
import json
from math import dist
from pathlib import Path
from tempfile import NamedTemporaryFile
from PIL import Image, ImageFilter, ImageOps

root = Path(__file__).resolve().parents[1]
catalog = root / 'catalog'
fallback = root / '.build/covers/catalog'
destination = root / '.build/packaged-covers'
frames = json.loads((catalog/'cover-frames.json').read_text())
content_bounds = json.loads((catalog/'content-bounds.json').read_text())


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


def correct_frame(data, frame):
    with Image.open(io.BytesIO(data)) as image:
        points = [(x * image.width / 100, y * image.height / 100)
                  for x, y in zip(frame[::2], frame[1::2])]
        top_left, bottom_left, bottom_right, top_right = points
        width = round(max(dist(top_left, top_right), dist(bottom_left, bottom_right)))
        height = round(max(dist(top_left, bottom_left), dist(top_right, bottom_right)))
        front = image.convert('RGB').transform((width, height), Image.Transform.QUAD,
            tuple(value for point in points for value in point), Image.Resampling.BICUBIC)
        size = (max(width, round(height * 576 / 718)), max(height, round(width * 718 / 576)))
        result = ImageOps.fit(front, size).filter(ImageFilter.GaussianBlur(max(4, min(size) / 17)))
        left = (size[0] - width) // 2
        top = (size[1] - height) // 2
        result.paste(front, (left, top))
        output = io.BytesIO()
        result.save(output, format='WEBP', lossless=True, method=3)
        return output.getvalue(), [left, top, left + width, top + height]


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
            if folder == 'art' and source.stem in frames:
                data, content_bounds[source.stem] = correct_frame(data, frames[source.stem])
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
    replace(destination/'content-bounds.json', json.dumps(content_bounds, separators=(',', ':')).encode())


if __name__ == '__main__':
    stage()
