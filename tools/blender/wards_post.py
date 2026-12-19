"""Grade the HEMOWORKS ward cards / result splashes rendered by make_wards.py (system Python + numpy + Pillow).

  python tools/blender/wards_post.py <ids...|all> --raw DIR [--out DIR] [--preview]

Reads <DIR>/<id>.npy (linear HDR) and <id>_depth.npy, adds depth haze, smoke, sparkles and bloom, tone-maps,
grades and writes 1920x1080 opaque PNGs:
  wards    -> assets/branding/wards/<id>.png   (left third calmer and darker: the title is drawn there)
  victory  -> assets/branding/splash_victory.png, defeat -> splash_defeat.png   (calm centre: a result card sits on it)
--out writes every image into one folder instead (previews).
"""
import os, sys, math
import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
W, H = 1920, 1080
RNG = np.random.default_rng(7)


# ---------------------------------------------------------------- helpers
def hexf(h):
    h = h.lstrip('#')
    c = np.array([int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)], np.float32)
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)      # linear

def blur(a, r):
    """Gaussian blur (sigma r px) of a float image (H, W[, C]); big radii are blurred at a lower resolution."""
    if r < 0.3:
        return a
    if a.ndim == 3:
        return np.stack([blur(a[..., c], r) for c in range(a.shape[2])], -1)
    if r <= 6:
        return gaussian_filter(a, r, mode='reflect')
    f = r / 3.0
    h, w = a.shape
    sw, sh = max(4, int(w / f)), max(4, int(h / f))
    small = np.asarray(Image.fromarray(a.astype(np.float32)).resize((sw, sh), Image.BOX), np.float32)
    small = gaussian_filter(small, r * sw / w, mode='reflect')
    return np.asarray(Image.fromarray(small).resize((w, h), Image.BICUBIC), np.float32)

def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)

def lum(c):
    return c[..., 0] * 0.2126 + c[..., 1] * 0.7152 + c[..., 2] * 0.0722

def fbm(h, w, scale, octaves=5, seed=0, warp=0.0):
    """Smooth value-noise fBm in [0, 1] (bilinear-upsampled random grids)."""
    rng = np.random.default_rng(seed)
    acc = np.zeros((h, w), np.float32); amp = 1.0; tot = 0.0
    for o in range(octaves):
        gh = max(2, int(h / scale * 2 ** o) + 2); gw = max(2, int(w / scale * 2 ** o) + 2)
        g = rng.random((gh, gw)).astype(np.float32)
        im = Image.fromarray(g).resize((w, h), Image.BICUBIC)
        acc += np.asarray(im, np.float32) * amp
        tot += amp; amp *= 0.5
    acc /= tot
    return np.clip((acc - acc.mean()) / (acc.std() * 4 + 1e-6) + 0.5, 0, 1)

def to_srgb(c):
    c = np.clip(c, 0, 1)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - 0.055)

def tonemap(c, white=4.0, knee=0.75):
    """Linear below the knee (keeps the 'Standard' look of the sprites), soft shoulder above it."""
    out = c.copy()
    m = c > knee
    x = (c[m] - knee) / (white - knee)
    out[m] = knee + (1 - knee) * (1 - np.exp(-3.0 * x)) / (1 - np.exp(-3.0))
    return np.clip(out, 0, 1)

def saturate(c, s):
    l = lum(c)[..., None]
    return np.clip(l + (c - l) * s, 0, None)


# ---------------------------------------------------------------- effects
def haze(c, depth, col, density, start=0.0, power=1.0, top=None):
    """Depth fog (linear colour), optionally stronger toward the top of the frame (top=(amount, curve))."""
    d = np.clip(depth - start, 0, None)
    f = 1 - np.exp(-(d * density) ** power)
    if top is not None:
        yy = np.linspace(1, 0, c.shape[0], dtype=np.float32)[:, None]
        f = np.clip(f + top[0] * yy ** top[1], 0, 1)
    return c * (1 - f[..., None]) + hexf(col) * f[..., None]

def bloom(c, thresh=0.9, strength=0.5, radii=(0.004, 0.012, 0.035, 0.09), tint=None):
    l = lum(c)
    k = np.clip((l - thresh) / max(thresh, 1e-3), 0, None)[..., None]
    br = c * np.minimum(k, 6.0)
    w = c.shape[1]
    g = np.zeros_like(c)
    for i, r in enumerate(radii):
        g += blur(br, r * w) * (0.55 ** i)
    if tint is not None:
        g *= hexf(tint)[None, None, :] / max(hexf(tint).max(), 1e-3)
    return c + g * strength

