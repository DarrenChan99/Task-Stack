"""Draw the Cosmo icon and write Sources/Cosmo/Resources/AppIcon.icns.
Usage: python3 -I tools/make_icon.py                 the old stripes icon
       python3 -I tools/make_icon.py --concepts      tesseract sketches → docs/design/ideas/AppIcon-{a,b,c,d}.jpg
       python3 -I tools/make_icon.py --concept c     that concept → AppIcon.icns
"""
import itertools, math, os, subprocess, sys, tempfile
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

# ---------- glass tesseract concepts ----------

def squircle(w, r):
    m = Image.new('L', (w, w), 0)
    ImageDraw.Draw(m).rounded_rectangle([0, 0, w - 1, w - 1], radius=r, fill=255)
    return m

def glass(w, r, base_top, base_bottom, blobs, rim=None, rim_glow=None):
    """Frosted glass tile: blurred gradient + colour blobs, top sheen, inner highlight ring, hairline border."""
    grad = Image.linear_gradient('L').resize((w, w))
    tile = Image.composite(Image.new('RGBA', (w, w), base_bottom + (255,)), Image.new('RGBA', (w, w), base_top + (255,)), grad)
    for (cx, cy, rad, col, a) in blobs:  # soft colour behind the frost
        b = Image.new('L', (w, w), 0)
        ImageDraw.Draw(b).ellipse([w * (cx - rad), w * (cy - rad), w * (cx + rad), w * (cy + rad)], fill=a)
        tile = Image.composite(Image.new('RGBA', (w, w), col + (255,)), tile, b.filter(ImageFilter.GaussianBlur(w * 0.12)))
    sheen = Image.new('L', (w, w), 0)
    ImageDraw.Draw(sheen).ellipse([-w * 0.35, -w * 0.8, w * 1.35, w * 0.38], fill=40)
    tile = Image.composite(Image.new('RGBA', (w, w), (255, 255, 255, 255)), tile, sheen.filter(ImageFilter.GaussianBlur(w * 0.05)))
    mask = squircle(w, r)
    if rim_glow:  # soft coloured light around the inside edge
        inner = squircle(w, r).filter(ImageFilter.GaussianBlur(w * 0.05))
        edge = ImageChops.subtract(mask, ImageChops.multiply(mask, inner.point(lambda v: min(255, v * 1.6))))
        tile = Image.composite(Image.new('RGBA', (w, w), rim_glow + (255,)), tile, edge.point(lambda v: v * 0.8))
    e = round(w * 0.006)
    inner = Image.new('L', (w, w), 0)
    ImageDraw.Draw(inner).rounded_rectangle([e, e, w - 1 - e, w - 1 - e], radius=r - e, fill=255)
    ring = ImageChops.subtract(mask, inner)
    ring = ImageChops.multiply(ring, Image.linear_gradient('L').resize((w, w)).point(lambda v: 210 - v * 0.6))
    tile = Image.composite(Image.new('RGBA', (w, w), rim or (255, 255, 255) + (255,)), tile, ring)
    tile.putalpha(mask)
    return tile

def tesseract(w, scale=0.3):
    """2D points + edges of a 4D hypercube: rotated in XW and ZW, perspective 4D→3D, then a tilted 3D→2D view."""
    verts = list(itertools.product((-1, 1), repeat=4))
    edges = [(i, j) for i in range(16) for j in range(i + 1, 16) if sum(a != b for a, b in zip(verts[i], verts[j])) == 1]
    def rot(v, i, j, t):
        v = list(v); a, b = v[i], v[j]
        v[i], v[j] = a * math.cos(t) - b * math.sin(t), a * math.sin(t) + b * math.cos(t)
        return v
    raw = []
    for v in verts:
        v = rot(rot(v, 0, 3, 0.3), 1, 3, 0.2)
        k = 1 / (3 - v[3])                         # 4D → 3D: the "inner cube" shrinks
        x, y, z = v[0] * k, v[1] * k, v[2] * k
        x, z = rot((x, z), 0, 1, 0.55)             # a gentle turn and tilt so the outer cube reads in 3D
        y, z = rot((y, z), 0, 1, -0.35)
        p = 1 / (4.5 - z)
        raw.append((x * p, y * p, v[3]))
    # centre on the bounding box and fit it to `scale`×2 of the tile
    xs, ys = [q[0] for q in raw], [q[1] for q in raw]
    f = w * scale * 2 / max(max(xs) - min(xs), max(ys) - min(ys))
    mx, my = (max(xs) + min(xs)) / 2, (max(ys) + min(ys)) / 2
    pts = [(w / 2 + (x - mx) * f, w / 2 + (y - my) * f, wv) for x, y, wv in raw]
    return pts, edges

