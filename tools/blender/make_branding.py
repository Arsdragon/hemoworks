"""HEMOWORKS marketing art (Blender 5.0 headless).

  blender -b --factory-startup -P tools/blender/make_branding.py -- keyart|logo|all [--raw DIR]

keyart  -> <raw>/keyart_raw.png (1920x1080) and keyart_wide_raw.png (3840x1240); run tools/blender/branding_post.py afterwards (bloom + grade).
           [--pct 50] renders at a fraction of the size (previews), [--only main|wide] renders just one of them.
logo    -> assets/branding/logo.png (transparent, 1600x420)
"""
import bpy, sys, os, math, random, builtins, importlib.util
from mathutils import Vector

builtins.PW_IMPORT = True
HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location('ms', os.path.join(HERE, 'make_sprites.py'))
ms = importlib.util.module_from_spec(_spec); _spec.loader.exec_module(ms)
mat, hexc, tube, sphere, crystal, halo, ring_at = ms.mat, ms.hexc, ms.tube, ms.sphere, ms.crystal, ms.halo, ms.ring_at
ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))
OUT = os.path.join(ROOT, 'assets', 'branding')


def place(fn, loc, scale=1.0, rot=0.0):
    """Build an organ model at the origin, fit its material height ramps to its own z range, then move the
    whole model under one empty (materials work in object space, so gradients and glows travel with it)."""
    before = set(bpy.data.objects)
    z0 = len(ms.ZMAPS)
    fn()
    new = [o for o in bpy.data.objects if o not in before]
    ms.fit_zmaps(ms.ZMAPS[z0:], new)
    emp = bpy.data.objects.new('grp', None)
    bpy.context.collection.objects.link(emp)
    emp.location = loc; emp.scale = (scale,) * 3; emp.rotation_euler = (0, 0, rot)
    for o in new:
        o.parent = emp
    return emp


def N(tree, typ, **kw):
    n = tree.nodes.new(typ)
    for k, v in kw.items():
        setattr(n, k, v)
    return n