def sparkles(c, mask_lum_thresh, n, size, seed, col='#ffffff', strength=2.0, region=None):
    """Four-point star glints on the brightest small highlights (sugar crystals, wet beads)."""
    h, w = c.shape[:2]
    l = lum(c)
    if region is not None:
        l = l * region
    sm = blur(l, 1.5)
    # local maxima on a coarse grid
    cell = max(8, int(size * 0.8))
    pts = []
    for y in range(0, h - cell, cell):
        for x in range(0, w - cell, cell):
            blk = sm[y:y + cell, x:x + cell]
            i = int(np.argmax(blk)); v = blk.flat[i]
            if v > mask_lum_thresh:
                pts.append((v, y + i // cell, x + i % cell))
    pts.sort(reverse=True)
    rng = np.random.default_rng(seed)
    pts = pts[:n * 3]
    if len(pts) > n:
        idx = rng.choice(len(pts), n, replace=False)
        pts = [pts[i] for i in idx]
    star = np.zeros((h, w), np.float32)
    for v, y, x in pts:
        s = size * rng.uniform(0.5, 1.2)
        r = int(s * 1.6)
        y0, y1, x0, x1 = max(0, y - r), min(h, y + r + 1), max(0, x - r), min(w, x + r + 1)
        yy, xx = np.mgrid[y0:y1, x0:x1].astype(np.float32)
        dy, dx = yy - y, xx - x
        rot = rng.uniform(-0.25, 0.25)
        ca, sa = math.cos(rot), math.sin(rot)
        u, vv = dx * ca - dy * sa, dx * sa + dy * ca
        arm = np.exp(-(np.abs(u) / (s * 0.06))) * np.exp(-(vv / s) ** 2 * 3) + \
              np.exp(-(np.abs(vv) / (s * 0.06))) * np.exp(-(u / s) ** 2 * 3)
        core = np.exp(-(dx * dx + dy * dy) / (s * 0.12) ** 2)
        star[y0:y1, x0:x1] += (arm * 0.6 + core) * rng.uniform(0.6, 1.0)
    return c + star[..., None] * hexf(col)[None, None, :] * strength

def smoke(c, col, alpha, scale, seed, region=None, warp=0.35, sharp=2.2):
    """Soft curling smoke wisps (domain-warped fBm ridges), alpha-blended in linear light."""
    h, w = c.shape[:2]
    wx = fbm(h, w, scale * 1.4, 4, seed + 1) - 0.5
    wy = fbm(h, w, scale * 1.4, 4, seed + 2) - 0.5
    base = fbm(h, w, scale, 5, seed)
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    sx = np.clip(xx + wx * warp * w * 0.25, 0, w - 1).astype(np.int32)
    sy = np.clip(yy + wy * warp * h * 0.25, 0, h - 1).astype(np.int32)
    b = base[sy, sx]
    ridge = 1 - np.abs(b - 0.5) * 2
    wisp = ridge ** (sharp * 3) * 0.7 + smoothstep(0.55, 0.85, b) * 0.5
    a = np.clip(wisp, 0, 1) * alpha
    if region is not None:
        a = a * region
    return c * (1 - a[..., None]) + hexf(col)[None, None, :] * a[..., None]

def left_calm(c, dark=0.7, width=0.5, plateau=0.2, desat=0.2, tint='#2a1236', tint_amt=0.3):
    """Ward cards: the left third (where the title is drawn) sinks into a soft plum shadow: flat across the title
    zone (0..plateau of the width), fading out by `width`. Also a little softer and less saturated."""
    h, w = c.shape[:2]
    x = np.linspace(0, 1, w, dtype=np.float32)[None, :]
    k = (1 - smoothstep(plateau, width, x)) * np.ones((h, 1), np.float32)
    sb = blur(c, w * 0.004)
    c = c * (1 - k[..., None] * 0.6) + sb * (k[..., None] * 0.6)
    c = c * (1 - k[..., None] * desat) + lum(c)[..., None] * (k[..., None] * desat)
    shade = c * (1 - dark) + hexf(tint)[None, None, :] * (dark * tint_amt)
    return c * (1 - k[..., None]) + shade * k[..., None]

def centre_calm(c, dark=0.3, rx=0.36, ry=0.42, soft_blur=0.006):
    """Splashes: a soft calm ellipse in the middle where the result card sits."""
    h, w = c.shape[:2]
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    d = np.sqrt(((xx / w - 0.5) / rx) ** 2 + ((yy / h - 0.5) / ry) ** 2)
    k = 1 - smoothstep(0.35, 1.0, d)
    sb = blur(c, w * soft_blur)
    c = c * (1 - k[..., None] * 0.75) + sb * (k[..., None] * 0.75)
    return c * (1 - dark * k)[..., None]

def vignette(c, amount=0.25, start=0.55):
    h, w = c.shape[:2]
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    d = np.sqrt(((xx - w / 2) / (w / 2)) ** 2 + ((yy - h / 2) / (h / 2)) ** 2) / math.sqrt(2)
    return c * (1 - amount * smoothstep(start, 1.0, d))[..., None]

def rays(c, amount, origin=(-0.1, -0.2), col='#ffe2b8'):
    """Soft warm light shafts falling from the top-left (radial streaks of a few noise bands)."""
    h, w = c.shape[:2]
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    ox, oy = origin[0] * w, origin[1] * h
    ang = np.arctan2(yy - oy, xx - ox)
    rng = np.random.default_rng(3)
    k = np.zeros_like(ang)
    for f, a in ((9, 0.5), (23, 0.3), (51, 0.2)):
        ph = rng.uniform(0, 6.28)
        k += a * (0.5 + 0.5 * np.sin(ang * f + ph))
    dist = np.hypot(xx - ox, yy - oy) / w
    fall = np.exp(-dist * 1.6) * smoothstep(0.0, 0.25, dist)
    a_ = (k ** 3) * fall * amount
    return c + hexf(col)[None, None, :] * a_[..., None]

def contrast_curve(srgb_img, amount):
    s = srgb_img * srgb_img * (3 - 2 * srgb_img)
    return srgb_img + (s - srgb_img) * amount

def split_tone(c, shadows='#4a2a6a', highlights='#ffd8c0', amount=0.08):
    l = np.clip(lum(c), 0, 1)[..., None]
    sh = hexf(shadows)[None, None, :]; hi = hexf(highlights)[None, None, :]
    return c * (1 - amount) + amount * (sh * (1 - l) * 2.0 * c + hi * l * c * 1.2)


# ---------------------------------------------------------------- per image
def grade(name, c, d):
    p = PARAMS.get(name, {})
    c = c * p.get('gain', 1.0)
    for hz in p.get('haze', []):
        c = haze(c, d, **hz)
    for sm in p.get('smoke', []):
        sm = dict(sm)
        reg = sm.pop('region', None)
        if callable(reg):
            reg = reg(c.shape[0], c.shape[1])
        sm['scale'] = sm['scale'] * c.shape[1] / 1920.0
        c = smoke(c, region=reg, **sm)
    k = c.shape[1] / 1920.0
    for sp in p.get('sparkles', []):
        sp = dict(sp)
        if callable(sp.get('region')):
            sp['region'] = sp['region'](c.shape[0], c.shape[1])
        sp['size'] = sp['size'] * k
        c = sparkles(c, **sp)
    if p.get('rays'):
        c = rays(c, p['rays'])
    c = bloom(c, **p.get('bloom', {}))
    if p.get('kind', 'ward') == 'ward':
        c = left_calm(c, **p.get('calm', {}))
    else:
        c = centre_calm(c, **p.get('calm', {}))
    c = vignette(c, **p.get('vignette', {}))
    c = saturate(c, p.get('sat', 1.0))
    if 'tone' in p:
        c = split_tone(c, **p['tone'])
    c = tonemap(c * p.get('exposure', 1.0), **p.get('tonemap', {}))
    out = to_srgb(c)
    if p.get('contrast'):
        out = contrast_curve(np.clip(out, 0, 1), p['contrast'])
    out = out + (RNG.random(out.shape).astype(np.float32) - 0.5) / 255.0 * 1.5     # dither (no banding)
    return np.clip(out * 255 + 0.5, 0, 255).astype(np.uint8)


def calm_band(y0, y1):
    def f(h, w):
        yy = np.linspace(0, 1, h, dtype=np.float32)[:, None]
        xx = np.linspace(0, 1, w, dtype=np.float32)[None, :]
        return smoothstep(y0, y1, 1 - yy) * smoothstep(0.25, 0.6, xx)
    return f


def right_region(x0=0.3, x1=0.55, y0=0.0, y1=1.0):
    def f(h, w):
        xx = np.linspace(0, 1, w, dtype=np.float32)[None, :]
        yy = np.linspace(0, 1, h, dtype=np.float32)[:, None]
        return smoothstep(x0, x1, xx) * smoothstep(y0 - 0.01, y0 + 0.2, yy) * (1 - smoothstep(y1 - 0.2, y1 + 0.01, yy))
    return f

def edge_region(rx=0.3, ry=0.36):
    def f(h, w):
        yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
        d = np.sqrt(((xx / w - 0.5) / rx) ** 2 + ((yy / h - 0.5) / ry) ** 2)
        return smoothstep(0.8, 1.4, d)
    return f


PARAMS = {
    'airlock': dict(kind='ward', bloom=dict(thresh=0.85, strength=0.45),
                    haze=[dict(col='#f4dbe6', density=1.6, start=0.17)], contrast=0.25, sat=1.06,
                    calm=dict(dark=0.62), tone=dict(shadows='#5a3070', highlights='#ffe0d0', amount=0.06)),
    'lymph_lagoon': dict(kind='ward', bloom=dict(thresh=0.85, strength=0.45),
                         haze=[dict(col='#dcf2ee', density=1.1, start=0.17)], contrast=0.25, sat=1.08,
                         calm=dict(dark=0.62), tone=dict(shadows='#3a3a70', highlights='#f0fff8', amount=0.05)),
    'chem_works': dict(kind='ward', bloom=dict(thresh=0.85, strength=0.5),
                       haze=[dict(col='#e6ecb8', density=1.0, start=0.16, top=(0.05, 2.0))], contrast=0.25, sat=1.05,
                       smoke=[dict(col='#d6f29a', alpha=0.25, scale=260, seed=3, region=right_region(0.4, 0.6, 0.0, 0.55)),
                              dict(col='#b8e070', alpha=0.12, scale=170, seed=8, region=right_region(0.4, 0.6, 0.0, 0.5))],
                       calm=dict(dark=0.62), tone=dict(shadows='#3a3050', highlights='#fff0c0', amount=0.06)),
    'thin_air': dict(kind='ward', bloom=dict(thresh=0.9, strength=0.35), sat=0.95, contrast=0.25,
                     haze=[dict(col='#d6d0dc', density=1.0, start=0.16, top=(0.04, 2.0))],
                     smoke=[dict(col='#ece6f0', alpha=0.25, scale=300, seed=5, region=right_region(0.3, 0.55, 0.0, 0.6)),
                            dict(col='#6a6270', alpha=0.25, scale=200, seed=12, region=right_region(0.3, 0.55, 0.0, 0.6))],
                     calm=dict(dark=0.62), tone=dict(shadows='#3a3248', highlights='#f4f0ff', amount=0.06)),
    'phage_nest': dict(kind='ward', bloom=dict(thresh=0.9, strength=0.45),
                       haze=[dict(col='#ffdcec', density=1.1, start=0.16)], contrast=0.25, sat=1.05,
                       sparkles=[dict(mask_lum_thresh=1.05, n=34, size=24, seed=4, col='#ffffff', strength=2.0,
                                      region=right_region(0.38, 0.5))],
                       calm=dict(dark=0.62), tone=dict(shadows='#6a2a5a', highlights='#fff0f6', amount=0.05)),
    'drill_core': dict(kind='ward', bloom=dict(thresh=0.88, strength=0.45),
                       haze=[dict(col='#f6d8de', density=1.5, start=0.15)], contrast=0.25, sat=1.06,
                       calm=dict(dark=0.62), tone=dict(shadows='#5a2a48', highlights='#fff0e0', amount=0.06)),
    'ark_heart': dict(kind='ward', bloom=dict(thresh=0.75, strength=0.65, radii=(0.004, 0.014, 0.04, 0.1)),
                      haze=[dict(col='#1a0e2c', density=2.4, start=0.22, top=(0.12, 2.0))], contrast=0.2,
                      smoke=[dict(col='#3a2260', alpha=0.45, scale=320, seed=21, region=right_region(0.2, 0.5, 0.0, 0.55))],
                      calm=dict(dark=0.62), exposure=1.05,
                      tone=dict(shadows='#2a1050', highlights='#ffd8e0', amount=0.08)),
    'allergy': dict(kind='ward', bloom=dict(thresh=0.85, strength=0.5), contrast=0.25, sat=1.06,
                    haze=[dict(col='#fff0d0', density=1.1, start=0.17)],
                    smoke=[dict(col='#fff2b0', alpha=0.18, scale=300, seed=31, region=right_region(0.45, 0.7, 0.0, 0.45))],
                    calm=dict(dark=0.62), tone=dict(shadows='#5a3050', highlights='#fff0c8', amount=0.06)),
    'thrombosis': dict(kind='ward', bloom=dict(thresh=0.85, strength=0.45), contrast=0.25, sat=1.06,
                       haze=[dict(col='#f8dce4', density=1.5, start=0.16)],
                       calm=dict(dark=0.62), tone=dict(shadows='#5a2040', highlights='#fff0f0', amount=0.06)),
    'tumor': dict(kind='ward', bloom=dict(thresh=0.85, strength=0.5), contrast=0.25, sat=1.06,
                  haze=[dict(col='#f2d8ec', density=1.6, start=0.16)],
                  calm=dict(dark=0.62), tone=dict(shadows='#4a2058', highlights='#ffe8f4', amount=0.07)),
    'autoimmune': dict(kind='ward', bloom=dict(thresh=1.0, strength=0.4), contrast=0.25, sat=1.08, exposure=0.95,
                       haze=[dict(col='#f2e4ec', density=1.1, start=0.17)],
                       calm=dict(dark=0.62), tone=dict(shadows='#2a3a50', highlights='#f0fff8', amount=0.06)),
    'victory': dict(kind='splash', bloom=dict(thresh=0.85, strength=0.55, tint='#ffd8b0'), exposure=0.92,
                    haze=[dict(col='#ffe4d4', density=1.3, start=0.17)], contrast=0.25, sat=1.1, rays=0.35,
                    sparkles=[dict(mask_lum_thresh=1.0, n=22, size=18, seed=9, col='#fff0d0', strength=1.4,
                                   region=edge_region())],
                    calm=dict(dark=0.08, rx=0.34, ry=0.4), tone=dict(shadows='#6a3a50', highlights='#ffe8c8', amount=0.08)),
    'defeat': dict(kind='splash', bloom=dict(thresh=0.8, strength=0.5),
                   haze=[dict(col='#30243e', density=1.8, start=0.17)], sat=0.92, contrast=0.2,
                   calm=dict(dark=0.3, rx=0.34, ry=0.4), tone=dict(shadows='#1e1030', highlights='#d8d0f0', amount=0.08)),
}


def out_path(name, out_dir):
    if out_dir:
        return os.path.join(out_dir, name + '.png')
    if name in ('victory', 'defeat'):
        return os.path.join(ROOT, 'assets', 'branding', 'splash_%s.png' % name)
    return os.path.join(ROOT, 'assets', 'branding', 'wards', name + '.png')


def main():
    argv = sys.argv[1:]
    raw = None; out_dir = None; ids = []
    i = 0
    while i < len(argv):
        if argv[i] == '--raw': raw = argv[i + 1]; i += 2
        elif argv[i] == '--out': out_dir = argv[i + 1]; i += 2
        else: ids.append(argv[i]); i += 1
    if not ids or 'all' in ids:
        ids = [k for k in ('airlock', 'lymph_lagoon', 'chem_works', 'thin_air', 'phage_nest', 'drill_core', 'ark_heart',
                           'victory', 'defeat', 'allergy', 'thrombosis', 'tumor', 'autoimmune')
               if os.path.exists(os.path.join(raw, k + '.npy'))]
    for n in ids:
        c = np.load(os.path.join(raw, n + '.npy')).astype(np.float32)
        dp = os.path.join(raw, n + '_depth.npy')
        d = np.load(dp).astype(np.float32)[..., 0] if os.path.exists(dp) else np.ones(c.shape[:2], np.float32)
        img = Image.fromarray(grade(n, c, d), 'RGB')
        if img.size != (W, H) and not out_dir:
            img = img.resize((W, H), Image.LANCZOS)
        p = out_path(n, out_dir)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        img.save(p, optimize=True)
        print(p, img.size)


if __name__ == '__main__':
    main()
