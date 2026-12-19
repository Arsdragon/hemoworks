"""HEMOWORKS seamless map textures (system Python + numpy + Pillow).

  python tools/make_textures.py [names...|all] [--out DIR] [--check DIR]

Writes 512x512 tiles to assets/textures/, designed for 1 tile = 16 x 16 map cells (32 px cells -> one texel per
screen pixel at zoom 1; in map.gdshader: uv = g / 16.0, g in cells):
  tissue_detail.png  greyscale (L) micro-detail of living tissue; 0.5 = no change -> overlay blend
  nutrient.png       RGBA glossy amber granules          -> alpha blend (straight alpha)
  mould.png          RGBA violet crystalline creep       -> alpha blend
  soot.png           RGBA dark soot specks and smudges   -> alpha blend
  sugar.png          RGBA white sugar crystals           -> alpha blend
  plaque.png         RGBA creamy-yellow fat lumps        -> alpha blend
Every field is built on a torus (FFT noise, wrapped Voronoi, wrapped stamps), so the tiles repeat exactly.
Objects are lit like the sprites: one warm key light from the top-left, a glossy coat and a soft rim glow.
Transparent texels carry the colour of their neighbours (no dark fringes under filtering / mipmaps).
--check DIR also writes 2x2 tilings over tissue-coloured backdrops for inspection.
All sizes below are in output texels; the work is done at SS x resolution and box-filtered down.
"""
import os, sys, math
import numpy as np
from PIL import Image

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
OUT = os.path.join(ROOT, 'assets', 'textures')
N = 512           # output tile
SS = 2            # supersampling
M = N * SS        # working resolution
LIGHT = np.array([-0.55, -0.68, 0.85]); LIGHT = LIGHT / np.linalg.norm(LIGHT)   # image space: x right, y down, z up
HALF = LIGHT + np.array([0, 0, 1.0]); HALF = HALF / np.linalg.norm(HALF)


# ================================================================ colour
def lin(h):
    h = h.lstrip('#')
    c = np.array([int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)], np.float32)
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)

def srgb(c):
    c = np.clip(c, 0, 1)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * np.power(c, 1 / 2.4) - 0.055)

def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)

def mix(a, b, t):
    t = np.asarray(t, np.float32)
    if t.ndim == 2:
        t = t[..., None]
    return a * (1 - t) + b * t


# ================================================================ periodic fields (sizes in output texels)
_K = {}
def _k(size):
    if size not in _K:
        f = np.fft.fftfreq(size).astype(np.float32)
        _K[size] = np.sqrt(f[None, :] ** 2 + f[:, None] ** 2)
    return _K[size]

def pblur(a, sigma, work=True):
    """Gaussian blur on the torus. sigma in output texels (work=True: the array is at working resolution)."""
    if sigma <= 0:
        return a
    if a.ndim == 3:
        return np.stack([pblur(a[..., c], sigma, work) for c in range(a.shape[2])], -1)
    s = sigma * (SS if work else 1)
    g = np.exp(-2 * (math.pi * s) ** 2 * _k(a.shape[0]) ** 2)
    return np.real(np.fft.ifft2(np.fft.fft2(a) * g)).astype(np.float32)

def pnoise(scale, seed):
    """Smooth periodic noise with features ~scale texels: mean 0.5, std ~0.17."""
    rng = np.random.default_rng(seed)
    w = rng.standard_normal((M, M)).astype(np.float32)
    f = np.real(np.fft.ifft2(np.fft.fft2(w) * np.exp(-((_k(M) * scale * SS * 1.2) ** 2)))).astype(np.float32)
    f = (f - f.mean()) / (f.std() + 1e-9)
    return np.clip(0.5 + f * 0.17, 0, 1)

def pfbm(scale, octaves, seed, gain=0.5):
    acc = np.zeros((M, M), np.float32); amp = 1.0; tot = 0.0
    for o in range(octaves):
        acc += (pnoise(scale / 2 ** o, seed + 17 * o) - 0.5) * amp
        tot += amp; amp *= gain
    acc /= tot
    return np.clip(0.5 + (acc - acc.mean()) / (acc.std() + 1e-9) * 0.17, 0, 1)

