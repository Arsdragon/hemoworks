"""HEMOWORKS main-menu background paintings (Blender 5.0 headless, EEVEE).

  blender -b --factory-startup -P tools/blender/make_menu.py -- <ids...|all> --raw DIR [--pct 50] [--samples 96]
  python tools/blender/menu_post.py <ids...|all> --raw DIR          # -> assets/branding/menu/menu_0N.png

ids: menu_01 (the Host in space)  menu_02 (heart chamber)  menu_03 (defence line)
     menu_04 (lung reef)          menu_05 (bloodstream)    menu_06 (genome)

How the menu shows them (scripts/ui/main_menu.gd): a box from 27 % of the screen width to the right edge, full
height, KEEP_ASPECT_COVERED -> on a 16:9 screen ~13.5 % of the image is cropped on each side; the box fades in over its
left 26 % (up to ~32 % of the image width), the top 12 % and the bottom 15 %. So every subject sits in roughly
x 35-80 %, y 15-80 % of the frame, slightly right of centre, and the left stays calm and dark (white button text).

Reuses make_wards.py (scene helpers, materials, EEVEE setup, beauty + depth render) and make_sprites.py models.
"""
import bpy, bmesh, sys, os, math, random, builtins, importlib.util, time
from mathutils import Vector, Matrix, Euler, noise

builtins.PW_IMPORT = True
builtins.PW_WARDS_IMPORT = True
HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location('mw', os.path.join(HERE, 'make_wards.py'))
mw = importlib.util.module_from_spec(_spec); _spec.loader.exec_module(mw)
ms = mw.ms
skin, glow_mat, sphere, sweep, shard = ms.skin, ms.glow_mat, ms.sphere, ms.sweep, ms.shard
nd, math_, maprange, mixc, ramp, noise_tex, voronoi = mw.nd, mw.math_, mw.maprange, mw.mixc, mw.ramp, mw.noise_tex, mw.voronoi
V = Vector


# ================================================================ shared bits
def space_world(strength=1.0, warm=0.0):
    """Deep plum space: a soft nebula (violet, a little teal and rose), fine stars and a few bright ones."""
    w = bpy.data.worlds.new('space')
    try: w.use_nodes = True
    except Exception: pass
    t = w.node_tree
    bg = ms.node_of(t, 'BACKGROUND')
    tc = nd(t, 'ShaderNodeTexCoord'); D = tc.outputs['Generated']
    neb = noise_tex(t, D, 1.4, 8.0, 0.62)
    col = ramp(t, neb, [(0.32, '#050310'), (0.48, '#140a28'), (0.6, '#2e1850'), (0.72, '#5a2a68'), (0.82, '#8a4a7a')])
    teal = maprange(t, noise_tex(t, D, 2.6, 6.0, 0.6), 0.6, 0.78, 0.0, 0.35)
    col = mixc(t, teal, col, '#163a4c')
    if warm:
        col = mixc(t, maprange(t, noise_tex(t, D, 0.9, 3.0, 0.5), 0.55, 0.8, 0.0, warm), col, '#5a2a3a')
    def stars(scale, thr, size, gain):
        d = voronoi(t, D, scale, 'F1')
        rv = voronoi(t, D, scale, 'F1', out='Color')
        sc = nd(t, 'ShaderNodeSeparateColor'); t.links.new(rv, sc.inputs[0])
        on = math_(t, 'GREATER_THAN', sc.outputs[0], thr)
        return math_(t, 'MULTIPLY', math_(t, 'MULTIPLY', maprange(t, d, 0.0, size, 1.0, 0.0), on), gain)
    st = math_(t, 'ADD', stars(260.0, 0.8, 0.045, 0.9), stars(70.0, 0.94, 0.03, 2.5))
    col = mixc(t, math_(t, 'MINIMUM', st, 1.0), col, '#f2ecff')
    t.links.new(col, bg.inputs['Color'])
    bg.inputs['Strength'].default_value = strength
    bpy.context.scene.world = w
    return w

def pastel_skin(name, col, emit=0.08):
    return skin(name, col, lo=ms.tint(col, -0.35), hi=ms.tint(col, 0.45), deep=ms.tint(col, -0.75), sss=0.45,
                coat=0.85, coat_rough=0.08, rim=0.5, rim_col='#ffffff', bump=0.0, grad='local', cavity=0.25,
                emit=emit, emit_col=col)

def coral(rng, p, d, L, r, depth, mats, tipm, tip_scale=1.7, spread=(0.45, 0.8)):
    """A branching coral twig with pearl tips (the Host's back fringe, the lung reef)."""
    d = d.normalized()
    ref = V((0, 0, 1)) if abs(d.z) < 0.95 else V((1, 0, 0))
    perp = d.cross(ref).normalized(); perp2 = d.cross(perp).normalized()
    end = p + d * L
    mid = p + d * (L * 0.5) + perp * rng.uniform(-0.12, 0.12) * L
    m = mats if not isinstance(mats, (list, tuple)) else rng.choice(mats)
    sweep([p, mid, end], [r, r * 0.8], m, sides=10, per=5)
    if depth == 0:
        if tipm is not None:
            sphere(end, r * tip_scale, tipm, seg=14)
        return [end]
    tips = []
    n = rng.randint(2, 3)
    for k in range(n):
        a = 2 * math.pi * k / n + rng.uniform(-0.5, 0.5)
        q = perp * math.cos(a) + perp2 * math.sin(a)
        nd_ = (d + q * rng.uniform(*spread)).normalized()
        tips += coral(rng, end, nd_, L * rng.uniform(0.6, 0.76), r * 0.72, depth - 1, m, tipm, tip_scale, spread)
    return tips