def ground_material():
    m = bpy.data.materials.new('ground'); m.use_nodes = True
    t = m.node_tree; t.nodes.clear()
    out = N(t, 'ShaderNodeOutputMaterial'); bsdf = N(t, 'ShaderNodeBsdfPrincipled')
    tc = N(t, 'ShaderNodeNewGeometry')
    vor = N(t, 'ShaderNodeTexVoronoi'); vor.feature = 'F1'; vor.inputs['Scale'].default_value = 1.1
    vor2 = N(t, 'ShaderNodeTexVoronoi'); vor2.feature = 'DISTANCE_TO_EDGE'; vor2.inputs['Scale'].default_value = 0.9
    noi = N(t, 'ShaderNodeTexNoise'); noi.inputs['Scale'].default_value = 0.22; noi.inputs['Detail'].default_value = 3
    noi2 = N(t, 'ShaderNodeTexNoise'); noi2.inputs['Scale'].default_value = 0.35
    t.links.new(tc.outputs['Position'], vor.inputs['Vector']); t.links.new(tc.outputs['Position'], vor2.inputs['Vector'])
    t.links.new(tc.outputs['Position'], noi.inputs['Vector']); t.links.new(tc.outputs['Position'], noi2.inputs['Vector'])
    # cell shading: lighter centre, pinker rim
    r1 = N(t, 'ShaderNodeValToRGB')
    r1.color_ramp.elements[0].position = 0.1; r1.color_ramp.elements[0].color = hexc('#f7cdb8')
    r1.color_ramp.elements[1].position = 0.7; r1.color_ramp.elements[1].color = hexc('#e9a7b0')
    t.links.new(vor.outputs['Distance'], r1.inputs['Fac'])
    r2 = N(t, 'ShaderNodeValToRGB')
    r2.color_ramp.elements[0].position = 0.35; r2.color_ramp.elements[0].color = hexc('#ffffff')
    r2.color_ramp.elements[1].position = 0.65; r2.color_ramp.elements[1].color = hexc('#d6bcf0')
    t.links.new(noi.outputs['Fac'], r2.inputs['Fac'])
    mix1 = N(t, 'ShaderNodeMix'); mix1.data_type = 'RGBA'; mix1.blend_type = 'MULTIPLY'
    mix1.inputs['Factor'].default_value = 0.55
    t.links.new(r1.outputs['Color'], mix1.inputs['A']); t.links.new(r2.outputs['Color'], mix1.inputs['B'])
    # infection mask along +X (object coords)
    sep = N(t, 'ShaderNodeSeparateXYZ'); t.links.new(tc.outputs['Position'], sep.inputs['Vector'])
    add = N(t, 'ShaderNodeMath'); add.operation = 'ADD'
    t.links.new(sep.outputs['X'], add.inputs[0]); t.links.new(noi2.outputs['Fac'], add.inputs[1]); add.inputs[1].default_value = 0
    mul = N(t, 'ShaderNodeMath'); mul.operation = 'MULTIPLY'; mul.inputs[1].default_value = 4.0
    t.links.new(noi2.outputs['Fac'], mul.inputs[0])
    add2 = N(t, 'ShaderNodeMath'); add2.operation = 'ADD'
    t.links.new(sep.outputs['X'], add2.inputs[0]); t.links.new(mul.outputs['Value'], add2.inputs[1])
    mr = N(t, 'ShaderNodeMapRange'); mr.inputs['From Min'].default_value = 6.0; mr.inputs['From Max'].default_value = 9.5
    t.links.new(add2.outputs['Value'], mr.inputs['Value'])
    mix2 = N(t, 'ShaderNodeMix'); mix2.data_type = 'RGBA'
    mix2.inputs['B'].default_value = hexc('#55307f')
    t.links.new(mr.outputs['Result'], mix2.inputs['Factor']); t.links.new(mix1.outputs['Result'], mix2.inputs['A'])
    # glowing cracks in infection
    mr2 = N(t, 'ShaderNodeMapRange'); mr2.inputs['From Min'].default_value = 0.0; mr2.inputs['From Max'].default_value = 0.045
    mr2.inputs['To Min'].default_value = 1.0; mr2.inputs['To Max'].default_value = 0.0
    t.links.new(vor2.outputs['Distance'], mr2.inputs['Value'])
    cm = N(t, 'ShaderNodeMath'); cm.operation = 'MULTIPLY'; cm.inputs[1].default_value = 1.1
    t.links.new(mr2.outputs['Result'], cm.inputs[0])
    cm2 = N(t, 'ShaderNodeMath'); cm2.operation = 'MULTIPLY'
    t.links.new(cm.outputs['Value'], cm2.inputs[0]); t.links.new(mr.outputs['Result'], cm2.inputs[1])
    # bump
    bump = N(t, 'ShaderNodeBump'); bump.inputs['Strength'].default_value = 0.15; bump.inputs['Distance'].default_value = 0.2
    t.links.new(vor.outputs['Distance'], bump.inputs['Height'])
    t.links.new(bump.outputs['Normal'], bsdf.inputs['Normal'])
    t.links.new(mix2.outputs['Result'], bsdf.inputs['Base Color'])
    bsdf.inputs['Roughness'].default_value = 0.8
    for k, v in (('Subsurface Weight', 0.4), ('Subsurface Scale', 0.3), ('Coat Weight', 0.0), ('Emission Strength', 1.0)):
        try: bsdf.inputs[k].default_value = v
        except Exception: pass
    t.links.new(cm2.outputs['Value'], bsdf.inputs['Emission Strength'])
    bsdf.inputs['Emission Color'].default_value = hexc('#b48cff')
    t.links.new(bsdf.outputs['BSDF'], out.inputs['Surface'])
    return m