def warpfield(scale, amp, seed):
    """A periodic displacement field (texels) for domain warping."""
    return ((pnoise(scale, seed) - 0.5) * 2 * amp, (pnoise(scale, seed + 1) - 0.5) * 2 * amp)

def pvoronoi(G, seed, jitter=0.85, warp=None):
    """Voronoi on the torus with G x G jittered sites. Distances in texels.
    Returns f1, edge (distance to the cell border), cell id."""
    rng = np.random.default_rng(seed)
    cs = M / G
    jit = (0.5 + (rng.random((G, G, 2)) - 0.5) * jitter).astype(np.float32)
    yy, xx = np.mgrid[0:M, 0:M].astype(np.float32)
    if warp is not None:
        xx = xx + warp[0] * SS; yy = yy + warp[1] * SS
    cx = np.floor(xx / cs).astype(np.int64); cy = np.floor(yy / cs).astype(np.int64)
    d1 = np.full((M, M), 1e9, np.float32); d2 = np.full((M, M), 1e9, np.float32)
    bid = np.zeros((M, M), np.int64)
    a = [np.zeros((M, M), np.float32), np.zeros((M, M), np.float32)]
    b = [np.zeros((M, M), np.float32), np.zeros((M, M), np.float32)]
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            ix = cx + dx; iy = cy + dy
            px = (ix + jit[iy % G, ix % G, 0]) * cs; py = (iy + jit[iy % G, ix % G, 1]) * cs
            d = np.hypot(xx - px, yy - py)
            m1 = d < d1
            m2 = (~m1) & (d < d2)
            d2 = np.where(m1, d1, np.where(m2, d, d2))
            b[0] = np.where(m1, a[0], np.where(m2, px, b[0])); b[1] = np.where(m1, a[1], np.where(m2, py, b[1]))
            d1 = np.where(m1, d, d1)
            a[0] = np.where(m1, px, a[0]); a[1] = np.where(m1, py, a[1])
            bid = np.where(m1, (iy % G) * G + (ix % G), bid)
    mx, my = (a[0] + b[0]) / 2, (a[1] + b[1]) / 2
    nx, ny = b[0] - a[0], b[1] - a[1]
    nl = np.hypot(nx, ny) + 1e-6
    edge = np.abs((xx - mx) * nx / nl + (yy - my) * ny / nl)
    return d1 / SS, edge / SS, bid


def torus_points(rng, n, dmin, tries=40000, accept=None, existing=()):
    """Dart throwing on the torus (texels)."""
    pts = [np.asarray(p, np.float64) for p in existing]
    out = []
    for _ in range(tries):
        if len(out) >= n:
            break
        p = rng.random(2) * N
        if accept is not None and not accept(p):
            continue
        ok = True
        for q in pts:
            d = np.abs(p - q); d = np.minimum(d, N - d)
            if d[0] * d[0] + d[1] * d[1] < dmin * dmin:
                ok = False; break
        if ok:
            pts.append(p); out.append(p)
    return out

def at(field, p):
    return field[int(p[1] * SS) % M, int(p[0] * SS) % M]


class Canvas:
    """Height field of opaque objects on the torus + per-pixel object id and an auxiliary value."""
    def __init__(self):
        self.h = np.zeros((M, M), np.float32)
        self.id = np.full((M, M), -1, np.int32)
        self.aux = np.zeros((M, M), np.float32)
        self.n = 0

    def stamp(self, cx, cy, r, fn, oid=None):
        """fn(dx, dy) -> height (<=0 outside) [or (height, aux)] in texels around (cx, cy), radius r texels."""
        R = int(math.ceil(r * SS)) + 3
        X, Y = cx * SS, cy * SS
        x0, y0 = int(math.floor(X)) - R, int(math.floor(Y)) - R
        ys = np.arange(y0, y0 + 2 * R + 1); xs = np.arange(x0, x0 + 2 * R + 1)
        dy = ((ys + 0.5 - Y) / SS)[:, None].astype(np.float32); dx = ((xs + 0.5 - X) / SS)[None, :].astype(np.float32)
        res = fn(dx, dy)
        hh, aux = (res if isinstance(res, tuple) else (res, None))
        iy = (ys % M)[:, None]; ix = (xs % M)[None, :]
        cur = self.h[iy, ix]
        win = hh > cur
        if oid is None:
            oid = self.n; self.n += 1
        self.h[iy, ix] = np.where(win, hh, cur)
        self.id[iy, ix] = np.where(win, oid, self.id[iy, ix])
        if aux is not None:
            self.aux[iy, ix] = np.where(win, aux, self.aux[iy, ix])
        return oid