def beam_mat(name, col, strength=0.6):
    """A soft additive light shaft: fully transparent plus a glow that is strongest face-on and fades at the edges."""
    m = bpy.data.materials.new(name)
    try: m.use_nodes = True
    except Exception: pass
    t = m.node_tree; t.nodes.clear()
    out = nd(t, 'ShaderNodeOutputMaterial')
    tr = nd(t, 'ShaderNodeBsdfTransparent'); tr.inputs['Color'].default_value = (1, 1, 1, 1)
    em = nd(t, 'ShaderNodeEmission'); em.inputs['Color'].default_value = ms.hexc(col)
    lw = nd(t, 'ShaderNodeLayerWeight'); lw.inputs['Blend'].default_value = 0.5
    f = math_(t, 'POWER', math_(t, 'SUBTRACT', 1.0, lw.outputs['Facing'], clamp=True), 2.5)
    t.links.new(math_(t, 'MULTIPLY', f, strength), em.inputs['Strength'])
    add = nd(t, 'ShaderNodeAddShader')
    t.links.new(tr.outputs[0], add.inputs[0]); t.links.new(em.outputs[0], add.inputs[1])
    t.links.new(add.outputs[0], out.inputs['Surface'])
    try: m.use_transparent_shadow = True
    except Exception: pass
    return m

def ground_s(mat, **kw):
    g = mw.ground(mat, **kw)
    return g, mw.surf_of([g])


# ================================================================ menu_01: the Host in deep space
def host_model():
    """The Host: a plump bean of a living ship (tail at -X, head at +X), pink translucent hull with pearl rows,
    a pastel coral fringe along the back, lilac tentacles trailing below, translucent fins, a teal eye and the
    warm glow of its heart showing through the skin near the head (as on the ship map)."""
    from mathutils.bvhtree import BVHTree
    rng = random.Random(7)
    hull = skin('hull', '#f4b0c2', lo='#d6789a', hi='#ffe0ea', deep='#8a2a52', sss=0.75, sss_scale=0.3, coat=0.45,
                coat_rough=0.3, rim=0.5, rim_col='#ffd6e4', rim_pow=2.0, bump=0.22, bump_scale=0.9, mottle=0.2, spec=0.25,
                mottle_scale=0.22, cavity=0.45, ao_dist=1.4, cells=0.3, cells_scale=0.7,
                glows=[((7.0, -0.6), 5.6, '#ff6a3c', 2.0), ((7.0, -0.6), 2.8, '#ffb070', 1.6)])
    elems = [((-11.4, 0.0, -0.3), 1.7, (1.25, 0.72, 0.55)),
             ((-8.4, 0.0, -0.1), 3.0, (1.1, 0.82, 0.58)),
             ((-4.0, 0.0, 0.15), 4.2, (1.15, 0.9, 0.62)),
             ((0.8, 0.0, -0.25), 3.5, (1.05, 0.86, 0.56)),
             ((6.2, 0.0, 0.1), 5.0, (1.12, 0.95, 0.64)),
             ((9.8, 0.0, 0.0), 3.3, (1.0, 0.9, 0.62))]
    b = ms.metaball(elems, hull, res=0.13)
    ms.relax(b, 2, 0.5)
    ms.lumpy(b, 0.1, 0.4, 3)
    bpy.context.view_layer.update()
    bvh = BVHTree.FromObject(b, bpy.context.evaluated_depsgraph_get())
    def hit(origin, direction):
        loc, nrm, idx, dist = bvh.ray_cast(V(origin), V(direction).normalized())
        return (loc, nrm) if loc is not None else (None, None)
    # pearl rows along the flanks
    pearl = glow_mat('pearl', '#fff0e8', 0.42, core='#ffffff')
    for side in (-1, 1):
        for zrow, step, pr in ((0.1, 0.62, 0.13), (1.6, 0.95, 0.1), (-1.4, 0.95, 0.1)):
            x = -12.8
            while x < 12.9:
                loc, nrm = hit((x, side * 40, zrow), (0, -side, 0))
                if loc is not None and abs(nrm.y) > 0.3:
                    sphere(loc + nrm * 0.04, pr, pearl, seg=12)
                x += step
    # pastel coral fringe along the back
    cmats = [pastel_skin('cor%d' % i, c) for i, c in enumerate(('#c9a6e6', '#9edcc4', '#f2c690', '#f2a6c2'))]
    tipm = glow_mat('ctip', '#fffaf2', 1.1, core='#ffffff')
    x = -11.2
    while x < 11.0:
        y = rng.uniform(-1.8, 1.8)
        loc, nrm = hit((x, y, 40), (0, 0, -1))
        if loc is not None:
            d = (nrm * 0.45 + V((0, 0, 1))).normalized()
            coral(rng, loc - d * 0.2, d, rng.uniform(1.0, 1.7), rng.uniform(0.11, 0.15), rng.choice((2, 2, 3)),
                  rng.choice(cmats), tipm)
        x += rng.uniform(0.85, 1.5)
    # lilac tentacles trailing back below
    tm = skin('tent', '#c6a0e2', lo='#8a62b8', hi='#eadcff', deep='#3a1e6a', sss=0.5, coat=0.8, rim=0.5,
              rim_col='#f0e4ff', bump=0.0, grad='local', cavity=0.2)
    ttip = glow_mat('ttip', '#ffffff', 1.3, core='#ffffff')
    x = -9.4
    while x < 9.2:
        y = rng.uniform(-1.8, 1.8)
        loc, nrm = hit((x, y, -40), (0, 0, 1))
        if loc is not None:
            L = rng.uniform(4.0, 6.6); ph = rng.uniform(0, 6)
            pts = [loc + V((0, 0, 0.3))]
            for k in range(1, 7):
                t = k / 6
                pts.append(loc + V((-2.0 * t * t * L / 5, 0.5 * math.sin(ph + t * 4.0) * t, -L * t)))
            sweep(pts, lambda t: 0.26 * (1 - 0.8 * t) + 0.02, tm, sides=12, per=5)
            sphere(pts[-1], 0.1, ttip, seg=10)
        x += rng.uniform(1.0, 1.5)
    # translucent ribbed fins: a tail fan and fins below the belly
    finm = mw.veil('fin', '#ffc4d4', '#ff94b4', alpha=0.35, edge_alpha=0.9, emit=0.35, emit_col='#ffa0bc',
                   rough=0.25, coat=0.6)
    ribm = skin('rib', '#ffd8e4', lo='#f096b4', hi='#ffffff', sss=0.4, coat=0.8, rim=0.5, bump=0.0, grad='local')
    def fin(base, d, length, width):
        d = V(d).normalized(); base = V(base)
        q = d.to_track_quat('X', 'Z')
        sphere(base + d * length * 0.5, 1.0, finm, scale=(length * 0.5, 0.06, width * 0.5), rot=q.to_euler(), seg=40)
        up = q @ V((0, 0, 1))
        for k in range(5):
            f = (k / 4 - 0.5) * 2
            e = base + d * length * (0.86 - 0.12 * abs(f)) + up * width * 0.34 * f
            sweep([base + d * 0.2, (base + d * 0.2 + e) / 2 + up * f * 0.15, e], [0.07, 0.03], ribm, sides=8, per=4)
    fin((-12.4, 0.0, 0.2), (-1.0, 0.0, 0.62), 4.6, 2.0)
    fin((-12.4, 0.0, -0.2), (-1.0, 0.0, -0.5), 4.0, 1.8)
    fin((-1.2, -3.0, -2.0), (-0.75, -0.45, -0.6), 3.4, 1.4)
    fin((5.2, -3.6, -2.0), (-0.6, -0.55, -0.65), 3.0, 1.2)
    fin((-1.2, 3.0, -2.0), (-0.75, 0.45, -0.6), 3.4, 1.4)
    # the eye at the head end, looking forward
    loc, nrm = hit((11.4, -40, 0.9), (0, 1, 0))
    if loc is not None:
        rot = nrm.to_track_quat('Z', 'Y').to_euler()
        ring = skin('eyering', '#f6f0f4', lo='#d8c8d8', hi='#ffffff', sss=0.4, coat=1.0, rim=0.3, bump=0.0,
                    grad='local', cavity=0.3)
        iris = skin('iris', '#78d6ea', lo='#2a86a6', hi='#d4f8ff', deep='#0e4a66', sss=0.4, coat=1.0, coat_rough=0.03,
                    rim=0.45, rim_col='#e0fbff', emit=0.3, emit_col='#68d0e8', bump=0.0, grad='local', cavity=0.2)
        pupil = skin('pupil', '#162838', lo='#0a141e', hi='#3a5a70', sss=0.0, coat=1.0, coat_rough=0.02, rim=0.2,
                     bump=0.0, grad='local', cavity=0.1)
        ms.torus(tuple(loc + nrm * 0.06), 0.74, 0.17, ring, normal=tuple(nrm), seg=48, mseg=12)
        sphere(loc + nrm * 0.02, 0.68, iris, scale=(1, 1, 0.58), rot=rot, seg=40)
        sphere(loc + nrm * 0.33, 0.3, pupil, scale=(1, 1, 0.42), rot=rot, seg=28)
        sphere(loc + nrm * 0.48 + V((-0.12, -0.04, 0.22)), 0.08, mw.emissive('eyehl', '#ffffff', 6.0), seg=12)


