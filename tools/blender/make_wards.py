"""HEMOWORKS ward title cards and result splashes (Blender 5.0 headless, EEVEE).

  blender -b --factory-startup -P tools/blender/make_wards.py -- <ids...|all> --raw DIR [--pct 50] [--samples 96]
          [--cycles [--threads 8]]

ids: airlock lymph_lagoon chem_works thin_air phage_nest drill_core ark_heart victory defeat
     allergy thrombosis tumor autoimmune (side wards)
Writes <DIR>/<id>.npy (linear HDR RGB, float16, top row first) and <DIR>/<id>_depth.npy (camera distance / FAR).
Then grade them with the system Python:

  python tools/blender/wards_post.py <ids...|all> --raw DIR      # -> assets/branding/wards/<id>.png, assets/branding/splash_*.png

Timing on the dev laptop (i5-13420H, Intel UHD): previews (--pct 50 --samples 48) 15-60 s per image, finals
(--pct 100 --samples 96) a few minutes each. EEVEE is the default: Cycles CPU took ~30 min for one half-size
preview of the same scene with the same look (--cycles is kept for reference).

Reuses the organ / enemy models and materials of make_sprites.py (imported as a module, never edited here).
Look: the game's pastel "bioluminescent coral reef" -- glossy SSS cells under one warm key light from the top-left.
Ward cards keep the left third calm (the title is drawn there); splashes keep the centre calm (a result card sits on it).
"""
import bpy, bmesh, sys, os, math, random, builtins, importlib.util, time
from mathutils import Vector, Matrix, Euler, noise

builtins.PW_IMPORT = True
HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location('ms', os.path.join(HERE, 'make_sprites.py'))
ms = importlib.util.module_from_spec(_spec); _spec.loader.exec_module(ms)
hexc, skin, glow_mat, sphere, sweep, shard = ms.hexc, ms.skin, ms.glow_mat, ms.sphere, ms.sweep, ms.shard

W, H = 1920, 1080
FAR = 120.0


# ================================================================ node helpers
def nd(t, typ, **kw):
    n = t.nodes.new(typ)
    for k, v in kw.items():
        setattr(n, k, v)
    return n

def maprange(t, src, a, b, c=0.0, d=1.0, clamp=True, smooth=False):
    n = nd(t, 'ShaderNodeMapRange'); n.clamp = clamp
    if smooth:
        n.interpolation_type = 'SMOOTHSTEP'
    t.links.new(src, n.inputs['Value'])
    n.inputs['From Min'].default_value = a; n.inputs['From Max'].default_value = b
    n.inputs['To Min'].default_value = c; n.inputs['To Max'].default_value = d
    return n.outputs[0]

def math_(t, op, a, b=None, clamp=False):
    n = nd(t, 'ShaderNodeMath'); n.operation = op; n.use_clamp = clamp
    for i, x in enumerate((a, b)):
        if x is None:
            continue
        if isinstance(x, (int, float)):
            n.inputs[i].default_value = x
        else:
            t.links.new(x, n.inputs[i])
    return n.outputs[0]

def mixc(t, fac, c1, c2, blend='MIX'):
    n = nd(t, 'ShaderNodeMixRGB'); n.blend_type = blend
    for sock, x in ((n.inputs['Factor'], fac), (n.inputs['Color1'], c1), (n.inputs['Color2'], c2)):
        if isinstance(x, str):
            sock.default_value = hexc(x)
        elif isinstance(x, (int, float)):
            sock.default_value = x
        else:
            t.links.new(x, sock)
    return n.outputs['Color']

def ramp(t, src, stops, interp='EASE'):
    n = nd(t, 'ShaderNodeValToRGB')
    el = n.color_ramp.elements
    el[0].position, el[0].color = stops[0][0], hexc(stops[0][1])
    el[1].position, el[1].color = stops[-1][0], hexc(stops[-1][1])
    for p, c in stops[1:-1]:
        e = el.new(p); e.color = hexc(c)
    n.color_ramp.interpolation = interp
    t.links.new(src, n.inputs['Fac'])
    return n.outputs['Color']

def noise_tex(t, vec, scale, detail=2.0, rough=0.5, out='Fac', w=None):
    n = nd(t, 'ShaderNodeTexNoise')
    n.inputs['Scale'].default_value = scale; n.inputs['Detail'].default_value = detail
    n.inputs['Roughness'].default_value = rough
    if w is not None:
        n.noise_dimensions = '4D'; n.inputs['W'].default_value = w
    t.links.new(vec, n.inputs['Vector'])
    return n.outputs[out]

def voronoi(t, vec, scale, feature='F1', out='Distance', rnd=1.0):
    n = nd(t, 'ShaderNodeTexVoronoi'); n.feature = feature
    n.inputs['Scale'].default_value = scale
    try: n.inputs['Randomness'].default_value = rnd
    except Exception: pass
    t.links.new(vec, n.inputs['Vector'])
    return n.outputs[out]

def bsdf_of(m):
    return ms.node_of(m.node_tree, 'BSDF_PRINCIPLED')

def pset(b, **kw):
    for k, v in kw.items():
        name = k.replace('_', ' ')
        ms._set(b, name, hexc(v) if isinstance(v, str) else v)


# ================================================================ materials
def tissue_mat(name, center, rim, mot=('#ffffff', '#d6bcf0'), mot_amt=0.5, cell=1.1, membrane=None, mem_amt=0.0,
               var=None, var_scale=0.05, var_amt=0.0, emit_col=None, emit=0.0, mem_glow=0.0, sss=0.25, rough=0.62,
               coat=0.15, bump=0.18, stain=None, infect=None, nuclei=None, attrs=None, attr_emit=None,
               attr_coat=None):
    """Living tissue floor seen from above: soft cells (lighter centres, pinker rims), membranes, mottle.
    attrs: [(point attribute, hex, amount, power)] colour mixes driven by per-vertex values (e.g. 'inflame', 'deep').
    attr_emit: [(attribute, hex, strength, power)] glow driven by an attribute. attr_coat: (attribute, coat, rough)
    makes those vertices wet and glossy.
    stain: (hex, amount, scale) dark specks (soot). infect: dict(center=(x, y), r0, r1, warp) -> dark violet
    crystalline creep with glowing cracks beyond r0..r1 from the centre (or along +X with axis='x')."""
    m, t, b = ms._new_mat(name)
    L = t.links.new
    tc = nd(t, 'ShaderNodeTexCoord'); P = tc.outputs['Object']
    # domain warp so the cells are not a perfect voronoi
    wn = nd(t, 'ShaderNodeTexNoise'); wn.inputs['Scale'].default_value = 0.35; wn.inputs['Detail'].default_value = 2
    L(P, wn.inputs['Vector'])
    wv = nd(t, 'ShaderNodeVectorMath'); wv.operation = 'SUBTRACT'
    L(wn.outputs['Color'], wv.inputs[0]); wv.inputs[1].default_value = (0.5, 0.5, 0.5)
    ws = nd(t, 'ShaderNodeVectorMath'); ws.operation = 'MULTIPLY_ADD'
    L(wv.outputs[0], ws.inputs[0]); ws.inputs[1].default_value = (0.55, 0.55, 0.0); L(P, ws.inputs[2])
    Q = ws.outputs[0]
    f1 = voronoi(t, Q, cell, 'F1')
    edge = voronoi(t, Q, cell, 'DISTANCE_TO_EDGE')
    col = ramp(t, f1, [(0.08, center), (0.72, rim)])
    mo = ramp(t, noise_tex(t, P, 0.22, 3.0), [(0.35, mot[0]), (0.65, mot[1])])
    col = mixc(t, mot_amt, col, mo, 'MULTIPLY')
    if var:
        vf = maprange(t, noise_tex(t, P, var_scale, 2.0), 0.35, 0.65, 0.0, var_amt)
        col = mixc(t, vf, col, var)
    memf = maprange(t, edge, 0.0, 0.07, 1.0, 0.0, smooth=True)
    if membrane and mem_amt > 0:
        col = mixc(t, math_(t, 'MULTIPLY', memf, mem_amt), col, membrane)
    if nuclei:
        nf = maprange(t, f1, 0.0, nuclei[1], 1.0, 0.0, smooth=True)
        col = mixc(t, math_(t, 'MULTIPLY', nf, nuclei[2]), col, nuclei[0])
    if stain:
        scol, samt, sscale = stain
        sv = voronoi(t, P, sscale, 'F1')
        rv = voronoi(t, P, sscale, 'F1', out='Color')
        rs = nd(t, 'ShaderNodeSeparateColor'); L(rv, rs.inputs[0])
        thr = math_(t, 'MULTIPLY', rs.outputs[0], 0.32)
        spec = math_(t, 'LESS_THAN', sv, thr)
        sm = maprange(t, noise_tex(t, P, 0.5, 4.0, 0.6), 0.45, 0.75, 0.0, 0.55)
        sfac = math_(t, 'MAXIMUM', math_(t, 'MULTIPLY', spec, samt), math_(t, 'MULTIPLY', sm, samt))
        col = mixc(t, sfac, col, scol)
    em = None
    if emit > 0 and emit_col:
        em = (emit_col, emit)
    inf_fac = None
    if infect:
        sep = nd(t, 'ShaderNodeSeparateXYZ'); L(P, sep.inputs[0])
        if infect.get('mode') == 'noise':                 # patchy overgrowth: r0..r1 are noise levels
            dd = noise_tex(t, P, infect.get('nscale', 0.09), 4.0, 0.55)
        else:                                             # grows toward a centre: r0..r1 are -distances
            if infect.get('axis') == 'x':
                dist = sep.outputs['X']
            else:
                cx, cy = infect['center']
                dx = math_(t, 'SUBTRACT', sep.outputs['X'], cx); dy = math_(t, 'SUBTRACT', sep.outputs['Y'], cy)
                dist = math_(t, 'MULTIPLY', math_(t, 'SQRT', math_(t, 'ADD', math_(t, 'MULTIPLY', dx, dx),
                                                                      math_(t, 'MULTIPLY', dy, dy))), -1.0)
            wv2 = math_(t, 'MULTIPLY', noise_tex(t, P, infect.get('wscale', 0.3), 3.0), infect.get('warp', 4.0))
            dd = math_(t, 'ADD', dist, wv2)
        inf_fac = maprange(t, dd, infect['r0'], infect['r1'], 0.0, 1.0, smooth=True)
        icol = ramp(t, voronoi(t, P, infect.get('cscale', 2.2), 'DISTANCE_TO_EDGE'),
                    [(0.0, infect.get('edge', '#9a6ad8')), (0.05, '#4a2a78'), (0.3, '#2c1648')])
        col = mixc(t, inf_fac, col, icol)
        crack = maprange(t, voronoi(t, P, infect.get('kscale', 0.9), 'DISTANCE_TO_EDGE'), 0.0, 0.04, 1.0, 0.0)
        inf_em = math_(t, 'MULTIPLY', math_(t, 'MULTIPLY', crack, inf_fac), infect.get('glow', 1.4))
    def attr_fac(an, pw, k):
        at = nd(t, 'ShaderNodeAttribute'); at.attribute_name = an
        return math_(t, 'MULTIPLY', math_(t, 'POWER', at.outputs['Fac'], pw), k, clamp=True)
    for (an, hx, amt, pw) in (attrs or []):
        col = mixc(t, attr_fac(an, pw, amt), col, hx)
    L(col, b.inputs['Base Color'])
    bp = nd(t, 'ShaderNodeBump'); bp.inputs['Strength'].default_value = bump; bp.inputs['Distance'].default_value = 0.2
    hb = math_(t, 'ADD', f1, math_(t, 'MULTIPLY', memf, -0.15))
    L(hb, bp.inputs['Height']); L(bp.outputs['Normal'], b.inputs['Normal'])
    pset(b, Roughness=rough, Subsurface_Weight=sss, Subsurface_Scale=0.12, Coat_Weight=coat, Coat_Roughness=0.25)
    ms._set(b, 'Subsurface Radius', (1.0, 0.4, 0.3))
    if attr_coat:
        an, cw, rr = attr_coat
        f = attr_fac(an, 1.0, 1.0)
        L(maprange(t, f, 0.0, 1.0, coat, cw), b.inputs['Coat Weight'])
        L(maprange(t, f, 0.0, 1.0, rough, rr), b.inputs['Roughness'])
        ms._set(b, 'Coat Roughness', 0.06)
    # emission: constant tint + glowing membranes + infection cracks
    parts = []
    for (an, hx, k, pw) in (attr_emit or []):
        parts.append((hx, attr_fac(an, pw, 1.0), k))
    if em:
        parts.append((em[0], None, em[1]))
    if mem_glow > 0:
        parts.append((membrane or rim, memf, mem_glow))
    if infect:
        parts.append(('#b48cff', inf_em, 1.0))
    acc = None
    for hx, fac, k in parts:
        rg = nd(t, 'ShaderNodeRGB'); rg.outputs[0].default_value = hexc(hx)
        f = math_(t, 'MULTIPLY', fac, k) if fac is not None else None
        sc = nd(t, 'ShaderNodeVectorMath'); sc.operation = 'SCALE'
        L(rg.outputs[0], sc.inputs[0])
        if f is None:
            sc.inputs['Scale'].default_value = k
        else:
            L(f, sc.inputs['Scale'])
        if acc is None:
            acc = sc.outputs['Vector']
        else:
            ad = nd(t, 'ShaderNodeVectorMath'); ad.operation = 'ADD'
            L(acc, ad.inputs[0]); L(sc.outputs['Vector'], ad.inputs[1]); acc = ad.outputs['Vector']
    if acc is not None:
        L(acc, b.inputs['Emission Color']); ms._set(b, 'Emission Strength', 1.0)
    return m


def glassy(name, col, ior=1.38, rough=0.03, trans=0.95, emit=0.0, emit_col=None, coat=1.0, absorb=None, sss=0.0):
    """Wet jelly / crystal: transmissive, glossy, optional inner absorption (volume) for a coloured depth."""
    m, t, b = ms._new_mat(name)
    pset(b, Base_Color=col, Transmission_Weight=trans, IOR=ior, Roughness=rough, Coat_Weight=coat,
         Coat_Roughness=0.02, Subsurface_Weight=sss)
    if emit:
        pset(b, Emission_Color=emit_col or col, Emission_Strength=emit)
    if absorb:
        out = ms.node_of(t, 'OUTPUT_MATERIAL')
        va = nd(t, 'ShaderNodeVolumeAbsorption')
        va.inputs['Color'].default_value = hexc(absorb[0]); va.inputs['Density'].default_value = absorb[1]
        t.links.new(va.outputs[0], out.inputs['Volume'])
    for k, v in (('use_raytrace_refraction', True), ('use_transparent_shadow', True)):
        try: setattr(m, k, v)
        except Exception: pass
    return m


def veil(name, col, edge_col=None, alpha=0.15, edge_alpha=0.85, emit=0.0, emit_col=None, rough=0.08, coat=1.0):
    """See-through membrane (vessel wall, bubble): transparent face-on, tinted and glossy at grazing angles.
    Transparent BSDF, so whatever is inside stays crisp (no refraction)."""
    m, t, b = ms._new_mat(name)
    out = ms.node_of(t, 'OUTPUT_MATERIAL')
    pset(b, Base_Color=edge_col or col, Roughness=rough, Coat_Weight=coat, Coat_Roughness=0.12,
         Subsurface_Weight=0.2)
    if emit:
        pset(b, Emission_Color=emit_col or col, Emission_Strength=emit)
    lw = nd(t, 'ShaderNodeLayerWeight'); lw.inputs['Blend'].default_value = 0.35
    fac = maprange(t, lw.outputs['Facing'], 0.0, 1.0, alpha, edge_alpha)
    tr = nd(t, 'ShaderNodeBsdfTransparent'); tr.inputs['Color'].default_value = hexc(col)
    mx = nd(t, 'ShaderNodeMixShader')
    t.links.new(fac, mx.inputs['Fac']); t.links.new(tr.outputs[0], mx.inputs[1]); t.links.new(b.outputs[0], mx.inputs[2])
    t.links.new(mx.outputs[0], out.inputs['Surface'])
    try: m.use_transparent_shadow = True
    except Exception: pass
    return m


def emissive(name, col, strength=3.0):
    m, t, b = ms._new_mat(name)
    out = ms.node_of(t, 'OUTPUT_MATERIAL')
    e = nd(t, 'ShaderNodeEmission'); e.inputs['Color'].default_value = hexc(col); e.inputs['Strength'].default_value = strength
    t.links.new(e.outputs[0], out.inputs['Surface'])
    return m


def space_mat(name='space'):
    """Deep violet nebula with stars, self-lit (seen through the airlock)."""
    m, t, b = ms._new_mat(name)
    out = ms.node_of(t, 'OUTPUT_MATERIAL')
    tc = nd(t, 'ShaderNodeTexCoord'); P = tc.outputs['Object']
    neb = ramp(t, noise_tex(t, P, 0.9, 6.0, 0.62), [(0.3, '#0b0618'), (0.55, '#2a1450'), (0.75, '#6a3a9a')])
    st = maprange(t, voronoi(t, P, 9.0, 'F1'), 0.0, 0.05, 1.0, 0.0)
    rs = nd(t, 'ShaderNodeSeparateColor'); t.links.new(voronoi(t, P, 9.0, 'F1', out='Color'), rs.inputs[0])
    st = math_(t, 'MULTIPLY', st, math_(t, 'GREATER_THAN', rs.outputs[0], 0.7))
    col = mixc(t, st, neb, '#f4ecff')
    e = nd(t, 'ShaderNodeEmission'); t.links.new(col, e.inputs['Color'])
    e.inputs['Strength'].default_value = 1.6
    t.links.new(e.outputs[0], out.inputs['Surface'])
    return m


# ================================================================ geometry helpers
def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    ms.ZMAPS.clear()

def place(fn, loc, scale=1.0, rot=0.0, tilt=(0.0, 0.0)):
    """Build a make_sprites model at the origin, fit its height ramps, then move it under one empty."""
    before = set(bpy.data.objects)
    z0 = len(ms.ZMAPS)
    fn()
    new = [o for o in bpy.data.objects if o not in before]
    ms.fit_zmaps(ms.ZMAPS[z0:], new)
    emp = bpy.data.objects.new('grp', None)
    bpy.context.collection.objects.link(emp)
    emp.location = loc; emp.scale = (scale,) * 3; emp.rotation_euler = (tilt[0], tilt[1], rot)
    for o in new:
        o.parent = emp
    return emp