# ================================================================ shading
def normals(h):
    """Normals of a height field given in texels."""
    gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 0.5 * SS
    gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 0.5 * SS
    n = np.stack([-gx, -gy, np.ones_like(h)], -1)
    return n / np.linalg.norm(n, axis=-1, keepdims=True)

def light_terms(n, shin=60.0, wrap=0.35):
    ndl = n @ LIGHT
    diff = np.clip((ndl + wrap) / (1 + wrap), 0, 1)
    spec = np.clip(n @ HALF, 0, 1) ** shin
    fres = (1 - np.clip(n[..., 2], 0, 1)) ** 2.2
    return diff, spec, fres, ndl

def cavity(h, sigma=3.0, k=0.1):
    return np.clip(1 - np.clip(pblur(h, sigma) - h, 0, None) * k, 0, 1)

def drop_shadow(mask, dx=2.5, dy=3.5, sigma=3.0):
    s = np.roll(np.roll(mask, int(round(dy * SS)), 0), int(round(dx * SS)), 1)
    return np.clip(pblur(s, sigma), 0, 1)

def layer(*parts):
    """Composite (rgb, alpha) layers bottom -> top (straight alpha, 'over')."""
    rgb = np.zeros((M, M, 3), np.float32); a = np.zeros((M, M), np.float32)
    for c, al in parts:
        c = np.broadcast_to(c, (M, M, 3))
        na = al + a * (1 - al)
        rgb = (c * al[..., None] + rgb * (a * (1 - al))[..., None]) / np.maximum(na[..., None], 1e-6)
        a = na
    return rgb, a

def finish(rgb, alpha, name, out):
    """Box-downsample, bleed colour into transparent texels, save straight-alpha RGBA."""
    a = alpha.reshape(N, SS, N, SS).mean(axis=(1, 3))
    pm = (rgb * alpha[..., None]).reshape(N, SS, N, SS, 3).mean(axis=(1, 3))
    col = pm / np.maximum(a[..., None], 1e-4)
    ba = pblur(a, 3.0, work=False)
    bl = pblur(pm, 3.0, work=False) / np.maximum(ba[..., None], 1e-5)
    bl2 = pblur(pm, 24.0, work=False) / np.maximum(pblur(a, 24.0, work=False)[..., None], 1e-5)
    fill = np.where((ba > 0.01)[..., None], bl, bl2)
    col = np.where(a[..., None] > 0.03, col, fill)
    img = np.dstack([srgb(col), np.clip(a, 0, 1)])
    Image.fromarray((img * 255 + 0.5).clip(0, 255).astype(np.uint8)).save(os.path.join(out, name + '.png'),
                                                                         optimize=True)


# ================================================================ shapes (texels)
def dome(r, flat=0.8):
    def f(dx, dy):
        d2 = (dx * dx + dy * dy) / (r * r)
        return np.where(d2 < 1, r * flat * np.sqrt(np.clip(1 - d2, 0, 1)), -1.0)
    return f

def shard_ridge(L, w0, H, ang):
    """A leaning faceted shard seen from above: a ridge (two facets) from a rounded base to a sharp tip.
    aux = position along the shard (0 base .. 1 tip)."""
    ca, sa = math.cos(ang), math.sin(ang)
    def f(dx, dy):
        u = dx * ca + dy * sa
        v = -dx * sa + dy * ca
        uu = np.clip(u / L, 0, 1)
        taper = np.where(uu < 0.6, 1.0 - 0.12 * uu, np.clip((1 - uu) / 0.4, 0, 1) * 0.93)
        width = np.maximum(w0 * taper, 1e-3)
        rise = 0.55 + 0.45 * np.minimum(uu / 0.6, 1.0)
        hh = H * rise * taper * (1 - np.abs(v) / width)
        body = (u >= 0) & (u < L) & (np.abs(v) < width)
        rb = np.sqrt(u * u + v * v)
        base = (u < 0) & (rb < w0)
        hb = H * 0.55 * np.sqrt(np.clip(1 - (rb / w0) ** 2, 0, 1))
        return np.where(body, hh, np.where(base, hb, -1.0)), uu
    return f