class Organ:
    """A placed organ: its centre and a ray-cast surface (world space) to find where a vessel meets it."""
    def __init__(self, emp, rmax):
        bpy.context.view_layer.update()
        kids = [o for o in emp.children_recursive if o.type == 'MESH']
        self.S = ms.Surf(kids)
        self.c = Vector((emp.location.x, emp.location.y, 0.0))
        self.rmax = rmax

    def edge(self, d):
        """Silhouette point (seen from above) in direction d from the centre, with its surface height."""
        r = self.rmax
        while r > 0.05:
            x, y = self.c.x + d.x * r, self.c.y + d.y * r
            z = self.S.z(x, y)
            if z is not None:
                return Vector((x, y, z)), r
            r -= 0.02
        return Vector((self.c.x, self.c.y, 0.5)), 0.0

    def z(self, x, y, default):
        return self.S.z(x, y, default)


GROUND = None

def ground_z(x, y):
    return GROUND.z(x, y, 0.0) if GROUND else 0.0

def vessel_mats():
    vess = ms.skin('vess', '#f07a92', lo='#c84a6c', hi='#ffb2c2', deep='#7a1c40', sss=0.5, coat=0.9, coat_rough=0.08,
                   rim=0.4, rim_col='#ffc8d4', emit=0.22, emit_col='#ff7a9a', bump=0.0, grad='local', cavity=0.3)
    pulse = ms.glow_mat('pulse', '#ff5c88', 0.9, core='#ff9cb8')
    return vess, pulse

def grow_vessel(A, B, r, mats, bend=0.0, pulses=(0.5,), sink=None):
    """A vessel that grows out of organ A through a flared, fleshy join, runs along the tissue and grows into
    organ B the same way. B may be an Organ or an (x, y) point beyond the frame (the network goes on).
    The tube's ends are buried inside the organ bodies: no caps, nothing ends in mid-air."""
    vess, pulse = mats
    ca = A.c
    off = not isinstance(B, Organ)
    cb = Vector((B[0], B[1], 0.0)) if off else B.c
    d = cb - ca; d.z = 0.0; d.normalize()
    nrm = Vector((-d.y, d.x, 0.0))
    pa, _ = A.edge(d)
    # the vessel stays low on the tissue and slides in under the organ's rounded flank (no hump, no knob)
    inside_a = pa - d * (r * 3.5)
    za = ground_z(pa.x, pa.y) + r * 0.9
    pts = [Vector((inside_a.x, inside_a.y, min(A.z(inside_a.x, inside_a.y, pa.z) - r * 2.6, za)))]
    pts.append(Vector((pa.x, pa.y, za)))
    if off:
        pb = cb
    else:
        pb, _ = B.edge(-d)
    L = (pb - pa).length
    for t in (0.18, 0.4, 0.6, 0.82):
        q = pa.lerp(pb, t) + nrm * bend * math.sin(math.pi * t)
        q.z = ground_z(q.x, q.y) + r * 0.75
        pts.append(q)
    if off:
        pts.append(Vector((pb.x, pb.y, ground_z(pb.x, pb.y) + r * 0.75)))
    else:
        zb = ground_z(pb.x, pb.y) + r * 0.9
        pts.append(Vector((pb.x, pb.y, zb)))
        inside_b = pb + d * (r * 3.5)
        pts.append(Vector((inside_b.x, inside_b.y, min(B.z(inside_b.x, inside_b.y, pb.z) - r * 2.6, zb))))
    # arc-length positions of the two joins -> the vessel widens into a smooth trumpet as it reaches each
    # organ and stays wide inside the body (hidden), so the join reads as tissue growing into tissue
    segs = [(pts[i + 1] - pts[i]).length for i in range(len(pts) - 1)]
    tot = sum(segs)
    ta = segs[0] / tot
    tb = 1.0 - (segs[-1] / tot if not off else -1.0)
    wf = min(r * 5.0, 0.3 * (pb - pa).length) / tot      # short vessels get short trumpets (no merged lump)
    def flare(u):        # 0 far from the join -> 1 at the join (smooth, monotonic)
        u = max(0.0, min(1.0, u))
        return u * u * (3 - 2 * u)
    def rad(t):
        k = 1.0 + 0.95 * flare(1.0 - (t - ta) / wf)
        if not off:
            k = max(k, 1.0 + 0.95 * flare(1.0 - (tb - t) / wf))
        return r * k
    # light pulses travelling in the vessel: soft glows inside its own skin (no sleeves, nothing that reads as
    # a cap or a joint)
    path = ms.catmull(pts, 10)
    glows = []
    for t in pulses:
        q = path[int(t * (len(path) - 1))]
        glows.append(((q.x, q.y), r * 2.4, '#ff4c80', 1.6))
    vm = ms.skin('vess', '#f07a92', lo='#c84a6c', hi='#ffb2c2', deep='#7a1c40', sss=0.5, coat=0.9, coat_rough=0.08,
                 rim=0.4, rim_col='#ffc8d4', emit=0.22, emit_col='#ff7a9a', bump=0.0, grad='local', cavity=0.3,
                 glows=glows)
    ms.sweep(pts, rad, vm, sides=28, per=12)