def ground(mat, sx=170, sy=150, res=(560, 480), disp=0.5, nscale=1.6, holes=(), loc=(0, 0, 0)):
    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=res[0], y_segments=res[1], size=0.5)
    bmesh.ops.scale(bm, vec=Vector((sx, sy, 1)), verts=bm.verts)
    bmesh.ops.translate(bm, vec=Vector(loc), verts=bm.verts)
    if holes:
        dead = [v for v in bm.verts if any((v.co.x - hx) ** 2 + (v.co.y - hy) ** 2 < hr * hr for hx, hy, hr in holes)]
        bmesh.ops.delete(bm, geom=dead, context='VERTS')
    g = ms.obj_from_bm(bm, mat, 'ground')
    tex = bpy.data.textures.new('bumps', 'CLOUDS'); tex.noise_scale = nscale; tex.noise_depth = 2
    d = g.modifiers.new('d', 'DISPLACE'); d.texture = tex; d.strength = disp; d.mid_level = 0.5
    d.texture_coords = 'GLOBAL'
    return g

def surf_of(objs):
    bpy.context.view_layer.update()
    return ms.Surf(objs)

def disc_pts(rng, n, x0, x1, y0, y1, dmin, accept=None, tries=20000):
    pts = []
    for _ in range(tries):
        if len(pts) >= n:
            break
        p = (rng.uniform(x0, x1), rng.uniform(y0, y1))
        if accept and not accept(p):
            continue
        if all((p[0] - q[0]) ** 2 + (p[1] - q[1]) ** 2 >= dmin * dmin for q in pts):
            pts.append(p)
    return pts

def capsule(a, b, r, m, sides=24):
    """Rod with round caps from a to b."""
    return sweep([Vector(a), Vector(b)], r, m, sides=sides, per=6, caps=(True, True))

def bead_ring(c, R, r, n, m, z=0.0, scale=(1, 1, 1), phase=0.0):
    for i in range(n):
        a = phase + 2 * math.pi * i / n
        sphere((c[0] + R * math.cos(a), c[1] + R * math.sin(a), z), r, m, scale=scale, seg=16)

def spore(loc, r, body, shd, tip, glow, rng, n=9):
    """A floating spore: glossy violet ball, a ring of little crystal spikes, a glowing heart."""
    sphere(loc, r, body, seg=28)
    sphere((loc[0], loc[1], loc[2] + r * 0.35), r * 0.42, glow, scale=(1, 1, 0.7), seg=16)
    c = Vector(loc)
    for p in ms.fib_sphere(n):
        d = Vector(p).normalized()
        d = (d + Vector((rng.uniform(-.2, .2), rng.uniform(-.2, .2), rng.uniform(-.2, .2)))).normalized()
        shard(c + d * r * 0.85, c + d * r * rng.uniform(1.45, 1.75), r * 0.16, shd, tip, sides=5)


# ================================================================ scene setup
def lights(key=2.6, key_col=(1.0, 0.95, 0.9), key_dir=(-1.0, 1.0, 1.25), fill=0.5, fill_col=(0.82, 0.8, 1.0),
           rim=1.0, rim_col=(1.0, 0.85, 0.9), rim_dir=(1.0, -0.6, 0.35), key_angle=16):
    ms.sun('key', key_dir, key, key_col, angle=key_angle)
    if fill:
        ms.sun('fill', (0.9, -0.8, 1.1), fill, fill_col, angle=40)
    if rim:
        ms.sun('rim', rim_dir, rim, rim_col, angle=10)

def point(loc, col, energy, radius=1.0):
    pl = bpy.data.lights.new('pl', 'POINT'); pl.energy = energy; pl.color = col; pl.shadow_soft_size = radius
    o = ms.add_obj(pl, None, 'pl'); o.location = loc
    return o

def world(col=(0.8, 0.72, 0.95), strength=0.35):
    w = bpy.data.worlds.new('w')
    try: w.use_nodes = True
    except Exception: pass
    bg = ms.node_of(w.node_tree, 'BACKGROUND')
    bg.inputs[0].default_value = (*col, 1); bg.inputs[1].default_value = strength
    bpy.context.scene.world = w

def camera(loc, target, lens=35, focus=None, fstop=4.0, shift=(0.0, 0.0)):
    sc = bpy.context.scene
    cd = bpy.data.cameras.new('cam'); cd.lens = lens; cd.sensor_width = 36
    cd.clip_start = 0.1; cd.clip_end = 400
    cd.shift_x, cd.shift_y = shift
    if focus is not None:
        cd.dof.use_dof = True; cd.dof.aperture_fstop = fstop
        fo = bpy.data.objects.new('focus', None); bpy.context.collection.objects.link(fo); fo.location = focus
        cd.dof.focus_object = fo
    co = ms.add_obj(cd, None, 'cam'); co.location = loc
    tg = bpy.data.objects.new('tgt', None); bpy.context.collection.objects.link(tg); tg.location = target
    c = co.constraints.new('TRACK_TO'); c.target = tg; c.track_axis = 'TRACK_NEGATIVE_Z'; c.up_axis = 'UP_Y'
    sc.camera = co
    return co

def setup_cycles(samples, pct, threads):
    sc = bpy.context.scene
    sc.render.engine = 'CYCLES'
    cy = sc.cycles
    cy.device = 'CPU'; cy.samples = samples
    cy.use_adaptive_sampling = True; cy.adaptive_threshold = 0.02
    cy.use_denoising = True
    try: cy.denoiser = 'OPENIMAGEDENOISE'
    except Exception: pass
    cy.max_bounces = 8; cy.diffuse_bounces = 3; cy.glossy_bounces = 4
    cy.transmission_bounces = 8; cy.transparent_max_bounces = 16; cy.volume_bounces = 0
    cy.filter_width = 1.3
    try: cy.use_auto_tile = False
    except Exception: pass
    if threads:
        sc.render.threads_mode = 'FIXED'; sc.render.threads = threads
    sc.render.resolution_x = W; sc.render.resolution_y = H; sc.render.resolution_percentage = pct
    sc.render.film_transparent = False
    sc.view_settings.view_transform = 'Standard'
    try: sc.view_settings.look = 'None'
    except Exception: pass
    sc.view_settings.exposure = 0.0
    im = sc.render.image_settings
    im.file_format = 'OPEN_EXR'; im.color_depth = '16'
    try: im.exr_codec = 'ZIP'
    except Exception: pass
    im.color_mode = 'RGB'


def setup_eevee(samples, pct):
    """EEVEE (raytraced reflections/refraction, soft shadows): ~20x faster than Cycles on this CPU-only laptop."""
    sc = bpy.context.scene
    sc.render.engine = 'BLENDER_EEVEE'
    ee = sc.eevee
    for k, v in (('taa_render_samples', samples), ('use_raytracing', True), ('ray_tracing_method', 'SCREEN'),
                 ('use_shadows', True), ('shadow_ray_count', 2), ('shadow_step_count', 8),
                 ('use_volumetric_shadows', True), ('volumetric_tile_size', '4'), ('use_gtao', True),
                 ('fast_gi_method', 'GLOBAL_ILLUMINATION'), ('horizon_quality', 0.75)):
        try: setattr(ee, k, v)
        except Exception as e: print('eevee setting', k, e)
    try:
        ro = ee.ray_tracing_options
        ro.resolution_scale = '1'; ro.use_denoise = True; ro.trace_max_roughness = 0.6
    except Exception as e:
        print('eevee rt', e)
    for l in bpy.data.lights:
        try: l.use_shadow = True; l.shadow_jitter = True
        except Exception: pass
    sc.render.resolution_x = W; sc.render.resolution_y = H; sc.render.resolution_percentage = pct
    sc.render.film_transparent = False
    sc.render.filter_size = 1.3
    sc.view_settings.view_transform = 'Standard'
    try: sc.view_settings.look = 'None'
    except Exception: pass
    im = sc.render.image_settings
    im.file_format = 'OPEN_EXR'; im.color_depth = '16'
    try: im.exr_codec = 'ZIP'
    except Exception: pass
    im.color_mode = 'RGB'


def exr_to_npy(exr, npy, channels=3):
    import numpy as np
    img = bpy.data.images.load(exr)
    w, h = img.size
    a = np.empty(w * h * 4, dtype=np.float32)
    img.pixels.foreach_get(a)
    a = a.reshape(h, w, 4)[::-1, :, :channels]
    np.save(npy, a.astype(np.float16))
    bpy.data.images.remove(img)
    try: os.remove(exr)
    except Exception: pass


def render_pair(name, raw):
    """Beauty render + a crisp depth render (material override) -> two .npy files."""
    sc = bpy.context.scene
    os.makedirs(raw, exist_ok=True)
    t0 = time.time()
    exr = os.path.join(raw, name + '_beauty.exr')
    sc.render.filepath = exr
    bpy.ops.render.render(write_still=True)
    exr_to_npy(exr, os.path.join(raw, name + '.npy'))
    t1 = time.time()
    # depth: camera distance / FAR as plain emission, no DOF, background = 1
    dm = bpy.data.materials.new('depth')
    try: dm.use_nodes = True
    except Exception: pass
    t = dm.node_tree; t.nodes.clear()
    out = nd(t, 'ShaderNodeOutputMaterial'); cam = nd(t, 'ShaderNodeCameraData')
    e = nd(t, 'ShaderNodeEmission'); dv = math_(t, 'DIVIDE', cam.outputs['View Distance'], FAR)
    t.links.new(dv, e.inputs['Strength']); e.inputs['Color'].default_value = (1, 1, 1, 1)
    t.links.new(e.outputs[0], out.inputs['Surface'])
    vl = bpy.context.view_layer
    vl.material_override = dm
    old_world = sc.world
    world((1.0, 1.0, 1.0), 1.0)
    cd = sc.camera.data; dof = cd.dof.use_dof; cd.dof.use_dof = False
    eevee = sc.render.engine == 'BLENDER_EEVEE'
    if eevee:
        s0 = sc.eevee.taa_render_samples; sc.eevee.taa_render_samples = 4
    else:
        cy = sc.cycles; s0, dn, ad = cy.samples, cy.use_denoising, cy.use_adaptive_sampling
        cy.samples = 4; cy.use_denoising = False; cy.use_adaptive_sampling = False
        fw = cy.filter_width; cy.filter_width = 1.0
    sc.view_settings.view_transform = 'Standard'
    exr = os.path.join(raw, name + '_depth.exr')
    sc.render.filepath = exr
    bpy.ops.render.render(write_still=True)
    exr_to_npy(exr, os.path.join(raw, name + '_depth.npy'), channels=1)
    vl.material_override = None; sc.world = old_world; cd.dof.use_dof = dof
    if eevee:
        sc.eevee.taa_render_samples = s0
    else:
        cy.samples, cy.use_denoising, cy.use_adaptive_sampling, cy.filter_width = s0, dn, ad, fw
    print('RENDERED %s beauty %.0fs depth %.0fs' % (name, t1 - t0, time.time() - t1), flush=True)


# ================================================================ scene helpers
def cam_orbit(target, dist, elev, azim, lens=35, focus=None, fstop=4.0, shift=(0.0, 0.0)):
    """Camera looking at target from `elev` degrees above the ground, `azim` degrees left of straight-on (-Y)."""
    el, az = math.radians(elev), math.radians(azim)
    loc = (target[0] - dist * math.sin(az) * math.cos(el), target[1] - dist * math.cos(az) * math.cos(el),
           target[2] + dist * math.sin(el))
    return camera(loc, target, lens, focus, fstop, shift)

def rbc(loc, R, m, rot=None):
    """Red blood cell: the classic biconcave disc (Evans-Fung profile)."""
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=36, v_segments=18, radius=1.0)
    for v in bm.verts:
        r2 = min(v.co.x ** 2 + v.co.y ** 2, 1.0)
        v.co.z = v.co.z * 0.5 * (0.207 + 2.003 * r2 - 1.123 * r2 * r2) * 1.15
    R4 = (rot or Euler((0, 0, 0))).to_matrix().to_4x4()
    bmesh.ops.transform(bm, matrix=Matrix.Translation(Vector(loc)) @ R4 @ Matrix.Diagonal((R, R, R, 1.0)), verts=bm.verts)
    return ms.obj_from_bm(bm, m, 'rbc')

def rand_rot(rng):
    return Euler((rng.uniform(0, math.pi), rng.uniform(0, math.pi), rng.uniform(0, 2 * math.pi)))

