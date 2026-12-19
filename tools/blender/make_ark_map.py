"""HEMOWORKS campaign map: a cut-away of the living Ark drifting in plum space (Blender 5.0, Cycles CPU).

  blender -b --factory-startup -P tools/blender/make_ark_map.py -- [--samples 64] [--out PATH] [--scale 1.0]

Writes assets/branding/ark_map.png (1600x1200, opaque). The scene is laid out in world units with an
orthographic top-down camera (1 unit = 100 px), so image fraction (fx, fy) maps exactly to
X = (fx - 0.5) * 16, Y = (0.5 - fy) * 12. The seven ward centres in WARDS are where the game draws its
clickable nodes: each centre is kept calm and mid-dark (about 60 px), props sit around the chamber rims.
The seven chambers are the campaign's diseases: common cold, bacteremia, poisoning, smoker's lungs, diabetes,
atherosclerosis and, in the heart itself, arrhythmia.
Reuses the sprite toolkit (skin(), sweep(), m_heart() ...) from make_sprites.py for a consistent look.
"""
import bpy, bmesh, math, os, sys, random, builtins, importlib.util
import numpy as np
from mathutils import Vector, Matrix, noise

builtins.PW_IMPORT = True
HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location('ms', os.path.join(HERE, 'make_sprites.py'))
ms = importlib.util.module_from_spec(_spec); _spec.loader.exec_module(ms)
skin, glow_mat, hexc, sweep, sphere, torus, crystal = ms.skin, ms.glow_mat, ms.hexc, ms.sweep, ms.sphere, ms.torus, ms.crystal
ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))

PX_W, PX_H = 1600, 1200
WW, WH = 16.0, 12.0

def w(fx, fy):
    return ((fx - 0.5) * WW, (0.5 - fy) * WH)

# id, image position, chamber colour, chamber radii (rx, ry), chamber centre offset (units)
WARDS = [
    ('cold', (0.10, 0.70), '#f6b4c6', (0.88, 0.88), (0.0, 0.0)),          # common cold: mucus droplets
    ('bacteremia', (0.24, 0.45), '#7fe8c0', (1.12, 1.0), (0.0, 0.0)),     # mint lagoon, floating rods
    ('poisoning', (0.38, 0.66), '#e2c452', (1.02, 1.0), (0.0, 0.0)),      # amber + toxic green vats
    ('smoke', (0.52, 0.40), '#a4a0b2', (1.12, 1.04), (0.0, 0.0)),         # smoker's lungs: soot, smoke
    ('sugar', (0.66, 0.62), '#ff9cc8', (1.06, 1.04), (0.0, 0.0)),         # diabetes: sugar crystals
    ('plaque', (0.80, 0.38), '#ffb894', (1.02, 0.96), (0.0, 0.0)),        # atherosclerosis: fatty plaque
    ('ark_heart', (0.92, 0.62), '#ff8a8a', (1.02, 1.5), (0.0, -0.2)),     # arrhythmia: the heart
]

def ward(i):
    n, (fx, fy), col, (rx, ry), (ox, oy) = WARDS[i]
    x, y = w(fx, fy)
    return n, x, y, col, rx, ry, x + ox, y + oy

# side wards (optional levels in data/campaign.json): small pods budding off the hull, same calm centre rule
SIDE = [
    ('allergy', (0.30, 0.20), '#f2c94c'),       # pollen clouds
    ('tumor', (0.62, 0.18), '#c878b4'),         # fleshy rose-violet growths
    ('thrombosis', (0.46, 0.88), '#c8344e'),    # a dark-red vessel knot clogged with clots
    ('autoimmune', (0.78, 0.88), '#4fd8c0'),    # teal immune cells fighting each other
]
POD_R = 0.5

def side_xy():
    return [w(fx, fy) for _, (fx, fy), _ in SIDE]

def near_pod(x, y, margin):
    return any(math.hypot(x - px, y - py) < POD_R + margin for px, py in side_xy())

# outer hull silhouette (closed, world units): tapering tail on the left (airlock), bulbous head on the right (heart)
HULL = [(-7.72, -2.4), (-7.5, -1.55), (-6.95, -0.35), (-6.1, 1.0), (-5.0, 2.0), (-3.7, 2.5), (-2.6, 2.05),
        (-1.9, 1.62), (-1.05, 2.25), (0.2, 2.95), (1.8, 3.22), (3.6, 3.1), (5.2, 3.2), (6.35, 2.98), (7.3, 2.15),
        (7.84, 0.75), (7.94, -0.9), (7.7, -2.45), (7.1, -3.62), (6.0, -4.38), (4.6, -4.55), (3.3, -4.1),
        (2.2, -3.6), (1.0, -3.3), (-0.4, -3.5), (-1.6, -3.85), (-3.0, -3.95), (-4.6, -3.92), (-6.0, -3.62),
        (-7.0, -3.2), (-7.55, -2.95)]

def loop_catmull(pts, per=24):
    P = [Vector((p[0], p[1], 0)) for p in pts]
    n = len(P); out = []
    for i in range(n):
        p0, p1, p2, p3 = P[i - 1], P[i], P[(i + 1) % n], P[(i + 2) % n]
        for k in range(per):
            t = k / per; t2 = t * t; t3 = t2 * t
            out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (-p0 + 3 * p1 - 3 * p2 + p3) * t3))
    return np.array([(p.x, p.y) for p in out])

OUTLINE = None
def outline():
    global OUTLINE
    if OUTLINE is None:
        OUTLINE = loop_catmull(HULL, 24)
    return OUTLINE

def inside(xy, poly):
    """Even-odd point in polygon for an (N,2) array."""
    x, y = xy[:, 0], xy[:, 1]
    res = np.zeros(len(xy), bool)
    px, py = poly[:, 0], poly[:, 1]
    qx, qy = np.roll(px, -1), np.roll(py, -1)
    for a, b, c, d in zip(px, py, qx, qy):
        cond = ((b > y) != (d > y)) & (x < (c - a) * (y - b) / (d - b + 1e-12) + a)
        res ^= cond
    return res

def dist_to_poly(xy, poly):
    best = np.full(len(xy), 1e9)
    for a, b in zip(poly, np.roll(poly, -1, axis=0)):
        ab = b - a
        t = np.clip(((xy - a) @ ab) / max(ab @ ab, 1e-12), 0, 1)
        best = np.minimum(best, np.linalg.norm(xy - (a + t[:, None] * ab), axis=1))
    return best

def offset_poly(poly, d):
    """Offset a CCW/CW closed polygon inward by d (positive = toward the inside)."""
    n = len(poly)
    prev = np.roll(poly, 1, axis=0); nxt = np.roll(poly, -1, axis=0)
    t = nxt - prev; t /= np.linalg.norm(t, axis=1)[:, None]
    nrm = np.stack([-t[:, 1], t[:, 0]], axis=1)
    # make normals point inward
    test = poly + nrm * 0.05
    sign = np.where(inside(test, poly), 1.0, -1.0)
    dd = d(poly) if callable(d) else np.full(n, d)
    return poly + nrm * (sign * dd)[:, None]

def wall_thickness(p):
    x = p[:, 0]
    return 0.42 - 0.16 * np.clip((x - 6.3) / 1.2, 0, 1)   # thinner around the heart's bulbous head

# ---------------------------------------------------------------- noise helpers (numpy)
def vnoise(xy, scale, seed=0.0):
    off = Vector((seed * 13.1, seed * 7.7, seed * 3.3))
    return np.array([noise.noise(Vector((p[0] * scale, p[1] * scale, 0.0)) + off) for p in xy])

def hexa(h):
    return np.array(ms.rgb(h))