def menu_01():
    """The Host from outside: the whole living ship drifting in deep space, heart glowing through the skin."""
    rng = random.Random(211)
    space_world(0.85, warm=0.3)
    mw.place(host_model, (0, 0, 0), 1.0, rot=math.radians(-24), tilt=(math.radians(-6), math.radians(3)))
    cam = mw.cam_orbit((1.6, 0.0, 0.0), 52.0, 12, 0, lens=35, focus=(4.0, -3.0, 0.5), fstop=11.0, shift=(-0.04, 0.03))
    bpy.context.view_layer.update()
    M = cam.matrix_world.to_3x3()
    sd = (M @ V((math.tan(math.radians(-7.5)), math.tan(math.radians(11.0)), -1.0))).normalized()
    star = mw.emissive('star', '#fff2d8', 60.0)
    mw.no_shadow(sphere(tuple(cam.location + sd * 300), 1.1, star, seg=32))
    corona = mw.veil('corona', '#ffd6a0', '#ffd6a0', alpha=0.25, edge_alpha=0.0, emit=3.0, emit_col='#ffcc90', rough=1.0)
    mw.no_shadow(sphere(tuple(cam.location + sd * 301), 4.0, corona, seg=32))
    ms.sun('starlight', tuple(sd), 1.0, (1.0, 0.86, 0.7), angle=6.0)
    ms.sun('fill', (-0.5, -1.0, 0.6), 1.1, (0.98, 0.8, 0.92), angle=25)
    ms.sun('rim', (-0.2, 1.0, 0.8), 1.4, (0.78, 0.66, 1.0), angle=8)
    # a little drifting matter around it (no gore, just glittering dust and two tiny ice-spores far behind)
    dust = mw.emissive('dust', '#e8d8ff', 2.5)
    for i in range(70):
        p = V((rng.uniform(-30, 45), rng.uniform(0, 60), rng.uniform(-14, 20)))
        mw.no_shadow(sphere(tuple(p), rng.uniform(0.03, 0.07), dust, seg=6))


