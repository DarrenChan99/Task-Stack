"""Render the idle tiger on a dark crimson rounded square and write Sources/Cosmo/Resources/AppIcon.icns.
Usage: python3 -I tools/make_icon.py
"""
import os, subprocess, tempfile
from PIL import Image, ImageDraw

root = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
sprite = Image.open(os.path.join(root, 'Sources/Cosmo/Resources/tiger-idle.png')).convert('RGBA')

def render(n):
    img = Image.new('RGBA', (n, n), (0, 0, 0, 0))
    pad = round(n * 0.1)  # macOS icon grid: ~10% inset
    tile = Image.new('RGBA', (n - 2 * pad, n - 2 * pad), (0, 0, 0, 0))
    d = ImageDraw.Draw(tile)
    d.rounded_rectangle([0, 0, tile.width - 1, tile.height - 1], radius=round(tile.width * 0.225), fill=(38, 12, 20, 255))
    glow = Image.radial_gradient('L').resize(tile.size).point(lambda v: max(0, 150 - v))
    tile.paste(Image.new('RGBA', tile.size, (214, 38, 66, 255)), (0, 0), Image.composite(glow, Image.new('L', tile.size), tile.split()[3]))
    scale = max(1, int(tile.width * 0.72 // sprite.width))
    s = sprite.resize((sprite.width * scale, sprite.height * scale), Image.NEAREST)
    tile.alpha_composite(s, ((tile.width - s.width) // 2, (tile.height - s.height) // 2))
    img.alpha_composite(tile, (pad, pad))
    return img

with tempfile.TemporaryDirectory() as tmp:
    iconset = os.path.join(tmp, 'AppIcon.iconset')
    os.mkdir(iconset)
    for size in (16, 32, 128, 256, 512):
        render(size).save(os.path.join(iconset, f'icon_{size}x{size}.png'))
        render(size * 2).save(os.path.join(iconset, f'icon_{size}x{size}@2x.png'))
    subprocess.run(['iconutil', '-c', 'icns', iconset, '-o', os.path.join(root, 'Sources/Cosmo/Resources/AppIcon.icns')], check=True)