# ================================================================ interior (cut face) heightfield
def build_interior():
    poly = outline()
    xs = np.arange(-7.95, 7.95, 0.03); ys = np.arange(-4.62, 3.22, 0.03)
    X, Y = np.meshgrid(xs, ys)
    xy = np.stack([X.ravel(), Y.ravel()], axis=1)
    inn = inside(xy, poly)
    dwall = dist_to_poly(xy, poly)
    z = 0.05 * vnoise(xy, 0.7, 1) + 0.025 * vnoise(xy, 2.2, 2)
    # base flesh colour: dusky plum-rose, warmer toward the hull wall
    flesh_a, flesh_b, flesh_c = hexa('#3c1f3e'), hexa('#5c2c52'), hexa('#7a3a5c')
    nf = np.clip(0.5 + 0.6 * vnoise(xy, 0.55, 3), 0, 1)[:, None]
    col = flesh_a * (1 - nf) + flesh_b * nf
    near = np.clip(1 - (dwall - 0.3) / 0.9, 0, 1)[:, None]
    col = col * (1 - 0.55 * near) + flesh_c * 0.55 * near
    emit = np.zeros((len(xy), 3))
    for i in range(len(WARDS)):
        n, x, y, c, rx, ry, cx, cy = ward(i)
        q = np.sqrt(((xy[:, 0] - cx) / rx) ** 2 + ((xy[:, 1] - cy) / ry) ** 2)
        bowl = np.clip((1.06 - q) / 0.4, 0, 1)
        bowl = bowl * bowl * (3 - 2 * bowl)
        z += -0.3 * bowl + 0.1 * np.exp(-((q - 1.04) / 0.09) ** 2)
        cc = hexa(c)
        floor = cc * 0.36 + hexa('#2a1830') * 0.64          # calm, mid-dark chamber floor
        rimc = cc * 0.8 + 0.2
        m = np.clip((1.02 - q) / 0.12, 0, 1)[:, None]
        col = col * (1 - m) + floor * m
        ring = np.exp(-((q - 0.86) / 0.12) ** 2)[:, None]
        col = col * (1 - 0.5 * ring) + rimc * 0.5 * ring
        spill = np.exp(-((q - 1.15) / 0.35) ** 2)[:, None] * (q > 1.0)[:, None]
        strength = {'ark_heart': 1.5, 'bacteremia': 0.6, 'smoke': 0.4, 'sugar': 0.9}.get(n, 1.0)
        if n == 'ark_heart':
            cc = hexa('#ffa070')
            spill = np.exp(-((q - 1.1) / 0.5) ** 2)[:, None] * (q > 0.9)[:, None]
        emit += cc * (0.55 * ring + 0.05 * m + 0.2 * spill) * strength
    # faint glowing capillaries threading through the flesh
    rngc = random.Random(11)
    for k in range(16):
        x0 = rngc.uniform(-7.0, 7.2); y0 = rngc.uniform(-3.6, 2.6)
        a = rngc.uniform(0, 2 * math.pi)
        pts = []
        for s in range(10):
            a += rngc.uniform(-0.5, 0.5)
            x0 += math.cos(a) * 0.22; y0 += math.sin(a) * 0.22
            pts.append((x0, y0))
        d = ms.poly_dist_np(xy, pts)
        g = np.exp(-(d / 0.018) ** 2)
        far = np.ones(len(xy))
        for i in range(len(WARDS)):
            _, _, _, _, rx, ry, cx, cy = ward(i)
            q = np.sqrt(((xy[:, 0] - cx) / rx) ** 2 + ((xy[:, 1] - cy) / ry) ** 2)
            far *= np.clip((q - 0.9) / 0.4, 0, 1)
        g *= far
        emit += hexa('#ff7aa6')[None, :] * (0.35 * g)[:, None]
        col = col * (1 - 0.3 * g[:, None]) + hexa('#a04870') * 0.3 * g[:, None]
    # smoker's lungs: the chamber floor is stained with soot specks (kept off the calm centre)
    n, x, y, c, rx, ry, cx, cy = ward(3)
    q = np.sqrt(((xy[:, 0] - cx) / rx) ** 2 + ((xy[:, 1] - cy) / ry) ** 2)
    sel = np.where((q > 0.42) & (q < 1.25))[0]
    if len(sel):
        sp = vnoise(xy[sel], 11.0, 17)
        speck = np.clip((sp - 0.32) / 0.12, 0, 1) * np.clip((q[sel] - 0.42) / 0.2, 0, 1)
        col[sel] = col[sel] * (1 - 0.65 * speck[:, None]) + hexa('#141016') * 0.65 * speck[:, None]
        smudge = np.clip(0.5 + 0.8 * vnoise(xy[sel], 2.0, 19), 0, 1) * np.exp(-((q[sel] - 0.95) / 0.3) ** 2)
        col[sel] = col[sel] * (1 - 0.45 * smudge[:, None]) + hexa('#2a2430') * 0.45 * smudge[:, None]
    # faces only inside the hull
    nx, ny = len(xs), len(ys)
    me = bpy.data.meshes.new('interior')
    verts = np.stack([xy[:, 0], xy[:, 1], z], axis=1)
    idx = np.arange(nx * ny).reshape(ny, nx)
    a = idx[:-1, :-1].ravel(); b = idx[:-1, 1:].ravel(); c_ = idx[1:, 1:].ravel(); d_ = idx[1:, :-1].ravel()
    keep = inn[a] | inn[b] | inn[c_] | inn[d_]
    faces = np.stack([a, b, c_, d_], axis=1)[keep]
    me.from_pydata(verts.tolist(), [], faces.tolist())
    me.update()
    ca = me.color_attributes.new('col', 'FLOAT_COLOR', 'POINT')
    ca.data.foreach_set('color', np.concatenate([col ** 2.2, np.ones((len(col), 1))], axis=1).ravel())
    ea = me.color_attributes.new('emit', 'FLOAT_COLOR', 'POINT')
    ea.data.foreach_set('color', np.concatenate([np.clip(emit, 0, 4) ** 2.2, np.ones((len(col), 1))], axis=1).ravel())
    o = ms.link(bpy.data.objects.new('interior', me))
    ms.smooth(o)
    me.materials.append(interior_mat())
    return o

def interior_mat():
    m, nt, b = ms._new_mat('flesh')
    N = nt.nodes; L = nt.links.new
    ca = N.new('ShaderNodeAttribute'); ca.attribute_name = 'col'
    ea = N.new('ShaderNodeAttribute'); ea.attribute_name = 'emit'
    geo = N.new('ShaderNodeNewGeometry')
    vo = N.new('ShaderNodeTexVoronoi'); vo.feature = 'DISTANCE_TO_EDGE'; vo.inputs['Scale'].default_value = 2.2
    L(geo.outputs['Position'], vo.inputs['Vector'])
    mr = N.new('ShaderNodeMapRange'); L(vo.outputs['Distance'], mr.inputs['Value'])
    mr.inputs['From Min'].default_value = 0.0; mr.inputs['From Max'].default_value = 0.12
    mr.inputs['To Min'].default_value = 0.72; mr.inputs['To Max'].default_value = 1.0
    mul = N.new('ShaderNodeMixRGB'); mul.blend_type = 'MULTIPLY'; mul.inputs['Factor'].default_value = 1.0
    L(ca.outputs['Color'], mul.inputs['Color1']); L(mr.outputs[0], mul.inputs['Color2'])
    L(mul.outputs['Color'], b.inputs['Base Color'])
    L(ea.outputs['Color'], b.inputs['Emission Color']); b.inputs['Emission Strength'].default_value = 1.0
    bn = N.new('ShaderNodeTexNoise'); bn.inputs['Scale'].default_value = 6.0; bn.inputs['Detail'].default_value = 3
    L(geo.outputs['Position'], bn.inputs['Vector'])
    ad = N.new('ShaderNodeMath'); ad.operation = 'MULTIPLY_ADD'
    L(vo.outputs['Distance'], ad.inputs[0]); ad.inputs[1].default_value = 1.5; L(bn.outputs[0], ad.inputs[2])
    bp = N.new('ShaderNodeBump'); bp.inputs['Strength'].default_value = 0.35; bp.inputs['Distance'].default_value = 0.05
    L(ad.outputs[0], bp.inputs['Height']); L(bp.outputs['Normal'], b.inputs['Normal'])
    for k, v in (('Roughness', 0.42), ('Subsurface Weight', 0.25), ('Subsurface Scale', 0.05), ('Coat Weight', 0.55),
                 ('Coat Roughness', 0.18), ('Specular IOR Level', 0.4)):
        b.inputs[k].default_value = v
    return m

# ================================================================ hull wall (thick rounded ring)
def ring_curve(name, outer, inner, z, extrude, bevel, m):
    cu = bpy.data.curves.new(name, 'CURVE'); cu.dimensions = '2D'; cu.fill_mode = 'BOTH'
    cu.extrude = extrude; cu.bevel_depth = bevel; cu.bevel_resolution = 5; cu.resolution_u = 2
    for P in (outer, inner):
        sp = cu.splines.new('POLY'); sp.points.add(len(P) - 1)
        for pt, (x, y) in zip(sp.points, P):
            pt.co = (x, y, 0, 1)
        sp.use_cyclic_u = True
    o = ms.link(bpy.data.objects.new(name, cu)); cu.materials.append(m)
    o.location = (0, 0, z)
    return o

def fiber_mat():
    m = skin('muscle', '#f6a69a', lo='#d0687a', hi='#ffd2c4', deep='#7a2c4a', sss=0.55, sss_scale=0.12, coat=0.6,
             coat_rough=0.2, rim=0.3, rim_col='#ffd0c8', bump=0.0, mottle=0.15, grad='local', cavity=0.6)
    nt = m.node_tree; N = nt.nodes; L = nt.links.new
    b = N['Principled BSDF']
    geo = N.new('ShaderNodeNewGeometry')
    wv = N.new('ShaderNodeTexWave'); wv.wave_type = 'RINGS'; wv.inputs['Scale'].default_value = 1.6
    wv.inputs['Distortion'].default_value = 3.0; wv.inputs['Detail'].default_value = 2.0
    L(geo.outputs['Position'], wv.inputs['Vector'])
    bp = N.new('ShaderNodeBump'); bp.inputs['Strength'].default_value = 0.5; bp.inputs['Distance'].default_value = 0.03
    L(wv.outputs['Factor'], bp.inputs['Height']); L(bp.outputs['Normal'], b.inputs['Normal'])
    return m