# ================================================================ menu_02: the heart chamber
def menu_02():
    """The heart chamber: the heart beating among glowing vessels that branch to organs; calm and warm."""
    rng = random.Random(223)
    tis = mw.tissue_mat('tissue', '#ffd6c4', '#f0a2a2', mot=('#ffffff', '#ffd8b4'), mot_amt=0.4, cell=1.6,
                        membrane='#fff0cc', mem_amt=0.35, mem_glow=0.12, var='#ffbc9c', var_amt=0.3,
                        nuclei=('#f4a890', 0.12, 0.3), emit_col='#ff9078', emit=0.03, sss=0.35)
    g, S = ground_s(tis, disp=0.6)
    # the chamber: warm haze and drifting lights in the distance, soft mounds of tissue rising at its edges
    vm = mw.vessel_skin('vess', '#f27896')
    bead = glow_mat('bead', '#ffd0b8', 2.6, core='#fff6ea')
    for (x, y, r, sx, sy, sz) in ((-22, 44, 12, 1.5, 1.0, 0.7), (4, 58, 16, 1.8, 1.0, 0.6), (30, 46, 13, 1.4, 1.0, 0.7),
                                  (40, 20, 11, 1.0, 1.4, 0.6), (-32, 16, 10, 1.0, 1.5, 0.6)):
        sphere((x, y, S.z(x, y, 0.0) - r * sz * 0.35), r, tis, scale=(sx, sy, sz), seg=64)
    lamp = [glow_mat('lamp%d' % i, c, 1.3, core='#ffe8d8') for i, c in enumerate(('#ffc890', '#ff9cb8', '#ffe0a0'))]
    for i in range(20):                                  # floating lights far behind: soft bokeh
        p = (rng.uniform(-10, 34), rng.uniform(26, 60), rng.uniform(3.0, 14.0))
        mw.no_shadow(sphere(p, rng.uniform(0.3, 0.7), rng.choice(lamp), seg=16))
    # the heart on a soft mound, with the faint rings of its beat
    HX, HY = 4.6, 5.6
    sphere((HX, HY, S.z(HX, HY, 0.0) - 1.4), 3.4, tis, scale=(1.7, 1.6, 0.6), seg=48)
    heart = mw.place(ms.m_heart, (HX, HY, S.z(HX, HY, 0.0) + 0.75), 4.6, rot=0.1)
    mw.boost(heart, 1.7)
    ring = mw.veil('beat', '#ffb4c0', '#ffb4c0', alpha=0.5, edge_alpha=0.1, emit=1.6, emit_col='#ff9cb0', rough=1.0)
    mw.no_shadow(ms.torus((HX, HY, S.z(HX, HY, 0.0) + 0.6), 6.6, 0.08, ring, seg=96, mseg=10))
    mw.point((HX, HY - 4.0, 5.0), (1.0, 0.72, 0.58), 900, 2.5)
    mw.point((HX, HY + 2.0, 1.2), (1.0, 0.55, 0.45), 300, 1.5)
    organs = [(ms.m_lung, (8.6, 18.6), 3.0, -0.2), (ms.m_liver, (13.0, 10.2), 2.5, 0.3), (ms.m_gut, (-3.4, 15.6), 2.6, 0.1)]
    for fn, (x, y), sc, r_ in organs:
        mw.place(fn, (x, y, S.z(x, y, 0.0) + 0.2), sc, rot=r_)
    def vessel(pts, r, beads=True):
        P = [V((x, y, S.z(x, y, 0.0) + r * 0.75)) for x, y in pts]
        sweep(P, r, vm, sides=24, per=12)
        if beads:
            pp = ms.catmull(P, 12)
            for i in range(3, len(pp) - 2, 6):
                mw.no_shadow(sphere(pp[i] + V((0, 0, r * 0.85)), r * 0.32, bead, scale=(1, 1, 0.7), seg=12))
    vessel([(HX + 1.0, HY + 3.2), (6.8, 12.8), (8.0, 16.0)], 0.5)           # to the lung
    vessel([(HX + 3.2, HY + 0.8), (9.0, 8.4), (10.8, 9.6)], 0.46)           # to the liver
    vessel([(HX - 2.6, HY + 2.8), (-0.2, 11.6), (-2.2, 14.0)], 0.44)        # to the gut
    vessel([(HX + 1.0, HY - 2.8), (8.0, -2.0), (13.0, -4.0), (20.0, -5.0)], 0.32)
    vessel([(9.0, 8.4), (12.0, 6.0), (16.0, 4.0), (22.0, 3.0)], 0.26)
    vessel([(6.8, 12.8), (4.0, 17.0), (2.0, 23.0)], 0.28)
    mw.motes(rng, 70, ((-6, 22), (-6, 22), (0.5, 9)), '#ffe0b0', (0.03, 0.08), 4.0)
    mw.lights(key=2.2, key_col=(1.0, 0.88, 0.78), fill=0.45, fill_col=(1.0, 0.85, 0.85), rim=1.2,
              rim_dir=(0.7, 1.0, 0.45), rim_col=(1.0, 0.86, 0.8))
    mw.world((0.89, 0.55, 0.48), 0.8)
    mw.cam_orbit((6.0, 9.0, 1.2), 40.0, 19, 6, lens=40, focus=(HX, HY - 2.6, 2.0), fstop=4.0, shift=(-0.1, -0.02))