def build_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    rng = random.Random(5)
    # ground
    bpy.ops.mesh.primitive_grid_add(x_subdivisions=360, y_subdivisions=220, size=1)
    g = bpy.context.object; g.scale = (80, 48, 1)
    g.data.materials.append(ground_material())
    ms.smooth(g)
    tex = bpy.data.textures.new('bumps', 'CLOUDS'); tex.noise_scale = 1.6; tex.noise_depth = 2
    d = g.modifiers.new('d', 'DISPLACE'); d.texture = tex; d.strength = 0.5; d.mid_level = 0.5; d.texture_coords = 'GLOBAL'
    Z = 0.2
    # amber nutrient patch under gut
    GUT_XY = (-9.0, -4.75)
    halo(GUT_XY, [2.6 - 0.19 * k for k in range(9)], '#ffb85a', 0.055, 0.12, 3.0)   # many faint discs: soft edge
    # organs (the left half: our glowing base), spaced so every vessel shows as a tube between two trumpets
    global GROUND
    heart = place(ms.m_heart, (-5.0, -0.8, Z), 2.6, rot=0.0)
    lung = place(ms.m_lung, (-0.8, 3.7, Z), 1.7)
    gut = place(ms.m_gut, (GUT_XY[0], GUT_XY[1], Z), 1.5, rot=0.1)
    liver = place(ms.m_liver, (-0.75, -5.0, Z), 1.7, rot=0.15)
    gland = place(ms.m_antibody_gland, (1.3, -0.7, Z), 1.35)
    pump = place(ms.m_pump, (-10.6, 2.6, Z), 1.25, rot=0.4)
    bpy.context.view_layer.update()
    GROUND = ms.Surf([g])
    H = Organ(heart, 3.6)
    Lg, Gt, Lv, Gl, Pm = Organ(lung, 2.4), Organ(gut, 1.9), Organ(liver, 2.4), Organ(gland, 1.6), Organ(pump, 1.5)
    mats = vessel_mats()
    grow_vessel(H, Lg, 0.27, mats, bend=0.7, pulses=(0.45,))           # heart -> lung
    grow_vessel(H, Gl, 0.23, mats, bend=-0.35, pulses=(0.55,))         # heart -> antibody gland
    grow_vessel(H, Lv, 0.25, mats, bend=0.45, pulses=(0.5,))           # heart -> liver
    grow_vessel(H, Gt, 0.24, mats, bend=-0.5, pulses=(0.5,))           # heart -> gut
    grow_vessel(H, Pm, 0.23, mats, bend=0.4, pulses=(0.5,))            # heart -> pump node
    grow_vessel(Pm, (-34.0, 14.0), 0.2, mats, bend=-1.2, pulses=(0.12,))   # ... and on out of the frame
    grow_vessel(Lv, (1.0, -22.0), 0.18, mats, bend=1.0, pulses=(0.25,))    # liver -> beyond the frame
    grow_vessel(Lg, (-4.0, 22.0), 0.17, mats, bend=0.8, pulses=(0.22,))    # lung -> beyond the frame
    # cartilage ridge
    ivory = mat('ivory', '#f6efdc', emit=0.1, sss=0.5, coat=0.5, rough=0.35)
    ivory2 = mat('ivory2', '#e8dcc0', emit=0.05, sss=0.4, coat=0.4)
    pts = [(3.9 + 0.5 * math.sin(y * 0.28), y, 0.35) for y in [i * 0.35 - 11 for i in range(64)]]
    tube(pts[::3], 0.62, ivory2)
    for i, p in enumerate(pts[::2]):
        sphere((p[0], p[1], 0.35), 0.72 if i % 2 == 0 else 0.62, ivory if i % 2 == 0 else ivory2, scale=(1, 1.15, 0.85), seg=20)
    # infection: wound + crystals
    dark, glow, mid = ms.enemy_mats()
    wound = mat('wound', '#2c1646', emit=0.4, emit_col='#5a2a96', sss=0, coat=0.8, rough=0.2)
    sphere((8.6, -0.4, 0.15), 2.0, wound, scale=(1.3, 1.0, 0.18), seg=40)
    bpy.ops.mesh.primitive_torus_add(major_radius=2.5, minor_radius=0.14, major_segments=48, minor_segments=10, location=(8.6, -0.4, 0.3))
    t = bpy.context.object; t.scale = (1.15, 0.9, 1); t.data.materials.append(glow)
    for i in range(34):
        a = rng.uniform(0, 2 * math.pi); rr = rng.uniform(2.0, 3.6)
        bx, by = 8.6 + rr * math.cos(a) * 1.15, -0.4 + rr * math.sin(a) * 0.95
        h = rng.uniform(0.8, 2.2)
        crystal((bx, by, 0.2), (bx + rng.uniform(-.3, .3), by + rng.uniform(-.3, .3), h), rng.uniform(0.14, 0.3), dark, glow, split=0.5)
    for i in range(46):
        bx = rng.uniform(5.6, 15); by = rng.uniform(-9, 9)
        if (bx - 8.6) ** 2 / 9 + (by + 0.4) ** 2 / 6 < 1: continue
        h = rng.uniform(0.35, 1.2) * (1 + (bx - 5.6) * 0.04)
        crystal((bx, by, 0.15), (bx + rng.uniform(-.2, .2), by + rng.uniform(-.2, .2), h), rng.uniform(0.1, 0.2), dark, glow, split=0.5)
    # enemies
    place(ms.m_spore_mother, (11.6, 1.0, 0.3), 1.9, rot=math.pi + 0.15)
    for (x, y, rt) in ((6.4, -2.2, math.pi + 0.3), (7.4, 2.6, math.pi - 0.2), (5.4, 0.5, math.pi + 0.1), (8.4, -4.4, math.pi + 0.5)):
        place(ms.m_spore_mite, (x, y, 0.3), 1.05, rot=rt)
    # lights
    sc = bpy.context.scene
    ld = bpy.data.lights.new('key', 'SUN'); ld.energy = 2.2; ld.angle = math.radians(18)
    ko = ms.add_obj(ld, None, 'key')
    ko.rotation_euler = Vector((1.0, -0.8, -1.3)).normalized().to_track_quat('-Z', 'Y').to_euler()
    fd = bpy.data.lights.new('fill', 'SUN'); fd.energy = 0.6; fd.color = (0.85, 0.8, 1.0); fd.angle = math.radians(40)
    fo = ms.add_obj(fd, None, 'fill')
    fo.rotation_euler = Vector((-1.0, 1.0, -1.8)).normalized().to_track_quat('-Z', 'Y').to_euler()
    for (loc, col, en, rad) in (((-5.0, -0.8, 3.5), (1.0, 0.65, 0.55), 750, 1.2), ((GUT_XY[0], GUT_XY[1], 2.5), (1.0, 0.75, 0.4), 200, 1.0),
                                ((9.5, 0.0, 3.0), (0.65, 0.4, 1.0), 700, 1.2)):
        pl = bpy.data.lights.new('pl', 'POINT'); pl.energy = en; pl.color = col; pl.shadow_soft_size = rad
        po = ms.add_obj(pl, None, 'pl'); po.location = loc
    w = bpy.data.worlds.new('w'); w.use_nodes = True
    bg = ms.node_of(w.node_tree, 'BACKGROUND'); bg.inputs[0].default_value = (0.8, 0.72, 0.95, 1); bg.inputs[1].default_value = 0.5
    sc.world = w
    sc.render.engine = 'BLENDER_EEVEE'
    sc.eevee.taa_render_samples = 64
    sc.view_settings.view_transform = 'Standard'
    sc.view_settings.exposure = -0.5
    sc.render.film_transparent = False
    sc.render.image_settings.file_format = 'PNG'