def build_hull():
    poly = outline()
    T = wall_thickness(poly)
    skin_out = offset_poly(poly, 0.13)
    mid_in = offset_poly(poly, lambda q: wall_thickness(q) - 0.09)
    inner = offset_poly(poly, wall_thickness)
    hull = skin('hull', '#f6c2c6', lo='#d07e96', hi='#fff0ea', deep='#7a3456', sss=0.55, sss_scale=0.15, coat=0.9,
                coat_rough=0.08, rim=0.45, rim_col='#ffe0ea', bump=0.2, bump_scale=3.0, mottle=0.2, grad='local',
                sheen=0.4, sheen_col='#fff4f6', film=300)
    lining = skin('lining', '#ff8fae', lo='#e05a86', hi='#ffc8d8', deep='#8a1e4c', sss=0.5, coat=0.9, rim=0.5,
                  rim_col='#ffd0de', bump=0.0, grad='local', emit=0.45, emit_col='#ff6a96', cavity=0.3)
    ring_curve('hull_skin', poly, skin_out, 0.4, 0.14, 0.17, hull)
    ring_curve('hull_muscle', skin_out, mid_in, 0.3, 0.12, 0.16, fiber_mat())
    ring_curve('hull_lining', mid_in, inner, 0.2, 0.06, 0.07, lining)
    # transverse ribs across the wall (whale ribs / seed-pod segments)
    rib = skin('rib', '#ffd6d0', lo='#e89aa6', hi='#fff6f2', deep='#a04a66', sss=0.5, coat=0.9, rim=0.4, bump=0.0,
               grad='local', cavity=0.4)
    n = len(poly)
    for k in range(0, n, 13):
        a = poly[k]; b = inner[k]
        mid = (a + b) / 2
        sweep([(a[0] * 0.98 + b[0] * 0.02, a[1] * 0.98 + b[1] * 0.02, 0.5), (mid[0], mid[1], 0.6),
               (b[0], b[1], 0.42)], [0.07, 0.085, 0.05], rib, sides=12, per=6)
    return None, inner


def hull_point(t):
    """Point on the outer outline at parameter t in [0,1) plus its outward normal."""
    poly = outline(); n = len(poly)
    i = int(t * n) % n
    p = poly[i]; q = poly[(i + 1) % n]; r = poly[i - 1]
    tg = q - r; tg /= np.linalg.norm(tg)
    nrm = np.array([tg[1], -tg[0]])
    if inside(np.array([p + nrm * 0.05]), poly)[0]:
        nrm = -nrm
    return p, nrm

def nearest_t(x, y):
    poly = outline()
    d = np.hypot(poly[:, 0] - x, poly[:, 1] - y)
    return int(np.argmin(d)) / len(poly)

# ================================================================ exterior life: dorsal coral, belly tendrils, pores
def top_y(X):
    poly = outline()
    sel = poly[(np.abs(poly[:, 0] - X) < 0.1) & (poly[:, 1] > 0)]
    return sel[:, 1].max() if len(sel) else None

def bottom_y(X):
    poly = outline()
    sel = poly[(np.abs(poly[:, 0] - X) < 0.1) & (poly[:, 1] < 0)]
    return sel[:, 1].min() if len(sel) else None

def build_eye():
    ex, ey = 6.95, 1.75
    lid = skin('lid', '#f6c2c6', lo='#d07e96', hi='#fff0ea', deep='#7a3456', sss=0.55, coat=0.9, rim=0.45,
               rim_col='#ffe0ea', bump=0.0, grad='local', cavity=0.5)
    iris = skin('iris', '#5ee0c8', lo='#2a9a98', hi='#c8fff0', deep='#0e4a5a', sss=0.3, coat=1.0, coat_rough=0.02,
                rim=0.6, rim_col='#c8fff4', bump=0.0, grad='local', emit=0.6, emit_col='#5ee6d0', cavity=0.2)
    pupil = skin('pupil', '#241638', lo='#120a20', hi='#3a2458', coat=1.0, coat_rough=0.02, rim=0.3, bump=0.0,
                 grad='local', cavity=0.0)
    shine = glow_mat('shine', '#ffffff', 3.0)
    sphere((ex, ey, 0.55), 0.36, lid, scale=(1.25, 0.95, 0.5), seg=48)
    sphere((ex, ey, 0.66), 0.27, iris, scale=(1.0, 1.0, 0.45), seg=48)
    sphere((ex + 0.02, ey - 0.01, 0.75), 0.12, pupil, scale=(0.8, 1.0, 0.35), seg=32)
    sphere((ex - 0.08, ey + 0.09, 0.8), 0.045, shine, scale=(1, 1, 0.4), seg=16)
    torus((ex, ey, 0.64), 0.33, 0.06, lid, scale=(1.22, 0.92, 0.8))


def build_exterior(rng):
    build_eye()
    pal = (('#ff9fb8', '#ffd6e2'), ('#ffb894', '#ffe2cc'), ('#c9a6ff', '#ece0ff'), ('#86e8c4', '#d4fff0'),
           ('#ffd27f', '#fff0c8'))
    corals = [skin('coral%d' % i, c, sss=0.55, coat=0.8, rim=0.5, bump=0.0, grad='local', cavity=0.35)
              for i, (c, t) in enumerate(pal)]
    tipg = [glow_mat('ctip%d' % i, t, 2.2) for i, (c, t) in enumerate(pal)]
    def branch(base, ang, length, r, depth, k):
        end = base + Vector((math.cos(ang), math.sin(ang), 0)) * length
        mid = (base + end) / 2 + Vector((-math.sin(ang), math.cos(ang), 0)) * rng.uniform(-0.12, 0.12) * length
        sweep([base, mid, end], [r, r * 0.72], corals[k], sides=12, per=6)
        if depth == 0:
            sphere(end, r * 1.25, tipg[k], seg=14)
            return
        nb = 2 if rng.random() < 0.75 else 3
        for j in range(nb):
            da = (j - (nb - 1) / 2) * rng.uniform(0.45, 0.7)
            branch(end, ang + da, length * rng.uniform(0.62, 0.75), r * 0.72, depth - 1, k)
    def brain(x, y, r, k):
        o = sphere((x, y, 0.45), r, corals[k], scale=(1, 0.8, 0.6), seg=40)
        ms.deform(o, lambda c, nn: c + nn * 0.02 * math.sin(c.x * 40 + math.sin(c.y * 30) * 2))
    def clear_of_pods(x, y0, y1, margin):
        """True when the vertical strip x, y0..y1 stays clear of every side-ward pod."""
        for px, py in side_xy():
            yy = min(max(py, min(y0, y1)), max(y0, y1))
            if math.hypot(px - x, py - yy) < POD_R + margin:
                return False
        return True
    X = -5.9
    i = 0
    while X < 6.0:
        y = top_y(X)
        if y is not None and not clear_of_pods(X, y, y + 1.0, 0.12):
            y = None
        if y is not None:
            k = i % len(pal)
            kind = i % 3
            if kind == 0:
                for s in range(3):
                    branch(Vector((X + (s - 1) * 0.14, y - 0.15, 0.42)), math.pi / 2 + (s - 1) * 0.38 + rng.uniform(-0.15, 0.15),
                           rng.uniform(0.42, 0.58), rng.uniform(0.07, 0.09), 2, k)
            elif kind == 1:
                brain(X, y - 0.02, rng.uniform(0.26, 0.34), k)
                branch(Vector((X + 0.28, y - 0.15, 0.42)), math.pi / 2 - 0.3, 0.45, 0.07, 2, (k + 2) % len(pal))
                branch(Vector((X - 0.26, y - 0.15, 0.42)), math.pi / 2 + 0.35, 0.38, 0.06, 2, (k + 3) % len(pal))
            else:
                branch(Vector((X, y - 0.15, 0.42)), math.pi / 2 + rng.uniform(-0.2, 0.2), rng.uniform(0.5, 0.66),
                       0.095, 3, k)
        X += rng.uniform(0.6, 0.85)
        i += 1
    # tail flukes (translucent fins behind the airlock end)
    fin = skin('fin', '#f4b0c8', lo='#c47aa8', hi='#ffe2ec', deep='#6a2a5a', sss=0.7, sss_scale=0.2, coat=0.8,
               rim=0.7, rim_col='#ffe0f0', bump=0.0, grad='local', emit=0.12, emit_col='#ff9ac0', cavity=0.4)
    vein = glow_mat('finvein', '#ffb8d4', 1.4)
    for sgn in (1, -1):
        base = Vector((-7.1, -2.4 + sgn * 0.75, -0.05))
        tip = Vector((-7.92, -2.4 + sgn * 1.65, -0.05))
        mid = (base + tip) / 2 + Vector((-0.15, sgn * 0.1, 0))
        ms.metaball([(tuple(base), 0.42, (1, 1, 0.3)), (tuple(mid), 0.3, (1.3, 0.9, 0.3), math.atan2(tip.y - base.y, tip.x - base.x)),
                     (tuple(tip), 0.16, (1, 1, 0.3))], fin, res=0.03)
        for j in (-1, 0, 1):
            e = tip + Vector((j * 0.15, -sgn * j * 0.05, 0.08))
            sweep([base + Vector((0, 0, 0.1)), mid + Vector((j * 0.08, 0, 0.12)), e], [0.022, 0.012], vein, sides=8, per=6)
    # pectoral fin under the belly (between the two belly pods)
    FX = 1.25
    by = bottom_y(FX) + 0.15
    fb = Vector((FX, by, 0.0))
    ms.metaball([((FX, by - 0.15, 0.0), 0.5, (1.5, 0.7, 0.3), -0.35), ((FX + 0.7, by - 0.75, 0.0), 0.36, (1.6, 0.6, 0.3), -0.6),
                 ((FX + 1.25, by - 1.25, 0.0), 0.2, (1.4, 0.6, 0.3), -0.8)], fin, res=0.03)
    for j in range(4):
        sweep([fb + Vector((0.1 * j - 0.1, 0, 0.15)), Vector((FX + 0.4 + 0.12 * j, by - 0.6 - 0.05 * j, 0.15)),
               Vector((FX + 1.0 + 0.1 * j, by - 1.1 - 0.06 * j, 0.12))], [0.02, 0.01], vein, sides=8, per=6)
    # jellyfish tendrils drifting below the ship
    tend = skin('tend', '#d9a8ff', lo='#9a6ad8', hi='#f4e6ff', sss=0.6, coat=0.8, rim=0.7, rim_col='#f4e8ff',
                bump=0.0, grad='local', emit=0.15, emit_col='#c9a6ff')
    tglow = glow_mat('ttip', '#e6c8ff', 2.2)
    for i, X in enumerate((-6.2, -5.3, -4.3, -3.2, -2.1, -1.4, 0.2, 3.0, 3.7, 5.6, 6.5)):
        y = bottom_y(X)
        if y is None or not clear_of_pods(X, y, y - 1.7, 0.25):
            continue
        y += 0.12
        Lt = rng.uniform(0.9, 1.6)
        sw = rng.uniform(-0.35, 0.35)
        pts = [Vector((X, y, 0.15)), Vector((X + sw * 0.5, y - Lt * 0.33, 0.12)),
               Vector((X - sw * 0.4, y - Lt * 0.66, 0.08)), Vector((X + sw, y - Lt, 0.05))]
        sweep(pts, lambda t: 0.085 * (1 - t) ** 1.2 + 0.014, tend, sides=12, per=10)
        sphere(pts[-1], 0.035, tglow, seg=12)
        for s in (0.35, 0.62):
            q = pts[1].lerp(pts[2], s)
            sphere(q, 0.026, tglow, seg=10)
    # glowing pores along the outer skin
    pore = glow_mat('pore', '#ffe0ea', 1.5)
    poly = outline(); sk = offset_poly(poly, 0.065)
    for k in range(4, len(poly), 11):
        if rng.random() < 0.7:
            sphere((sk[k][0], sk[k][1], 0.72), rng.uniform(0.03, 0.045), pore, scale=(1, 1, 0.5), seg=12)