# ================================================================ menu_03: the defence line
def menu_03():
    """The defence line: a membrane wall with a mast cell and an antibody gland holding off a few spore mites."""
    rng = random.Random(239)
    tis = mw.tissue_mat('tissue', '#f6dcd6', '#dca8b8', mot=('#ffffff', '#ead6f0'), mot_amt=0.45, cell=1.4,
                        membrane='#fff2f0', mem_amt=0.3, var='#d8b8d8', var_amt=0.3, sss=0.3,
                        infect=dict(center=(9.0, 44.0), r0=-28.0, r1=-22.0, warp=3.0, glow=0.9, cscale=1.8, kscale=0.6))
    g, S = ground_s(tis, disp=0.55)
    # the wall: membrane panels standing shoulder to shoulder along a gentle arc
    for i in range(10):
        x = -5.0 + i * 3.05
        y = 7.0 + 0.022 * (x - 9.0) ** 2
        ang = math.atan(0.044 * (x - 9.0))
        mw.place(ms.m_membrane, (x, y, S.z(x, y, 0.0) + 1.55), 1.62, rot=ang + rng.uniform(-0.04, 0.04),
                 tilt=(math.radians(80), 0.0))
    # the defenders on our side
    mast = mw.place(ms.m_mast_cell, (5.8, 4.8, S.z(5.8, 4.8, 0.0) + 0.2), 2.2, rot=0.3)
    gland = mw.place(ms.m_antibody_gland, (12.6, 4.4, S.z(12.6, 4.4, 0.0) + 0.25), 2.1, rot=0.2)
    mw.place(ms.m_antibody_gland, (17.2, 5.6, S.z(17.2, 5.6, 0.0) + 0.25), 1.4, rot=1.0)
    mw.boost(mast, 1.15)
    # small, readable spore mites approaching on the far side
    mites = [(3.6, 13.0, 1.5), (8.2, 14.6, 1.4), (12.8, 12.6, 1.6), (16.8, 14.6, 1.45)]
    for (x, y, sc) in mites:
        mw.place(ms.m_spore_mite, (x, y, S.z(x, y, 0.0) + 0.05), sc, rot=-math.pi / 2 + rng.uniform(-0.35, 0.35))
    # a volley of antibodies arcing over the wall into the nearest mite, and the mast cell's granules lobbed after another
    abm = skin('abfly', '#c4f8e6', lo='#74d4b8', hi='#f0fff8', deep='#2e8878', sss=0.35, coat=0.95, rim=0.45,
               rim_col='#ffffff', grad='local', bump=0.0, cavity=0.3, emit=0.12, emit_col='#80ffd8')
    abt = glow_mat('abtip3', '#5af0c8', 1.6, core='#d0fff2')
    def arc(a, b, h, t):
        p = a.lerp(b, t); p.z += h * 4 * t * (1 - t)
        return p
    A = V((12.6, 5.2, 3.0)); B = V((12.8, 12.4, 1.8))
    for k in range(7):
        t = 0.2 + 0.11 * k
        p = arc(A, B, 3.4, t); q = arc(A, B, 3.4, t + 0.02)
        mw.antibody(p, q - p, 0.55, abm, abt)
    spark = mw.emissive('spark', '#ffe6b0', 3.0)
    mw.spark_burst((12.8, 12.0, 2.2), 1.2, spark, rng, n=9)
    gr = glow_mat('gran', '#ff3c98', 2.0, core='#ffc0e0')
    A2 = V((5.8, 5.4, 3.0)); B2 = V((3.8, 12.8, 1.6))
    for k in range(9):
        t = 0.18 + 0.09 * k
        p = arc(A2, B2, 3.8, t); q = arc(A2, B2, 3.8, t + 0.02)
        mw.stretched(p, 0.16 - 0.008 * k, gr, q - p, k=1.8)
    mw.motes(rng, 50, ((-2, 22), (-4, 20), (0.5, 7)), '#fff0f6', (0.025, 0.06), 3.0)
    mw.lights(key=2.4, key_col=(1.0, 0.95, 0.9), fill=0.5, fill_col=(0.9, 0.86, 1.0), rim=1.3,
              rim_dir=(0.5, 1.0, 0.45), rim_col=(0.82, 0.7, 1.0))
    mw.world((0.92, 0.86, 0.95), 0.4)
    mw.point((12.0, 24.0, 6.0), (0.8, 0.7, 1.0), 2200, 4.0)            # rim light on the mites from behind
    mw.cam_orbit((10.4, 7.6, 1.2), 27.0, 43, 4, lens=32, focus=(10.0, 5.6, 1.8), fstop=5.0, shift=(-0.07, 0.0))