def pyramid(R, H, sides, rot):
    nk = [(math.cos(rot + 2 * math.pi * (k + 0.5) / sides), math.sin(rot + 2 * math.pi * (k + 0.5) / sides))
          for k in range(sides)]
    c = math.cos(math.pi / sides)
    def f(dx, dy):
        d = np.max(np.stack([dx * a + dy * b for a, b in nk]), axis=0) / (R * c)
        return np.where(d < 1, H * (1 - d), -1.0), np.clip(1 - d, 0, 1)
    return f

def block(s, H, rot, bevel=0.25):
    """A sugar crystal seen from above: flat top facet, four sloped sides, at an angle."""
    ca, sa = math.cos(rot), math.sin(rot)
    top = s * (1 - bevel)
    def f(dx, dy):
        u = np.abs(dx * ca + dy * sa); v = np.abs(-dx * sa + dy * ca)
        d = np.maximum(u, v)
        return np.where(d < top, H, np.where(d < s, H * (0.2 + 0.8 * (s - d) / (s - top)), -1.0))
    return f


# ================================================================ textures
def tex_tissue_detail(out):
    """Plump cells in soft relief (lit from the top-left like everything else), thin membranes, faint nuclei,
    a sparse web of capillaries and soft mottling. 0.5 = neutral."""
    G = 26
    cs = N / G                                                                      # ~20 texel cells
    f1, edge, cid = pvoronoi(G, 11, 0.95, warp=warpfield(18, 4.5, 3))
    rnd = np.random.default_rng(5).random(G * G).astype(np.float32)[cid]
    hgt = np.sqrt(smoothstep(0.0, cs * 0.5, edge)) * (2.2 + 1.2 * rnd)              # each cell a soft cushion
    hgt += (pnoise(6, 44) - 0.5) * 1.2
    n = normals(hgt)
    lit = n @ LIGHT
    v = (lit - lit.mean()) * 0.42
    v += (rnd - 0.5) * 0.035
    v += np.exp(-(edge / 0.45) ** 2) * 0.035                                          # thin bright membrane
    v -= np.exp(-(f1 / (cs * 0.13)) ** 2) * (rnd > 0.35) * 0.03                       # faint nuclei
    # capillaries: a sparse web of thin wavy lines (borders of coarse, strongly warped cells)
    _, e2, _ = pvoronoi(4, 21, 0.9, warp=warpfield(48, 22, 7))
    _, e3, _ = pvoronoi(8, 33, 0.9, warp=warpfield(26, 11, 9))
    cap = np.exp(-(e2 / 0.7) ** 2) * 0.085 + np.exp(-(e2 / 2.2) ** 2) * 0.02
    cap += np.exp(-(e3 / 0.5) ** 2) * smoothstep(0.45, 0.6, pnoise(60, 12)) * 0.05
    v -= cap
    v += (pfbm(120, 3, 41) - 0.5) * 0.12                                            # soft mottling
    v += (pnoise(0.8, 42) - 0.5) * 0.04                                             # fine grain
    v -= v.mean()
    img = np.clip(0.5 + v, 0, 1).reshape(N, SS, N, SS).mean(axis=(1, 3))
    Image.fromarray((img * 255 + 0.5).astype(np.uint8)).save(os.path.join(out, 'tissue_detail.png'), optimize=True)