def rim_pts(i, n, q=0.8, phase=0.0, jitter=0.0, rng=None):
    _, x, y, c, rx, ry, cx, cy = ward(i)
    out = []
    for k in range(n):
        a = phase + k * 2 * math.pi / n + (rng.uniform(-jitter, jitter) if rng else 0)
        qq = q + (rng.uniform(-0.06, 0.06) if rng else 0)
        out.append((cx + math.cos(a) * rx * qq, cy + math.sin(a) * ry * qq, a))
    return out

def mucus_mat():
    return skin('mucus', '#94de70', lo='#4ea040', hi='#d6ffbc', deep='#2a6a24', sss=0.75, sss_scale=0.12, coat=1.0,
                coat_rough=0.015, rough=0.06, rim=0.6, rim_col='#eaffd8', emit=0.26, emit_col='#90f068', bump=0.0,
                grad='local', cavity=0.2, sheen=0.3, sheen_col='#f0fff0')

def ward_cold(rng):
    """Common cold: a pale pink chamber beaded with glossy pale-green mucus droplets, strands sagging inward."""
    i = 0
    _, x, y, c, rx, ry, cx, cy = ward(i)
    muc = mucus_mat()
    for k, (px, py, a) in enumerate(rim_pts(i, 15, 0.8, 0.3, 0.16, rng)):
        if math.cos(a) < -0.75:              # leave the hull side to the airlock door
            continue
        r = rng.uniform(0.1, 0.16)
        sphere((px, py, -0.17 + r * 0.45), r, muc, scale=(1, 1, 0.7), seg=32)
        for j in range(rng.randint(1, 2)):
            aa = rng.uniform(0, 2 * math.pi); dd = r * rng.uniform(1.25, 1.7)
            rr = r * rng.uniform(0.35, 0.55)
            sphere((px + math.cos(aa) * dd, py + math.sin(aa) * dd, -0.17 + rr * 0.4), rr, muc, scale=(1, 1, 0.7), seg=20)
    for k, (px, py, a) in enumerate(rim_pts(i, 4, 0.9, 1.1, 0.3, rng)):
        if math.cos(a) < -0.6:
            continue
        d = Vector((-math.cos(a), -math.sin(a), 0))
        p0 = Vector((px, py, -0.12))
        ms.metaball([(tuple(p0), 0.1, (1, 1, 0.6)), (tuple(p0 + d * 0.15 + Vector((0, 0, -0.02))), 0.055, (1.5, 0.8, 0.6), a),
                     (tuple(p0 + d * 0.29 + Vector((0, 0, -0.03))), 0.07, (1, 1, 0.65))], muc, res=0.012)
    # a round organic airlock door in the hull wall, where the sniffles get in
    t = nearest_t(cx - rx - 0.3, cy)
    p, nrm = hull_point(t)
    dc = p - nrm * 0.22
    door_r = 0.34
    lipm = skin('lip', '#ffd2da', lo='#e88aa4', hi='#fff4f6', deep='#9a3a5e', sss=0.5, coat=0.9, rim=0.4, bump=0.0,
                grad='local')
    flap = skin('flap', '#f6a8bc', lo='#d06888', hi='#ffd8e2', deep='#8a2a50', sss=0.5, coat=0.9, rim=0.35, bump=0.0,
                grad='local')
    hole = glow_mat('hole', '#2a1d4a', 0.6, core='#6a4ab0')
    torus((dc[0], dc[1], 0.62), door_r, 0.09, lipm, scale=(1, 1, 0.9))
    sphere((dc[0], dc[1], 0.56), door_r * 0.92, hole, scale=(1, 1, 0.15), seg=40)
    for k in range(7):
        a = k * 2 * math.pi / 7 + 0.2
        fx, fy = dc[0] + math.cos(a) * door_r * 0.52, dc[1] + math.sin(a) * door_r * 0.52
        sphere((fx, fy, 0.6), door_r * 0.42, flap, scale=(1.0, 0.5, 0.22), seg=24, rot=ms.rotz(a + 0.35))

def ward_bacteremia(rng):
    """Bacteremia: the mint lagoon, with rod-shaped bacteria (some in short chains, some whipping a flagellum)
    floating on it."""
    i = 1
    _, x, y, c, rx, ry, cx, cy = ward(i)
    pool = skin('pool', '#22705f', lo='#185a50', hi='#3a9a84', deep='#0a3430', sss=0.2, coat=1.0, coat_rough=0.02,
                rough=0.05, rim=0.35, rim_col='#8af0d0', bump=0.25, bump_scale=2.5, emit=0.06, emit_col='#5ee0b8',
                grad='local', cavity=0.0)
    sphere((cx, cy, -0.16), 1.0, pool, scale=(rx * 0.97, ry * 0.97, 0.02), seg=64)
    rod = skin('rod', '#b892ec', lo='#7a56c4', hi='#e6d4ff', deep='#3a1e6e', sss=0.45, coat=1.0, coat_rough=0.04,
               rim=0.6, rim_col='#eadcff', emit=0.2, emit_col='#a070ff', bump=0.0, grad='local', cavity=0.3)
    flag = glow_mat('flag', '#cbb0ff', 0.9)
    ripple = skin('ripple', '#9af0d4', sss=0.0, coat=1.0, rim=0.6, bump=0.0, grad='local', emit=0.3,
                  emit_col='#8af0d0', cavity=0.0)
    placed = []
    for k in range(17):
        for _try in range(40):
            a = rng.uniform(0, 2 * math.pi); q = rng.uniform(0.64, 0.88)
            px, py = cx + math.cos(a) * rx * q, cy + math.sin(a) * ry * q
            if all((px - u) ** 2 + (py - v) ** 2 > 0.24 ** 2 for u, v in placed):
                break
        placed.append((px, py))
        ang = rng.uniform(0, math.pi)
        d = Vector((math.cos(ang), math.sin(ang), 0)); pp = Vector((-d.y, d.x, 0))
        nseg = 1 if rng.random() < 0.65 else 2
        L = rng.uniform(0.13, 0.19); r = rng.uniform(0.036, 0.044)
        p0 = Vector((px, py, -0.115)) - d * (L + 0.03) * (nseg - 1) / 2
        for j in range(nseg):
            q0 = p0 + d * (L + 0.03) * j
            sweep([q0 - d * L / 2, q0 + d * L / 2], r, rod, sides=16, per=2, caps=(True, True))
        if rng.random() < 0.45:              # a whip-like flagellum trailing from one pole
            st = p0 - d * (L / 2 + r * 0.8)
            fl = [st - d * 0.045 * t + pp * 0.022 * math.sin(t * 1.9) for t in range(7)]
            sweep(fl, [0.009, 0.004], flag, sides=6, per=4)
        if rng.random() < 0.35:
            torus((px, py, -0.14), 0.15, 0.006, ripple)