# ================================================================ menu_04: the lung reef
def menu_04():
    """The lung reef: bioluminescent alveoli coral, oxygen bubbles drifting, a lymph node glowing like a lantern."""
    rng = random.Random(251)
    tis = mw.tissue_mat('tissue', '#3e4c7c', '#262c56', mot=('#ffffff', '#6a7ab8'), mot_amt=0.4, cell=2.4,
                        membrane='#6ac8e8', mem_amt=0.25, mem_glow=0.16, var='#2a5a7a', var_amt=0.4, sss=0.25,
                        rough=0.75, coat=0.03)
    g, S = ground_s(tis, disp=0.9)
    stalk = skin('stalk', '#a8c4ec', lo='#5a70b0', hi='#e0ecff', deep='#1e2a60', sss=0.5, coat=0.85, rim=0.6,
                 rim_col='#c8f0ff', bump=0.0, grad='local', cavity=0.3, emit=0.08, emit_col='#8ad0ff')
    alv = [skin('alv%d' % i, c, lo=ms.tint(c, -0.4), hi=ms.tint(c, 0.5), deep=ms.tint(c, -0.8), sss=0.6, sss_scale=0.12,
                coat=1.0, coat_rough=0.05, rim=0.6, rim_col='#ffffff', emit=e, emit_col=c, bump=0.08, bump_scale=14,
                grad='local', cavity=0.35)
           for i, (c, e) in enumerate((('#7ae0ff', 0.7), ('#8aa8ff', 0.55), ('#c09cff', 0.6), ('#7af0d0', 0.65)))]
    def head(x, y, h, depth=2, n=10, r=0.32):
        z = S.z(x, y, 0.0)
        tips = coral(rng, V((x, y, z - 0.3)), V((rng.uniform(-.15, .15), rng.uniform(-.15, .15), 1.0)), h * 0.4,
                     0.14 + 0.03 * h, depth, stalk, None, spread=(0.55, 0.95))
        for tp in tips:                                  # a grape of glowing alveoli at every twig end
            for k in range(n):
                d = V((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-0.3, 1))).normalized()
                sphere(tp + d * r * rng.uniform(0.6, 1.4), r * rng.uniform(0.65, 1.1), rng.choice(alv), seg=24)
        return tips
    heads = [(18.0, 1.6, 6.4, 3, 9, 0.36), (6.4, 9.4, 6.2, 2, 12, 0.38), (17.8, 11.2, 6.8, 3, 8, 0.34),
             (2.6, 3.4, 3.6, 2, 9, 0.3), (11.0, 15.6, 5.6, 2, 11, 0.34), (21.0, 4.0, 5.0, 2, 11, 0.34),
             (9.4, -1.6, 3.4, 2, 9, 0.32), (23.0, 15.0, 5.6, 2, 10, 0.32), (3.4, 14.0, 4.6, 2, 10, 0.32),
             (14.6, 21.0, 6.0, 2, 10, 0.34), (5.0, 21.0, 5.0, 2, 10, 0.32), (25.0, 9.6, 4.4, 2, 9, 0.3),
             (21.4, -2.0, 3.0, 1, 10, 0.32), (7.6, 2.4, 2.6, 1, 9, 0.3)]
    tipsall = []
    for (x, y, h, dpt, n, r) in heads:
        tipsall += head(x, y, h, dpt, n, r)
    # the lantern: an arching stalk with a lymph node hanging from its tip, glowing warm green-gold
    base = V((9.0, 4.4, S.z(9.0, 4.4, 0.0) - 0.2))
    top = V((11.2, 5.4, 7.0)); hook = V((12.8, 5.2, 6.4))
    sweep([base, V((9.4, 4.6, 3.4)), V((10.2, 5.0, 6.2)), top, hook], lambda t: 0.36 * (1 - 0.6 * t) + 0.06, stalk,
          sides=16, per=10)
    lx, ly, lz = 12.9, 5.0, 4.5
    sweep([hook, V((12.9, 5.1, 5.6)), V((lx, ly, lz + 1.1))], [0.07, 0.05], stalk, sides=10, per=6)
    lan = mw.place(ms.m_lymph_node, (lx, ly, lz), 1.7, rot=0.4, tilt=(math.radians(64), 0.0))
    mw.boost(lan, 3.2)
    mw.point((lx, ly - 0.6, lz), (0.78, 1.0, 0.5), 1500, 1.0)
    halo = mw.veil('lanhalo', '#d8ffa0', '#d8ffa0', alpha=0.05, edge_alpha=0.0, emit=0.7, emit_col='#c8f088', rough=1.0)
    mw.no_shadow(sphere((lx, ly - 0.4, lz), 2.4, halo, seg=32))
    # oxygen bubbles drifting up from the reef
    bub = mw.glassy('o2', '#e8fbff', ior=1.2, rough=0.02, trans=0.92, emit=0.12, emit_col='#bff4ff')
    for i in range(90):
        if tipsall and rng.random() < 0.6:
            tp = rng.choice(tipsall)
            p = tp + V((rng.uniform(-.5, .5), rng.uniform(-.5, .5), rng.uniform(0.6, 6.0)))
        else:
            p = V((rng.uniform(1, 22), rng.uniform(-3, 18), rng.uniform(1.0, 9.0)))
        sphere(p, rng.uniform(0.05, 0.3), bub, seg=20)
    mw.motes(rng, 60, ((0, 23), (-4, 20), (0.5, 9)), '#a8f0ff', (0.025, 0.06), 3.0)
    mw.lights(key=1.0, key_col=(0.7, 0.82, 1.0), fill=0.35, fill_col=(0.4, 0.62, 1.0), rim=1.2,
              rim_dir=(0.5, 1.0, 0.6), rim_col=(0.6, 0.92, 1.0))
    mw.world((0.06, 0.1, 0.22), 0.6)
    mw.cam_orbit((11.4, 6.6, 3.4), 21.0, 15, 6, lens=32, focus=(lx, ly, lz), fstop=3.5, shift=(-0.07, 0.04))


