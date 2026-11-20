"""Extract 12 animals x 6 states from mascot-sheet.png into native-resolution PNGs.

The sheet is a screenshot: each art pixel is ~5 screen px. We flood-fill the
dark background to transparent from the crop edges (so dark eye/stripe pixels
inside the face survive), then sample the center of each 5px cell.
Output: mascots/native/<animal>-<state>.png at ~16x13 px.
Usage: python3 -I tools/extract_sprites.py mascots/source/mascot-sheet.png mascots/native
"""
import sys, os
from collections import deque
import numpy as np
from PIL import Image

ROWS = [(35,100),(121,191),(218,283),(309,374),(396,466),(498,558),(580,650),(672,741),(768,833),(860,925),(952,1017),(1038,1108)]
ANIMALS = ['cat','bunny','bear','pig','mouse','tiger','dragon','wolf','monkey','penguin','duck','octopus']
COLS = [(27,106),(169,250),(311,391),(453,533),(596,675),(738,817)]
STATES = ['idle','talk','work','confused','sleep','alert']
BG = np.array([33,30,39]); CELL = 5

def key(crop):
    h, w = crop.shape[:2]
    near = np.abs(crop[:,:,:3].astype(int) - BG).sum(2) <= 24
    seen = np.zeros((h,w), bool); q = deque()
    for y in range(h): q += [(y,0),(y,w-1)]
    for x in range(w): q += [(0,x),(h-1,x)]
    while q:
        y, x = q.popleft()
        if 0 <= y < h and 0 <= x < w and not seen[y,x] and near[y,x]:
            seen[y,x] = True; q.extend([(y+1,x),(y-1,x),(y,x+1),(y,x-1)])
    crop[seen,3] = 0
    return crop

def main(src, out):
    os.makedirs(out, exist_ok=True)
    sheet = Image.open(src).convert('RGBA')
    for (y0,y1), animal in zip(ROWS, ANIMALS):
        for (x0,x1), state in zip(COLS, STATES):
            a = key(np.array(sheet.crop((x0-3, y0-3, x1+4, y1+4))))
            ys, xs = np.where(a[:,:,3] > 0)
            a = a[ys.min():ys.max()+1, xs.min():xs.max()+1]
            h, w = a.shape[:2]; nw, nh = round(w/CELL), round(h/CELL)
            n = np.zeros((nh,nw,4), np.uint8)
            for y in range(nh):
                for x in range(nw):
                    n[y,x] = a[min(h-1,int((y+.5)*h/nh)), min(w-1,int((x+.5)*w/nw))]
            Image.fromarray(n).save(f'{out}/{animal}-{state}.png')

if __name__ == '__main__':
    main(sys.argv[1], sys.argv[2])
