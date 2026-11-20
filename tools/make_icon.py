"""Draw the Cosmo icon (red-to-black glass rounded square, three white stripes) and write Sources/Cosmo/Resources/AppIcon.icns.
Usage: python3 -I tools/make_icon.py
"""
import os, subprocess, tempfile
from PIL import Image, ImageChops, ImageDraw, ImageFilter

root = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
S = 1024  # draw once large, downsample for every size

def radial(size, center, radius, inner, outer):
    """L-mode radial falloff from `inner` at center to `outer` at radius."""
    g = Image.radial_gradient('L').resize((radius * 2, radius * 2))  # 0 at center → 255 at edge
    g = g.point(lambda v: round(inner + (outer - inner) * min(v, 255) / 255))
    out = Image.new('L', size, outer)
    out.paste(g, (center[0] - radius, center[1] - radius))
    return out

def master():
    pad = round(S * 0.1)  # macOS icon grid: ~10% inset
    w = S - 2 * pad
    r = round(w * 0.225)
    mask = Image.new('L', (w, w), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, w - 1, w - 1], radius=r, fill=255)

    # red-to-black: vertical gradient, then a crimson glow from the top-left
    top, bottom = (120, 14, 34), (10, 4, 7)
    grad = Image.linear_gradient('L').resize((w, w))
    tile = Image.composite(Image.new('RGBA', (w, w), bottom + (255,)), Image.new('RGBA', (w, w), top + (255,)), grad)
    glow = radial((w, w), (round(w * 0.3), round(w * 0.22)), round(w * 0.62), 220, 0)
    tile = Image.composite(Image.new('RGBA', (w, w), (232, 44, 72, 255)), tile, glow)

    # frosted highlight: soft white sheen across the top third
    sheen = Image.new('L', (w, w), 0)
    ImageDraw.Draw(sheen).ellipse([-w * 0.3, -w * 0.75, w * 1.3, w * 0.42], fill=46)
    sheen = sheen.filter(ImageFilter.GaussianBlur(w * 0.04))
    tile = Image.composite(Image.new('RGBA', (w, w), (255, 255, 255, 255)), tile, sheen)

    # three white stripes, centered, with a soft glow under them
    sw, gap, sh = round(w * 0.085), round(w * 0.075), round(w * 0.42)
    x0 = (w - 3 * sw - 2 * gap) // 2
    y0 = (w - sh) // 2
    stripes = Image.new('L', (w, w), 0)
    d = ImageDraw.Draw(stripes)
    for i in range(3):
        x = x0 + i * (sw + gap)
        d.rounded_rectangle([x, y0, x + sw, y0 + sh], radius=sw // 2, fill=255)
    halo = stripes.filter(ImageFilter.GaussianBlur(w * 0.03)).point(lambda v: v * 0.45)
    tile = Image.composite(Image.new('RGBA', (w, w), (255, 160, 170, 255)), tile, halo)
    tile = Image.composite(Image.new('RGBA', (w, w), (255, 248, 249, 255)), tile, stripes)

    # hairline edge: a 1.5px light ring just inside the shape, brighter at the top
    inner = Image.new('L', (w, w), 0)
    e = round(w * 0.004)
    ImageDraw.Draw(inner).rounded_rectangle([e, e, w - 1 - e, w - 1 - e], radius=r - e, fill=255)
    ring = ImageChops.subtract(mask, inner)
    ring = ImageChops.multiply(ring, Image.linear_gradient('L').resize((w, w)).point(lambda v: 150 - v * 0.4))
    tile = Image.composite(Image.new('RGBA', (w, w), (255, 255, 255, 255)), tile, ring)

    tile.putalpha(mask)
    img = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    img.alpha_composite(tile, (pad, pad))
    return img

big = master()
with tempfile.TemporaryDirectory() as tmp:
    iconset = os.path.join(tmp, 'AppIcon.iconset')
    os.mkdir(iconset)
    for size in (16, 32, 128, 256, 512):
        big.resize((size, size), Image.LANCZOS).save(os.path.join(iconset, f'icon_{size}x{size}.png'))
        big.resize((size * 2, size * 2), Image.LANCZOS).save(os.path.join(iconset, f'icon_{size}x{size}@2x.png'))
    big.resize((256, 256), Image.LANCZOS).save(os.path.join(os.environ.get('ICON_PREVIEW_DIR', tmp), 'icon-preview.png'))
    subprocess.run(['iconutil', '-c', 'icns', iconset, '-o', os.path.join(root, 'Sources/Cosmo/Resources/AppIcon.icns')], check=True)