# ================================================================ menu_05: the bloodstream
def menu_05():
    """The bloodstream: inside a wide translucent vessel like a river, red cells and a few immune cells flowing past,
    light streaming in through the wall."""
    rng = random.Random(263)
    wall = mw.tissue_mat('vwall', '#ffb0b2', '#e07a8e', mot=('#ffffff', '#ffd0c0'), mot_amt=0.45, cell=1.5,
                         membrane='#ffd8c8', mem_amt=0.22, mem_glow=0.1, var='#f08a96', var_amt=0.4, emit_col='#ff7a6c',
                         emit=0.12, sss=0.6, rough=0.3, coat=0.5, bump=0.35)
    path = [V((-4.0, -34.0, 0.0)), V((-1.0, -10.0, 0.0)), V((4.0, 12.0, 0.6)), V((13.0, 30.0, 1.6)), V((26.0, 44.0, 2.4))]
    R = 8.0
    sweep(path, R, wall, sides=128, per=24, caps=(False, False))
    pp = ms.catmull(path, 24)
    Ls = [0.0]
    for i in range(1, len(pp)):
        Ls.append(Ls[-1] + (pp[i] - pp[i - 1]).length)
    def at_len(s):
        for i in range(1, len(Ls)):
            if Ls[i] >= s:
                f = (s - Ls[i - 1]) / max(Ls[i] - Ls[i - 1], 1e-6)
                return pp[i - 1].lerp(pp[i], f), (pp[i] - pp[i - 1]).normalized()
        return pp[-1], (pp[-1] - pp[-2]).normalized()
    def inside(s_, frac):
        p, d = at_len(s_)
        up = V((0, 0, 1)); u = d.cross(up).normalized(); v = d.cross(u).normalized()
        a = rng.uniform(0, 2 * math.pi); rr = R * frac * math.sqrt(rng.random())
        return p + u * math.cos(a) * rr + v * math.sin(a) * rr, d
    rbcm = skin('rbc', '#ff7a9c', lo='#e04a74', hi='#ffd0dc', deep='#9a2452', sss=0.6, coat=0.9, coat_rough=0.08,
                rim=0.5, rim_col='#ffe4ec', emit=0.2, emit_col='#ff7a9e', bump=0.0, grad='local', cavity=0.45)
    for i in range(240):
        s_ = 26.0 + rng.random() ** 0.8 * 62.0
        q, d = inside(s_, 0.86)
        mw.rbc(q, rng.uniform(0.55, 0.78), rbcm, mw.rand_rot(rng))
    for (s_, fn, sc) in ((36.0, ms.m_macrophage, 2.6), (43.0, ms.m_nk_cell, 1.9), (58.0, ms.m_nk_cell, 1.6),
                         (50.0, ms.m_stem_cell, 1.6)):
        q, d = inside(s_, 0.45)
        mw.place(fn, tuple(q), sc, rot=rng.uniform(0, 6), tilt=(rng.uniform(0.6, 1.2), rng.uniform(-0.4, 0.4)))
    # light streaming in through the thin upper-right wall
    beam = beam_mat('beam', '#fff0d8', 3.2)
    window = glow_mat('window', '#fff2dc', 3.0, core='#ffffff')
    for k in range(9):
        s_ = 34.0 + k * 5.0 + rng.uniform(-2, 2)
        p, d = at_len(s_)
        up = V((0, 0, 1)); u = d.cross(up).normalized()
        a = p + u * (-R * 0.55) + up * (R * 0.82)            # enters high on the right wall
        b = p + u * (R * 0.35) + up * (-R * 0.75) + d * 3.0   # lands low on the left
        mw.no_shadow(sphere(tuple(a + (a - p).normalized() * 0.25), 1.1, window, scale=(1, 1, 0.5), seg=20))
        wbeam = rng.uniform(1.0, 2.0)
        mw.no_shadow(sweep([a, b], lambda t, w_=wbeam: w_ * (0.6 + 0.8 * t), beam, sides=16, per=1,
                           smooth_path=False))
    glow = glow_mat('bend', '#ffd8b0', 2.0)
    pb, db = at_len(58.0)
    for k in range(5):
        fl = mw.point(tuple(at_len(30.0 + k * 13.0)[0] + V((0, 0, R * 0.5))), (1.0, 0.72, 0.62), 900, 3.0)
        fl.data.use_shadow = False                     # soft fill only: keeps EEVEE's shadow pool from overflowing
    mw.point(tuple(pb), (1.0, 0.85, 0.7), 12000, 6.0)
    mw.no_shadow(sphere(tuple(pb + db * 4.0), 5.0, beam_mat('endglow', '#ffd8b8', 2.6), seg=32))   # light at the bend
    mw.motes(rng, 120, ((-8, 24), (10, 50), (-6, 8)), '#fff0e0', (0.03, 0.08), 3.0)
    mw.world((0.9, 0.55, 0.55), 0.3)
    cam_p, cam_d = at_len(20.0)
    up = V((0, 0, 1)); u = cam_d.cross(up).normalized()
    loc = cam_p + u * (-R * 0.42) + up * (-R * 0.28)
    tgt, _ = at_len(56.0)
    focus, _ = at_len(44.0)
    focus, _ = at_len(38.0)
    mw.camera(tuple(loc), tuple(tgt + V((0, 0, 0.5))), lens=24, focus=tuple(focus), fstop=3.2, shift=(-0.1, 0.02))