def ward_poisoning(rng):
    """Poisoning: amber vats of bubbling toxic-green brew alternating with amber glands weeping green."""
    i = 2
    _, x, y, c, rx, ry, cx, cy = ward(i)
    vat = skin('vat', '#f2b050', lo='#c07a28', hi='#ffe0a0', deep='#6a3a10', sss=0.4, coat=0.9, rim=0.4, bump=0.0,
               grad='local', cavity=0.4)
    brew = glow_mat('brew', '#4ed636', 1.5, core='#b8ff7a')
    bub = skin('bub', '#ccff7e', sss=0.0, coat=1.0, coat_rough=0.02, rough=0.05, rim=0.8, rim_col='#eeffc4',
               bump=0.0, grad='local', emit=0.6, emit_col='#a8f050', cavity=0.0)
    gland = skin('gland', '#ffbe5a', lo='#e08a2a', hi='#ffe2a8', deep='#7a400c', sss=0.6, coat=1.0, coat_rough=0.05,
                 rim=0.5, rim_col='#fff0c8', bump=0.0, grad='local', cavity=0.3)
    tpore = glow_mat('tpore', '#6ee83a', 1.6, core='#c8ff90')
    for k, (px, py, a) in enumerate(rim_pts(i, 8, 0.8, 0.2, 0.12, rng)):
        if k % 2 == 0:
            r = rng.uniform(0.17, 0.21)
            torus((px, py, -0.12), r, 0.06, vat)
            sphere((px, py, -0.16), r * 0.95, vat, scale=(1, 1, 0.5), seg=32)
            sphere((px, py, -0.1), r * 0.92, brew, scale=(1, 1, 0.05), seg=32)
            for j in range(rng.randint(3, 5)):
                bx = px + rng.uniform(-0.55, 0.55) * r; by = py + rng.uniform(-0.55, 0.55) * r
                sphere((bx, by, -0.05 + rng.uniform(0, 0.14)), rng.uniform(0.022, 0.05), bub, seg=14)
        else:
            r = rng.uniform(0.12, 0.15)
            sphere((px, py, -0.12), r, gland, scale=(1, 1, 0.7), seg=32)
            for j in range(3):
                aa = j * 2.1 + rng.uniform(0, 0.5)
                sphere((px + math.cos(aa) * r * 0.45, py + math.sin(aa) * r * 0.45, -0.12 + r * 0.62), 0.026, tpore,
                       scale=(1, 1, 0.5), seg=12)
    for k in range(10):                     # stray toxic bubbles drifting out over the flesh
        a = rng.uniform(0, 2 * math.pi); q = rng.uniform(1.06, 1.35)
        sphere((cx + math.cos(a) * rx * q, cy + math.sin(a) * ry * q, 0.05 + rng.uniform(0, 0.1)),
               rng.uniform(0.018, 0.04), bub, seg=12)

def smoke_mat():
    """Soft smoke: opaque-ish in the middle of each puff, fading to nothing at its rim."""
    m, nt, b = ms._new_mat('smoke')
    for k, v in (('Base Color', hexc('#d6d0dc')), ('Roughness', 0.95), ('Coat Weight', 0.0),
                 ('Emission Color', hexc('#c8c0d6')), ('Emission Strength', 0.16), ('Specular IOR Level', 0.05)):
        try: b.inputs[k].default_value = v
        except Exception: pass
    lw = nt.nodes.new('ShaderNodeLayerWeight'); lw.inputs['Blend'].default_value = 0.5
    inv = nt.nodes.new('ShaderNodeMath'); inv.operation = 'SUBTRACT'; inv.inputs[0].default_value = 1.0
    nt.links.new(lw.outputs['Facing'], inv.inputs[1])
    pw = nt.nodes.new('ShaderNodeMath'); pw.operation = 'POWER'; pw.inputs[1].default_value = 2.5
    nt.links.new(inv.outputs[0], pw.inputs[0])
    mu = nt.nodes.new('ShaderNodeMath'); mu.operation = 'MULTIPLY'; mu.inputs[1].default_value = 0.3
    nt.links.new(pw.outputs[0], mu.inputs[0])
    nt.links.new(mu.outputs[0], b.inputs['Alpha'])
    return m

def ward_smoke(rng):
    """Smoker's lungs: grey, soot-stained alveolar sacs around the rim, dark specks, soft smoke wisps."""
    i = 3
    _, x, y, c, rx, ry, cx, cy = ward(i)
    sac = skin('sootsac', '#a89aa8', lo='#6e6270', hi='#d6ccd8', deep='#2e2632', sss=0.5, coat=0.6, coat_rough=0.2,
               rim=0.3, rim_col='#e0d8e8', bump=0.15, bump_scale=9, grad='local', cavity=0.6, mottle=0.3, mottle_scale=6)
    soot = skin('soot', '#2c2630', lo='#18141c', hi='#4a4250', coat=0.3, rough=0.7, bump=0.0, grad='local', rim=0.1,
                cavity=0.0)
    puff = smoke_mat()
    for k, (px, py, a) in enumerate(rim_pts(i, 10, 0.82, 0.1, 0.18, rng)):
        r = rng.uniform(0.13, 0.21)
        sphere((px, py, -0.12 + r * 0.2), r, sac, scale=(1, 1, 0.75), seg=36)
        for j in range(2):
            aa = rng.uniform(0, 2 * math.pi)
            sphere((px + math.cos(aa) * r * 1.1, py + math.sin(aa) * r * 1.1, -0.13 + r * 0.1), r * 0.55, sac,
                   scale=(1, 1, 0.7), seg=24)
        for j in range(rng.randint(4, 7)):     # soot specks pressed into the sac
            aa = rng.uniform(0, 2 * math.pi); dd = r * rng.uniform(0.0, 0.75)
            zt = -0.12 + r * 0.2 + r * 0.75 * math.sqrt(max(0.0, 1 - (dd / r) ** 2))
            sphere((px + math.cos(aa) * dd, py + math.sin(aa) * dd, zt), rng.uniform(0.012, 0.022), soot,
                   scale=(1, 1, 0.6), seg=10)
    for k in range(40):                        # loose soot on the chamber floor ring
        a = rng.uniform(0, 2 * math.pi); q = rng.uniform(0.5, 1.0)
        sphere((cx + math.cos(a) * rx * q, cy + math.sin(a) * ry * q, -0.17), rng.uniform(0.01, 0.022), soot,
               scale=(1, 1, 0.5), seg=10)
    for k in range(4):                         # smoke wisps curling around the chamber edge
        a0 = k * math.pi / 2 + rng.uniform(-0.3, 0.3)
        for j, sv in enumerate(np.linspace(0, 1, 16)):
            a = a0 + sv * 1.4
            q = 0.74 + 0.42 * sv + 0.09 * math.sin(sv * 8 + k)
            pnt = (cx + math.cos(a) * rx * q, cy + math.sin(a) * ry * q, 0.05 + 0.15 * sv + 0.01 * j)
            sphere(pnt, 0.09 + 0.12 * sv, puff, scale=(1, 1, 0.3), seg=24)

def sugar_mat():
    m, nt, b = ms._new_mat('sugar')
    for k, v in (('Base Color', hexc('#fff6fa')), ('Roughness', 0.08), ('Transmission Weight', 0.45), ('IOR', 1.55),
                 ('Coat Weight', 0.8), ('Coat Roughness', 0.03), ('Emission Color', hexc('#ffe6f2')),
                 ('Emission Strength', 0.28), ('Subsurface Weight', 0.3)):
        try: b.inputs[k].default_value = v
        except Exception: pass
    return m

def sugar_cube(loc, size, m, rot):
    from mathutils import Euler
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.bevel(bm, geom=bm.edges[:], offset=0.12, segments=2, affect='EDGES')
    M = Matrix.Translation(Vector(loc)) @ Euler(rot).to_matrix().to_4x4() @ Matrix.Scale(size, 4)
    bmesh.ops.transform(bm, matrix=M, verts=bm.verts)
    return ms.obj_from_bm(bm, m, 'sugar')

def sparkle(p, L, rot, m):
    bm = bmesh.new()
    vs = []
    for k in range(8):
        a = rot + k * math.pi / 4
        rr = L if k % 2 == 0 else L * 0.16
        vs.append(bm.verts.new((p[0] + math.cos(a) * rr, p[1] + math.sin(a) * rr, p[2])))
    bm.faces.new(vs)
    return ms.obj_from_bm(bm, m, 'sparkle')

def ward_sugar(rng):
    """Diabetes: a candy-pink chamber crusted with sparkling white sugar crystals."""
    i = 4
    _, x, y, c, rx, ry, cx, cy = ward(i)
    sug = sugar_mat()
    spark = glow_mat('spark', '#ffffff', 9.0)
    for k, (px, py, a) in enumerate(rim_pts(i, 10, 0.82, 0.35, 0.2, rng)):
        for j in range(rng.randint(4, 6)):
            s_ = rng.uniform(0.12, 0.17) if j == 0 else rng.uniform(0.06, 0.11)
            ox, oy = (0.0, 0.0) if j == 0 else (rng.uniform(-0.17, 0.17), rng.uniform(-0.17, 0.17))
            rot = (rng.uniform(0, 0.6), rng.uniform(0, 0.6), rng.uniform(0, math.pi))
            sugar_cube((px + ox, py + oy, -0.15 + s_ * 0.5), s_, sug, rot)
        if k % 2 == 0 or k == 5:
            sparkle((px + 0.03, py + 0.04, 0.09), rng.uniform(0.08, 0.12), rng.uniform(0, 0.5), spark)
    for k in range(45):                        # loose grains across the floor ring
        a = rng.uniform(0, 2 * math.pi); q = rng.uniform(0.52, 1.05)
        s_ = rng.uniform(0.02, 0.04)
        sugar_cube((cx + math.cos(a) * rx * q, cy + math.sin(a) * ry * q, -0.17 + s_ * 0.4), s_, sug,
                   (rng.uniform(0, 1), rng.uniform(0, 1), rng.uniform(0, 3)))
    for k in range(6):
        a = rng.uniform(0, 2 * math.pi); q = rng.uniform(1.0, 1.3)
        sparkle((cx + math.cos(a) * rx * q, cy + math.sin(a) * ry * q, 0.1), rng.uniform(0.05, 0.08),
                rng.uniform(0, 0.5), spark)

