"""Grade the HEMOWORKS main-menu paintings rendered by make_menu.py (system Python + numpy + Pillow + scipy).

  python tools/blender/menu_post.py <ids...|all> --raw DIR [--out DIR]     # -> assets/branding/menu/menu_0N.png

Same grading tools as the ward cards (wards_post.py) plus the menu's calm zones: the left of the frame sinks into a
soft plum shadow (under the menu's own fade and the white button text), and the top / bottom bands are quieter.
"""
import os, sys, importlib.util
import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location('wp', os.path.join(HERE, 'wards_post.py'))
wp = importlib.util.module_from_spec(_spec); _spec.loader.exec_module(wp)
ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))
W, H = 1920, 1080
RNG = np.random.default_rng(11)


def menu_calm(c, dark=0.55, x0=0.16, x1=0.44, tint='#1c0e28', tint_amt=0.35, top=0.13, bottom=0.16, band=0.3):
    """Left: plum shadow, flat up to x0 (mostly under the menu's crop and fade), gone by x1. Top/bottom: softer bands."""
    h, w = c.shape[:2]
    x = np.linspace(0, 1, w, dtype=np.float32)[None, :]
    y = np.linspace(0, 1, h, dtype=np.float32)[:, None]
    k = (1 - wp.smoothstep(x0, x1, x)) * np.ones((h, 1), np.float32)
    shade = c * (1 - dark) + wp.hexf(tint)[None, None, :] * (dark * tint_amt)
    c = c * (1 - k[..., None]) + shade * k[..., None]
    kb = (1 - wp.smoothstep(0.0, top, y)) + wp.smoothstep(1 - bottom, 1.0, y)
    kb = np.clip(kb, 0, 1) * np.ones((1, w), np.float32)
    return c * (1 - band * kb[..., None])


def grade(name, c, d):
    p = PARAMS.get(name, {})
    c = c * p.get('gain', 1.0)
    for hz in p.get('haze', []):
        c = wp.haze(c, d, **hz)
    for sm in p.get('smoke', []):
        sm = dict(sm)
        reg = sm.pop('region', None)
        if callable(reg):
            reg = reg(c.shape[0], c.shape[1])
        sm['scale'] = sm['scale'] * c.shape[1] / 1920.0
        c = wp.smoke(c, region=reg, **sm)
    k = c.shape[1] / 1920.0
    for sp in p.get('sparkles', []):
        sp = dict(sp)
        if callable(sp.get('region')):
            sp['region'] = sp['region'](c.shape[0], c.shape[1])
        sp['size'] = sp['size'] * k
        c = wp.sparkles(c, **sp)
    if p.get('rays'):
        c = wp.rays(c, p['rays'], **p.get('rays_kw', {}))
    c = wp.bloom(c, **p.get('bloom', {}))
    c = menu_calm(c, **p.get('calm', {}))
    c = wp.vignette(c, **p.get('vignette', {}))
    c = wp.saturate(c, p.get('sat', 1.0))
    if 'tone' in p:
        c = wp.split_tone(c, **p['tone'])
    c = wp.tonemap(c * p.get('exposure', 1.0), **p.get('tonemap', {}))
    out = wp.to_srgb(c)
    if p.get('contrast'):
        out = wp.contrast_curve(np.clip(out, 0, 1), p['contrast'])
    out = out + (RNG.random(out.shape).astype(np.float32) - 0.5) / 255.0 * 1.5
    return np.clip(out * 255 + 0.5, 0, 255).astype(np.uint8)


PARAMS = {
    'menu_01': dict(bloom=dict(thresh=0.75, strength=0.75, radii=(0.004, 0.014, 0.04, 0.1)), contrast=0.15, sat=1.05,
                    calm=dict(dark=0.5), tone=dict(shadows='#1e0e34', highlights='#ffe0d0', amount=0.06)),
    'menu_02': dict(bloom=dict(thresh=0.85, strength=0.55, tint='#ffd8c0'), contrast=0.22, sat=1.06,
                    haze=[dict(col='#d8a09c', density=1.7, start=0.3)], rays=0.12,
                    calm=dict(dark=0.72), tone=dict(shadows='#4a2040', highlights='#ffe8d0', amount=0.07)),
    'menu_03': dict(bloom=dict(thresh=0.88, strength=0.45), contrast=0.22, sat=1.05,
                    haze=[dict(col='#efe0ee', density=1.5, start=0.17)],
                    calm=dict(dark=0.58), tone=dict(shadows='#3a2a50', highlights='#fff0e8', amount=0.06)),
    'menu_04': dict(bloom=dict(thresh=0.7, strength=0.7, radii=(0.004, 0.014, 0.04, 0.1)), contrast=0.18, sat=1.06,
                    haze=[dict(col='#0e1a34', density=2.0, start=0.16)], rays=0.16,
                    rays_kw=dict(origin=(0.55, -0.3), col='#a8e8ff'),
                    calm=dict(dark=0.5), tone=dict(shadows='#081430', highlights='#e0fff8', amount=0.07)),
    'menu_05': dict(bloom=dict(thresh=0.85, strength=0.55, tint='#ffd8c0'), contrast=0.2, sat=1.05,
                    haze=[dict(col='#ffb8a8', density=1.2, start=0.1)], rays=0.34,
                    rays_kw=dict(origin=(0.85, -0.25), col='#ffe2c0'),
                    calm=dict(dark=0.72), tone=dict(shadows='#4a1830', highlights='#ffe8d8', amount=0.07)),
    'menu_06': dict(bloom=dict(thresh=0.75, strength=0.7, radii=(0.004, 0.014, 0.04, 0.1)), contrast=0.18, sat=1.05,
                    haze=[dict(col='#1c1032', density=4.2, start=0.22)],
                    calm=dict(dark=0.5), tone=dict(shadows='#1e1034', highlights='#ffe8f4', amount=0.07)),
}


def main():
    argv = sys.argv[1:]
    raw = None; out_dir = None; ids = []
    i = 0
    while i < len(argv):
        if argv[i] == '--raw': raw = argv[i + 1]; i += 2
        elif argv[i] == '--out': out_dir = argv[i + 1]; i += 2
        else: ids.append(argv[i]); i += 1
    if not ids or 'all' in ids:
        ids = [k for k in sorted(PARAMS) if os.path.exists(os.path.join(raw, k + '.npy'))]
    dest = out_dir or os.path.join(ROOT, 'assets', 'branding', 'menu')
    os.makedirs(dest, exist_ok=True)
    for n in ids:
        c = np.load(os.path.join(raw, n + '.npy')).astype(np.float32)
        dp = os.path.join(raw, n + '_depth.npy')
        d = np.load(dp).astype(np.float32)[..., 0] if os.path.exists(dp) else np.ones(c.shape[:2], np.float32)
        img = Image.fromarray(grade(n, c, d))
        if img.size != (W, H) and not out_dir:
            img = img.resize((W, H), Image.LANCZOS)
        p = os.path.join(dest, n + '.png')
        img.save(p, optimize=True)
        print(p, img.size)


if __name__ == '__main__':
    main()