# ================================================================ menu_06: the genome
def menu_06():
    """The genome: a glowing DNA helix rising out of living tissue, gene nodes softly lit in the four branch colours
    (pink heart, orange defence, teal new cells, amber blood)."""
    rng = random.Random(277)
    space_world(0.45)
    tis = mw.tissue_mat('tissue', '#e8b4d6', '#b07ab4', mot=('#ffffff', '#d8c0f0'), mot_amt=0.45, cell=1.3,
                        membrane='#ffe0f4', mem_amt=0.35, mem_glow=0.22, var='#c08ad0', var_amt=0.35, emit_col='#ff90d0',
                        emit=0.04, sss=0.3, rough=0.75, coat=0.04)
    g, S = ground_s(tis, disp=0.8)
    HX, HY, H, RH, TURNS = 7.0, 8.0, 11.2, 2.1, 2.3
    z0 = S.z(HX, HY, 0.0)
    back = skin('backbone', '#efe4ff', lo='#b8a0e8', hi='#ffffff', deep='#6a4a9a', sss=0.5, coat=1.0, coat_rough=0.04,
                rim=0.7, rim_col='#ffffff', emit=0.12, emit_col='#e0d0ff', grad='local', bump=0.0, cavity=0.2)
    BR = {'heart': '#ff7aa8', 'defence': '#ffa24a', 'cells': '#4ee6cc', 'blood': '#ffc24a'}
    rung = {k: skin('rung_' + k, ms.tint(c, 0.25), lo=ms.tint(c, -0.2), hi=ms.tint(c, 0.6), sss=0.45, coat=1.0,
                    coat_rough=0.05, rim=0.5, rim_col='#ffffff', emit=0.25, emit_col=c, bump=0.0, grad='local',
                    cavity=0.2) for k, c in BR.items()}
    node = {k: glow_mat('gene_' + k, c, 1.5, core=ms.tint(c, 0.45)) for k, c in BR.items()}
    keys = list(BR)
    def strand_pt(z, ph):
        a = 2 * math.pi * TURNS * z / H + ph
        return V((HX + RH * math.cos(a), HY + RH * math.sin(a), z0 + z))
    for ph in (0.0, math.pi):
        pts = [strand_pt(z, ph) for z in [i * H / 80 for i in range(81)]]
        sweep(pts, lambda t: 0.3 * (1 - smooth(0.72, 1.0, t)) + 0.012, back, sides=20, per=3)
    z = 0.5; i = 0
    while z < H * 0.84:
        a = strand_pt(z, 0.0); b = strand_pt(z, math.pi); m = (a + b) / 2
        k1, k2 = keys[i % 4], keys[(i + 1 + i // 4) % 4]
        sweep([a, m], [0.13, 0.12], rung[k1], sides=12, per=1, smooth_path=False)
        sweep([m, b], [0.12, 0.13], rung[k2], sides=12, per=1, smooth_path=False)
        sphere(m, 0.12, rung[k1], seg=12)
        if i % 3 == 1:                                    # a gene node lit in its branch colour
            kk = keys[(i // 3) % 4]
            sphere(m, 0.52 * (1.0 - 0.4 * z / H), node[kk], seg=24)
            col = ms.rgb(BR[kk])
            mw.point(tuple(m + V((0, -1.0, 0))), col, 40, 0.5)
        z += 0.5; i += 1
    # the helix dissolves into motes at the top instead of ending in a cut
    for k in range(60):
        zz = H * rng.uniform(0.78, 1.12)
        a = rng.uniform(0, 2 * math.pi); rr = RH * rng.uniform(0.3, 1.6)
        c = BR[rng.choice(keys)]
        mw.no_shadow(sphere((HX + rr * math.cos(a), HY + rr * math.sin(a), z0 + zz), rng.uniform(0.04, 0.11),
                            mw.emissive('mote_%s' % c, c, 4.0), seg=8))
    # where it rises from the tissue: a glowing ring and root-vessels spreading out
    mw.no_shadow(ms.torus((HX, HY, z0 + 0.15), 2.4, 0.09, mw.emissive('basering', '#ffc8f0', 2.0), seg=72, mseg=10))
    sphere((HX, HY, z0 - 0.9), 2.8, tis, scale=(1.3, 1.3, 0.45), seg=40)
    roots = mw.vessel_skin('root', '#e890c8')
    bead = glow_mat('rbead', '#ffd0f0', 2.2, core='#ffffff')
    for k in range(7):
        a = k * 2 * math.pi / 7 + rng.uniform(-0.2, 0.2)
        L = rng.uniform(6, 11)
        pts = []
        for j in range(5):
            t = j / 4
            x = HX + math.cos(a) * (1.6 + L * t) + math.sin(a) * math.sin(t * 3) * 0.8
            y = HY + math.sin(a) * (1.6 + L * t) - math.cos(a) * math.sin(t * 3) * 0.8
            pts.append(V((x, y, S.z(x, y, 0.0) + 0.22 * (1 - 0.5 * t))))
        sweep(pts, lambda t: 0.3 * (1 - 0.7 * t) + 0.05, roots, sides=16, per=8)
        pp = ms.catmull(pts, 8)
        for j in range(2, len(pp), 5):
            mw.no_shadow(sphere(pp[j] + V((0, 0, 0.2)), 0.1, bead, seg=10))
    mw.motes(rng, 80, ((-4, 20), (-4, 22), (0.5, 14)), '#f0d8ff', (0.025, 0.07), 3.0)
    mw.lights(key=1.6, key_col=(1.0, 0.88, 0.95), fill=0.35, fill_col=(0.7, 0.6, 1.0), rim=1.4,
              rim_dir=(0.6, 1.0, 0.5), rim_col=(0.6, 0.9, 1.0))
    for (x, y, r, sx, sy, sz) in ((-24, 52, 14, 1.6, 1.0, 0.5), (6, 64, 18, 1.8, 1.0, 0.42), (34, 50, 15, 1.5, 1.0, 0.5),
                                  (46, 26, 12, 1.0, 1.5, 0.45), (-36, 22, 12, 1.0, 1.5, 0.45)):
        sphere((x, y, S.z(x, y, 0.0) - r * sz * 0.4), r, tis, scale=(sx, sy, sz), seg=64)   # soft hills on the horizon
    mw.cam_orbit((HX + 0.6, HY, z0 + 5.6), 28.0, 8, 6, lens=34, focus=(HX, HY - 2.1, z0 + 5.4), fstop=5.6,
                 shift=(-0.085, 0.0))


def smooth(e0, e1, x):
    t = max(0.0, min(1.0, (x - e0) / (e1 - e0)))
    return t * t * (3 - 2 * t)


SCENES = {'menu_01': menu_01, 'menu_02': menu_02, 'menu_03': menu_03, 'menu_04': menu_04, 'menu_05': menu_05,
          'menu_06': menu_06}


def main():
    argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
    raw = None; pct = 100; samples = 96; ids = []
    i = 0
    while i < len(argv):
        a = argv[i]
        if a == '--raw': raw = argv[i + 1]; i += 2
        elif a == '--pct': pct = int(argv[i + 1]); i += 2
        elif a == '--samples': samples = int(argv[i + 1]); i += 2
        else: ids.append(a); i += 1
    if not ids or 'all' in ids:
        ids = list(SCENES)
    raw = raw or os.path.join(os.environ.get('TEMP', '.'), 'hemoworks_menu_raw')
    import traceback
    for n in ids:
        try:
            t0 = time.time()
            mw.reset()
            SCENES[n]()
            mw.setup_eevee(samples, pct)
            try: bpy.context.scene.eevee.shadow_pool_size = '1024'
            except Exception as e: print('shadow pool', e)
            print('BUILT %s in %.0fs' % (n, time.time() - t0), flush=True)
            mw.render_pair(n, raw)
        except Exception:
            traceback.print_exc()
            print('FAILED', n, flush=True)


main()