def tex_nutrient(out):
    rng = np.random.default_rng(101)
    cv = Canvas()
    tint = []
    centres = torus_points(rng, 19, 96)
    for (cx, cy) in centres:
        R = rng.uniform(16, 30)
        n = int(rng.integers(9, 18))
        for k in range(n):
            a = rng.uniform(0, 2 * math.pi); d = R * math.sqrt(rng.random()) * (0.25 if k == 0 else 1.0)
            r = rng.uniform(12, 16) if k == 0 else rng.uniform(5, 11.5) * (1.1 - 0.5 * d / R)
            cv.stamp(cx + d * math.cos(a), cy + d * math.sin(a), r, dome(r, rng.uniform(0.72, 0.92)))
            tint.append(rng.random())
    for (x, y) in torus_points(rng, 60, 26, existing=centres):
        r = rng.uniform(2.5, 5.5)
        cv.stamp(x, y, r, dome(r, 0.85)); tint.append(rng.random())
    tint = np.array(tint + [0.5], np.float32)
    h = cv.h; inside = h > 0
    m = smoothstep(0.0, 0.6, h)
    n = normals(np.maximum(h, 0))
    diff, spec, fres, ndl = light_terms(n, shin=110, wrap=0.45)
    t = tint[cv.id]
    base = mix(lin('#ec8e22'), lin('#f7ac3c'), t)
    deep = mix(lin('#8a3206'), lin('#a8480c'), t)
    thick = np.clip(h / 11.0, 0, 1)
    col = mix(deep, base, diff ** 0.9)
    col = col + lin('#ffd27a') * (thick ** 1.6 * 0.55)[..., None]                       # light glowing through amber
    col = col * cavity(np.maximum(h, 0), 2.5, 0.12)[..., None]
    col = col + lin('#ffe6a8') * (fres * 0.35)[..., None]
    col = col + lin('#fffaf0') * (spec * 1.8)[..., None]
    glow = np.clip(pblur(m, 9) * 1.5, 0, 1) * (1 - m)
    sh = drop_shadow(m, 2.0, 3.0, 2.2) * (1 - m)
    rgb, a = layer((lin('#ffb347'), glow * 0.28), (lin('#5a2208'), sh * 0.4), (col, m))
    finish(rgb, a, 'nutrient', out)


def tex_mould(out):
    rng = np.random.default_rng(202)
    s = pfbm(80, 5, 5) * 0.72 + pfbm(26, 4, 6) * 0.38
    stain = smoothstep(0.50, 0.58, s)
    dense = smoothstep(0.58, 0.70, s)
    front = stain * (1 - smoothstep(0.52, 0.62, s))                                    # the advancing edge
    _, ek, _ = pvoronoi(8, 77, 0.9, warp=warpfield(22, 9, 2))
    crack = np.exp(-(ek / 0.6) ** 2)
    _, ef, cid = pvoronoi(20, 78, 0.9)
    tile = np.random.default_rng(3).random(400).astype(np.float32)[cid]
    facet = smoothstep(0, 4, ef) * 0.4 + tile * 0.6
    cv = Canvas()
    tone = []
    centres = torus_points(rng, 19, 76, accept=lambda p: at(dense, p) > 0.45)
    for (cx, cy) in centres:
        lean = rng.uniform(0, 2 * math.pi)            # a clump grows leaning one way, with a few strays
        k = int(rng.integers(6, 11))
        for i in range(k):
            a = lean + rng.normal(0, 0.6) if rng.random() < 0.7 else rng.uniform(0, 2 * math.pi)
            side = rng.uniform(-7, 7)
            bx, by = cx - side * math.sin(lean), cy + side * math.cos(lean)
            L = rng.uniform(18, 42); w0 = rng.uniform(4.5, 8.0)
            cv.stamp(bx, by, L + w0, shard_ridge(L, w0, rng.uniform(9, 16), a)); tone.append(rng.random())
        for j in range(int(rng.integers(1, 3))):
            R = rng.uniform(6, 10)
            cv.stamp(cx + rng.uniform(-5, 5), cy + rng.uniform(-5, 5), R,
                     pyramid(R, R * 1.8, int(rng.integers(5, 7)), rng.uniform(0, 6))); tone.append(rng.random())
    for (x, y) in torus_points(rng, 60, 20, accept=lambda p: at(stain, p) > 0.4, existing=centres):
        L = rng.uniform(8, 16); w0 = rng.uniform(2.5, 4.0)
        cv.stamp(x, y, L + w0, shard_ridge(L, w0, rng.uniform(5, 8), rng.uniform(0, 2 * math.pi)))
        tone.append(rng.random())
    tone = np.array(tone + [0.5], np.float32)
    h = cv.h; inside = h > 0
    n = normals(np.maximum(h, 0))
    diff, spec, fres, ndl = light_terms(n, shin=160, wrap=0.05)
    t = tone[cv.id]
    dark = mix(lin('#2a1450'), lin('#341a60'), t)
    mid = mix(lin('#6440aa'), lin('#7048b8'), t)
    lit = mix(lin('#c4a8ff'), lin('#d8c4ff'), t)
    k = np.clip(ndl, -1, 1)
    col = np.where((k < 0.35)[..., None], mix(dark, mid, np.clip((k + 0.3) / 0.65, 0, 1)),
                   mix(mid, lit, np.clip((k - 0.35) / 0.5, 0, 1)))
    tip = cv.aux ** 2.2
    col = col + lin('#d4b8ff') * (tip * 0.75)[..., None]                               # glowing tips
    col = col + lin('#f6f0ff') * (spec * 2.4)[..., None] + lin('#c8a8ff') * (fres * 0.6)[..., None]
    m = smoothstep(0.0, 0.5, h)
    sh = drop_shadow(m, 2.0, 3.0, 2.0) * (1 - m)
    sc = mix(lin('#1c0c30'), lin('#3e2268'), facet)
    sc = sc + lin('#b48cff') * (crack * stain * 1.2)[..., None] + lin('#8a5ad8') * (front * 0.8)[..., None]
    sc = sc + lin('#6a40b0') * (np.exp(-(ek / 3.0) ** 2) * stain * 0.3)[..., None]
    halo = np.clip(pblur(front, 4) * 1.5, 0, 1) * (1 - stain)
    rgb, a = layer((lin('#9a6ae0'), halo * 0.35), (sc, stain * (0.78 + 0.17 * dense)), (lin('#0e0618'), sh * 0.5),
                   (col, m))
    finish(rgb, a, 'mould', out)