def draw_tesseract(w, color, width, shadow=None):
    ss = 2  # draw at 2× and downsample for smooth lines
    pts, edges = tesseract(w * ss)
    layer = Image.new('RGBA', (w * ss, w * ss), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    for i, j in sorted(edges, key=lambda e: pts[e[0]][2] + pts[e[1]][2]):   # far (inner) edges first, a little fainter
        depth = (pts[i][2] + pts[j][2]) / 2
        a = int(255 * (0.55 if depth < 0 else 1))
        d.line([pts[i][:2], pts[j][:2]], fill=color + (a,), width=round(width * ss * (0.75 if depth < 0 else 1)))
    for x, y, wv in pts:
        rr = width * ss * (0.55 if wv < 0 else 0.8)
        d.ellipse([x - rr, y - rr, x + rr, y + rr], fill=color + (255,))
    layer = layer.resize((w, w), Image.LANCZOS)
    if shadow:
        sh = Image.new('RGBA', (w, w), shadow + (0,))
        sh.putalpha(layer.getchannel('A').filter(ImageFilter.GaussianBlur(w * 0.012)).point(lambda v: v * 0.55))
        out = Image.new('RGBA', (w, w), (0, 0, 0, 0))
        out.alpha_composite(sh, (0, round(w * 0.012)))
        out.alpha_composite(layer)
        return out
    return layer

def solid_cube(w):
    """A faceted cube: three shaded faces, lit from the top-left."""
    ss = 2; W = w * ss
    c, s = W / 2, W * 0.24
    top = [(c, c - s * 1.15), (c + s, c - s * 0.58), (c, c), (c - s, c - s * 0.58)]
    left = [(c - s, c - s * 0.58), (c, c), (c, c + s * 1.15), (c - s, c + s * 0.58)]
    right = [(c, c), (c + s, c - s * 0.58), (c + s, c + s * 0.58), (c, c + s * 1.15)]
    layer = Image.new('RGBA', (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    d.polygon(top, fill=(255, 150, 160, 255)); d.polygon(left, fill=(226, 52, 78, 255)); d.polygon(right, fill=(150, 18, 40, 255))
    for f in (top, left, right): d.line(f + [f[0]], fill=(255, 235, 238, 160), width=round(W * 0.004))
    return layer.resize((w, w), Image.LANCZOS)

def concept(name):
    pad = round(S * 0.1); w = S - 2 * pad; r = round(w * 0.225)
    light = dict(base_top=(236, 238, 244), base_bottom=(196, 202, 214),
                 blobs=[(0.25, 0.2, 0.35, (255, 196, 206), 150), (0.8, 0.85, 0.4, (180, 200, 240), 150)])
    if name == 'a':
        tile = glass(w, r, **light)
        art = draw_tesseract(w, (255, 255, 255), w * 0.016, shadow=(70, 80, 110))
    elif name == 'b':
        tile = glass(w, r, **light)
        art = draw_tesseract(w, (226, 40, 66), w * 0.016, shadow=(120, 20, 40))
    elif name == 'c':
        tile = glass(w, r, (44, 40, 46), (10, 9, 12), [(0.3, 0.25, 0.4, (110, 20, 36), 120), (0.75, 0.9, 0.35, (60, 10, 20), 120)],
                     rim=(255, 160, 170), rim_glow=(255, 70, 90))
        art = draw_tesseract(w, (255, 248, 249), w * 0.016)
        glow = art.getchannel('A').filter(ImageFilter.GaussianBlur(w * 0.02)).point(lambda v: v * 0.5)
        halo = Image.new('RGBA', (w, w), (255, 110, 130, 0)); halo.putalpha(glow)
        tile.alpha_composite(halo)
    else:
        tile = glass(w, r, **light)
        art = solid_cube(w)
        sh = Image.new('RGBA', (w, w), (60, 20, 30, 0))
        sh.putalpha(art.getchannel('A').filter(ImageFilter.GaussianBlur(w * 0.03)).point(lambda v: v * 0.45))
        tile.alpha_composite(sh, (0, round(w * 0.03)))
    tile.alpha_composite(art)
    tile.putalpha(ImageChops.multiply(tile.getchannel('A'), squircle(w, r)))
    img = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    shadow = Image.new('RGBA', (S, S), (0, 0, 0, 0))   # soft drop shadow under the tile
    sm = Image.new('L', (S, S), 0); sm.paste(squircle(w, r), (pad, pad + round(S * 0.015)))
    shadow.putalpha(sm.filter(ImageFilter.GaussianBlur(S * 0.02)).point(lambda v: v * 0.35))
    img.alpha_composite(shadow)
    img.alpha_composite(tile, (pad, pad))
    return img

def write_icns(big):
    with tempfile.TemporaryDirectory() as tmp:
        iconset = os.path.join(tmp, 'AppIcon.iconset')
        os.mkdir(iconset)
        for size in (16, 32, 128, 256, 512):
            big.resize((size, size), Image.LANCZOS).save(os.path.join(iconset, f'icon_{size}x{size}.png'))
            big.resize((size * 2, size * 2), Image.LANCZOS).save(os.path.join(iconset, f'icon_{size}x{size}@2x.png'))
        subprocess.run(['iconutil', '-c', 'icns', iconset, '-o', os.path.join(root, 'Sources/Cosmo/Resources/AppIcon.icns')], check=True)

if '--concepts' in sys.argv:
    for n in 'abcd':
        out = Image.new('RGB', (S, S), (250, 250, 252))
        out.paste(concept(n), (0, 0), concept(n))
        out.save(os.path.join(root, f'docs/design/ideas/AppIcon-{n}.jpg'), quality=92)
    sys.exit()
if '--concept' in sys.argv:
    write_icns(concept(sys.argv[sys.argv.index('--concept') + 1]))
    sys.exit()

big = master()
with tempfile.TemporaryDirectory() as tmp:
    iconset = os.path.join(tmp, 'AppIcon.iconset')
    os.mkdir(iconset)
    for size in (16, 32, 128, 256, 512):
        big.resize((size, size), Image.LANCZOS).save(os.path.join(iconset, f'icon_{size}x{size}.png'))
        big.resize((size * 2, size * 2), Image.LANCZOS).save(os.path.join(iconset, f'icon_{size}x{size}@2x.png'))
    big.resize((256, 256), Image.LANCZOS).save(os.path.join(os.environ.get('ICON_PREVIEW_DIR', tmp), 'icon-preview.png'))
    subprocess.run(['iconutil', '-c', 'icns', iconset, '-o', os.path.join(root, 'Sources/Cosmo/Resources/AppIcon.icns')], check=True)