def camera(loc, target, lens, focus):
    sc = bpy.context.scene
    for o in [o for o in bpy.data.objects if o.type == 'CAMERA']:
        bpy.data.objects.remove(o)
    cd = bpy.data.cameras.new('cam'); cd.lens = lens; cd.sensor_width = 36
    cd.clip_start = 0.1; cd.clip_end = 300
    cd.dof.use_dof = True; cd.dof.aperture_fstop = 4.5
    tgt = bpy.data.objects.new('tgt', None); bpy.context.collection.objects.link(tgt); tgt.location = target
    fo = bpy.data.objects.new('focus', None); bpy.context.collection.objects.link(fo); fo.location = focus
    cd.dof.focus_object = fo
    co = ms.add_obj(cd, None, 'cam'); co.location = loc
    c = co.constraints.new('TRACK_TO'); c.target = tgt; c.track_axis = 'TRACK_NEGATIVE_Z'; c.up_axis = 'UP_Y'
    sc.camera = co


def render_keyart(rawdir, pct=100, only=None):
    os.makedirs(rawdir, exist_ok=True)
    build_scene()
    sc = bpy.context.scene
    sc.render.resolution_percentage = pct
    camera((-0.5, -19, 22), (0.8, -0.4, 0), 36, (-5, -0.8, 0.5))
    sc.render.resolution_x = 1920; sc.render.resolution_y = 1080
    if only in (None, 'main'):
        sc.render.filepath = os.path.join(rawdir, 'keyart_raw.png'); bpy.ops.render.render(write_still=True)
    camera((2.0, -19, 22), (3.2, -0.2, 0), 27, (-3, -0.8, 0.5))
    sc.render.resolution_x = 3840; sc.render.resolution_y = 1240
    if only in (None, 'wide'):
        sc.render.filepath = os.path.join(rawdir, 'keyart_wide_raw.png'); bpy.ops.render.render(write_still=True)
    print('rendered keyart')