def tex_soot(out):
    rng = np.random.default_rng(303)
    wx, wy = warpfield(60, 30, 11)
    yy, xx = np.mgrid[0:M, 0:M].astype(np.float32)
    base = pfbm(80, 5, 13)
    b = base[((yy + wy * SS) % M).astype(np.int32), ((xx + wx * SS) % M).astype(np.int32)]
    grain = pnoise(0.8, 16)
    smudge = smoothstep(0.50, 0.78, b) * (0.30 + 0.18 * grain) + smoothstep(0.66, 0.9, b) * 0.12
    cv = Canvas()
    for (x, y) in torus_points(rng, 170, 14, accept=lambda p: rng.random() < 0.2 + 1.2 * at(b, p)):
        r0 = rng.uniform(1.2, 4.0)
        for k in range(int(rng.integers(3, 8))):
            a = rng.uniform(0, 2 * math.pi); d = rng.uniform(0, r0 * 1.3)
            r = r0 * rng.uniform(0.4, 0.85)
            cv.stamp(x + d * math.cos(a), y + d * math.sin(a), r, dome(r, 0.55))
    for (x, y) in torus_points(rng, 7, 120):                                          # a few glossy tar beads
        r = rng.uniform(4, 6.5)
        cv.stamp(x, y, r, dome(r, 0.7))
    dust = (np.random.default_rng(9).random((M, M)) > 0.9965).astype(np.float32)
    dust = np.clip(pblur(dust, 0.5) * 8, 0, 1) * (0.25 + 0.75 * b)
    h = cv.h
    m = smoothstep(0.0, 0.4, h)
    n = normals(np.maximum(h, 0))
    diff, spec, fres, ndl = light_terms(n, shin=50)
    col = mix(lin('#141012'), lin('#3a3236'), diff) + lin('#b0a8b8') * (spec * 0.5)[..., None]
    sm_col = mix(lin('#2a2226'), lin('#4a4046'), pnoise(3, 15))
    rgb, a = layer((sm_col, np.clip(smudge, 0, 0.55)), (lin('#1e181c'), dust * 0.55), (col, m * 0.96))
    finish(rgb, a, 'soot', out)


