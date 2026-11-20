"""Trim each native sprite and place it on a fixed 18x15 canvas (centered horizontally, bottom-aligned)
so the mascot doesn't jump between states.
Usage: python3 -I tools/normalize_sprites.py assets/mascots/native Sources/Cosmo/Resources tiger
"""
import sys, os
from PIL import Image

W, H = 18, 15
STATES = ['idle', 'talk', 'work', 'confused', 'sleep', 'alert']

def main(src, out, animal):
    os.makedirs(out, exist_ok=True)
    for s in STATES:
        im = Image.open(f'{src}/{animal}-{s}.png').convert('RGBA')
        im = im.crop(im.getbbox())
        assert im.width <= W and im.height <= H, (s, im.size)
        canvas = Image.new('RGBA', (W, H), (0, 0, 0, 0))
        canvas.paste(im, ((W - im.width) // 2, H - im.height))
        canvas.save(f'{out}/{animal}-{s}.png')
        print(s, im.size, '->', canvas.size)

if __name__ == '__main__':
    main(*sys.argv[1:4])