def lathe(profile, c, m, segs=64, wob=0.0, seed=0.0, name='lathe'):
    """Surface of revolution from (r, z) pairs around the vertical axis through c (organic wobble optional)."""
    bm = bmesh.new(); rings = []
    for (r, z) in profile:
        ring = []
        for i in range(segs):
            a = 2 * math.pi * i / segs
            k = 1.0 + wob * noise.noise(Vector((math.cos(a) * 1.7 + seed, math.sin(a) * 1.7, z * 1.3)))
            ring.append(bm.verts.new((c[0] + r * k * math.cos(a), c[1] + r * k * math.sin(a), c[2] + z)))
        rings.append(ring)
    for a_, b_ in zip(rings, rings[1:]):
        for i in range(segs):
            j = (i + 1) % segs
            bm.faces.new((a_[i], a_[j], b_[j], b_[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return ms.obj_from_bm(bm, m, name)

def bacterium(a, b, r, body, flag, dots, rng, nflag=3):
    """Rod-shaped bacterium: a glossy capsule with glowing studs and wavy flagella trailing from the back."""
    a, b = Vector(a), Vector(b)
    capsule(a, b, r, body, sides=28)
    ax = (b - a).normalized()
    up = Vector((0, 0, 1)) if abs(ax.z) < 0.9 else Vector((1, 0, 0))
    u = ax.cross(up).normalized(); v = ax.cross(u).normalized()
    L = (b - a).length
    for i in range(5):
        t = rng.uniform(0.1, 0.9); ang = rng.uniform(0, 2 * math.pi)
        p = a + ax * (L * t) + (u * math.cos(ang) + v * math.sin(ang)) * r * 0.97
        sphere(p, r * 0.16, dots, seg=12)
    for k in range(nflag):
        ang = 2 * math.pi * k / nflag + rng.uniform(-.4, .4)
        d0 = (u * math.cos(ang) + v * math.sin(ang))
        st = a + d0 * r * 0.5 - ax * r * 0.6
        pts = []
        ph = rng.uniform(0, 6)
        for s in range(9):
            tt = s / 8
            p = st - ax * (tt * L * 1.1) + d0 * (tt * r * 1.6)
            p += (u * math.cos(ang + 1.6) + v * math.sin(ang + 1.6)) * math.sin(ph + tt * 9) * r * 0.55 * tt
            pts.append(p)
        sweep(pts, lambda t: r * 0.13 * (1 - 0.7 * t), flag, sides=8, per=4)

def sugar_crystal(loc, s, m, rng, stretch=1.0):
    """A sugar crystal: a slightly elongated block with softly bevelled edges, at a random angle."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=2.0)
    bmesh.ops.bevel(bm, geom=list(bm.edges), offset=0.12, segments=2, affect='EDGES', profile=0.6)
    S = Matrix.Diagonal((s, s * rng.uniform(0.75, 1.0), s * stretch * rng.uniform(1.0, 1.5), 1.0))
    R = rand_rot(rng).to_matrix().to_4x4()
    bmesh.ops.transform(bm, matrix=Matrix.Translation(Vector(loc)) @ R @ S, verts=bm.verts)
    o = ms.obj_from_bm(bm, m, 'sugar')
    for f in o.data.polygons:
        f.use_smooth = False
    return o

def crystal_field(rng, pts, mats, hmin, hmax, rmin, rmax, S=None, lean=0.35, z0=0.0):
    shd, tip = mats
    for (x, y) in pts:
        z = S.z(x, y, z0) if S else z0
        h = rng.uniform(hmin, hmax)
        d = Vector((rng.uniform(-lean, lean), rng.uniform(-lean, lean), 1.0)).normalized()
        shard(Vector((x, y, z - 0.1)), Vector((x, y, z - 0.1)) + d * h, rng.uniform(rmin, rmax), shd, tip,
              sides=int(rng.choice((5, 6))))

def crystal_clump(rng, c, n, mats, size, S=None, spread=0.5):
    """A clump of violet infection shards radiating from a point (as in the key art)."""
    shd, tip = mats
    x, y = c
    z = S.z(x, y, 0.0) if S else 0.0
    for i in range(n):
        a = rng.uniform(0, 2 * math.pi)
        off = rng.uniform(0, spread) * size
        bx, by = x + off * math.cos(a), y + off * math.sin(a)
        bz = S.z(bx, by, z) if S else z
        tilt = rng.uniform(0.15, 0.9)
        d = Vector((math.cos(a) * tilt, math.sin(a) * tilt, 1.0)).normalized()
        h = size * rng.uniform(0.5, 1.4)
        shard(Vector((bx, by, bz - 0.08 * size)), Vector((bx, by, bz)) + d * h, size * rng.uniform(0.1, 0.17),
              shd, tip, sides=int(rng.choice((5, 6))))

def recolor(emp, m):
    """Give every mesh under a placed model one material (the grey heart)."""
    for o in emp.children_recursive:
        if o.type == 'MESH':
            for i in range(len(o.data.materials)):
                o.data.materials[i] = m

def boost(emp, k):
    """Scale the emission of every material in a placed model (a heart glowing from within)."""
    seen = set()
    for o in emp.children_recursive:
        if o.type != 'MESH':
            continue
        for m in o.data.materials:
            if m is None or m.name in seen:
                continue
            seen.add(m.name)
            for n in m.node_tree.nodes:
                if n.type == 'BSDF_PRINCIPLED':
                    s = n.inputs['Emission Strength']
                    s.default_value = s.default_value * k
                elif n.type == 'EMISSION':
                    n.inputs['Strength'].default_value *= k

def no_shadow(o):
    try: o.visible_shadow = False
    except Exception: pass

def glow_line(pts, r, core_col, halo_col, core_str=6.0, halo_str=1.4, halo_k=2.6):
    """A glowing trace (the ECG): a hot core tube inside a softer, wider halo tube. Sharp corners kept."""
    core = emissive('ecg_core', core_col, core_str)
    halo = veil('ecg_halo', halo_col, halo_col, alpha=0.2, edge_alpha=0.0, emit=halo_str, emit_col=halo_col, rough=1.0)
    o1 = sweep(pts, r, core, sides=12, per=1, smooth_path=False)
    o2 = sweep(pts, r * halo_k, halo, sides=12, per=1, smooth_path=False)
    no_shadow(o1); no_shadow(o2)
    for p in pts[1:-1]:
        no_shadow(sphere(p, r, core, seg=12))

def vessel_skin(name='vess', col='#f07a92'):
    return skin(name, col, lo=ms.tint(col, -0.35), hi=ms.tint(col, 0.35), deep=ms.tint(col, -0.7), sss=0.5, coat=0.9,
                coat_rough=0.08, rim=0.4, rim_col=ms.tint(col, 0.6), emit=0.18, emit_col=ms.tint(col, 0.2), bump=0.0,
                grad='local', cavity=0.3)

def motes(rng, n, box, col, size=(0.03, 0.08), strength=4.0):
    m = emissive('mote', col, strength)
    (x0, x1), (y0, y1), (z0, z1) = box
    for i in range(n):
        o = sphere((rng.uniform(x0, x1), rng.uniform(y0, y1), rng.uniform(z0, z1)), rng.uniform(*size), m, seg=8)
        no_shadow(o)


# ================================================================ v2 toolkit: organic ground, slime, story props
# (The v1 cards scattered loose objects over a flat floor seen from above. v2 scenes tell one story around one
#  focal subject, seen low with real depth: a blurred near fold, a sharp subject, hazy hills behind.)
import numpy as _np
V = Vector


def _hash(ix, iy, seed):
    n = (ix * 374761393 + iy * 668265263 + seed * 1442695041) & 0xFFFFFFFF
    n = ((n ^ (n >> 13)) * 1274126177) & 0xFFFFFFFF
    return ((n ^ (n >> 16)) & 0xFFFF) / 65535.0

def vnoise(x, y, seed=0):
    """Smooth value noise in [-1, 1] at numpy points."""
    np = _np
    xi = np.floor(x).astype(np.int64); yi = np.floor(y).astype(np.int64)
    xf = x - xi; yf = y - yi
    u = xf * xf * (3 - 2 * xf); v = yf * yf * (3 - 2 * yf)
    a = _hash(xi, yi, seed); b = _hash(xi + 1, yi, seed); c = _hash(xi, yi + 1, seed); d = _hash(xi + 1, yi + 1, seed)
    return (a * (1 - u) * (1 - v) + b * u * (1 - v) + c * (1 - u) * v + d * u * v) * 2 - 1

def fbm(x, y, scale, octaves=3, seed=0, gain=0.5):
    acc = 0.0; amp = 1.0; tot = 0.0; f = scale
    for o in range(octaves):
        acc = acc + vnoise(x * f + 17.3 * o, y * f - 9.1 * o, seed + o * 31) * amp
        tot += amp; amp *= gain; f *= 2.0
    return acc / tot

def sstep(e0, e1, x):
    t = _np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3 - 2 * t)

def polar_ground(mat, hfn, attr_fn=None, center=(0.0, 0.0), r_inner=7.5, dr=0.035, r_max=130.0, n_outer=130,
                 segs=720, name='ground'):
    """Ground mesh as a polar grid around `center`: fine rings near the subject (lips, pits, folds need detail),
    coarse far away. Heights come from hfn(x, y) on numpy arrays; attr_fn(x, y) -> {name: values} adds point
    attributes for the material (e.g. 'lip', 'inflame', 'deep')."""
    np = _np
    radii = np.concatenate([np.arange(0.03, r_inner, dr),
                            r_inner * (r_max / r_inner) ** (np.arange(1, n_outer + 1) / n_outer)])
    th = np.linspace(0, 2 * np.pi, segs, endpoint=False)
    R, T = np.meshgrid(radii, th, indexing='ij')
    X = np.append(center[0] + (R * np.cos(T)).ravel(), center[0])
    Y = np.append(center[1] + (R * np.sin(T)).ravel(), center[1])
    Z = hfn(X, Y)
    nr = len(radii)
    i = np.arange(nr - 1)[:, None]; j = np.arange(segs)[None, :]; j2 = (j + 1) % segs
    quads = np.stack([i * segs + j, (i + 1) * segs + j, (i + 1) * segs + j2, i * segs + j2], -1).reshape(-1, 4)
    cidx = nr * segs
    fan = np.stack([np.full(segs, cidx), np.arange(segs), (np.arange(segs) + 1) % segs], -1)
    me = bpy.data.meshes.new(name)
    me.from_pydata(np.stack([X, Y, Z], -1).tolist(), [], quads.tolist() + fan.tolist())
    me.update()
    o = bpy.data.objects.new(name, me); bpy.context.collection.objects.link(o)
    me.materials.append(mat)
    ms.smooth(o)
    if attr_fn:
        for an, vals in attr_fn(X, Y).items():
            ms.set_attr(o, an, vals)
    return o

def scalar_h(hfn):
    return lambda x, y: float(hfn(_np.array([float(x)]), _np.array([float(y)]))[0])

def slime(name, tint='#dffdf1', edge='#86e6c8', alpha_face=0.1, alpha_edge=0.62, emit=0.2, spec=1.0):
    """Mucus: clear and wet face-on (lightly tints what is behind it), pale green-teal and softly glowing at the
    rims, with a sharp fresnel gloss over everything. Thin threads and drops read as slime, not as opaque balls."""
    m = bpy.data.materials.new(name)
    try: m.use_nodes = True
    except Exception: pass
    t = m.node_tree; t.nodes.clear(); L = t.links.new
    out = nd(t, 'ShaderNodeOutputMaterial')
    tr = nd(t, 'ShaderNodeBsdfTransparent'); tr.inputs['Color'].default_value = hexc(tint)
    pb = nd(t, 'ShaderNodeBsdfPrincipled')
    pset(pb, Base_Color=edge, Roughness=0.12, Subsurface_Weight=0.35, Subsurface_Scale=0.05, Coat_Weight=0.0,
         Emission_Color=edge, Emission_Strength=emit)
    lw = nd(t, 'ShaderNodeLayerWeight'); lw.inputs['Blend'].default_value = 0.35
    fac = maprange(t, lw.outputs['Facing'], 0.0, 1.0, alpha_face, alpha_edge)
    mx = nd(t, 'ShaderNodeMixShader')
    L(fac, mx.inputs['Fac']); L(tr.outputs[0], mx.inputs[1]); L(pb.outputs[0], mx.inputs[2])
    gl = nd(t, 'ShaderNodeBsdfGlossy'); gl.inputs['Roughness'].default_value = 0.025
    fr = nd(t, 'ShaderNodeLayerWeight'); fr.inputs['Blend'].default_value = 0.15
    L(maprange(t, fr.outputs['Fresnel'], 0.0, 1.0, 0.08 * spec, 0.9 * spec), gl.inputs['Color'])
    add = nd(t, 'ShaderNodeAddShader')
    L(mx.outputs[0], add.inputs[0]); L(gl.outputs[0], add.inputs[1])
    L(add.outputs[0], out.inputs['Surface'])
    try: m.use_transparent_shadow = True
    except Exception: pass
    return m

def strand(p0, p1, sag, r_end, r_mid, m, beads=(), sides=12, n=14, down=(0.0, 0.0, -1.0)):
    """A slime thread between two points: sags under its weight, thick where it clings, thin in the middle,
    beaded with droplets. beads: (t, radius, width)."""
    p0 = V(p0); p1 = V(p1); dn = V(down)
    pts = [p0.lerp(p1, k / n) + dn * (sag * 4 * (k / n) * (1 - k / n)) for k in range(n + 1)]
    def rad(t):
        r = r_mid + (r_end - r_mid) * (abs(2 * t - 1) ** 1.8)
        r += r_end * 0.45 * (math.exp(-(t / 0.07) ** 2) + math.exp(-((1 - t) / 0.07) ** 2))    # sticky flared feet
        for (tb, rb, wb) in beads:
            r = max(r, rb * math.exp(-((t - tb) / wb) ** 2))
        return r
    return sweep(pts, rad, m, sides=sides, per=6)

def drip(p0, length, r0, drop_r, m, lean=(0.0, 0.0, 0.0)):
    """A thread hanging from a lip, ending in a heavy drop."""
    p0 = V(p0); ln = V(lean)
    pts = [p0 + V((0, 0, -length * t)) + ln * (t * t) for t in (0.0, 0.25, 0.5, 0.75, 1.0)]
    sweep(pts, lambda t: r0 * (1 - 0.72 * t), m, sides=12, per=6, caps=(True, True))
    sphere(pts[-1] + V((0, 0, -drop_r * 0.55)), drop_r, m, scale=(1, 1, 1.4), seg=28)

def ooze(hz, pts_xy, rfn, m, flat=0.42, sink=0.3):
    """A viscous tongue of slime flowing over a surface (a flattened tube draped on the height field)."""
    n = len(pts_xy)
    P = [V((x, y, hz(x, y) + rfn(i / (n - 1)) * flat * (1 - sink))) for i, (x, y) in enumerate(pts_xy)]
    return sweep(P, rfn, m, sides=22, per=8, flat=flat)

def place_on(fn, hz, x, y, heading, scale, lift=0.0, extra_pitch=0.0, roll=None):
    """Place a make_sprites model (facing +X) on the height field: yawed to `heading`, pitched and rolled to the
    local slope so it stands on the surface."""
    e = 0.3
    hx, hy = math.cos(heading), math.sin(heading)
    fwd = (hz(x + hx * e, y + hy * e) - hz(x - hx * e, y - hy * e)) / (2 * e)
    lat = (hz(x - hy * e, y + hx * e) - hz(x + hy * e, y - hx * e)) / (2 * e)
    pitch = -math.atan(fwd) + extra_pitch
    rl = math.atan(lat) if roll is None else roll
    emp = place(fn, (x, y, hz(x, y) + lift), scale, rot=heading, tilt=(rl, pitch))
    bpy.context.view_layer.update()
    return emp

def local_pt(emp, p):
    return emp.matrix_world @ V(p)


# ================================================================ wards
def vessel_wall(name, col='#ffc8d6', edge='#ff8aac', alpha_face=0.05, alpha_edge=0.8, emit=0.22, bump=0.3):
    """Translucent living vessel wall: clear face-on, rosy at the rims, softly glossy, with an organic bump so it
    never reads as a plastic tube."""
    m = veil(name, col, edge, alpha=alpha_face, edge_alpha=alpha_edge, emit=emit, emit_col=edge, rough=0.18, coat=0.45)
    t = m.node_tree
    b = ms.node_of(t, 'BSDF_PRINCIPLED')
    tc = nd(t, 'ShaderNodeTexCoord')
    bp = nd(t, 'ShaderNodeBump'); bp.inputs['Strength'].default_value = bump; bp.inputs['Distance'].default_value = 0.1
    t.links.new(noise_tex(t, tc.outputs['Object'], 1.4, 3.0, 0.55), bp.inputs['Height'])
    t.links.new(bp.outputs['Normal'], b.inputs['Normal'])
    return m

def path_sampler(P):
    """Arc-length sampler over a dense polyline: at(s) -> (point, unit tangent); returns (at, total length)."""
    Ls = [0.0]
    for i in range(1, len(P)):
        Ls.append(Ls[-1] + (P[i] - P[i - 1]).length)
    def at(s):
        s = max(0.0, min(Ls[-1], s))
        for i in range(1, len(Ls)):
            if Ls[i] >= s:
                f = (s - Ls[i - 1]) / max(Ls[i] - Ls[i - 1], 1e-6)
                return P[i - 1].lerp(P[i], f), (P[i] - P[i - 1]).normalized()
        return P[-1], (P[-1] - P[-2]).normalized()
    return at, Ls[-1]

def nearest_s(P, xy):
    best, bs, acc = 1e9, 0.0, 0.0
    for i in range(1, len(P)):
        acc += (P[i] - P[i - 1]).length
        d = (P[i].x - xy[0]) ** 2 + (P[i].y - xy[1]) ** 2
        if d < best:
            best, bs = d, acc
    return bs

def perp_frame(d):
    up = V((0, 0, 1)) if abs(d.z) < 0.95 else V((1, 0, 0))
    u = d.cross(up).normalized(); v = d.cross(u).normalized()
    return u, v

def organic_tube(path, R, m, ripple=0.03, period=1.4, bulge=0.08, sides=72, per=16, caps=(False, False), seed=0):
    """A living tube along a path: gentle muscular ripple and slow bulges instead of a perfect cylinder."""
    P = ms.catmull(path, per)
    L = sum((P[i + 1] - P[i]).length for i in range(len(P) - 1))
    ph = seed * 1.7
    def rf(t):
        s_ = t * L
        return R * (1 + ripple * math.sin(2 * math.pi * s_ / period + ph)
                    + bulge * math.sin(2 * math.pi * s_ / (period * 7.3) + 2 * ph))
    o = sweep(path, rf, m, sides=sides, per=per, caps=caps)
    return o

def flow_rot(d, rng, tilt=0.35):
    """A rotation for a disc riding a flow along d: the disc faces across the stream, wobbling."""
    u, v = perp_frame(d)
    a = rng.uniform(0, 2 * math.pi)
    n = (u * math.cos(a) + v * math.sin(a) + d * rng.uniform(-tilt, tilt)).normalized()
    return n.to_track_quat('Z', 'Y').to_euler()

def prism(base, d, length, r, m, sides=6, tip=0.26, taper=0.86, twist=0.0):
    """A crystal: a slightly tapered prism with a pointed termination, flat-shaded facets."""
    base = V(base); d = V(d).normalized()
    u, v = perp_frame(d)
    bm = bmesh.new()
    r0, r1 = [], []
    for k in range(sides):
        a = 2 * math.pi * k / sides + twist
        off = u * math.cos(a) + v * math.sin(a)
        r0.append(bm.verts.new(base + off * r))
        r1.append(bm.verts.new(base + d * (length * (1 - tip)) + off * (r * taper)))
    apex = bm.verts.new(base + d * length)
    for k in range(sides):
        k2 = (k + 1) % sides
        bm.faces.new((r0[k], r0[k2], r1[k2], r1[k]))
        bm.faces.new((r1[k], r1[k2], apex))
    bm.faces.new(list(reversed(r0)))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    o = ms.obj_from_bm(bm, m, 'prism')
    for f in o.data.polygons:
        f.use_smooth = False
    return o

def druse(rng, base, nrm, n, size, mats, spread=0.75, sink=0.25):
    """A cluster of crystals fanning out of one spot along its normal (rock candy, mineral druse)."""
    nrm = V(nrm).normalized(); base = V(base)
    u, v = perp_frame(nrm)
    for k in range(n):
        a = rng.uniform(0, 2 * math.pi); tilt = rng.uniform(0.0, spread) * (0.4 if k == 0 else 1.0)
        d = (nrm + (u * math.cos(a) + v * math.sin(a)) * tilt).normalized()
        L = size * (1.0 if k == 0 else rng.uniform(0.35, 0.85))
        r = L * rng.uniform(0.12, 0.18)
        off = (u * math.cos(a + 1.3) + v * math.sin(a + 1.3)) * size * rng.uniform(0.0, 0.3)
        prism(base + off - d * (L * sink * 0.4), d, L, r, rng.choice(mats), sides=6, twist=rng.uniform(0, 1))

def puffs(rng, centres, m, shadow=False):
    """Soft translucent puffs (smoke, vapour, pollen haze)."""
    for (c, r) in centres:
        o = sphere(c, r, m, seg=24)
        if not shadow:
            no_shadow(o)

def plume(rng, start, drift, n, r0, r1, m, jitter=0.5):
    """A rising column of puffs from one source, widening and drifting."""
    out = []
    for k in range(n):
        t = k / max(n - 1, 1)
        c = V(start) + V(drift) * t + V((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-0.3, 0.3))) * jitter * (0.3 + t)
        out.append((c, r0 + (r1 - r0) * t * rng.uniform(0.8, 1.2)))
    puffs(rng, out, m)

def surf_point(S, x, y, default=None):
    z = S.z(x, y)
    return None if z is None else V((x, y, z))


def ward_airlock():
    """Common Cold. One story: a fleshy wound in the tissue; crystalline spore mites try to crawl out of it and get
    caught in the glossy translucent mucus that oozes from the wound's lips (the ward's rule: mucus slows enemies)."""
    np = _np
    A, B, PHI = 3.0, 1.75, 0.22                      # wound half-axes and rotation
    c, s = math.cos(PHI), math.sin(PHI)
    def wound(x, y):
        xr = c * x + s * y; yr = -s * x + c * y
        th = np.arctan2(yr / B, xr / A)
        rho = np.sqrt((xr / A) ** 2 + (yr / B) ** 2) * (1 + 0.07 * np.sin(3 * th + 0.5) + 0.04 * np.sin(7 * th + 1.3))
        return rho, th
    MOUNDS = ((-11, 15, 4.5, 2.4), (6, 19, 5.5, 3.2), (17, 12, 4.0, 2.0), (-3, 27, 7, 4.0), (24, 24, 6, 3.0),
              (-22, 30, 8, 4.0))
    def hfn(x, y):
        rho, th = wound(x, y)
        lip_h = 0.85 + 0.2 * np.sin(2 * th + 1.0) + 0.08 * np.sin(5 * th + 2.0)
        z = lip_h * np.exp(-((rho - 1.0) / 0.2) ** 2)
        z = z + 0.07 * np.sin(13 * th + 1.7 * np.sin(3 * th)) * np.exp(-((rho - 1.08) / 0.25) ** 2)   # puckered folds
        z = z + 0.65 * np.exp(-(rho / 2.4) ** 2)                                                   # inflamed swelling
        z = z - 4.6 * sstep(0.95, 0.58, rho) ** 1.1                                                # the throat
        far = sstep(1.3, 2.8, rho)
        z = z + far * (0.9 * fbm(x, y, 0.05, 3, 1) + 0.2 * fbm(x, y, 0.35, 2, 7)) + 0.035 * fbm(x, y, 1.6, 2, 9)
        for (hx, hy, hr, ha) in MOUNDS:
            z = z + ha * np.exp(-(((x - hx) / hr) ** 2 + ((y - hy) / (hr * 0.75)) ** 2))
        z = z + 5.6 * np.exp(-(((x + 7.5) / 5.5) ** 2 + ((y + 8.6) / 1.5) ** 2))                    # near ridge (blurred)
        return z
    def attrs(x, y):
        rho, th = wound(x, y)
        return {'lip': np.exp(-((rho - 1.0) / 0.26) ** 2), 'inflame': np.exp(-(rho / 2.3) ** 2),
                'deep': sstep(0.99, 0.83, rho), 'glow': sstep(0.8, 0.5, rho)}
    hz = scalar_h(hfn)
    def at(th, rho, up=0.0):
        e = 1 + 0.07 * math.sin(3 * th + 0.5) + 0.04 * math.sin(7 * th + 1.3)
        r0 = rho / e
        xr, yr = r0 * A * math.cos(th), r0 * B * math.sin(th)
        x, y = c * xr - s * yr, s * xr + c * yr
        return V((x, y, hz(x, y) + up))
    def out_dir(th):
        p = at(th, 1.0)
        return math.atan2(p.y, p.x)
    tis = tissue_mat('tissue', '#fbe0d8', '#eeb2bc', mot=('#ffffff', '#efd2ea'), mot_amt=0.4, cell=3.2,
                     membrane='#fff2ee', mem_amt=0.16, var='#f6c4d2', var_amt=0.35, nuclei=('#f2a4b2', 0.12, 0.3),
                     sss=0.35, attrs=[('inflame', '#f490a6', 0.55, 1.0), ('lip', '#e06c88', 0.6, 1.4),
                                      ('deep', '#12051a', 0.98, 1.0)],
                     attr_emit=[('glow', '#8a4ae0', 3.0, 2.0)], attr_coat=('lip', 1.0, 0.16), coat=0.04)
    polar_ground(tis, hfn, attrs)
    # ---- the mites: one hauling itself over the front lip (the hero), one already out and stuck in a puddle,
    #      one climbing the far wall behind the web, one more down in the glow
    hA = out_dir(-1.35) + 0.25
    mA = place_on(ms.m_spore_mite, hz, *at(-1.35, 1.3)[:2], hA, 1.35, lift=0.14)
    mB = place_on(ms.m_spore_mite, hz, *at(-0.62, 1.72)[:2], out_dir(-0.62) + 0.5, 1.1, lift=-0.06)
    mC = place_on(ms.m_spore_mite, hz, *at(1.75, 0.78)[:2], out_dir(1.75), 1.05, lift=0.12)
    mD = place_on(ms.m_spore_mite, hz, *at(-0.5, 0.58)[:2], out_dir(-0.5) + 0.3, 0.9, lift=0.1)
    # ---- mucus
    thin = slime('mucus', emit=0.28, alpha_edge=0.55)
    thick = slime('mucus_thick', tint='#c4f7e2', edge='#62d6b4', alpha_face=0.2, alpha_edge=0.75, emit=0.3)
    # a web of threads across the opening, sagging into the throat
    # like saliva strings in a yawning mouth: from the crest of the near lip to the inner edge of the far lip,
    # sagging into the dark throat (both ends visible from the camera), plus two strung across the back
    web = [(-2.2, 2.05, 1.25, ((0.45, 0.05, 0.035), (0.7, 0.045, 0.03))), (-1.95, 2.45, 1.05, ((0.55, 0.055, 0.04),)),
           (-1.6, 1.3, 1.4, ((0.4, 0.045, 0.03), (0.62, 0.06, 0.04))), (-0.95, 1.2, 0.95, ((0.5, 0.05, 0.035),)),
           (-0.65, 0.4, 0.8, ((0.58, 0.045, 0.035),)), (-2.5, 2.9, 1.1, ((0.5, 0.05, 0.035),)),
           (-1.75, 1.72, 0.9, ())]
    for (t1, t2, sag, beads) in web:
        strand(at(t1, 1.0, 0.02), at(t2, 0.92, 0.0), sag, 0.045, 0.012, thin, beads=beads, sides=10)
    for (t1, ln, dr) in ((-2.25, 1.6, 0.12), (2.3, 2.1, 0.14), (1.0, 1.3, 0.1), (-1.85, 1.9, 0.13)):
        p = at(t1, 0.9, 0.0)
        drip(p, ln, 0.05, dr, thin, lean=(-p.x * 0.08, -p.y * 0.08, 0.0))
    # tongues of mucus oozing over the lips and down the outer slopes
    def tongue(th0, th1, r_end, w=0.22, drips=1):
        rr = [0.88 + (r_end - 0.88) * k / 9 for k in range(10)]
        els = []
        for k, r_ in enumerate(rr):
            t = k / 9
            p = at(th0 + (th1 - th0) * t, r_)
            rad = w * (0.8 + 0.9 * t ** 1.5)
            els.append(((p.x, p.y, p.z + rad * 0.12), rad, (1.15, 1.15, 0.5)))
        ms.metaball(els, thick, res=0.04)
        e = at(th1, r_end)
        for k in range(drips):                        # a heavy bead at the front of the flow
            sphere((e.x, e.y, e.z + w * 0.35), w * 0.75, thick, scale=(1, 1, 0.8), seg=24)
    tongue(-0.75, -0.66, 1.55, w=0.24)                   # this one feeds mite B's puddle
    # mite A: threads from the lip behind it drape over its back and pin it to the tissue; a glob on its rear legs
    def drape(pts, r0=0.055, r1=0.03):
        sweep([V(p) for p in pts], lambda t: r1 + (r0 - r1) * abs(2 * t - 1) ** 1.5, thin, sides=10, per=8)
    def ground_near(emp, lp):
        g = local_pt(emp, lp); g.z = hz(g.x, g.y) + 0.03
        return g
    for tl, lp, sag in ((-1.62, (-0.5, 0.6, 0.35), 0.3), (-1.0, (-0.2, -0.65, 0.3), 0.32),
                        (-1.45, (-0.3, 0.25, 0.95), 0.18), (-1.15, (0.1, -0.3, 0.9), 0.22)):
        strand(at(tl, 0.97, 0.03), local_pt(mA, lp), sag, 0.05, 0.016, thin)
    lipA = at(-1.38, 0.97, 0.05)
    tailA = local_pt(mA, (-1.15, 0.0, 0.18))
    rear = [(local_pt(mA, (-0.45, 0.0, 0.36)), 0.64, (1.15, 1.08, 0.9)), (local_pt(mA, (-0.25, 0.52, 0.12)), 0.32, (1, 1, 0.7)),
            (local_pt(mA, (-0.25, -0.52, 0.12)), 0.32, (1, 1, 0.7)), (tailA, 0.42, (1.2, 1, 0.65))]
    for k in range(1, 4):                                # a slime bridge back to the lip it came over
        q = tailA.lerp(lipA, k / 4)
        rear.append((q, 0.3 - 0.03 * k, (1.1, 1.1, 0.7)))
    ms.metaball([(tuple(p), r, sc) for p, r, sc in rear], thick, res=0.045)
    # mite B: legs sunk in a puddle that the right-hand tongue feeds; threads pull at its back
    cB = local_pt(mB, (0.0, 0.0, 0.0))
    pud = [((cB.x, cB.y, hz(cB.x, cB.y) + 0.1), 0.85, (1.3, 1.15, 0.55)),
           ((cB.x - 0.65, cB.y + 0.35, hz(cB.x - 0.65, cB.y + 0.35) + 0.06), 0.6, (1.2, 1.0, 0.5)),
           ((cB.x + 0.45, cB.y - 0.5, hz(cB.x + 0.45, cB.y - 0.5) + 0.05), 0.5, (1.1, 1.0, 0.5))]
    ms.metaball(pud, thick, res=0.045)
    drape([ground_near(mB, (-0.9, 0.9, 0.0)), local_pt(mB, (-0.4, 0.3, 0.8)), local_pt(mB, (0.2, -0.1, 0.85)),
           ground_near(mB, (0.8, -0.9, 0.0))], 0.05, 0.025)
    drape([ground_near(mB, (-1.1, -0.6, 0.0)), local_pt(mB, (-0.6, -0.2, 0.7)), local_pt(mB, (0.0, 0.35, 0.8)),
           ground_near(mB, (0.6, 1.0, 0.0))], 0.05, 0.025)
    # mite C behind the web: two threads hold its crystal crest back toward the far lip
    for tl, lp in ((1.55, (-0.1, 0.25, 0.8)), (1.95, (-0.2, -0.25, 0.75))):
        strand(at(tl, 0.97, 0.02), local_pt(mC, lp), 0.15, 0.055, 0.02, thin)
    # ---- light: warm key from the upper left, violet glow from inside the wound, cool rim from behind
    lights(key=2.4, key_col=(1.0, 0.94, 0.9), key_dir=(-0.9, -0.25, 1.1), fill=0.35, rim=0.85,
           rim_dir=(0.5, 1.0, 0.45), rim_col=(1.0, 0.86, 0.95))
    point((0.0, 0.0, -3.8), (0.62, 0.36, 1.0), 1500, 1.4)
    point((0.3, 0.2, -2.0), (0.66, 0.42, 1.0), 260, 1.0)
    world((0.95, 0.84, 0.9), 0.35)
    cam_orbit((1.3, -0.3, -0.5), 16.8, 46, 8, lens=40, focus=tuple(local_pt(mA, (0.0, 0.0, 0.5))), fstop=2.2,
              shift=(-0.1, 0.05))


def ward_lymph_lagoon():
    """Bacteremia. One story: rod-shaped bacteria ride the bloodstream inside a translucent vessel; at the focal point
    a lilac macrophage has caught one of them in the flow. A lymph node glows mint in the background."""
    np = _np
    rng = random.Random(23)
    path = [V((-13.0, -9.5, 2.0)), V((-6.0, -5.5, 2.1)), V((0.5, -0.8, 2.2)), V((5.5, 4.8, 2.15)), V((7.5, 13.5, 2.0)),
            V((7.0, 26.0, 1.9))]
    P = ms.catmull(path, 14)
    pxy = [(p.x, p.y) for p in P]
    MOUNDS = ((-14, 16, 6, 3.0), (18, 14, 6, 3.5), (1, 34, 9, 5.0), (-26, 32, 9, 5.0), (26, 36, 9, 4.0))
    def hfn(x, y):
        d = ms.poly_dist_np(np.stack([x, y], -1), pxy)
        z = -0.9 * np.exp(-(d / 2.7) ** 2) + 0.3 * np.exp(-((d - 3.2) / 1.2) ** 2)       # a soft bed for the vessel
        z = z + 0.8 * fbm(x, y, 0.05, 3, 3) + 0.16 * fbm(x, y, 0.35, 2, 5)
        for (hx, hy, hr, ha) in MOUNDS:
            z = z + ha * np.exp(-(((x - hx) / hr) ** 2 + ((y - hy) / (hr * 0.75)) ** 2))
        return z
    tis = tissue_mat('tissue', '#f7d8e6', '#dca2c4', mot=('#ffffff', '#cdeee2'), mot_amt=0.4, cell=3.0,
                     membrane='#fff0f6', mem_amt=0.15, var='#c4ecdc', var_scale=0.06, var_amt=0.35, sss=0.3, coat=0.05)
    polar_ground(tis, hfn, center=(0.5, -0.8))
    R = 2.0
    organic_tube(path, R, vessel_wall('wall'), seed=1)
    at_s, L = path_sampler(P)
    sF = nearest_s(P, (0.5, -0.8))
    # red cells riding the stream (aligned with the flow, not tumbling dice)
    rbcm = skin('rbc', '#ff7aa0', lo='#ea4c7a', hi='#ffd0dc', deep='#a8285a', sss=0.6, coat=0.9, coat_rough=0.08,
                rim=0.5, rim_col='#ffe4ec', emit=0.25, emit_col='#ff7a9e', bump=0.0, grad='local', cavity=0.45)
    def inside(s_, frac):
        p, d = at_s(s_)
        u, v = perp_frame(d)
        a = rng.uniform(0, 2 * math.pi); rr = R * frac * math.sqrt(rng.random())
        return p + u * math.cos(a) * rr + v * math.sin(a) * rr, d
    for i in range(130):
        s_ = rng.uniform(0.5, L - 0.5)
        if abs(s_ - sF) < 1.8:
            continue
        q, d = inside(s_, 0.8)
        rbc(q, rng.uniform(0.34, 0.44), rbcm, flow_rot(d, rng))
    # bacteria riding along, and the one being caught
    body, shd, tip, eye = ms.inf_mats()
    flag = skin('flag', '#9a72d8', lo='#5a3696', hi='#d0b0ff', sss=0.2, coat=0.8, rim=0.7, rim_col='#e0c8ff',
                bump=0.0, grad='local', cavity=0.2)
    dots = glow_mat('bdot', '#d8b8ff', 3.0, core='#ffffff')
    for (s_, ln, rr) in ((sF - 4.6, 1.5, 0.3), (sF + 3.8, 1.6, 0.32), (sF + 7.5, 1.4, 0.28), (sF - 9.0, 1.3, 0.27),
                         (sF + 12.0, 1.2, 0.25), (sF - 14.0, 1.2, 0.25)):
        q, d = inside(s_, 0.45)
        d = (d + V((rng.uniform(-.2, .2), rng.uniform(-.2, .2), rng.uniform(-.1, .1)))).normalized()
        bacterium(q - d * ln * 0.5, q + d * ln * 0.5, rr, body, flag, dots, rng)
    pF, dF = at_s(sF)
    uF, vF = perp_frame(dF)
    cam_side = V((0.45, -0.9, 0.25)).normalized()
    cF = pF + cam_side * 0.55                              # a little toward the camera so we see it clearly
    bq = cF + cam_side * 0.75 + dF * 0.7
    hero_d = (dF + vF * 0.15).normalized()
    bacterium(bq - hero_d * 0.95, bq + hero_d * 0.95, 0.36, body, flag, dots, rng, nflag=3)
    mac = place(ms.m_macrophage, tuple(cF - dF * 0.35), 1.45, rot=math.atan2(dF.y, dF.x) - 0.3, tilt=(1.15, 0.0))
    macm = skin('macro2', '#c9a6ff', lo='#8a68e0', hi='#ecdfff', deep='#46288e', sss=0.7, sss_scale=0.16, coat=0.75,
                rim=0.45, rim_col='#f0e6ff', bump=0.2, bump_scale=6, grad='local')
    for sgn in (-1, 1):                                    # two pseudopods reaching around the germ
        a0 = cF + uF * (0.5 * sgn) + V((0, 0, 0.2))
        pts = [a0, bq + uF * (0.55 * sgn) - hero_d * 0.3, bq + uF * (0.45 * sgn) + hero_d * 0.55 + V((0, 0, 0.15)),
               bq + uF * (0.12 * sgn) + hero_d * 0.95]
        sweep(pts, lambda t: 0.26 * (1 - 0.65 * t) + 0.05, macm, sides=16, per=8)
    point(tuple(cF + V((0, 0, 1.2))), (1.0, 0.75, 0.85), 220, 0.8)
    # the lymph node glowing mint in the background
    ln_ = place(ms.m_lymph_node, (-4.5, 15.0, hfn(np.array([-4.5]), np.array([15.0]))[0] + 0.3), 3.2, rot=0.6)
    point((-4.5, 13.0, 3.5), (0.5, 1.0, 0.8), 1400, 2.5)
    lights(key=2.3, key_col=(1.0, 0.95, 0.92), key_dir=(-0.9, -0.3, 1.1), fill=0.5, fill_col=(0.78, 1.0, 0.92),
           rim=1.1, rim_dir=(0.4, 1.0, 0.45), rim_col=(0.85, 1.0, 0.95))
    world((0.86, 0.92, 0.95), 0.4)
    cam_orbit(tuple(cF), 15.5, 17, -30, lens=38, focus=tuple(cF), fstop=2.4, shift=(-0.12, 0.0))


def ward_chem_works():
    """Poisoning. One story: an old gland swells out of the tissue like a soft volcano; glowing amber-green poison wells
    up in the fleshy pore on its top, spills over the lip and runs down its veined slope into a pool that stains the
    tissue, and a toxic vapour rises from the pore."""
    np = _np
    rng = random.Random(37)
    GLANDS = ((0.0, 0.0, 1.0), (-11.0, 13.0, 0.6), (12.0, 15.0, 0.65))
    def gland(x, y, gx, gy, k):
        dx, dy = (x - gx) / k, (y - gy) / k
        r = np.sqrt(dx * dx + dy * dy); th = np.arctan2(dy, dx)
        lobes = 1 + 0.12 * np.sin(3 * th + 0.6) + 0.07 * np.sin(5 * th + 1.9)
        return r / lobes, th
    MOUNDS = ((-18, 20, 7, 3.0), (20, 22, 7, 3.0), (0, 36, 10, 5.0), (-30, 32, 9, 4.0), (30, 36, 9, 4.0))
    def body(x, y):
        z = 0.0
        for (gx, gy, k) in GLANDS:
            rr, th = gland(x, y, gx, gy, k)
            notch = 1 - 0.55 * np.exp(-((np.angle(np.exp(1j * (th + 1.55)))) / 0.35) ** 2)   # a low spot in the lip
            z = z + k * (3.4 * np.exp(-(rr / 3.3) ** 2.2) - 1.55 * np.exp(-(rr / 1.12) ** 2.6)
                         + 0.36 * notch * np.exp(-((rr - 1.25) / 0.3) ** 2))
        return z
    def hfn(x, y):
        rr, th = gland(x, y, 0.0, 0.0, 1.0)
        z = body(x, y)
        z = z + 0.12 * fbm(x, y, 0.7, 2, 14) * sstep(0.9, 1.8, rr) * np.exp(-(rr / 4.0) ** 2)    # lumpy flesh
        far = sstep(3.5, 6.5, rr)
        z = z + far * 0.7 * fbm(x, y, 0.05, 3, 11) + 0.1 * fbm(x, y, 0.35, 2, 12)
        for (hx, hy, hr, ha) in MOUNDS:
            z = z + ha * np.exp(-(((x - hx) / hr) ** 2 + ((y - hy) / (hr * 0.75)) ** 2))
        return z
    def attrs(x, y):
        g = np.zeros_like(x); pore = np.zeros_like(x)
        for (gx, gy, k) in GLANDS:
            rr, th = gland(x, y, gx, gy, k)
            g = np.maximum(g, np.exp(-(rr / 3.5) ** 3))
            pore = np.maximum(pore, np.exp(-(rr / 1.25) ** 6))
        rr0, th0 = gland(x, y, 0.0, 0.0, 1.0)
        front = sstep(0.5, -2.0, (y + 0.0) / 1.0)
        stain = np.clip(np.exp(-((rr0 - 3.6) / 1.6) ** 2) * front * (0.7 + 0.5 * fbm(x, y, 0.6, 2, 13)), 0, 1)
        return {'gland': g, 'pore': pore, 'stain': stain}
    tis = tissue_mat('tissue', '#f6d6c8', '#e0a0a0', mot=('#ffffff', '#ecdcb0'), mot_amt=0.4, cell=3.0,
                     membrane='#fff2e8', mem_amt=0.15, var='#e8c48a', var_scale=0.06, var_amt=0.3, sss=0.35, coat=0.05,
                     attrs=[('gland', '#f0a07c', 0.75, 1.0), ('stain', '#b8c850', 0.7, 1.0), ('pore', '#5a2a12', 0.9, 1.0)],
                     attr_emit=[('stain', '#c8e050', 0.35, 2.0), ('pore', '#ff9a30', 1.2, 2.0)],
                     attr_coat=('gland', 0.9, 0.2))
    polar_ground(tis, hfn, attrs)
    hz = scalar_h(hfn)
    # veins climbing the gland
    vein = skin('vein', '#b84a6e', lo='#7a1c44', hi='#e48aa8', sss=0.3, coat=0.9, rim=0.3, bump=0.0, grad='local',
                cavity=0.3)
    for k in range(10):
        th = k * 2 * math.pi / 10 + rng.uniform(-0.15, 0.15)
        pts = []
        for j in range(10):
            rr = 1.55 + j * 0.27
            a = th + 0.16 * math.sin(j * 1.1 + k)
            x, y = rr * math.cos(a), rr * math.sin(a)
            pts.append(V((x, y, hz(x, y) + 0.02)))
        sweep(pts, lambda t: 0.075 * (1 - 0.55 * t) + 0.02, vein, sides=10, per=6)
    # the poison: brimming in the pore, spilling through the low spot in the lip, running down into a pool
    tox = slime('toxic', tint='#efffb8', edge='#b4e040', alpha_face=0.4, alpha_edge=0.92, emit=1.4)
    zpool = hz(0.0, 0.0) + 0.95
    sphere((0.0, 0.0, zpool), 1.32, tox, scale=(1, 1, 0.12), seg=56)
    def downhill(x, y, steps, ds=0.16, wander=0.0):
        out = []
        for i in range(steps):
            e = 0.05
            gx = (hz(x + e, y) - hz(x - e, y)) / (2 * e); gy = (hz(x, y + e) - hz(x, y - e)) / (2 * e)
            gl = math.hypot(gx, gy) + 1e-6
            x -= gx / gl * ds; y -= gy / gl * ds
            x += wander * math.sin(i * 0.7) * ds * 0.3
            out.append((x, y))
        return out
    for (th, steps, w, wander) in ((-1.55, 26, 0.3, 0.5), (-1.2, 20, 0.22, -0.6), (-1.95, 18, 0.2, 0.4)):
        x0, y0 = 1.2 * math.cos(th), 1.2 * math.sin(th)
        pts = [(0.85 * math.cos(th), 0.85 * math.sin(th)), (x0, y0)] + downhill(x0, y0, steps, wander=wander)
        els = []
        for i, (x, y) in enumerate(pts):
            t = i / (len(pts) - 1)
            r = w * (0.9 + 0.5 * t)
            els.append(((x, y, hz(x, y) + r * 0.25 + (0.12 if i == 0 else 0.0)), r, (1.0, 1.0, 0.62)))
        ms.metaball(els, tox, res=0.035)
    pool = []
    for (th, rr, rad) in ((-1.6, 4.1, 1.05), (-1.25, 4.3, 0.8), (-1.95, 4.2, 0.85), (-1.45, 4.9, 0.7), (-1.8, 5.0, 0.6)):
        x, y = rr * math.cos(th), rr * math.sin(th)
        pool.append(((x, y, hz(x, y) + 0.05), rad, (1.3, 1.15, 0.22)))
    ms.metaball(pool, tox, res=0.05)
    for (gx, gy, k) in GLANDS[1:]:                         # the far glands brim too
        sphere((gx, gy, hz(gx, gy) + 0.95 * k), 1.32 * k, tox, scale=(1, 1, 0.12), seg=40)
    point((0.0, -3.4, hz(0.0, -3.4) + 1.2), (0.8, 1.0, 0.4), 450, 1.5)
    point((0.0, 0.0, zpool + 1.0), (0.85, 1.0, 0.45), 500, 1.2)
    # bubbles breaking the poison surface, and the vapour plume rising from the pore
    bub = slime('bub', tint='#f6ffd8', edge='#c8f070', alpha_face=0.12, alpha_edge=0.8, emit=0.5)
    for k in range(7):
        a = rng.uniform(0, 2 * math.pi); rr = rng.uniform(0.1, 0.8)
        sphere((rr * math.cos(a), rr * math.sin(a), zpool + 0.06), rng.uniform(0.1, 0.22), bub, scale=(1, 1, 0.7), seg=20)
    for k in range(4):
        t = (k + 1) / 4
        sphere((0.2 * t, 0.1, zpool + 0.4 + t * 1.6), 0.2 - 0.1 * t, bub, seg=20)
    vap = puff_mat('vapour', '#d8ec8c', alpha=0.4, emit=0.3)
    plume(rng, (0.3, 0.2, zpool + 1.6), (4.5, 2.0, 5.0), 16, 0.8, 2.4, vap, jitter=0.6)
    for (gx, gy, k) in GLANDS[1:]:
        plume(rng, (gx, gy, hz(gx, gy) + 1.6 * k), (2.5, 1.0, 4.0), 9, 0.5, 1.4, vap, jitter=0.5)
    lights(key=2.3, key_col=(1.0, 0.94, 0.86), key_dir=(-0.9, -0.3, 1.1), fill=0.45, fill_col=(0.9, 1.0, 0.85),
           rim=1.0, rim_dir=(0.5, 1.0, 0.45), rim_col=(1.0, 0.95, 0.8))
    world((0.95, 0.9, 0.82), 0.38)
    cam_orbit((0.0, -0.6, hz(0.0, 0.0) + 0.6), 16.0, 34, 6, lens=40, focus=(0.0, -2.2, hz(0.0, -2.2) + 0.4), fstop=2.8,
              shift=(-0.12, 0.03))


def acinus(rng, c, R, n, mats, specm, rmin=0.2, rmax=0.42, squash=0.75):
    """A bunch of alveoli around a bronchiole tip: glossy translucent sacs packed in a rounded lobule."""
    pts = []
    for _ in range(6000):
        if len(pts) >= n:
            break
        p = Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-1, 1)))
        if p.length > 1:
            continue
        q = Vector((c[0] + p.x * R, c[1] + p.y * R, c[2] + p.z * R * squash))
        r = rng.uniform(rmin, rmax) * (1.15 - 0.35 * p.length)
        if all((q - o).length > (r + ro) * 0.6 for o, ro in pts):
            pts.append((q, r))
    # a soft lobule body underneath holds the sacs together (grapes on a stalk, not loose marbles)
    ms.metaball([(tuple(c), R * 0.78, (1.0, 1.0, squash))] + [(tuple(q), r * 0.9, (1, 1, 1)) for q, r in pts[:12]],
                mats[-2], res=0.08, thr=0.6)
    for q, r in pts:
        sphere(q, r, rng.choice(mats), seg=32)
        if rng.random() < 0.22:              # a soot speck stuck to the sac
            d = Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(0.3, 1))).normalized()
            sphere(q + d * r * 0.97, r * rng.uniform(0.07, 0.13), specm, seg=10)


def ward_thin_air():
    """Smoker's Lungs. One story: a bronchiole ends in a bunch of alveoli; dark smoke rolls in along it and its soot
    settles on the sacs: the far side of the bunch is grey and blackened, the near side still pink. A dust-cell
    macrophage clings to a sooty sac, speckled with the soot it has eaten."""
    np = _np
    rng = random.Random(41)
    MOUNDS = ((-15, 16, 6, 3.0), (16, 16, 6, 3.0), (2, 32, 10, 5.0), (-28, 30, 9, 4.0), (28, 34, 9, 4.0))
    def hfn(x, y):
        z = 0.8 * fbm(x, y, 0.05, 3, 21) + 0.15 * fbm(x, y, 0.35, 2, 22)
        for (hx, hy, hr, ha) in MOUNDS:
            z = z + ha * np.exp(-(((x - hx) / hr) ** 2 + ((y - hy) / (hr * 0.75)) ** 2))
        return z
    tis = tissue_mat('tissue', '#e6d2d8', '#c4a6b2', mot=('#ffffff', '#cac2d4'), mot_amt=0.45, cell=3.0,
                     membrane='#f6eef2', mem_amt=0.15, var='#a89aa8', var_scale=0.06, var_amt=0.35,
                     stain=('#4a3e44', 0.45, 4.0), sss=0.25, coat=0.05)
    polar_ground(tis, hfn)
    hz = scalar_h(hfn)
    C = V((1.2, 1.0, hz(1.2, 1.0) + 2.3))
    healthy = skin('alv_h', '#f4b4c2', lo='#d0708a', hi='#ffe2ea', deep='#8a2a4e', sss=0.6, sss_scale=0.12, coat=1.0,
                   coat_rough=0.05, rim=0.55, rim_col='#fff0f4', bump=0.08, bump_scale=12, grad='local', cavity=0.4)
    stained = skin('alv_s', '#c8aab4', lo='#8a6c7a', hi='#ece0e6', deep='#3a2a34', sss=0.5, coat=0.9, coat_rough=0.08,
                   rim=0.45, rim_col='#f4ecf0', bump=0.12, bump_scale=12, grad='local', cavity=0.55, mottle=0.3)
    def sooty_mat(name, base, amt):
        m = skin(name, base, lo=ms.tint(base, -0.5), hi=ms.tint(base, 0.35), deep='#14100f', sss=0.35, coat=0.7,
                 coat_rough=0.12, rim=0.3, rim_col='#e0d8dc', bump=0.2, bump_scale=14, grad='local', cavity=0.7,
                 mottle=0.4)
        t = m.node_tree; b = ms.node_of(t, 'BSDF_PRINCIPLED')
        src = b.inputs['Base Color'].links[0].from_socket
        tc = nd(t, 'ShaderNodeTexCoord')
        vd = voronoi(t, tc.outputs['Object'], 9.0, 'F1')
        spec = maprange(t, vd, 0.06, 0.16, amt, 0.0)
        t.links.new(mixc(t, spec, src, '#18120f'), b.inputs['Base Color'])
        return m
    sooty = sooty_mat('alv_k', '#8a7a82', 1.0)
    grey = sooty_mat('alv_g', '#b09ca6', 0.6)
    # the bunch of alveoli: packed sacs; soot grows toward the smoke (the -X side)
    pts = []
    for _ in range(9000):
        if len(pts) >= 85:
            break
        p = V((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-1, 1)))
        if p.length > 1:
            continue
        q = C + V((p.x * 2.6, p.y * 2.1, p.z * 1.7))
        r = rng.uniform(0.42, 0.66) * (1.12 - 0.3 * p.length)
        if all((q - o).length > (r + ro) * 0.68 for o, ro in pts):
            pts.append((q, r))
    ms.metaball([(tuple(C), 1.9, (1.3, 1.1, 0.85))], stained, res=0.1)
    for q, r in pts:
        k = (C.x - q.x) / 2.6 * 0.6 + 0.45 + rng.uniform(-0.15, 0.15)     # 0 = clean (right) .. 1 = sooty (left)
        m = healthy if k < 0.32 else stained if k < 0.55 else grey if k < 0.78 else sooty
        sphere(q, r, m, seg=32)
    # the bronchiole: from the dark left into the bunch, cartilage-ringed, sooty inside
    bron = skin('bron', '#e6d2da', lo='#a8909c', hi='#fff4f8', deep='#5a4250', sss=0.45, coat=0.85, rim=0.35,
                grad='local', bump=0.0, cavity=0.45)
    bpath = [V((-14.0, 7.0, C.z + 1.6)), V((-8.0, 5.0, C.z + 1.1)), V((-3.5, 2.8, C.z + 0.5)), C + V((-2.0, 0.6, 0.2))]
    sweep(bpath, lambda t: 0.8 - 0.35 * t, bron, sides=28, per=12, ribs=(0.5, 0.06))
    # smoke rolling in along the bronchiole and curling around the sooty side
    smk = puff_mat('smoke', '#5c5460', alpha=0.5, emit=0.0)
    smk2 = puff_mat('smoke2', '#8a8290', alpha=0.38, emit=0.0)
    BP = ms.catmull(bpath, 10)
    for k in range(16):
        t = 0.35 + 0.65 * k / 15
        p = BP[min(int(t * (len(BP) - 1)), len(BP) - 1)]
        c = p + V((rng.uniform(-0.8, 0.8), rng.uniform(-0.9, 0.9), rng.uniform(-0.2, 1.2))) * (0.6 + t)
        puffs(rng, [(c, rng.uniform(0.6, 1.2) * (0.8 + 0.6 * t))], smk if k % 2 else smk2)
    for k in range(7):
        a = rng.uniform(2.2, 4.0); rr = rng.uniform(2.7, 3.4)
        c = C + V((rr * math.cos(a), rr * math.sin(a) * 0.8, rng.uniform(-0.2, 1.8)))
        puffs(rng, [(c, rng.uniform(0.7, 1.3))], smk2)
    # soot: specks carried by the smoke and settling on the left sacs
    soot = skin('soot', '#2a2226', lo='#120e10', hi='#5a5056', sss=0.0, coat=0.5, rim=0.15, bump=0.3, bump_scale=30,
                grad='local', cavity=0.3)
    for k in range(70):
        t = rng.random() ** 0.7
        p = BP[min(int(t * (len(BP) - 1)), len(BP) - 1)]
        c = p + V((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-0.6, 1.0))) * (0.5 + 0.8 * t)
        sphere(c, rng.uniform(0.03, 0.08), soot, seg=10)
    for q, r in pts:
        if (C.x - q.x) > 0.6:
            for j in range(rng.randint(1, 4)):
                d = V((rng.uniform(-1, 0.2), rng.uniform(-1, 1), rng.uniform(-0.2, 1))).normalized()
                sphere(q + d * r * 0.97, rng.uniform(0.04, 0.09), soot, seg=10)
    # a dust-cell macrophage clinging to the front of the bunch, full of eaten soot
    lights(key=1.9, key_col=(0.98, 0.94, 0.9), key_dir=(-0.4, -0.6, 1.1), fill=0.55, fill_col=(0.8, 0.82, 0.98),
           rim=1.2, rim_dir=(0.6, 1.0, 0.45), rim_col=(0.95, 0.92, 1.0))
    point(tuple(C + V((1.5, -2.5, 1.5))), (1.0, 0.8, 0.82), 350, 1.5)
    world((0.82, 0.8, 0.86), 0.4)
    cam_orbit(tuple(C + V((-0.4, 0.0, -0.6))), 15.5, 34, 8, lens=42, focus=tuple(C + V((0.0, -1.6, 0.0))), fstop=2.6,
              shift=(-0.12, 0.03))


def ward_phage_nest():
    """Diabetes. One story: the blood is far too sweet: sugar crystallises out of a vessel wall in sparkling rock-candy
    druses that eat into it, and phages have made their nest among the biggest crystals."""
    np = _np
    rng = random.Random(53)
    path = [V((-14.0, -8.0, 0.9)), V((-6.0, -3.5, 0.95)), V((1.0, 0.0, 1.0)), V((6.5, 4.0, 0.95)), V((9.5, 12.0, 0.9)),
            V((10.5, 24.0, 0.8))]
    P = ms.catmull(path, 14)
    pxy = [(p.x, p.y) for p in P]
    MOUNDS = ((-15, 15, 6, 3.0), (18, 14, 6, 3.0), (2, 32, 10, 5.0), (-28, 30, 9, 4.0), (28, 34, 9, 4.0))
    def hfn(x, y):
        d = ms.poly_dist_np(np.stack([x, y], -1), pxy)
        z = -0.55 * np.exp(-(d / 1.6) ** 2) + 0.2 * np.exp(-((d - 2.0) / 0.9) ** 2)
        z = z + 0.7 * fbm(x, y, 0.05, 3, 31) + 0.14 * fbm(x, y, 0.35, 2, 32)
        for (hx, hy, hr, ha) in MOUNDS:
            z = z + ha * np.exp(-(((x - hx) / hr) ** 2 + ((y - hy) / (hr * 0.75)) ** 2))
        return z
    tis = tissue_mat('tissue', '#ffd0e2', '#f29ac0', mot=('#ffffff', '#ffd6ea'), mot_amt=0.4, cell=3.0,
                     membrane='#fff0f8', mem_amt=0.15, var='#ffb4d4', var_amt=0.3, nuclei=('#f58cb6', 0.12, 0.25),
                     sss=0.3, coat=0.05)
    polar_ground(tis, hfn, center=(1.0, 0.0))
    for p in path:
        p.z = hfn(np.array([p.x]), np.array([p.y]))[0] + 0.55
    R = 0.95
    vm = vessel_skin('vess', '#f27a9a')
    organic_tube(path, R, vm, ripple=0.025, period=1.0, bulge=0.06, sides=48, per=14, seed=2)
    P = ms.catmull(path, 14)
    at_s, L = path_sampler(P)
    sugar = slime('sugar', tint='#fffafd', edge='#ffffff', alpha_face=0.18, alpha_edge=0.85, emit=0.18, spec=1.3)
    frost = skin('frost', '#fff4fa', lo='#e6d2e2', hi='#ffffff', deep='#b496b4', sss=0.6, coat=0.6, coat_rough=0.2,
                 rough=0.4, rim=0.5, rim_col='#ffffff', bump=0.4, bump_scale=30, grad='local', cavity=0.3)
    crust = skin('crust', '#fbe6f0', lo='#e8c4d8', hi='#ffffff', sss=0.4, coat=0.3, rough=0.6, rim=0.3, bump=0.5,
                 bump_scale=40, grad='local', cavity=0.4)
    sF = nearest_s(P, (1.0, 0.0))
    mats = [sugar, sugar, sugar, frost]
    hero_top = None
    for (ds, size, n, ang) in ((0.0, 2.8, 18, 0.35), (-6.5, 1.3, 9, -0.2), (5.2, 1.5, 10, 0.5), (10.5, 1.1, 8, -0.4),
                               (16.5, 0.9, 7, 0.3)):
        p, d = at_s(sF + ds)
        u = V((-d.y, d.x, 0)).normalized()
        nrm = (V((0, 0, 1)) + u * math.sin(ang) * 0.8 - V((0.45, -0.9, 0)).normalized() * 0.25).normalized()
        base = p + nrm * (R * 0.85)
        druse(rng, base, nrm, n, size, mats, spread=0.85)
        # where the sugar eats into the wall: a pale crust and a sprinkle of small grains
        sphere(base - nrm * 0.15, R * 0.75, crust, scale=(1.2, 1.2, 0.45), rot=nrm.to_track_quat('Z', 'Y').to_euler(),
               seg=24)
        for j in range(10):
            a = rng.uniform(0, 2 * math.pi); rr = rng.uniform(0.5, 1.3) * size * 0.6
            q = base + (u * math.cos(a) + d * math.sin(a)) * rr
            prism(q - nrm * 0.05, (nrm + V((rng.uniform(-.5, .5), rng.uniform(-.5, .5), 0))).normalized(),
                  rng.uniform(0.12, 0.3), rng.uniform(0.04, 0.07), rng.choice(mats))
        if ds == 0.0:
            hero_top = base + nrm * size
            hero_base, hero_n, hero_u = base, nrm, u
    # the nest: a phage perched on the big druse, another climbing the next one
    perch = hero_base + hero_n * 1.35 - hero_u * 0.95 + V((0, -0.35, 0))
    place(ms.m_phage, tuple(perch), 1.0, rot=-1.75, tilt=(0.25, -0.35))
    p2, d2 = at_s(sF + 5.2)
    place(ms.m_phage, tuple(p2 + V((0.2, -0.6, R + 0.75))), 0.72, rot=-2.4, tilt=(0.3, -0.2))
    lights(key=2.5, key_col=(1.0, 0.96, 0.94), key_dir=(-0.9, -0.3, 1.1), fill=0.5, fill_col=(1.0, 0.86, 0.95),
           rim=1.3, rim_dir=(0.5, 1.0, 0.45), rim_col=(1.0, 0.92, 0.96))
    point(tuple(hero_top + V((1.5, -2.0, 1.0))), (1.0, 0.9, 0.95), 250, 1.0)
    world((1.0, 0.86, 0.92), 0.45)
    pF, _ = at_s(sF)
    cam_orbit(tuple(pF + V((0.2, 0.0, 1.4))), 14.5, 36, -24, lens=40, focus=tuple(pF + V((0, -0.4, 1.8))), fstop=2.6,
              shift=(-0.12, 0.03))


def halfpipe(path, R, r, th0, th1, m_out, m_in, m_cut, per=14, sides=72, radial=8):
    """A vessel cut open lengthwise: outer wall, inner lining and the layered cut faces (attribute 'rad')."""
    import numpy as np
    P = ms.catmull(path, per)
    n = len(P)
    T = [(P[min(i + 1, n - 1)] - P[max(i - 1, 0)]).normalized() for i in range(n)]
    bm = bmesh.new()
    lay = bm.verts.layers.float.new('rad')
    def frame(i):
        t = T[i]; up = Vector((0, 0, 1))
        Nn = (up - t * up.dot(t)).normalized(); Bn = t.cross(Nn).normalized()
        return Nn, Bn
    ths = [th0 + (th1 - th0) * j / sides for j in range(sides + 1)]
    outer, inner = [], []
    for i in range(n):
        Nn, Bn = frame(i)
        ro, ri = [], []
        for th in ths:
            dirv = Bn * math.cos(th) + Nn * math.sin(th)
            vo = bm.verts.new(P[i] + dirv * R); vo[lay] = 1.0; ro.append(vo)
            vi = bm.verts.new(P[i] + dirv * r); vi[lay] = 0.0; ri.append(vi)
        outer.append(ro); inner.append(ri)
    for i in range(n - 1):
        for j in range(sides):
            f = bm.faces.new((outer[i][j], outer[i + 1][j], outer[i + 1][j + 1], outer[i][j + 1])); f.material_index = 0
            f = bm.faces.new((inner[i][j], inner[i][j + 1], inner[i + 1][j + 1], inner[i + 1][j])); f.material_index = 1
    # cut faces along both edges and the two end caps, subdivided radially so the layer bands can show
    def strip(a, b, idx):
        """quad strip between vertex a (inner) and b (outer) with `radial` steps; returns the new verts"""
        vs = [a]
        for k in range(1, radial):
            f = k / radial
            v = bm.verts.new(a.co.lerp(b.co, f)); v[lay] = f; vs.append(v)
        vs.append(b)
        return vs
    for j in (0, sides):
        rows = [strip(inner[i][j], outer[i][j], j) for i in range(n)]
        for i in range(n - 1):
            for k in range(radial):
                f = bm.faces.new((rows[i][k], rows[i][k + 1], rows[i + 1][k + 1], rows[i + 1][k])); f.material_index = 2
    for i in (0, n - 1):
        cols = [strip(inner[i][j], outer[i][j], j) for j in range(sides + 1)]
        for j in range(sides):
            for k in range(radial):
                f = bm.faces.new((cols[j][k], cols[j + 1][k], cols[j + 1][k + 1], cols[j][k + 1])); f.material_index = 2
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    o = ms.obj_from_bm(bm, [m_out, m_in, m_cut], 'halfpipe')
    # the 'rad' layer -> a point attribute for the shader
    me = o.data
    return o, P


def layered_mat(name):
    """Cut face of a vessel wall: pale lining, a band of rosy muscle with fine fibres, an ivory outer coat."""
    m, t, b = ms._new_mat(name)
    at = nd(t, 'ShaderNodeAttribute'); at.attribute_name = 'rad'
    tc = nd(t, 'ShaderNodeTexCoord')
    fib = noise_tex(t, tc.outputs['Object'], 18.0, 2.0)
    col = ramp(t, at.outputs['Fac'], [(0.0, '#ffe8ec'), (0.12, '#ffd2da'), (0.18, '#f0809a'), (0.55, '#e4607e'),
                                      (0.62, '#f6d8c8'), (1.0, '#fbeee0')], interp='LINEAR')
    col = mixc(t, maprange(t, fib, 0.4, 0.7, 0.0, 0.18), col, '#b8405e', 'MULTIPLY')
    t.links.new(col, b.inputs['Base Color'])
    pset(b, Roughness=0.4, Subsurface_Weight=0.4, Subsurface_Scale=0.1, Coat_Weight=0.6, Coat_Roughness=0.1)
    return m


def ward_drill_core():
    """Atherosclerosis: a cut-away vessel clogged with creamy-yellow fatty plaque, pink blood squeezing through."""
    rng = random.Random(61)
    tis = tissue_mat('tissue', '#f8d6d2', '#e2a4ac', mot=('#ffffff', '#f0d0e0'), mot_amt=0.45, cell=1.0,
                     membrane='#fff0ee', mem_amt=0.3, var='#f0c0c8', var_amt=0.3, sss=0.3)
    g = ground(tis, disp=0.45)
    path = [Vector((21.0, -9.0, 2.3)), Vector((14.0, -3.6, 2.4)), Vector((9.0, 2.0, 2.4)), Vector((6.6, 8.6, 2.3)),
            Vector((6.4, 17.0, 2.2)), Vector((7.0, 26.0, 2.1))]
    Ro, Ri = 2.5, 2.0
    outer = vessel_skin('vout', '#f08aa0')
    lining = skin('lining', '#ffa6ba', lo='#ec7894', hi='#ffe0e8', deep='#c0406a', sss=0.6, coat=1.0, coat_rough=0.05,
                  rim=0.35, rim_col='#ffe4ec', bump=0.15, bump_scale=5, grad='local', cavity=0.45, emit=0.08,
                  emit_col='#ffb0c0')
    o, P = halfpipe(path, Ro, Ri, math.radians(-195), math.radians(15), outer, lining, layered_mat('cut'))
    plaque = skin('plaque', '#ffecc4', lo='#ffcaa4', hi='#fffcf0', deep='#f0a080', sss=1.0, sss_scale=0.25, coat=0.9,
                  coat_rough=0.07, rim=0.55, rim_col='#fff8ec', bump=0.22, bump_scale=9, cells=0.35, cells_scale=7,
                  grad='local', cavity=0.15, emit=0.3, emit_col='#ffc09c', sss_col='#f8a878')
    n = len(P)
    T = [(P[min(i + 1, n - 1)] - P[max(i - 1, 0)]).normalized() for i in range(n)]
    def frame(i):
        t = T[i]; up = Vector((0, 0, 1))
        Nn = (up - t * up.dot(t)).normalized(); Bn = t.cross(Nn).normalized()
        return Nn, Bn
    elems = []
    mid = int(n * 0.34)
    for i in range(int(n * 0.12), int(n * 0.62)):
        k = math.exp(-((i - mid) / (n * 0.1)) ** 2)
        Nn, Bn = frame(i)
        for _ in range(3):
            th = math.radians(rng.uniform(-170, -10))
            dirv = Bn * math.cos(th) + Nn * math.sin(th)
            q = P[i] + dirv * Ri * (0.93 - 0.2 * k)
            elems.append((tuple(q), 0.35 + 0.8 * k * rng.uniform(0.6, 1.1), (1.0, 1.0, 0.9)))
    mb = ms.metaball(elems, plaque, res=0.06, thr=0.6)
    ms.lumpy(mb, 0.05, 2.5, 3)
    pinkc = skin('rbc', '#ff86a6', lo='#e44c78', hi='#ffccd8', deep='#9a2452', sss=0.6, coat=0.9, coat_rough=0.08,
                 rim=0.45, rim_col='#ffe0ea', emit=0.1, emit_col='#ff8aa8', bump=0.0, grad='local', cavity=0.5)
    for i in range(160):
        idx = int(rng.random() * (n - 1))
        Nn, Bn = frame(idx)
        k = math.exp(-((idx - mid) / (n * 0.1)) ** 2)
        lim = Ri * (0.75 - 0.55 * k)
        a = rng.uniform(0, 2 * math.pi); rr = lim * math.sqrt(rng.random())
        q = P[idx] + Bn * math.cos(a) * rr + Nn * (0.4 * Ri * k + math.sin(a) * rr * 0.6)
        rbc(q, rng.uniform(0.27, 0.33) if k > 0.5 else rng.uniform(0.31, 0.39), pinkc, rand_rot(rng))
    plasma = veil('plasma', '#ffc0cc', '#ff9cb4', alpha=0.03, edge_alpha=0.2, emit=0.3, emit_col='#ff9cb8')
    sweep([p.copy() for p in path], Ri * 0.98, plasma, sides=48, per=12, caps=(False, False))
    Nn, Bn = frame(mid)
    q = P[mid] - Nn * 0.4 + Bn * 0.9
    place(ms.m_driller, (q.x, q.y, q.z + 0.2), 1.25, rot=math.atan2(-Bn.y, -Bn.x), tilt=(0.0, -0.3))
    motes(rng, 30, ((4, 18), (-6, 12), (0.5, 6)), '#ffe0e8', (0.025, 0.06))
    lights(key=2.6, key_col=(1.0, 0.95, 0.9), fill=0.55, rim=1.3, rim_dir=(0.6, 1.0, 0.45))
    point((10.0, 0.0, 4.2), (1.0, 0.8, 0.78), 300, 1.0)
    Nn, Bn = frame(mid)
    q = P[mid] + Nn * 1.2
    point((q.x, q.y, q.z), (1.0, 0.7, 0.6), 160, 0.8)               # warm light inside the narrowing
    world((0.95, 0.84, 0.88), 0.38)
    cam_orbit((10.4, 1.0, 1.8), 15.5, 46, 2, lens=32, focus=(10.0, -0.2, 2.2), fstop=3.0, shift=(-0.1, 0.02))


def ward_ark_heart():
    """Arrhythmia (final): the giant glowing heart, a jagged ECG glow, the Spore Mother looming in violet dark."""
    rng = random.Random(71)
    tis = tissue_mat('tissue', '#8a5a8a', '#5a3466', mot=('#ffffff', '#9a7ab8'), mot_amt=0.5, cell=1.0,
                     membrane='#b490c0', mem_amt=0.3, var='#3a2050', var_amt=0.5, sss=0.2, rough=0.5,
                     infect=dict(center=(16.0, 18.0), r0=-24.0, r1=-12.0, warp=6.0, glow=1.5))
    g = ground(tis, sx=110, sy=90, disp=0.8)
    S = surf_of([g])
    HX, HY = 5.2, 3.4
    heart = place(ms.m_heart, (HX, HY, S.z(HX, HY, 0.0) + 0.6), 4.1, rot=0.1, tilt=(0.3, 0.0))
    boost(heart, 2.4)
    point((HX, HY - 4.0, 5.0), (1.0, 0.62, 0.6), 900, 2.5)
    point((HX, HY + 1.0, 7.5), (1.0, 0.55, 0.5), 500, 2.0)
    for (dx, dy) in ((-4.5, -1.0), (4.5, 0.5), (0.0, 4.5), (0.0, -4.0)):  # the heart's warm light spilling around it
        point((HX + dx, HY + dy, 1.2), (1.0, 0.45, 0.45), 160, 1.5)
    sm = place(ms.m_spore_mother, (15.6, 21.0, S.z(15.6, 21.0, 0.0) + 0.3), 7.2, rot=math.radians(-122))
    point((17.0, 34.0, 12.0), (0.62, 0.42, 1.0), 7000, 5.0)          # rim light from behind
    point((27.0, 24.0, 5.0), (0.55, 0.35, 1.0), 1200, 3.0)
    body, shd, tip, eye = ms.inf_mats()
    for (x, y, r) in ((10.8, 5.4, 1.6), (16.2, 3.6, 2.2), (12.4, 9.6, 1.3)):
        place(ms.m_spore_mite, (x, y, S.z(x, y, 0.0) + 0.1), r, rot=math.atan2(HY - y, HX - x))
    pts = disc_pts(rng, 130, 0, 28, -6, 28, 0.6,
                   accept=lambda p: (p[0] - HX) ** 2 + (p[1] - HY) ** 2 > 26 and math.hypot(p[0] - 16, p[1] - 18) < 17)
    crystal_field(rng, pts, (shd, tip), 0.4, 1.6, 0.1, 0.24, S)
    for c in ((11.0, 1.0), (9.6, -3.2), (14.6, 6.8), (8.6, 9.4), (17.4, -0.6), (20.0, 8.0)):
        crystal_clump(rng, c, rng.randint(8, 13), (shd, tip), rng.uniform(1.0, 1.7), S)
    # the ECG behind the heart: a calm flat trace entering from the left, breaking into erratic spikes
    y0, z0 = HY + 6.4, 4.8
    xs = [1.4, 1.5, 1.6, 2.0, 2.4, 2.7, 3.2, 4.6, 5.2, 5.5, 6.0, 6.4, 7.4, 8.0, 8.3, 8.8, 9.4, 9.9, 10.3, 11.2, 11.8,
          12.2, 12.6, 13.5, 14.2, 14.6, 15.1, 15.8, 17.0, 17.6, 18.0, 18.8, 20.5, 26.0]
    zs = [0.0, 0.0, 0.0, 0.15, -0.3, 1.1, 0.0, 0.0, 0.2, -0.5, 2.0, -0.9, 0.0, 0.3, -1.4, 2.6, -1.1, 1.4, 0.0, 0.0,
          -0.6, 3.1, -1.8, 0.4, 0.0, 1.9, -0.8, 0.0, 0.0, -0.4, 1.5, 0.0, 0.0, 0.0]
    pts = [Vector((x, y0 + max(x, 0) * 0.15, z0 + z * 0.85)) for x, z in zip(xs, zs)]
    glow_line(pts, 0.055, '#d8fff8', '#4ee6cc', core_str=7.0, halo_str=1.0, halo_k=2.6)
    motes(rng, 60, ((2, 24), (-6, 20), (0.5, 9)), '#c8a4ff', (0.03, 0.08), 4.0)
    lights(key=0.8, key_col=(1.0, 0.85, 0.85), fill=0.25, fill_col=(0.6, 0.5, 1.0), rim=1.3, rim_dir=(0.6, 1.0, 0.35),
           rim_col=(0.72, 0.55, 1.0))
    world((0.22, 0.13, 0.36), 0.32)
    cam_orbit((8.6, 6.0, 2.6), 25.0, 33, 8, lens=30, focus=(HX, HY - 0.6, 1.6), fstop=4.0, shift=(-0.08, 0.04))


def ward_victory():
    """Victory: healed glowing tissue, warm light, a calm heart (calm centre for the result card)."""
    rng = random.Random(83)
    tis = tissue_mat('tissue', '#ffd8c8', '#f2a2a8', mot=('#ffffff', '#ffd8b8'), mot_amt=0.4, cell=1.9,
                     membrane='#ffeec0', mem_amt=0.3, mem_glow=0.1, var='#ffc0a0', var_amt=0.3,
                     nuclei=('#f6b098', 0.12, 0.3), emit_col='#ff9a80', emit=0.03, sss=0.35)
    g = ground(tis, disp=0.5)
    S = surf_of([g])
    heart = place(ms.m_heart, (-6.9, -2.0, S.z(-6.9, -2.0, 0.0) + 0.3), 2.9, rot=0.2)
    boost(heart, 1.6)
    point((-6.9, -3.4, 3.4), (1.0, 0.72, 0.58), 650, 2.0)
    place(ms.m_lung, (9.8, 6.8, S.z(9.8, 6.8, 0.0) + 0.2), 2.3, rot=-0.2)
    place(ms.m_antibody_gland, (10.8, -3.6, S.z(10.8, -3.6, 0.0) + 0.2), 1.7, rot=0.3)
    place(ms.m_gut, (-9.4, 7.0, S.z(-9.4, 7.0, 0.0) + 0.2), 2.0, rot=0.1)
    place(ms.m_macrophage, (13.6, 1.8, S.z(13.6, 1.8, 0.0) + 0.2), 1.3, rot=0.4)
    vm = vessel_skin('vess', '#f47c96')
    bead = ms.glow_mat('bead', '#ffc8b0', 2.2, core='#fff6ea')
    def vessel(pts, r, pulses=(0.5,)):
        P = [Vector((x, y, S.z(x, y, 0.0) + r * 0.7)) for x, y in pts]
        sweep(P, r, vm, sides=24, per=12)
        pp = ms.catmull(P, 12)
        for i in range(3, len(pp) - 3, 5):              # soft glowing beads along the top (a calm pulse)
            sphere(pp[i] + Vector((0, 0, r * 0.82)), r * 0.28, bead, scale=(1, 1, 0.6), seg=16)
    vessel([(-6.0, -1.6), (-2.0, -5.4), (4.0, -6.8), (9.6, -4.2)], 0.3, (0.35, 0.75))
    vessel([(-6.8, 0.2), (-7.6, 4.0), (-8.8, 5.8)], 0.26, (0.5,))
    vessel([(-5.8, -0.6), (-1.6, 7.6), (4.0, 9.8), (8.6, 7.2)], 0.28, (0.3, 0.7))
    vessel([(10.8, -2.2), (12.6, 1.2), (11.0, 5.0)], 0.22, (0.5,))
    motes(rng, 70, ((-15, 16), (-8, 13), (0.4, 6)), '#ffe2a0', (0.03, 0.08), 4.0)
    for i in range(26):                                  # bigger golden bokeh near the frame edges, not the middle
        x, y = rng.uniform(-15, 16), rng.uniform(-9, 13)
        if ((x - 0.6) / 9.0) ** 2 + ((y - 1.2) / 6.5) ** 2 < 1.0:
            continue
        no_shadow(sphere((x, y, rng.uniform(1.0, 5.0)), rng.uniform(0.07, 0.14), emissive('gold', '#ffd890', 5.0), seg=10))
    lights(key=2.8, key_col=(1.0, 0.88, 0.76), fill=0.45, fill_col=(1.0, 0.85, 0.85), rim=1.2,
           rim_dir=(0.7, 1.0, 0.4), rim_col=(1.0, 0.88, 0.78))
    world((1.0, 0.86, 0.8), 0.42)
    cam_orbit((0.6, 1.2, 0.0), 21.0, 44, 0, lens=32, focus=(0.0, 0.0, 0.5), fstop=4.0)


def ward_defeat():
    """Defeat: dim tissue overgrown by the violet infection, a grey heart (calm centre for the result card)."""
    rng = random.Random(97)
    tis = tissue_mat('tissue', '#a2909c', '#76606e', mot=('#ffffff', '#a494b0'), mot_amt=0.5, cell=1.0,
                     membrane='#bcaabc', mem_amt=0.25, var='#5a4a66', var_amt=0.45, sss=0.2, rough=0.55,
                     infect=dict(mode='noise', nscale=0.085, r0=0.42, r1=0.52, glow=0.45, kscale=0.42, edge='#6e4aa8',
                                 cscale=1.6))
    g = ground(tis, disp=0.6)
    S = surf_of([g])
    greym = skin('grey', '#a49ca6', lo='#5a5260', hi='#d2ccd6', deep='#2a2430', sss=0.3, coat=0.5, coat_rough=0.3,
                 rim=0.12, rim_col='#d8d4dc', bump=0.2, bump_scale=6, cavity=0.8)
    HX, HY = 8.4, -1.2
    heart = place(ms.m_heart, (HX, HY, S.z(HX, HY, 0.0) + 0.3), 3.0, rot=-0.3)
    recolor(heart, greym)
    body, shd, tip, eye = ms.inf_mats()
    hs = surf_of([o for o in heart.children_recursive if o.type == 'MESH'])
    for k in range(18):
        a = rng.uniform(0, 2 * math.pi); rr = rng.uniform(0.9, 2.7)
        x, y = HX + rr * math.cos(a), HY + rr * math.sin(a)
        z = hs.z(x, y)
        if z is None:
            continue
        d = Vector((math.cos(a) * 0.5, math.sin(a) * 0.5, 1.0)).normalized()
        shard(Vector((x, y, z - 0.1)), Vector((x, y, z)) + d * rng.uniform(0.4, 1.1), rng.uniform(0.08, 0.16), shd, tip)
    pts = disc_pts(rng, 170, -16, 18, -9, 15, 0.55,
                   accept=lambda p: ((p[0] - 0.4) / 7.2) ** 2 + ((p[1] - 1.4) / 5.2) ** 2 > 1.0 and
                   (p[0] - HX) ** 2 + (p[1] - HY) ** 2 > 9)
    crystal_field(rng, pts, (shd, tip), 0.4, 1.5, 0.1, 0.22, S)
    for c in ((-9.0, 4.5), (-11.0, -3.5), (-5.5, 8.0), (4.0, 9.5), (13.5, 5.5), (-3.0, -6.5), (14.0, -6.5)):
        crystal_clump(rng, c, rng.randint(8, 14), (shd, tip), rng.uniform(1.1, 1.8), S)
    for (x, y, r) in ((-8.6, 0.6, 1.2), (6.0, 7.6, 1.0), (-11.8, 7.4, 1.4)):
        place(ms.m_spore_sac, (x, y, S.z(x, y, 0.0) + 0.05), r, rot=rng.uniform(0, 6))
    for (x, y, r) in ((-6.0, -4.6, 0.9), (4.0, -5.6, 0.8), (13.0, 2.6, 0.9)):
        place(ms.m_spore_mite, (x, y, S.z(x, y, 0.0) + 0.05), r, rot=math.atan2(HY - y, HX - x))
    motes(rng, 50, ((-15, 17), (-8, 13), (0.4, 6)), '#b894ff', (0.03, 0.07), 3.0)
    lights(key=1.4, key_col=(0.9, 0.88, 0.95), fill=0.35, fill_col=(0.6, 0.55, 0.9), rim=1.0, rim_dir=(0.6, 1.0, 0.4),
           rim_col=(0.7, 0.55, 1.0))
    point((0.0, 2.0, 5.0), (0.6, 0.45, 1.0), 300, 4.0)
    world((0.45, 0.38, 0.6), 0.35)
    cam_orbit((0.6, 1.2, 0.0), 21.0, 44, 0, lens=32, focus=(0.0, 0.0, 0.5), fstop=4.0)


# ================================================================ side wards (allergy, thrombosis, tumor, autoimmune)
def puff_mat(name, col, alpha=0.55, emit=0.35, noise_scale=3.0):
    """A fluffy translucent puff: dense in the middle, fading at the silhouette, with a soft noise breakup."""
    m, t, b = ms._new_mat(name)
    out = ms.node_of(t, 'OUTPUT_MATERIAL')
    pset(b, Base_Color=col, Roughness=1.0, Coat_Weight=0.0, Subsurface_Weight=0.0, Specular_IOR_Level=0.1,
         Emission_Color=col, Emission_Strength=emit)
    lw = nd(t, 'ShaderNodeLayerWeight'); lw.inputs['Blend'].default_value = 0.5
    core = math_(t, 'POWER', math_(t, 'SUBTRACT', 1.0, lw.outputs['Facing'], clamp=True), 2.2)
    tc = nd(t, 'ShaderNodeTexCoord')
    nz = maprange(t, noise_tex(t, tc.outputs['Object'], noise_scale, 4.0, 0.6), 0.3, 0.7, 0.35, 1.0)
    fac = math_(t, 'MULTIPLY', math_(t, 'MULTIPLY', core, nz), alpha, clamp=True)
    tr = nd(t, 'ShaderNodeBsdfTransparent')
    mx = nd(t, 'ShaderNodeMixShader')
    t.links.new(fac, mx.inputs['Fac']); t.links.new(tr.outputs[0], mx.inputs[1]); t.links.new(b.outputs[0], mx.inputs[2])
    t.links.new(mx.outputs[0], out.inputs['Surface'])
    try: m.use_transparent_shadow = True
    except Exception: pass
    return m

def cloud(rng, c, size, m, n=26):
    """A stylised fluffy cloud: a cluster of soft puffs, flatter at the bottom."""
    for i in range(n):
        p = Vector((rng.gauss(0, 1) * size[0], rng.gauss(0, 1) * size[1], abs(rng.gauss(0, 1)) * size[2]))
        r = rng.uniform(0.55, 1.0) * min(size) * (1.3 - 0.4 * min(p.length / max(size), 1.0))
        o = sphere(Vector(c) + p, r, m, seg=24)
        no_shadow(o)

def pollen(loc, r, mat, spk, rng, n=34):
    """A pollen grain: a glossy yellow ball covered in short spines (like sunflower / ragweed pollen)."""
    sphere(loc, r, mat, seg=28)
    c = Vector(loc)
    for p in ms.fib_sphere(n):
        d = Vector(p)
        shard(c + d * r * 0.9, c + d * r * rng.uniform(1.28, 1.42), r * 0.13, spk, None, sides=5, split=0.35)

def stretched(loc, r, m, d, k=2.2, seg=16):
    """A blob stretched along direction d (motion streak of a flying granule)."""
    q = Vector(d).normalized().to_track_quat('Z', 'Y')
    return sphere(loc, r, m, scale=(1, 1, k), seg=seg, rot=q.to_euler())

def spark_burst(c, size, m, rng, n=9):
    """A little star of sparks where two cells clash."""
    c = Vector(c)
    for i in range(n):
        d = Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-0.3, 1))).normalized()
        L = size * rng.uniform(0.5, 1.0)
        o = sweep([c + d * size * 0.15, c + d * L], lambda t: size * 0.035 * (1 - 0.85 * t), m, sides=8, per=2,
                  smooth_path=False)
        no_shadow(o)
    no_shadow(sphere(c, size * 0.12, m, seg=12))

def antibody(base, d, s, body, tipm):
    """A Y-shaped antibody: stem along d, two arms splaying forward, glowing tips."""
    base = Vector(base); d = Vector(d).normalized()
    ref = Vector((0, 0, 1)) if abs(d.z) < 0.9 else Vector((1, 0, 0))
    u = d.cross(ref).normalized()
    hinge = base + d * s
    sweep([base, hinge], [s * 0.13, s * 0.12], body, sides=12, per=2, smooth_path=False)
    sphere(hinge, s * 0.13, body, seg=14)
    for sgn in (-1, 1):
        a = (d * math.cos(0.55) + u * math.sin(0.55) * sgn).normalized()
        end = hinge + a * s * 0.75
        sweep([hinge, end], [s * 0.11, s * 0.1], body, sides=12, per=2, smooth_path=False)
        sphere(end, s * 0.12, tipm, seg=12)


def ward_allergy():
    """Allergy. One story: a golden cloud of pollen drifts in and settles on a mast cell; the cell bursts in a fountain
    of magenta histamine granules and the tissue around it swells into a puffy wheal."""
    np = _np
    rng = random.Random(131)
    MX, MY = 1.0, 0.5
    MOUNDS = ((-15, 15, 6, 3.0), (17, 15, 6, 3.0), (2, 32, 10, 5.0), (-28, 30, 9, 4.0), (28, 34, 9, 4.0))
    def hfn(x, y):
        r = np.sqrt((x - MX) ** 2 + (y - MY) ** 2)
        z = 1.5 * np.exp(-(r / 3.4) ** 2) + 0.2 * np.exp(-(r / 1.2) ** 2)                  # the wheal
        z = z + 0.7 * fbm(x, y, 0.05, 3, 41) * sstep(2.5, 6.0, r) + 0.14 * fbm(x, y, 0.35, 2, 42)
        for (hx, hy, hr, ha) in MOUNDS:
            z = z + ha * np.exp(-(((x - hx) / hr) ** 2 + ((y - hy) / (hr * 0.75)) ** 2))
        return z
    def attrs(x, y):
        r = np.sqrt((x - MX) ** 2 + (y - MY) ** 2)
        return {'swell': np.exp(-(r / 3.6) ** 2)}
    tis = tissue_mat('tissue', '#ffd4d6', '#f29aae', mot=('#ffffff', '#ffdcc8'), mot_amt=0.4, cell=3.0,
                     membrane='#fff0f0', mem_amt=0.15, var='#ffa8b8', var_amt=0.3, sss=0.35, coat=0.05,
                     attrs=[('swell', '#f47e98', 0.55, 1.2)], attr_coat=('swell', 0.6, 0.3))
    polar_ground(tis, hfn, attrs, center=(MX, MY))
    hz = scalar_h(hfn)
    mz = hz(MX, MY)
    mast = place(ms.m_mast_cell, (MX, MY, mz + 0.15), 2.5, rot=0.3, tilt=(0.25, 0.0))
    boost(mast, 1.15)
    bpy.context.view_layer.update()
    MS = ms.Surf([o for o in mast.children_recursive if o.type == 'MESH'])
    pol = skin('pollen', '#ffd848', lo='#e09a18', hi='#fff4b0', deep='#8a5208', sss=0.6, sss_scale=0.1, coat=0.8,
               coat_rough=0.12, rim=0.5, rim_col='#fff8d0', emit=0.12, emit_col='#ffd040', bump=0.3, bump_scale=18,
               grad='local', cavity=0.6)
    spk = skin('pspike', '#ffe680', lo='#e8b030', hi='#fffbe0', sss=0.4, coat=0.6, rim=0.5, rim_col='#ffffff',
               bump=0.0, grad='local', cavity=0.2, emit=0.1, emit_col='#ffe060')
    # pollen that has landed on the cell (top and the side facing the cloud)
    for (dx, dy, r) in ((0.9, 0.6, 0.24), (1.4, -0.2, 0.2), (0.3, 1.2, 0.22), (1.6, 0.9, 0.18), (0.7, -0.9, 0.2),
                        (-0.4, 1.4, 0.17)):
        z = MS.z(MX + dx, MY + dy)
        if z is not None:
            pollen((MX + dx, MY + dy, z + r * 0.5), r, pol, spk, rng)
    # the burst: a fountain of granules from the top of the cell
    glite = glow_mat('burst', '#ff3c98', 2.0, core='#ffc0e0')
    gpink = skin('burstp', '#ff8ab8', lo='#e0407a', hi='#ffd0e4', sss=0.6, coat=1.0, rim=0.6, rim_col='#ffe4f0',
                 emit=0.4, emit_col='#ff5aa8', bump=0.0, grad='local', cavity=0.2)
    top = V((MX, MY, (MS.z(MX, MY) or mz + 1.0) + 0.2))
    for k in range(46):
        a = rng.uniform(0, 2 * math.pi); el = rng.uniform(0.35, 1.25)
        vdir = V((math.cos(a) * math.cos(el), math.sin(a) * math.cos(el), math.sin(el)))
        spd = rng.uniform(2.5, 5.0)
        t = rng.uniform(0.15, 1.0)
        p = top + vdir * spd * t + V((0, 0, -1.6 * t * t))
        vel = vdir * spd + V((0, 0, -3.2 * t))
        stretched(p, rng.uniform(0.07, 0.16) * (1.1 - 0.4 * t), glite if rng.random() < 0.55 else gpink, vel,
                  k=1.0 + 1.4 * t)
    point(tuple(top + V((0, -0.8, 1.2))), (1.0, 0.45, 0.75), 380, 1.5)
    # the pollen cloud drifting in from the upper right, trailing grains toward the cell
    cloudm = puff_mat('cloud', '#ffe49a', alpha=0.5, emit=0.3)
    cloudm2 = puff_mat('cloud2', '#ffd88a', alpha=0.4, emit=0.25)
    CC = V((6.4, 6.2, mz + 4.6))
    puffs(rng, [(CC + V((rng.gauss(0, 1) * 2.6, rng.gauss(0, 1) * 1.6, abs(rng.gauss(0, 1)) * 1.1)),
                 rng.uniform(0.9, 1.6)) for _ in range(26)], cloudm)
    puffs(rng, [(CC + V((-2.5, -1.5, -1.2)) + V((rng.gauss(0, 1), rng.gauss(0, 1), rng.gauss(0, 0.5))),
                 rng.uniform(0.6, 1.1)) for _ in range(8)], cloudm2)
    for k in range(16):
        t = (k + rng.random()) / 16
        p = CC.lerp(top + V((0.6, 0.4, 0.8)), t) + V((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-0.5, 0.5))) * (1.4 - t)
        pollen(tuple(p), rng.uniform(0.16, 0.3), pol, spk, rng)
    pollen((5.4, -5.2, mz + 4.8), 0.6, pol, spk, rng, n=44)        # one close to the camera, out of focus
    # a swollen vessel passing behind the wheal
    lights(key=2.5, key_col=(1.0, 0.95, 0.84), key_dir=(-0.9, -0.3, 1.1), fill=0.5, fill_col=(1.0, 0.88, 0.9),
           rim=1.2, rim_dir=(0.6, 1.0, 0.45), rim_col=(1.0, 0.92, 0.8))
    world((1.0, 0.92, 0.84), 0.4)
    cam_orbit((MX + 0.6, MY + 0.8, mz + 1.6), 16.0, 34, 8, lens=40, focus=(MX, MY - 1.0, mz + 1.0), fstop=2.6,
              shift=(-0.12, 0.03))


def ward_thrombosis():
    """Thrombosis. One story: inside a translucent vessel a dark-red clot bound in pale fibrin threads plugs the flow;
    red cells pile up behind it and the vessel bulges, while past the plug the stream runs almost empty."""
    np = _np
    rng = random.Random(149)
    path = [V((-13.0, -9.5, 2.0)), V((-6.0, -5.5, 2.1)), V((0.5, -0.8, 2.2)), V((5.5, 4.8, 2.15)), V((7.5, 13.5, 2.0)),
            V((7.0, 26.0, 1.9))]
    P = ms.catmull(path, 14)
    pxy = [(p.x, p.y) for p in P]
    MOUNDS = ((-14, 16, 6, 3.0), (18, 14, 6, 3.5), (1, 34, 9, 5.0), (-26, 32, 9, 5.0), (26, 36, 9, 4.0))
    def hfn(x, y):
        d = ms.poly_dist_np(np.stack([x, y], -1), pxy)
        z = -0.9 * np.exp(-(d / 2.7) ** 2) + 0.3 * np.exp(-((d - 3.2) / 1.2) ** 2)
        z = z + 0.8 * fbm(x, y, 0.05, 3, 61) + 0.16 * fbm(x, y, 0.35, 2, 62)
        for (hx, hy, hr, ha) in MOUNDS:
            z = z + ha * np.exp(-(((x - hx) / hr) ** 2 + ((y - hy) / (hr * 0.75)) ** 2))
        return z
    tis = tissue_mat('tissue', '#fbd6dc', '#e8a2b2', mot=('#ffffff', '#f2d2e2'), mot_amt=0.45, cell=3.0,
                     membrane='#fff0f2', mem_amt=0.15, var='#f4b8c8', var_amt=0.3, sss=0.3, coat=0.05)
    polar_ground(tis, hfn, center=(0.5, -0.8))
    R = 2.0
    at_s, L = path_sampler(P)
    sF = nearest_s(P, (0.5, -0.8))
    # the wall bulges a little upstream of the plug (pressure), then runs slim past it
    Pw = ms.catmull(path, 16)
    Lw = sum((Pw[i + 1] - Pw[i]).length for i in range(len(Pw) - 1))
    def rw(t):
        s_ = t * Lw
        return R * (1 + 0.03 * math.sin(2 * math.pi * s_ / 1.4) + 0.12 * math.exp(-((s_ - (sF + 3.5)) / 3.0) ** 2)
                    - 0.06 * math.exp(-((s_ - (sF - 4.0)) / 3.0) ** 2))
    sweep(path, rw, vessel_wall('wall'), sides=72, per=16, caps=(False, False))
    plasma = veil('plasma', '#ffe8ee', '#ffb0c4', alpha=0.03, edge_alpha=0.2, emit=0.5, emit_col='#ffb0c4', rough=0.4,
                  coat=0.0)
    sweep(path, lambda t: rw(t) * 0.9, plasma, sides=48, per=16, caps=(False, False))
    clotm = skin('clot', '#b42a50', lo='#6e1030', hi='#ec7094', deep='#3a0418', sss=0.55, coat=1.0, coat_rough=0.05,
                 rim=0.55, rim_col='#ffa0b8', emit=0.08, emit_col='#d03060', bump=0.0, grad='local', cavity=0.6)
    clot2 = skin('clot2', '#9a2046', lo='#5a0a26', hi='#d85a80', deep='#2e0414', sss=0.5, coat=1.0, coat_rough=0.05,
                 rim=0.5, rim_col='#ff94b0', bump=0.0, grad='local', cavity=0.6)
    pinkc = skin('rbc', '#ff7aa0', lo='#ea4c7a', hi='#ffd0dc', deep='#a8285a', sss=0.6, coat=0.9, coat_rough=0.08,
                 rim=0.5, rim_col='#ffe4ec', emit=0.25, emit_col='#ff7a9e', bump=0.0, grad='local', cavity=0.45)
    fib = skin('fibrin', '#fff2dc', lo='#e8d0b0', hi='#ffffff', sss=0.4, coat=0.9, rim=0.6, rim_col='#ffffff',
               emit=0.35, emit_col='#fff0d0', bump=0.0, grad='local', cavity=0.1)
    plat = skin('platelet', '#ffe4c8', lo='#f0b890', hi='#fffaf0', sss=0.5, coat=0.9, rim=0.5, emit=0.2,
                emit_col='#ffd8b0', bump=0.0, grad='local', cavity=0.3)
    pc, dc = at_s(sF)
    uc, vc = perp_frame(dc)
    def in_clot(rad, length):
        a = rng.uniform(0, 2 * math.pi); rr = rad * math.sqrt(rng.random())
        return pc + dc * rng.uniform(-length, length) + uc * math.cos(a) * rr + vc * math.sin(a) * rr
    for i in range(150):
        rbc(in_clot(R * 0.86, 1.3), rng.uniform(0.3, 0.42), clotm if rng.random() < 0.6 else clot2, rand_rot(rng))
    anchors = [in_clot(R * 0.95, 1.6) for i in range(44)]
    for i in range(24):
        a = rng.uniform(0, 2 * math.pi)
        anchors.append(pc + dc * rng.uniform(-1.6, 1.6) + (uc * math.cos(a) + vc * math.sin(a)) * R * 0.97)
    for i in range(190):
        a = rng.choice(anchors); b_ = rng.choice(anchors)
        if (a - b_).length < 0.6 or (a - b_).length > 3.4:
            continue
        sag = (a - b_).length * 0.18
        m1 = a.lerp(b_, 0.33) + V((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-1, 1))) * sag
        m2 = a.lerp(b_, 0.66) + V((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-1, 1))) * sag
        sweep([a, m1, m2, b_], rng.uniform(0.011, 0.022), fib, sides=6, per=5)
    for i in range(28):
        q = in_clot(R * 0.95, 1.5)
        sphere(q, 0.13, plat, scale=(1, 1, 0.45), rot=rand_rot(rng), seg=14)
        for k in range(5):
            d = V((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-1, 1))).normalized()
            sweep([q, q + d * 0.22], [0.03, 0.008], plat, sides=6, per=1, smooth_path=False)
    # upstream: cells pile up against the plug, riding the flow; downstream: almost empty
    for i in range(110):
        s_ = sF + 1.6 + (rng.random() ** 1.7) * 14.0
        p, d = at_s(s_)
        u, v = perp_frame(d)
        a = rng.uniform(0, 2 * math.pi); rr = R * 0.82 * math.sqrt(rng.random())
        rbc(p + u * math.cos(a) * rr + v * math.sin(a) * rr, rng.uniform(0.32, 0.44), pinkc, flow_rot(d, rng))
    for i in range(7):
        s_ = rng.uniform(2.0, sF - 3.0)
        p, d = at_s(s_)
        u, v = perp_frame(d)
        a = rng.uniform(0, 2 * math.pi); rr = R * 0.7 * math.sqrt(rng.random())
        rbc(p + u * math.cos(a) * rr + v * math.sin(a) * rr, rng.uniform(0.32, 0.42), pinkc, flow_rot(d, rng))
    point(tuple(pc + V((0, 0, 2.6))), (1.0, 0.72, 0.78), 300, 1.5)
    place(ms.m_spleen, (13.0, 10.0, hfn(np.array([13.0]), np.array([10.0]))[0] + 0.1), 2.0, rot=2.0)
    lights(key=2.4, key_col=(1.0, 0.95, 0.92), key_dir=(-0.9, -0.3, 1.1), fill=0.55, fill_col=(1.0, 0.86, 0.9),
           rim=1.1, rim_dir=(0.4, 1.0, 0.45), rim_col=(1.0, 0.92, 0.95))
    world((0.95, 0.85, 0.9), 0.4)
    cam_orbit(tuple(pc), 15.5, 17, -30, lens=38, focus=tuple(pc), fstop=2.6, shift=(-0.12, 0.0))


def ward_tumor():
    """Tumour: a rose-violet lumpy growth (our own cells gone wrong) spreading on pink tissue, fed by vessels."""
    rng = random.Random(163)
    TX, TY = 9.6, 3.0
    tis = tissue_mat('tissue', '#fcd4dc', '#eca0b4', mot=('#ffffff', '#f0d0ea'), mot_amt=0.45, cell=1.4,
                     membrane='#fff0f4', mem_amt=0.3, var='#e8b0d0', var_amt=0.35, sss=0.3,
                     infect=dict(center=(TX, TY), r0=-9.0, r1=-5.0, warp=3.0, glow=1.0, cscale=1.8, kscale=0.6))
    g = ground(tis, disp=0.55)
    S = surf_of([g])
    vm = vessel_skin('vess', '#f07090')
    sugar = glow_mat('glucose', '#ffb84a', 2.6, core='#fff0c0')
    def feeder(pts, r):
        P = [Vector((x, y, S.z(x, y, 0.0) + r * 0.7)) for x, y in pts]
        d = (Vector((TX, TY, 0)) - P[-1]); d.z = 0
        P.append(P[-1] + d.normalized() * 1.6 + Vector((0, 0, -0.4)))   # dives under the growth
        sweep(P, lambda t: r * (1.0 + 0.5 * t), vm, sides=24, per=12)
        pp = ms.catmull(P, 12)
        for i in range(2, len(pp) - 4, 3):          # glucose beads streaming into the tumour
            sphere(pp[i] + Vector((0, 0, r * 0.98)), r * 0.42, sugar, scale=(1, 1, 0.7), seg=14)
    feeder([(21.0, -8.0), (16.0, -3.0), (12.6, 0.4)], 0.36)
    feeder([(20.0, 12.0), (15.6, 8.0), (12.2, 5.4)], 0.32)
    feeder([(7.0, 18.0), (8.0, 12.0), (8.6, 7.4)], 0.3)
    feeder([(4.4, -7.0), (5.4, -2.4), (6.0, 0.2)], 0.28)
    t0 = place(ms.m_tumor, (TX, TY, S.z(TX, TY, 0.0) - 0.1), 4.4, rot=0.4)
    boost(t0, 1.0)
    # crowd the mass with extra swollen nodules so it reads as a lumpy growth up close
    bpy.context.view_layer.update()
    tm = bpy.data.materials.get('tumor')
    TS = ms.Surf([o for o in t0.children_recursive if o.type == 'MESH' and o.data.materials and
                  o.data.materials[0] == tm])
    for (x, y) in disc_pts(rng, 34, TX - 3.4, TX + 3.4, TY - 3.4, TY + 3.4, 0.75,
                           accept=lambda p: (p[0] - TX) ** 2 + (p[1] - TY) ** 2 < 3.0 ** 2):
        z = TS.z(x, y)
        if z is not None:
            r = rng.uniform(0.35, 0.7)
            sphere((x, y, z - r * 0.45), r, tm, scale=(1, 1, 0.85), seg=32)
    for (x, y, sc, r_) in ((13.6, -1.6, 1.6, 1.0), (5.6, 7.0, 1.2, 2.2), (14.2, 6.8, 1.9, 0.2), (11.4, 9.6, 0.9, 1.4)):
        place(ms.m_tumor, (x, y, S.z(x, y, 0.0) - 0.05), sc, rot=r_)
    point((TX, TY - 3.0, 4.0), (1.0, 0.45, 0.75), 700, 2.0)
    point((TX + 2.0, TY + 2.0, 1.2), (1.0, 0.35, 0.7), 260, 1.5)
    body, shd, tip, eye = ms.inf_mats()
    pts = disc_pts(rng, 40, TX - 7, TX + 8, TY - 6, TY + 7, 0.7,
                   accept=lambda p: 20 < (p[0] - TX) ** 2 + (p[1] - TY) ** 2 < 40)
    crystal_field(rng, pts, (shd, tip), 0.3, 0.8, 0.07, 0.14, S)
    motes(rng, 40, ((4, 20), (-6, 15), (0.5, 6)), '#ffb0d8', (0.025, 0.06), 3.5)
    lights(key=2.3, key_col=(1.0, 0.93, 0.9), fill=0.5, fill_col=(0.9, 0.82, 1.0), rim=1.3, rim_dir=(0.7, 1.0, 0.4),
           rim_col=(1.0, 0.85, 0.95))
    world((0.92, 0.82, 0.92), 0.4)
    cam_orbit((11.2, 2.6, 1.0), 17.5, 36, 12, lens=31, focus=(TX, TY - 2.6, 1.6), fstop=3.0, shift=(-0.13, 0.03))


def ward_autoimmune():
    """Autoimmune revolt. One story: one of our own teal immune cells has turned (its core glows angry magenta) and
    fires a stream of antibodies into a cluster of healthy pink organ cells; the other defenders hang back."""
    np = _np
    rng = random.Random(181)
    MOUNDS = ((-15, 15, 6, 3.0), (17, 15, 6, 3.0), (2, 32, 10, 5.0), (-28, 30, 9, 4.0), (28, 34, 9, 4.0))
    def hfn(x, y):
        z = 0.7 * fbm(x, y, 0.05, 3, 51) + 0.14 * fbm(x, y, 0.35, 2, 52)
        for (hx, hy, hr, ha) in MOUNDS:
            z = z + ha * np.exp(-(((x - hx) / hr) ** 2 + ((y - hy) / (hr * 0.75)) ** 2))
        return z
    tis = tissue_mat('tissue', '#fcd6dc', '#eea2b2', mot=('#ffffff', '#f6d6e6'), mot_amt=0.45, cell=3.0,
                     membrane='#fff0f2', mem_amt=0.15, var='#f8b8c8', var_amt=0.3, sss=0.3, coat=0.05)
    polar_ground(tis, hfn)
    hz = scalar_h(hfn)
    CX, CY = -1.4, 1.6                                   # the organ cells
    RX, RY = 4.6, -0.6                                   # the rogue
    ocell = skin('ocell', '#ff9cb4', lo='#e8607e', hi='#ffd4de', deep='#9a2a4e', sss=0.6, sss_scale=0.1, coat=0.95,
                 coat_rough=0.06, rim=0.4, rim_col='#ffe4ec', bump=0.1, bump_scale=8, grad='local', cavity=0.6)
    hurt = skin('ocellh', '#e2708e', lo='#b03a5e', hi='#ffbccc', deep='#6a1236', sss=0.55, coat=0.9, coat_rough=0.08,
                rim=0.4, rim_col='#ffd0dc', bump=0.3, bump_scale=12, grad='local', cavity=0.7)
    nuc = skin('onuc', '#d0507a', lo='#a02a58', hi='#f490b0', sss=0.4, coat=1.0, rim=0.3, emit=0.1,
               emit_col='#ff7aa0', bump=0.0, grad='local', cavity=0.3)
    cells = [(0.0, 0.0, 1.25)]
    for k in range(6):
        a = k * 2 * math.pi / 6 + 0.3
        cells.append((math.cos(a) * 2.15, math.sin(a) * 1.95, rng.uniform(0.95, 1.1)))
    for k in range(5):
        a = k * 2 * math.pi / 5 + 0.9
        cells.append((math.cos(a) * 3.7, math.sin(a) * 3.3, rng.uniform(0.7, 0.88)))
    tgt = []
    for i, (x, y, r) in enumerate(cells):
        z = hz(CX + x, CY + y) + r * 0.45
        facing = x > 0.5 and abs(y) < 2.6
        o = sphere((CX + x, CY + y, z), r, hurt if facing else ocell, scale=(1, 1, 0.8), seg=40)
        ms.lumpy(o, 0.04, 2.0, i)
        sphere((CX + x - r * 0.12, CY + y + r * 0.1, z + r * 0.42), r * 0.34, nuc, scale=(1, 1, 0.6), seg=24)
        if facing:
            tgt.append((V((CX + x, CY + y, z)), r))
    # the rogue: a teal antibody gland whose core now glows angry magenta
    hd = math.atan2(CY - RY, CX - RX)
    rog = place(ms.m_antibody_gland, (RX, RY, hz(RX, RY) + 0.35), 2.0, rot=hd, tilt=(0.0, 0.25))
    bpy.context.view_layer.update()
    angry = glow_mat('angry', '#ff3ca0', 3.2, core='#ffd0ec')
    sphere(local_pt(rog, (0.0, 0.0, 0.34)), 0.5, angry, scale=(1, 1, 0.45), seg=32)
    for i in range(12):
        a = (i + 0.5) * 2 * math.pi / 12
        for da in (-0.2, 0.2):
            sphere(local_pt(rog, (math.cos(a + da) * 1.02, math.sin(a + da) * 1.02, 0.2)), 0.07, angry, seg=12)
    point(tuple(local_pt(rog, (0.0, 0.0, 1.4))), (1.0, 0.3, 0.7), 650, 1.0)
    point(tuple(local_pt(rog, (1.2, 0.0, 0.6))), (1.0, 0.35, 0.75), 250, 0.8)
    # the stream of antibodies from the rogue into the near cells
    abm = skin('abfree', '#c4f8e6', lo='#74d4b8', hi='#f0fff8', deep='#2e8878', sss=0.35, coat=0.95, rim=0.45,
               rim_col='#ffffff', grad='local', bump=0.0, cavity=0.3, emit=0.1, emit_col='#80ffd8')
    src = local_pt(rog, (0.9, 0.0, 0.6))
    for j, (tp, tr) in enumerate(tgt[:3]):
        dst = tp + (src - tp).normalized() * tr * 0.95
        for k in range(5):
            t = (k + 0.5) / 5 * 0.9
            p = src.lerp(dst, t) + V((0, 0, 2.2 * 4 * t * (1 - t)))
            q = src.lerp(dst, t + 0.02) + V((0, 0, 2.2 * 4 * (t + 0.02) * (1 - t - 0.02)))
            antibody(p, q - p, 0.8, abm, angry)
        # stuck in, Y facing out, and a spark where it bit
        d_in = (tp - dst).normalized()
        antibody(dst - d_in * 0.85, d_in, 0.8, abm, angry)
        spark_burst(dst - d_in * 0.1, 0.9, emissive('spark', '#ffe6b0', 3.0), rng, n=8)
    # the other defenders hang back, uncertain
    for (x, y, sc, r_) in ((9.5, 8.5, 1.6, 3.6), (-7.5, 9.5, 1.5, -0.8)):
        place(ms.m_antibody_gland, (x, y, hz(x, y) + 0.3), sc, rot=r_)
    lights(key=2.3, key_col=(1.0, 0.95, 0.92), key_dir=(-0.9, -0.3, 1.1), fill=0.5, fill_col=(0.82, 1.0, 0.95),
           rim=1.2, rim_dir=(0.6, 1.0, 0.45), rim_col=(0.9, 1.0, 0.96))
    world((0.94, 0.9, 0.92), 0.4)
    mid = V(((CX + RX) / 2 + 0.6, (CY + RY) / 2, hz(1.5, 0.5) + 1.2))
    cam_orbit(tuple(mid + V((0.4, 0.6, 0.0))), 16.0, 38, 4, lens=40, focus=tuple(src.lerp(tgt[0][0], 0.4)), fstop=2.8,
              shift=(-0.08, 0.03))


WARDS = {
    'airlock': ward_airlock, 'lymph_lagoon': ward_lymph_lagoon, 'chem_works': ward_chem_works,
    'thin_air': ward_thin_air, 'phage_nest': ward_phage_nest, 'drill_core': ward_drill_core,
    'ark_heart': ward_ark_heart, 'victory': ward_victory, 'defeat': ward_defeat,
    'allergy': ward_allergy, 'thrombosis': ward_thrombosis, 'tumor': ward_tumor, 'autoimmune': ward_autoimmune,
}


def main():
    argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
    raw = None; pct = 100; samples = None; threads = 8; ids = []; engine = 'eevee'
    i = 0
    while i < len(argv):
        a = argv[i]
        if a == '--raw': raw = argv[i + 1]; i += 2
        elif a == '--pct': pct = int(argv[i + 1]); i += 2
        elif a == '--samples': samples = int(argv[i + 1]); i += 2
        elif a == '--threads': threads = int(argv[i + 1]); i += 2
        elif a == '--cycles': engine = 'cycles'; i += 1
        else: ids.append(a); i += 1
    if not ids or 'all' in ids:
        ids = list(WARDS)
    raw = raw or os.path.join(os.environ.get('TEMP', '.'), 'hemoworks_wards_raw')
    import traceback
    for n in ids:
        try:
            t0 = time.time()
            reset()
            WARDS[n]()
            if engine == 'cycles':
                setup_cycles(samples or 64, pct, threads)
            else:
                setup_eevee(samples or 128, pct)
            print('BUILT %s in %.0fs' % (n, time.time() - t0), flush=True)
            render_pair(n, raw)
        except Exception:
            traceback.print_exc()
            print('FAILED', n, flush=True)


if not getattr(builtins, 'PW_WARDS_IMPORT', False):     # make_menu.py imports this file for its helpers
    main()