def ward_plaque(rng):
    """Atherosclerosis: peach vessels swollen and clogged with creamy-yellow fatty plaque."""
    i = 5
    _, x, y, c, rx, ry, cx, cy = ward(i)
    wall = skin('pwall', '#ffb894', lo='#e07a62', hi='#ffe0cc', deep='#8a3a3a', sss=0.5, coat=0.85, rim=0.4,
                rim_col='#ffe6d8', bump=0.0, grad='local', cavity=0.4)
    fat = skin('fat', '#ffe49a', lo='#f0c060', hi='#fff6d4', deep='#a8741c', sss=0.7, sss_scale=0.1, coat=1.0,
               coat_rough=0.04, rim=0.5, rim_col='#fff8e0', bump=0.0, grad='local', cavity=0.3, emit=0.08,
               emit_col='#ffe080')
    lumen = skin('lumen', '#5a2030', lo='#3a1220', hi='#7a3040', coat=0.6, bump=0.0, grad='local', rim=0.2, cavity=0.0)
    # a vessel wraps the chamber, rising out of the floor and diving back into it, lumpy with plaque
    a0, a1 = 0.6, 0.6 + 2 * math.pi * 0.74
    pts = []
    for sv in np.linspace(0, 1, 18):
        a = a0 + (a1 - a0) * sv
        q = 0.8 + 0.04 * math.sin(sv * 11)
        z = -0.32 + 0.34 * min(1.0, sv / 0.1, (1 - sv) / 0.1)
        pts.append(Vector((cx + math.cos(a) * rx * q, cy + math.sin(a) * ry * q, z)))
    sweep(pts, lambda t: 0.12 + 0.03 * math.sin(t * 31) ** 2, wall, sides=24, per=6)
    for sv in (0.15, 0.27, 0.39, 0.51, 0.63, 0.75, 0.87):
        k = sv * (len(pts) - 1); j = int(k); f = k - j
        pnt = pts[j].lerp(pts[min(j + 1, len(pts) - 1)], f)
        for t in range(rng.randint(2, 4)):
            off = Vector((rng.uniform(-0.08, 0.08), rng.uniform(-0.08, 0.08), 0.06))
            sphere(pnt + off, rng.uniform(0.07, 0.1), fat, scale=(1, 1, 0.7), seg=24)
    # cut vessels in the surrounding flesh: thick walls, a lumen squeezed by creamy plaque
    for k in range(4):
        a = 0.3 + k * 1.55 + rng.uniform(-0.2, 0.2); q = rng.uniform(1.16, 1.3)
        px, py = cx + math.cos(a) * rx * q, cy + math.sin(a) * ry * q
        R = rng.uniform(0.13, 0.17)
        torus((px, py, 0.0), R, R * 0.42, wall)
        sphere((px, py, -0.01), R * 0.95, fat, scale=(1, 1, 0.35), seg=28)
        aa = rng.uniform(0, 2 * math.pi)
        sphere((px + math.cos(aa) * R * 0.35, py + math.sin(aa) * R * 0.35, 0.03), R * 0.26, lumen,
               scale=(1, 1, 0.3), seg=20)
    for k in range(12):                        # fat globules drifting in the chamber edge
        a = rng.uniform(0, 2 * math.pi); q = rng.uniform(0.55, 0.95)
        sphere((cx + math.cos(a) * rx * q, cy + math.sin(a) * ry * q, -0.14), rng.uniform(0.02, 0.045), fat, seg=16)

def ward_heart(rng):
    i = 6
    _, x, y, c, rx, ry, cx, cy = ward(i)
    before = set(bpy.data.objects)
    z0 = len(ms.ZMAPS)
    ms.m_heart()
    new = [o for o in bpy.data.objects if o not in before]
    ms.fit_zmaps(ms.ZMAPS[z0:], new)
    S = 0.9
    T = Matrix.Translation((cx - 0.08, cy - 0.02, -0.22)) @ Matrix.Scale(S, 4)
    for o in new:
        o.matrix_world = T @ o.matrix_world
    # a faint jagged ECG trace rings the chamber; the spikes come at uneven intervals (arrhythmia)
    ecg = glow_mat('ecg', '#ff5a82', 2.2, core='#ffb0c4')
    spikes = (0.35, 1.2, 1.75, 3.3, 4.25, 5.35)
    tr = []
    for k in range(361):
        th = 2 * math.pi * k / 360
        r = 1.0
        for sp in spikes:
            d = (th - sp + math.pi) % (2 * math.pi) - math.pi
            r += (0.2 * math.exp(-(d / 0.03) ** 2) - 0.07 * math.exp(-((d + 0.065) / 0.025) ** 2)
                  - 0.09 * math.exp(-((d - 0.065) / 0.025) ** 2))
        tr.append(Vector((cx + math.cos(th) * rx * 0.98 * r, cy + math.sin(th) * ry * 0.96 * r, 0.9)))
    sweep(tr, 0.022, ecg, sides=10, per=1, smooth_path=False, caps=(False, False))
    # warm light around the heart
    ld = bpy.data.lights.new('heartlight', 'POINT'); ld.energy = 110; ld.color = (1.0, 0.62, 0.45)
    ld.shadow_soft_size = 0.6
    lo_ = ms.link(bpy.data.objects.new('heartlight', ld)); lo_.location = (cx, cy - 0.1, 1.8)

# ================================================================ side-ward pods
def nearest_hull(x, y):
    poly = outline()
    d = np.hypot(poly[:, 0] - x, poly[:, 1] - y)
    i = int(np.argmin(d))
    return poly[i], float(d[i])

def fluffy_pollen(p, r, m, fuzz):
    """A fluffy pollen grain: a soft yellow ball covered in little round tufts."""
    p = Vector(p)
    sphere(p, r, m, seg=24)
    for dx, dy, dz in ms.fib_sphere(26):
        if dz < -0.3:
            continue
        sphere(p + Vector((dx, dy, dz)) * r * 1.02, r * 0.3, fuzz, seg=10)

def signed_hull_dist(xy):
    """Distance to the hull outline, positive inside the Ark."""
    poly = outline()
    d = dist_to_poly(xy, poly)
    return np.where(inside(xy, poly), d, -d)

def side_vessel(x0, y0, z0, i, m):
    """A thin vessel from a side pod to main chamber i: it leaves the pod rim, arches over the hull wall and
    ends at the chamber's rim."""
    _, wx, wy, c, rx, ry, cx, cy = ward(i)
    A = np.array([x0, y0]); C = np.array([cx, cy])
    u = (C - A) / np.linalg.norm(C - A)
    a0 = A + u * POD_R * 0.95
    ang = math.atan2(-u[1] / ry, -u[0] / rx)
    b0 = np.array([cx + math.cos(ang) * rx * 1.0, cy + math.sin(ang) * ry * 1.0])
    nrm = np.array([-u[1], u[0]])
    n = 48
    t = np.linspace(0, 1, n)
    wob = 0.22 * np.sin(np.pi * t) * np.sin(3 * np.pi * t)
    xy = a0[None, :] + (b0 - a0)[None, :] * t[:, None] + nrm[None, :] * wob[:, None]
    sd = signed_hull_dist(xy)
    zin = np.where(sd > 0, 0.06, z0)
    arch = 0.86 * np.exp(-((sd - 0.14) / 0.36) ** 2)
    z = np.maximum(zin, arch)
    pts = [Vector((q[0], q[1], zz)) for q, zz in zip(xy, z)]
    sweep(pts, lambda tt: 0.034 + 0.012 * math.exp(-(tt / 0.06) ** 2) + 0.012 * math.exp(-((tt - 1.0) / 0.06) ** 2),
          m, sides=12, per=2)

