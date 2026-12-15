"""Generate PWA icons and a release-specific offline manifest."""
import argparse
import hashlib
import json
from pathlib import Path
from PIL import Image, ImageOps

ROOT = Path(__file__).resolve().parents[1]

def icons():
    # Use the same source image as the Android launcher icon, not the header logo.
    source = ROOT / 'android/app/src/main/res/drawable-nodpi/miau_launcher_art.webp'
    image = Image.open(source).convert('RGBA')
    target = ROOT / 'web/icons'
    target.mkdir(parents=True, exist_ok=True)
    for size in (192, 512):
        canvas = Image.new('RGBA', (size, size), '#D84678')
        icon = ImageOps.contain(image, (size, size))
        canvas.alpha_composite(icon, ((size-icon.width)//2, (size-icon.height)//2))
        canvas.convert('RGB').save(target / f'Icon-{size}.png')
    canvas = Image.new('RGBA', (512, 512), '#D84678')
    icon = ImageOps.contain(image, (360, 360))
    canvas.alpha_composite(icon, ((512-icon.width)//2, (512-icon.height)//2))
    canvas.convert('RGB').save(target / 'Icon-maskable-512.png')

def manifest():
    target = ROOT / 'build/web'
    # Exclude legacy Flutter workers, sourcemaps and this worker itself.
    files = sorted(p for p in target.rglob('*') if p.is_file()
                   and not p.name.endswith('.map')
                   and p.name not in ('miau-sw.js', 'flutter_service_worker.js', '.nojekyll', 'version.json'))
    names = [p.relative_to(target).as_posix() for p in files]
    assert {'index.html', 'flutter_bootstrap.js', 'manifest.json',
            'icons/Icon-192.png', 'icons/Icon-maskable-512.png'}.issubset(names)
    digest = hashlib.sha256()
    for p, name in zip(files, names):
        digest.update(name.encode())
        digest.update(hashlib.sha256(p.read_bytes()).digest())
    worker = target / 'miau-sw.js'
    worker.write_text(worker.read_text().replace('__MIAU_BUILD__', digest.hexdigest()[:24])
                      .replace('__MIAU_FILES__', json.dumps(names)), encoding='utf-8')
    (target / '.nojekyll').touch()

if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('phase', choices=['icons', 'manifest'])
    args = parser.parse_args()
    (icons if args.phase == 'icons' else manifest)()