def tex_sugar(out):
    rng = np.random.default_rng(404)
    cv = Canvas()
    tint = []
    centres = torus_points(rng, 19, 92)
    for (cx, cy) in centres:
        R = rng.uniform(12, 24)
        for i in range(int(rng.integers(10, 19))):
            a = rng.uniform(0, 2 * math.pi); d = R * math.sqrt(rng.random()) * (0.2 if i == 0 else 1.0)
            s = rng.uniform(11, 14) if i == 0 else rng.uniform(4.5, 9.5) * (1.15 - 0.45 * d / R)
            cv.stamp(cx + d * math.cos(a), cy + d * math.sin(a), s * 1.5,
                     block(s, s * rng.uniform(0.9, 1.5), rng.uniform(0, math.pi / 2), rng.uniform(0.18, 0.38)))
            tint.append(rng.random())
    for (x, y) in torus_points(rng, 80, 22, existing=centres):
        s = rng.uniform(1.6, 3.6)
        cv.stamp(x, y, s * 1.5, block(s, s, rng.uniform(0, math.pi / 2), 0.3)); tint.append(rng.random())
    tint = np.array(tint + [0.5], np.float32)
    h = cv.h; inside = h > 0
    m = smoothstep(0.0, 0.35, h)
    n = normals(np.maximum(h, 0))
    diff, spec, fres, ndl = light_terms(n, shin=260, wrap=0.25)
    t = tint[cv.id]
    flat = np.clip(n[..., 2], 0, 1)
    face = np.clip(ndl, 0, 1)
    side = mix(lin('#bfb2d6'), lin('#efe8f4'), face)                                    # sloped facets: lilac shade -> lit
    topc = mix(lin('#fff4f8'), lin('#f4f8ff'), t)
    col = mix(side, topc, smoothstep(0.985, 0.999, flat))
    gn = np.linalg.norm(np.roll(n, 1, 0) - n, axis=-1) + np.linalg.norm(np.roll(n, 1, 1) - n, axis=-1)
    edge = np.clip(gn * 2.0, 0, 1)
    col = col * (1 - edge[..., None] * 0.32)
    col = col * cavity(np.maximum(h, 0), 2.0, 0.07)[..., None]
    col = col + lin('#ffffff') * (spec * 2.4)[..., None] + lin('#ffc8e0') * (fres * 0.3)[..., None]
    # baked sparkle glints on some of the brightest corners
    star = np.zeros((M, M), np.float32)
    pk = np.argwhere((spec > 0.85) & inside)
    if len(pk):
        sel = pk[rng.choice(len(pk), min(34, len(pk)), replace=False)]
        for (y, x) in sel:
            s = rng.uniform(5, 11) * SS
            rr = int(s * 1.4)
            ys = np.arange(y - rr, y + rr + 1); xs = np.arange(x - rr, x + rr + 1)
            dy = (ys - y)[:, None].astype(np.float32); dx = (xs - x)[None, :].astype(np.float32)
            g = (np.exp(-np.abs(dx) / (s * 0.06)) * np.exp(-(dy / s) ** 2 * 3) +
                 np.exp(-np.abs(dy) / (s * 0.06)) * np.exp(-(dx / s) ** 2 * 3)) * 0.75
            g += np.exp(-(dx * dx + dy * dy) / (s * 0.14) ** 2)
            star[np.ix_(ys % M, xs % M)] += g * rng.uniform(0.5, 1.0)
    star = np.clip(star, 0, 1)
    sh = drop_shadow(m, 2.0, 3.0, 2.0) * (1 - m)
    glaze = np.clip(pblur(m, 7) * 1.4, 0, 1) * (1 - m)
    rgb, a = layer((lin('#fff2f8'), glaze * 0.16), (lin('#6a3050'), sh * 0.32), (np.clip(col, 0, 1.2), m),
                   (lin('#ffffff'), star * 0.95))
    finish(rgb, a, 'sugar', out)