def render_logo():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    font = bpy.data.fonts.load('C:/Windows/Fonts/segoeuib.ttf')
    def text(offset, ext, bev, z, m, name):
        cu = bpy.data.curves.new(name, 'FONT'); cu.body = 'HEMOWORKS'; cu.font = font
        cu.size = 0.9; cu.align_x = 'CENTER'; cu.align_y = 'CENTER'; cu.space_character = 1.35
        cu.extrude = ext; cu.bevel_depth = bev; cu.bevel_resolution = 6; cu.offset = offset; cu.resolution_u = 12
        o = ms.add_obj(cu, m, name); o.location = (0, 0, z); return o
    pink = bpy.data.materials.new('grad'); pink.use_nodes = True
    t = pink.node_tree; bsdf = ms.node_of(t, 'BSDF_PRINCIPLED')
    tc = N(t, 'ShaderNodeTexCoord'); sep = N(t, 'ShaderNodeSeparateXYZ'); ramp = N(t, 'ShaderNodeValToRGB')
    ramp.color_ramp.elements[0].position = 0.15; ramp.color_ramp.elements[0].color = hexc('#ffc9a8')
    ramp.color_ramp.elements[1].position = 0.85; ramp.color_ramp.elements[1].color = hexc('#f2879a')
    t.links.new(tc.outputs['Generated'], sep.inputs['Vector']); t.links.new(sep.outputs['Y'], ramp.inputs['Fac'])
    t.links.new(ramp.outputs['Color'], bsdf.inputs['Base Color']); t.links.new(ramp.outputs['Color'], bsdf.inputs['Emission Color'])
    for k, v in (('Emission Strength', 0.25), ('Coat Weight', 0.9), ('Coat Roughness', 0.1), ('Roughness', 0.3), ('Subsurface Weight', 0.3)):
        try: bsdf.inputs[k].default_value = v
        except Exception: pass
    plum = mat('plum', '#3a1d4a', emit=0.0, sss=0, rough=0.5, coat=0.3)
    main = text(0.0, 0.1, 0.035, 0.0, pink, 'main')
    outl = text(0.05, 0.12, 0.03, -0.08, plum, 'outline')
    lo, hi = ms.mesh_bounds()
    ym = 0.0; h = 0.78
    x0, x1 = lo.x - 0.55, hi.x + 0.55
    W = x1 - x0
    def f(u): return x0 + W * u
    pts = [(f(0.0), ym), (f(0.30), ym), (f(0.33), ym + 0.15 * h), (f(0.36), ym), (f(0.395), ym), (f(0.415), ym - 0.55 * h),
           (f(0.45), ym + 0.8 * h), (f(0.485), ym - 0.4 * h), (f(0.505), ym), (f(0.55), ym), (f(0.59), ym + 0.2 * h), (f(0.63), ym),
           (f(0.72), ym), (f(0.74), ym - 0.5 * h), (f(0.77), ym + 0.7 * h), (f(0.80), ym - 0.35 * h), (f(0.82), ym), (f(1.0), ym)]
    core = mat('ecg', '#5ee6d0', emit=3.0, emit_col='#5ee6d0', sss=0, coat=0, rough=1)
    for rad, em, al, col, z in ((0.028, 3.0, 1.0, '#8ffff0', -0.18), (0.065, 1.4, 1.0, '#2fbfaa', -0.2)):
        m = mat('ecg', col, emit=em, emit_col=col, sss=0, coat=0, rough=1)
        for i in range(len(pts) - 1):
            A = Vector((pts[i][0], pts[i][1], z)); B = Vector((pts[i + 1][0], pts[i + 1][1], z))
            L = (B - A).length
            bpy.ops.mesh.primitive_cylinder_add(vertices=14, radius=rad, depth=L, location=(A + B) / 2)
            c = bpy.context.object
            c.rotation_euler = (B - A).normalized().to_track_quat('Z', 'Y').to_euler()
            c.data.materials.append(m); ms.smooth(c)
            sphere(A, rad, m, seg=14)
        sphere(Vector((pts[-1][0], pts[-1][1], z)), rad, m, seg=14)
    ms.setup_render(0.93, 1600, world_col=(1, 0.95, 0.98), world_str=0.6, sun_energy=2.8)
    sc = bpy.context.scene
    sc.render.resolution_x = 1600; sc.render.resolution_y = 420
    os.makedirs(OUT, exist_ok=True)
    sc.render.filepath = os.path.join(OUT, 'logo.png'); bpy.ops.render.render(write_still=True)
    print('rendered logo')


def main():
    argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else ['all']
    raw = os.path.join(ROOT, 'assets', 'branding')
    if '--raw' in argv: raw = argv[argv.index('--raw') + 1]
    pct = int(argv[argv.index('--pct') + 1]) if '--pct' in argv else 100
    only = argv[argv.index('--only') + 1] if '--only' in argv else None
    if 'keyart' in argv or 'all' in argv: render_keyart(raw, pct, only)
    if 'logo' in argv or 'all' in argv: render_logo()

main()