def build_pods(rng):
    """The four side wards (optional levels): half-size chambers budding off the hull -- two nestled in the
    dorsal coral, two hanging among the belly tendrils -- each with a calm dim centre for the game's node,
    a fleshy stalk to the hull and a thin vessel to the nearest main chamber."""
    skinm = skin('podskin', '#f6c2c6', lo='#d07e96', hi='#fff0ea', deep='#7a3456', sss=0.55, sss_scale=0.15, coat=0.9,
                 coat_rough=0.08, rim=0.45, rim_col='#ffe0ea', bump=0.12, bump_scale=4.0, grad='local', sheen=0.3,
                 cavity=0.5)
    sideart = skin('sideart', '#f2708e', lo='#c8406a', hi='#ffb0c4', deep='#7a1a40', sss=0.5, coat=0.9, rim=0.45,
                   rim_col='#ffc0d0', bump=0.0, grad='local', emit=0.3, emit_col='#ff5a86', cavity=0.3)
    for name, (fx, fy), col in SIDE:
        x, y = w(fx, fy)
        cc = hexa(col)
        fl = ms.to_hex(cc * 0.3 + hexa('#2a1830') * 0.7)
        floor = skin('podfloor_' + name, fl, lo=ms.tint(fl, -0.4), hi=ms.tint(fl, 0.1), deep='#140a18', sss=0.2,
                     coat=0.7, coat_rough=0.12, rim=0.0, bump=0.2, bump_scale=7, grad='local', emit=0.18,
                     emit_col=ms.tint(col, -0.3), cavity=0.4, cells=0.3, cells_scale=6)
        lining = glow_mat('podline_' + name, col, 1.1, core=ms.tint(col, 0.5))
        (hx, hy), dist = nearest_hull(x, y)
        Z = 0.5 if dist < POD_R + 0.25 else 0.0      # a pod lying on the hull wall sits on top of it
        # a fleshy stalk grows from the hull wall to the pod
        d = Vector((hx - x, hy - y, 0.0)); L = d.length; d.normalize()
        if L > POD_R * 0.9:
            a = Vector((x, y, Z + 0.3)) + d * POD_R * 0.75
            b = Vector((hx, hy, 0.45 + Z * 0.3)) + d * 0.3
            mid = (a + b) / 2 + Vector((-d.y, d.x, 0)) * 0.08 + Vector((0, 0, 0.06))
            sweep([a, mid, b], [0.16, 0.12, 0.19], skinm, sides=20, per=8)
        # a thin vessel to the nearest main chamber
        near = min(range(len(WARDS)), key=lambda i: math.hypot(ward(i)[6] - x, ward(i)[7] - y))
        side_vessel(x, y, Z + 0.34, near, sideart)
        # the pod: a dim, calm floor in a thick glossy rim with a glowing lining
        sphere((x, y, Z + 0.18), POD_R * 0.98, floor, scale=(1, 1, 0.1), seg=64)
        torus((x, y, Z + 0.3), POD_R, 0.1, skinm, scale=(1, 1, 1.0), seg=72, mseg=18)
        torus((x, y, Z + 0.27), POD_R * 0.84, 0.022, lining, seg=72, mseg=8)
        ring = [(x + math.cos(a_) * POD_R * 0.68, y + math.sin(a_) * POD_R * 0.68, a_)
                for a_ in [k * 2 * math.pi / 7 + 0.4 for k in range(7)]]
        if name == 'allergy':
            m = skin('pollen', '#f6d050', lo='#d89a20', hi='#fff0a8', deep='#8a5a08', sss=0.5, coat=0.6, rim=0.5,
                     rim_col='#fff4c0', bump=0.0, grad='local', emit=0.25, emit_col='#ffd040', cavity=0.3, sheen=0.6,
                     sheen_col='#fff8d0')
            fuzz = skin('pfuzz', '#ffe27a', lo='#f0b030', hi='#fff6c8', sss=0.5, coat=0.3, rough=0.6, rim=0.6,
                        rim_col='#fffbe0', bump=0.0, grad='local', emit=0.3, emit_col='#ffe060', cavity=0.2, sheen=0.8)
            for k, (px, py, a_) in enumerate(ring[:6]):
                fluffy_pollen((px, py, Z + 0.3), rng.uniform(0.05, 0.062), m, fuzz)
            for k in range(8):                       # a little pollen cloud drifting off the pod
                a_ = rng.uniform(0, 2 * math.pi); q = rng.uniform(1.3, 1.9)
                fluffy_pollen((x + math.cos(a_) * POD_R * q, y + math.sin(a_) * POD_R * q, Z + 0.5),
                              rng.uniform(0.02, 0.03), m, fuzz)
        elif name == 'tumor':
            m = skin('growth', '#c878b4', lo='#8a3c80', hi='#f2bede', deep='#3a0c38', sss=0.6, sss_scale=0.1, coat=0.95,
                     rim=0.45, rim_col='#ffd8f0', bump=0.18, bump_scale=14, grad='local', cavity=0.7, cells=0.4,
                     cells_scale=18, emit=0.12, emit_col='#e070c0')
            for k, (px, py, a_) in enumerate(ring[:6]):
                els = [((px, py, Z + 0.27), 0.08, (1, 1, 0.8))]
                for j in range(3):
                    aa = rng.uniform(0, 2 * math.pi)
                    els.append(((px + math.cos(aa) * 0.065, py + math.sin(aa) * 0.065, Z + 0.26),
                                rng.uniform(0.042, 0.058), (1, 1, 0.8)))
                ms.metaball(els, m, res=0.011)
        elif name == 'thrombosis':
            vk = skin('knot', '#a8263e', lo='#6a0e22', hi='#e0566c', deep='#2a0410', sss=0.5, coat=0.95, coat_rough=0.05,
                      rim=0.45, rim_col='#ff9aac', bump=0.0, grad='local', cavity=0.4, emit=0.1, emit_col='#ff4060')
            clot = skin('clot', '#7a1428', lo='#4a0816', hi='#b8344a', deep='#1e0208', sss=0.4, coat=0.9, rim=0.35,
                        rim_col='#ff8098', bump=0.2, bump_scale=14, grad='local', cavity=0.5)
            fib = skin('fibrin', '#f6e6c8', lo='#d8bc90', hi='#fffaf0', coat=0.8, rim=0.4, bump=0.0, grad='local',
                       cavity=0.2, emit=0.12, emit_col='#ffe8c0')
            # a knotted vessel: two strands braided into a wreath around the rim
            for k in (0, 1):
                pts = []
                for j in range(97):
                    th = 2 * math.pi * j / 96 + 0.3
                    rr = POD_R * 0.7 + 0.05 * math.cos(4 * th + k * math.pi)
                    pts.append(Vector((x + math.cos(th) * rr, y + math.sin(th) * rr,
                                       Z + 0.3 + 0.035 * math.sin(4 * th + k * math.pi))))
                sweep(pts, 0.032, vk, sides=12, per=1, smooth_path=False)
            # clots lodged in the knot, netted with fibrin (one sits on the strands' seam)
            for k in range(4):
                th = k * math.pi / 2 + 0.3
                px, py = x + math.cos(th) * POD_R * 0.7, y + math.sin(th) * POD_R * 0.7
                ms.metaball([((px, py, Z + 0.32), 0.07, (1.3, 1, 0.75), th + math.pi / 2),
                             ((px + 0.03, py - 0.02, Z + 0.33), 0.05, (1, 1, 0.75))], clot, res=0.01)
                for j in range(2):
                    aa = th + math.pi / 2 + (j - 0.5) * 1.1
                    uu = Vector((math.cos(aa), math.sin(aa), 0))
                    sweep([Vector((px, py, Z + 0.36)) - uu * 0.1, Vector((px, py, Z + 0.39)),
                           Vector((px, py, Z + 0.36)) + uu * 0.1], 0.007, fib, sides=6, per=4)
        elif name == 'autoimmune':
            cellm = skin('tcell', '#5ad8c0', lo='#24a08e', hi='#c4fff0', deep='#0c5a52', sss=0.55, coat=0.95,
                         coat_rough=0.05, rim=0.5, rim_col='#d8fff6', bump=0.0, grad='local', cavity=0.3, emit=0.12,
                         emit_col='#5af0d0')
            spike = skin('tspike', '#c8fff0', lo='#7ae8d0', hi='#ffffff', coat=0.9, rim=0.4, bump=0.0, grad='local',
                         cavity=0.2)
            spark = glow_mat('spark', '#ff8a5a', 3.0, core='#fff0e0')
            # three pairs of teal immune cells locked in a fight around the rim, sparks flying between them
            for k in range(3):
                th = k * 2 * math.pi / 3 + 0.5
                tv = Vector((-math.sin(th), math.cos(th), 0))
                rv = Vector((math.cos(th), math.sin(th), 0))
                c0 = Vector((x, y, Z + 0.3)) + rv * POD_R * 0.68
                for sgn in (-1, 1):
                    cpos = c0 + tv * 0.085 * sgn
                    sphere(cpos, 0.062, cellm, scale=(1, 1, 0.8), seg=24)
                    for j in (-1, 0, 1):                 # spikes thrust at the opponent
                        dd = (-tv * sgn + rv * 0.45 * j).normalized()
                        crystal(cpos + dd * 0.05, cpos + dd * 0.1, 0.014, spike, spark, sides=4)
                sphere(c0 + Vector((0, 0, 0.03)), 0.026, spark, seg=14)
                for j in range(3):
                    aa = rng.uniform(0, 2 * math.pi)
                    sphere(c0 + Vector((math.cos(aa) * 0.05, math.sin(aa) * 0.05, 0.05)), 0.009, spark, seg=8)
        # a soft glow of the ward's colour on the pod
        ld = bpy.data.lights.new('podlight', 'POINT'); ld.energy = 9; ld.color = ms.rgb(col); ld.shadow_soft_size = 0.3
        o = ms.link(bpy.data.objects.new('podlight', ld)); o.location = (x, y, Z + 1.1)


# ================================================================ the artery linking the wards in order
def build_artery(rng):
    art = skin('artery', '#f2708e', lo='#c8406a', hi='#ffb0c4', deep='#7a1a40', sss=0.5, coat=0.9, rim=0.45,
               rim_col='#ffc0d0', bump=0.0, grad='local', emit=0.22, emit_col='#ff5a86', cavity=0.3)
    pulse = glow_mat('pulse', '#ff8aac', 1.4, core='#ffc8d8')
    junction = skin('junction', '#ffb4c8', lo='#e07090', hi='#ffe6ee', sss=0.5, coat=0.9, rim=0.4, bump=0.0,
                    grad='local', emit=0.3, emit_col='#ff90b0')
    for i in range(len(WARDS) - 1):
        _, x0, y0, c0, rx0, ry0, cx0, cy0 = ward(i)
        _, x1, y1, c1, rx1, ry1, cx1, cy1 = ward(i + 1)
        A = np.array([x0, y0]); B = np.array([x1, y1])
        d = B - A; L = np.linalg.norm(d); u = d / L; nrm = np.array([-u[1], u[0]])
        def rim_exit(cx, cy, rx, ry, dirv):
            a = math.atan2(dirv[1] / ry, dirv[0] / rx)
            return np.array([cx + math.cos(a) * rx * 1.0, cy + math.sin(a) * ry * 1.0])
        P0 = rim_exit(cx0, cy0, rx0, ry0, u)
        P1 = rim_exit(cx1, cy1, rx1, ry1, -u)
        pts = []
        sgn = 1 if i % 2 == 0 else -1
        for s in np.linspace(0, 1, 7):
            p = P0 + (P1 - P0) * s + nrm * sgn * 0.28 * math.sin(s * 2 * math.pi)
            pts.append(Vector((p[0], p[1], 0.04)))
        sweep(pts, 0.075, art, sides=16, per=8)
        k = 0.5 * (len(pts) - 1); a = int(k); f = k - a
        p = pts[a].lerp(pts[min(a + 1, len(pts) - 1)], f)
        sphere(p + Vector((0, 0, 0.01)), 0.085, pulse, scale=(1.3, 1, 0.6), seg=20)

