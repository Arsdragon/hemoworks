"""Post-process branding renders (system Python + Pillow + numpy).

  python tools/blender/branding_post.py keyart <raw_dir>      # keyart_raw.png, keyart_wide_raw.png -> assets/branding/keyart*.png (bloom + grade)
  python tools/blender/branding_post.py icon <heart_png_512>  # -> assets/branding/icon.png
"""
import os, sys, math
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
OUT = os.path.join(ROOT, 'assets', 'branding')


def bloom(im):
    a = np.asarray(im.convert('RGB')).astype(np.float32) / 255.0
    lum = a.max(axis=2)
    mask = np.clip((lum - 0.97) / 0.03, 0, 1)[..., None]
    bright = Image.fromarray((a * mask * 255).astype(np.uint8))
    w = im.size[0]
    glow = np.zeros_like(a)
    for r, k in ((w / 300, 0.35), (w / 100, 0.3), (w / 40, 0.25)):
        glow += np.asarray(bright.filter(ImageFilter.GaussianBlur(r))).astype(np.float32) / 255.0 * k
    gain = float(np.clip(0.55 / max(a.mean(), 1e-3), 0.85, 1.5))
    a = np.clip(a * gain, 0, 1) ** 1.15
    out = 1 - (1 - a) * (1 - np.clip(glow, 0, 1))      # screen
    # soft vignette + gentle warm grade
    h, ww = a.shape[:2]
    yy, xx = np.mgrid[0:h, 0:ww]
    d = np.sqrt(((xx - ww / 2) / (ww / 2)) ** 2 + ((yy - h / 2) / (h / 2)) ** 2)
    out *= (1 - 0.18 * np.clip(d - 0.6, 0, 1))[..., None]
    return Image.fromarray((np.clip(out, 0, 1) * 255).astype(np.uint8))


def keyart(raw):
    os.makedirs(OUT, exist_ok=True)
    for src, dst in (('keyart_raw.png', 'keyart.png'), ('keyart_wide_raw.png', 'keyart_wide.png')):
        bloom(Image.open(os.path.join(raw, src))).save(os.path.join(OUT, dst))
        print(dst)


def icon(heart):
    S = 512
    tile = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    # radial gradient plum tile
    yy, xx = np.mgrid[0:S, 0:S]
    d = np.sqrt((xx - S / 2) ** 2 + (yy - S / 2) ** 2) / (S / 2)
    base = np.array([27, 21, 48], np.float32); hi = np.array([52, 36, 84], np.float32)
    col = base + (hi - base) * np.clip(1 - d, 0, 1)[..., None] ** 1.5
    bg = Image.fromarray(np.dstack([col, np.full((S, S), 255)]).astype(np.uint8), 'RGBA')
    mask = Image.new('L', (S * 4, S * 4), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, S * 4 - 1, S * 4 - 1), radius=110 * 4, fill=255)
    mask = mask.resize((S, S), Image.LANCZOS)
    tile.paste(bg, (0, 0), mask)
    # ECG line with glow
    pts = [(0.06, .86), (0.30, .86), (0.36, .81), (0.42, .86), (0.50, .86), (0.54, .94), (0.60, .70), (0.66, .90), (0.70, .86), (0.94, .86)]
    pts = [(x * S, y * S) for x, y in pts]
    glow = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(glow).line(pts, fill=(94, 230, 208, 255), width=16, joint='curve')
    g2 = glow.filter(ImageFilter.GaussianBlur(10))
    line = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(line).line(pts, fill=(150, 255, 238, 255), width=7, joint='curve')
    layer = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    layer.alpha_composite(g2); layer.alpha_composite(glow.point(lambda v: int(v * 0.55)) if False else line)
    tile.alpha_composite(layer)
    h = Image.open(heart).convert('RGBA')
    hs = int(S * 0.76)
    h = h.resize((hs, hs), Image.LANCZOS)
    # soft shadow
    sh = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    a = h.split()[3].point(lambda v: int(v * 0.5))
    sh.paste((10, 5, 20, 255), ((S - hs) // 2 + 6, (S - hs) // 2 + 12 - 30), a)
    sh = sh.filter(ImageFilter.GaussianBlur(8))
    tile.alpha_composite(sh)
    tile.alpha_composite(h, ((S - hs) // 2, (S - hs) // 2 - 30))
    out = Image.new('RGBA', (S, S), (0, 0, 0, 0)); out.paste(tile, (0, 0), mask)
    os.makedirs(OUT, exist_ok=True)
    out.save(os.path.join(OUT, 'icon.png')); print('icon.png')


if __name__ == '__main__':
    if sys.argv[1] == 'keyart': keyart(sys.argv[2])
    elif sys.argv[1] == 'icon': icon(sys.argv[2])