def tex_plaque(out):
    rng = np.random.default_rng(505)
    yy, xx = np.mgrid[0:M, 0:M].astype(np.float32) / SS
    field = np.zeros((M, M), np.float32)
    lobes = []
    centres = torus_points(rng, 14, 112)
    for (cx, cy) in centres:
        R = rng.uniform(18, 34)
        for k in range(int(rng.integers(7, 14))):
            a = rng.uniform(0, 2 * math.pi); d = R * math.sqrt(rng.random())
            lobes.append((cx + d * math.cos(a), cy + d * math.sin(a), rng.uniform(7, 15)))
    for (x, y) in torus_points(rng, 40, 34, existing=centres):
        lobes.append((x, y, rng.uniform(4, 7)))
    for (x, y, r) in lobes:
        dx = (xx - x + N / 2) % N - N / 2; dy = (yy - y + N / 2) % N - N / 2
        field += np.exp(-(dx * dx + dy * dy) / (r * r))
    field += (pnoise(8, 51) - 0.5) * 0.28
    thr = 0.55
    m = smoothstep(thr - 0.04, thr + 0.04, field)
    h = 15 * np.sqrt(np.clip(field - thr, 0, None)) * (1 + (pnoise(4, 52) - 0.5) * 0.35)
    n = normals(h)
    diff, spec, fres, ndl = light_terms(n, shin=80, wrap=0.55)
    thick = np.clip(h / 12, 0, 1)
    col = mix(lin('#d89448'), lin('#f6dc98'), diff)
    col = mix(col, lin('#fff2cc'), thick ** 2 * 0.4)
    col = col + lin('#ffc070') * ((1 - thick) * 0.16 * m)[..., None]
    col = col * cavity(h, 3.5, 0.09)[..., None]
    col = col + lin('#fffdf2') * (spec * 1.5)[..., None] + lin('#fff0c8') * (fres * 0.25)[..., None]
    cv = Canvas()
    for (x, y) in torus_points(rng, 42, 16, accept=lambda p: at(field, p) < 0.25):
        r = rng.uniform(1.6, 3.6)
        cv.stamp(x, y, r, dome(r, 0.5))
    om = smoothstep(0, 0.3, cv.h)
    od, os_, of, _ = light_terms(normals(np.maximum(cv.h, 0)), shin=120)
    ocol = mix(lin('#e0a850'), lin('#ffe6a0'), od) + lin('#ffffff') * (os_ * 1.6)[..., None]
    sh = drop_shadow(np.maximum(m, om), 2.0, 3.0, 2.5) * (1 - np.maximum(m, om))
    rgb, a = layer((lin('#6a3a18'), sh * 0.35), (ocol, om * 0.8), (col, m))
    finish(rgb, a, 'plaque', out)


TEX = {'tissue_detail': tex_tissue_detail, 'nutrient': tex_nutrient, 'mould': tex_mould, 'soot': tex_soot,
       'sugar': tex_sugar, 'plaque': tex_plaque}


def check_sheet(names, src, out):
    """2x2 tilings over tissue-coloured backdrops (a seam would show as a line through the middle)."""
    os.makedirs(out, exist_ok=True)
    bg = {'sugar': (244, 160, 196), 'plaque': (226, 136, 150), 'soot': (214, 186, 194), 'mould': (236, 186, 190),
          'nutrient': (236, 178, 180), 'tissue_detail': (232, 168, 176)}
    for n in names:
        im = Image.open(os.path.join(src, n + '.png'))
        if n == 'tissue_detail':
            base = np.full((N * 2, N * 2, 3), np.array(bg[n], np.float32) / 255)
            v = np.tile(np.asarray(im, np.float32) / 255, (2, 2))[..., None]
            o = np.where(base < 0.5, 2 * base * v, 1 - 2 * (1 - base) * (1 - v))
            Image.fromarray((o * 255).astype(np.uint8)).save(os.path.join(out, n + '_2x2.png'))
            continue
        t = Image.new('RGBA', (N * 2, N * 2), bg.get(n, (230, 170, 180)) + (255,))
        for y in (0, N):
            for x in (0, N):
                t.alpha_composite(im, (x, y))
        t.convert('RGB').save(os.path.join(out, n + '_2x2.png'))


def main():
    argv = sys.argv[1:]
    out = OUT; check = None; names = []
    i = 0
    while i < len(argv):
        if argv[i] == '--out': out = argv[i + 1]; i += 2
        elif argv[i] == '--check': check = argv[i + 1]; i += 2
        else: names.append(argv[i]); i += 1
    if not names or 'all' in names:
        names = list(TEX)
    os.makedirs(out, exist_ok=True)
    for n in names:
        TEX[n](out)
        print('wrote', os.path.join(out, n + '.png'), flush=True)
    if check:
        check_sheet(names, out, check)


if __name__ == '__main__':
    main()