# ================================================================ space backdrop
def build_space():
    m = bpy.data.materials.new('space')
    try: m.use_nodes = True
    except Exception: pass
    nt = m.node_tree; N = nt.nodes; L = nt.links.new
    for n in list(N):
        N.remove(n)
    out = N.new('ShaderNodeOutputMaterial'); em = N.new('ShaderNodeEmission')
    L(em.outputs[0], out.inputs['Surface'])
    geo = N.new('ShaderNodeNewGeometry')
    sep = N.new('ShaderNodeSeparateXYZ'); L(geo.outputs['Position'], sep.inputs[0])
    gy = N.new('ShaderNodeMapRange'); L(sep.outputs['Y'], gy.inputs['Value'])
    gy.inputs['From Min'].default_value = 6.0; gy.inputs['From Max'].default_value = -6.0
    ramp = N.new('ShaderNodeValToRGB'); L(gy.outputs[0], ramp.inputs[0])
    ramp.color_ramp.elements[0].color = hexc('#1b1530'); ramp.color_ramp.elements[1].color = hexc('#2a1d3a')
    # nebula haze
    nz = N.new('ShaderNodeTexNoise'); nz.inputs['Scale'].default_value = 0.16; nz.inputs['Detail'].default_value = 5
    nz.inputs['Roughness'].default_value = 0.6
    L(geo.outputs['Position'], nz.inputs['Vector'])
    nm = N.new('ShaderNodeMapRange'); L(nz.outputs[0], nm.inputs['Value'])
    nm.inputs['From Min'].default_value = 0.5; nm.inputs['From Max'].default_value = 0.75
    nm.inputs['To Min'].default_value = 0.0; nm.inputs['To Max'].default_value = 0.55
    nz2 = N.new('ShaderNodeTexNoise'); nz2.inputs['Scale'].default_value = 0.29
    L(geo.outputs['Position'], nz2.inputs['Vector'])
    nramp = N.new('ShaderNodeValToRGB'); L(nz2.outputs[0], nramp.inputs[0])
    nramp.color_ramp.elements[0].color = hexc('#4a2a6a'); nramp.color_ramp.elements[1].color = hexc('#6a3060')
    mix = N.new('ShaderNodeMixRGB'); mix.blend_type = 'SCREEN'
    L(nm.outputs[0], mix.inputs['Factor']); L(ramp.outputs['Color'], mix.inputs['Color1'])
    L(nramp.outputs['Color'], mix.inputs['Color2'])
    # stars: a few soft points
    vo = N.new('ShaderNodeTexVoronoi'); vo.inputs['Scale'].default_value = 1.6
    L(geo.outputs['Position'], vo.inputs['Vector'])
    sel = N.new('ShaderNodeSeparateColor'); L(vo.outputs['Color'], sel.inputs[0])
    gate = N.new('ShaderNodeMath'); gate.operation = 'GREATER_THAN'; gate.inputs[1].default_value = 0.62
    L(sel.outputs[0], gate.inputs[0])
    sz = N.new('ShaderNodeMapRange'); L(vo.outputs['Distance'], sz.inputs['Value'])
    sz.inputs['From Min'].default_value = 0.0; sz.inputs['From Max'].default_value = 0.05
    sz.inputs['To Min'].default_value = 1.0; sz.inputs['To Max'].default_value = 0.0
    sz.interpolation_type = 'SMOOTHSTEP'
    st = N.new('ShaderNodeMath'); st.operation = 'MULTIPLY'; L(sz.outputs[0], st.inputs[0]); L(gate.outputs[0], st.inputs[1])
    br = N.new('ShaderNodeMath'); br.operation = 'MULTIPLY'; L(st.outputs[0], br.inputs[0]); L(sel.outputs[1], br.inputs[1])
    stc = N.new('ShaderNodeMixRGB'); stc.blend_type = 'ADD'
    L(br.outputs[0], stc.inputs['Factor']); L(mix.outputs['Color'], stc.inputs['Color1'])
    stc.inputs['Color2'].default_value = hexc('#f4e8ff')
    L(stc.outputs['Color'], em.inputs['Color']); em.inputs['Strength'].default_value = 1.0
    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=1.0)
    bmesh.ops.scale(bm, vec=(9.5, 7.0, 1), verts=bm.verts)
    bmesh.ops.translate(bm, vec=(0, 0, -3), verts=bm.verts)
    o = ms.obj_from_bm(bm, m, 'space')
    try:
        o.visible_shadow = False
    except Exception:
        pass

# ================================================================ render + bloom
def setup(samples):
    sc = bpy.context.scene
    sc.render.engine = 'CYCLES'
    cy = sc.cycles
    cy.device = 'CPU'; cy.samples = samples; cy.use_adaptive_sampling = True; cy.adaptive_threshold = 0.02
    cy.use_denoising = True
    cy.max_bounces = 8; cy.diffuse_bounces = 3; cy.glossy_bounces = 3; cy.transmission_bounces = 8
    cy.filter_width = 1.2
    sc.render.resolution_x = PX_W; sc.render.resolution_y = PX_H; sc.render.resolution_percentage = 100
    sc.render.film_transparent = False
    sc.render.image_settings.file_format = 'PNG'; sc.render.image_settings.color_mode = 'RGB'
    sc.view_settings.view_transform = 'Standard'
    wd = bpy.data.worlds.new('w')
    try: wd.use_nodes = True
    except Exception: pass
    ms.node_of(wd.node_tree, 'BACKGROUND').inputs[0].default_value = (0.42, 0.3, 0.55, 1)
    ms.node_of(wd.node_tree, 'BACKGROUND').inputs[1].default_value = 0.22
    sc.world = wd
    ms.sun('key', (-1.0, 1.0, 1.4), 2.3, (1.0, 0.95, 0.92), angle=10)
    ms.sun('fill', (0.8, -0.6, 1.2), 0.35, (0.75, 0.7, 1.0), angle=30)
    ms.sun('rim', (1.0, -1.0, 0.3), 1.2, (1.0, 0.8, 0.9), angle=8)
    for i in range(len(WARDS) - 1):
        n, x, y, c, rx, ry, cx, cy = ward(i)
        if n == 'bacteremia':
            continue
        ld = bpy.data.lights.new('wl', 'POINT'); ld.energy = 30; ld.color = ms.rgb(c); ld.shadow_soft_size = 0.5
        o = ms.link(bpy.data.objects.new('wl', ld)); o.location = (cx, cy, 1.4)
    cd = bpy.data.cameras.new('cam'); cd.type = 'ORTHO'; cd.ortho_scale = WW
    cd.clip_start = 0.1; cd.clip_end = 100
    co = ms.link(bpy.data.objects.new('cam', cd)); co.location = (0, 0, 30)
    sc.camera = co

def box_blur(a, r):
    r = max(1, int(r))
    for axis in (0, 1):
        c = np.cumsum(np.pad(a, [(r + 1, r) if k == axis else (0, 0) for k in range(3)], mode='edge'), axis=axis)
        if axis == 0:
            a = (c[2 * r + 1:] - c[:-2 * r - 1]) / (2 * r + 1)
        else:
            a = (c[:, 2 * r + 1:] - c[:, :-2 * r - 1]) / (2 * r + 1)
    return a

def bloom(path):
    img = bpy.data.images.load(path)
    W, H = img.size
    px = np.empty(W * H * 4, np.float32); img.pixels.foreach_get(px)
    a = px.reshape(H, W, 4)[:, :, :3].copy()
    lum = a.max(axis=2)
    bright = a * np.clip((lum - 0.72) / 0.28, 0, 1)[..., None]
    glow = np.zeros_like(a)
    for r, k in ((4, 0.4), (14, 0.35), (40, 0.3)):
        b = bright
        for _ in range(3):
            b = box_blur(b, r)
        glow += b * k
    out = 1 - (1 - a) * (1 - np.clip(glow, 0, 1))
    yy, xx = np.mgrid[0:H, 0:W]
    d = np.sqrt(((xx - W / 2) / (W / 2)) ** 2 + ((yy - H / 2) / (H / 2)) ** 2)
    out *= (1 - 0.16 * np.clip(d - 0.75, 0, 1))[..., None]
    px.reshape(H, W, 4)[:, :, :3] = np.clip(out, 0, 1)
    img.pixels.foreach_set(px)
    img.filepath_raw = path; img.file_format = 'PNG'
    img.save()

def main():
    argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
    samples = 64
    out = os.path.join(ROOT, 'assets', 'branding', 'ark_map.png')
    if '--samples' in argv: samples = int(argv[argv.index('--samples') + 1])
    if '--out' in argv: out = argv[argv.index('--out') + 1]
    if '--scale' in argv:
        global PX_W, PX_H
        s = float(argv[argv.index('--scale') + 1]); PX_W = int(1600 * s); PX_H = int(1200 * s)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    ms.ZMAPS.clear()
    rng = random.Random(7)
    build_space()
    build_interior()
    build_hull()
    build_exterior(rng)
    build_artery(rng)
    ward_cold(rng); ward_bacteremia(rng); ward_poisoning(rng); ward_smoke(rng)
    ward_sugar(rng); ward_plaque(rng); ward_heart(rng)
    build_pods(random.Random(23))
    setup(samples)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    bpy.context.scene.render.filepath = out
    bpy.ops.render.render(write_still=True)
    bloom(out)
    print('rendered ark map ->', out)

main()
