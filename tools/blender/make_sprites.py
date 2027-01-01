"""HEMOWORKS sprite generator (Blender 5.0, headless, Cycles CPU).

Usage:
  blender -b --factory-startup -P tools/blender/make_sprites.py -- [names...|all] [--size 512] [--out DIR]
          [--samples 96] [--eevee]

Renders top-down orthographic transparent PNGs (straight alpha) into assets/sprites/organs and
assets/sprites/enemies. Image up = +Y. Each model is one m_<name>() function in MODELS; it builds the
geometry around the origin and returns the fraction of the frame the silhouette should fill.

Look: soft pastel "bioluminescent coral reef" + glossy toy cells. Every body material is built by
skin(): a height ramp (deep -> base -> light), a soft mottle, cavity darkening (AO + pointiness),
a fine organic bump under a smooth clear coat, subsurface scattering and a fresnel rim glow.
One key light from the top-left, a cool fill and a warm low rim light from the bottom-right.
"""
import bpy, bmesh, math, sys, os, random
from mathutils import Vector, Matrix, noise
from mathutils.bvhtree import BVHTree

SAMPLES = 96
USE_EEVEE = False

# ================================================================ colour
def s2l(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4

def rgb(h):
    h = h.lstrip('#')
    return tuple(int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4))

def hexc(h):
    return tuple(s2l(c) for c in rgb(h)) + (1.0,)

def to_hex(c):
    return '#%02x%02x%02x' % tuple(max(0, min(255, int(round(x * 255)))) for x in c)

def lerp_hex(a, b, t):
    t = max(0.0, min(1.0, t))
    ca, cb = rgb(a), rgb(b)
    return to_hex([x + (y - x) * t for x, y in zip(ca, cb)])

def tint(h, light=0.0, sat=1.0, val=1.0):
    """Lighten toward white (light>0) or deepen (light<0: darker and a bit more saturated)."""
    import colorsys
    r, g, b = rgb(h)
    hh, ss, vv = colorsys.rgb_to_hsv(r, g, b)
    if light >= 0:
        ss *= (1 - light); vv = vv + (1 - vv) * light
    else:
        k = -light
        ss = min(1.0, ss * (1 + 0.9 * k)); vv *= (1 - 0.55 * k)
    ss = min(1.0, ss * sat); vv = min(1.0, vv * val)
    return to_hex(colorsys.hsv_to_rgb(hh, ss, vv))

# ================================================================ materials
ZMAPS = []   # (MapRange node, mode) -- filled with the organ's z range in finish()

def _sock(node, name, typ=None, out=False):
    for s in (node.outputs if out else node.inputs):
        if s.name == name and (typ is None or s.type == typ):
            return s
    raise KeyError(name)

def _set(b, k, v):
    try:
        b.inputs[k].default_value = v
    except Exception:
        pass

def node_of(nt, typ):
    """First node of a type (node names are translated in a localised Blender UI, types are not)."""
    for n in nt.nodes:
        if n.type == typ:
            return n
    raise KeyError(typ)

def _new_mat(name):
    m = bpy.data.materials.new(name)
    try: m.use_nodes = True
    except Exception: pass
    nt = m.node_tree
    return m, nt, node_of(nt, 'BSDF_PRINCIPLED')

def skin(name, col, lo=None, hi=None, deep=None, sss=0.45, sss_col=None, sss_scale=0.08,
         rough=0.38, coat=0.7, coat_rough=0.1, sheen=0.15, sheen_col=None,
         emit=0.0, emit_col=None, rim=0.22, rim_col=None, rim_pow=2.2,
         bump=0.35, bump_scale=7.0, mottle=0.18, mottle_scale=2.2, cavity=0.75, ao_dist=0.22,
         grad='world', glow=None, film=0.0, cells=0.0, cells_scale=9.0, spec=0.5, ytint=None, glows=None,
         spots=None, attr=None, pores=None):
    """Organic glossy body material.
    grad: 'world' ramps over the whole model height (ZMAPS, set in setup_render() / fit_zmaps()),
          'local' over each object's own bbox.
    glow: (center_xy, radius, hex, strength) adds a soft radial inner glow (emission) around a point.
    glows: list of such glows (soft lanterns under the skin: follicles, white pulp ...).
    spots: list of ((x, y), radius, hex, amount) soft colour spots mixed into the base colour.
    pores: (scale, strength) a fine sponge-like meshwork (voronoi edges) pressed into the surface.
    attr: (attribute_name, hex, amount) mixes toward hex by a 0..1 point attribute baked by the model
          (e.g. groove depth between muscle bands -- see set_attr()).
    cells: strength of a soft voronoi cell pattern in the bump (lobules / alveoli)."""
    m, nt, b = _new_mat(name)
    N = nt.nodes; L = nt.links.new
    # MixRGB input 0 is called Fac in Blender 4.3 and Factor in Blender 5.
    lo = lo or tint(col, -0.42)
    hi = hi or tint(col, 0.22)
    deep = deep or tint(col, -0.75)
    geo = N.new('ShaderNodeNewGeometry')
    tc = N.new('ShaderNodeTexCoord')
    # object-space position: identical to world space for the sprites (identity transforms), and it keeps
    # gradients, glows and spots on the organ when the model is moved/scaled into the key art or the map
    P = tc.outputs['Object']
    sep = N.new('ShaderNodeSeparateXYZ')
    if grad == 'local':
        L(tc.outputs['Generated'], sep.inputs[0])
    else:
        L(P, sep.inputs[0])
    zmap = N.new('ShaderNodeMapRange'); zmap.clamp = True
    L(sep.outputs['Z'], zmap.inputs['Value'])
    if grad == 'local':
        zmap.inputs['From Min'].default_value = 0.0; zmap.inputs['From Max'].default_value = 1.0
    else:
        ZMAPS.append(zmap)
    # soft large-scale mottle so big surfaces are never flat
    mn = N.new('ShaderNodeTexNoise')
    mn.inputs['Scale'].default_value = mottle_scale; mn.inputs['Detail'].default_value = 2.0
    mn.inputs['Roughness'].default_value = 0.45
    L(P, mn.inputs['Vector'])
    mm = N.new('ShaderNodeMapRange')
    L(mn.outputs[0], mm.inputs['Value'])
    mm.inputs['From Min'].default_value = 0.3; mm.inputs['From Max'].default_value = 0.7
    mm.inputs['To Min'].default_value = -mottle; mm.inputs['To Max'].default_value = mottle
    add = N.new('ShaderNodeMath'); add.operation = 'ADD'; add.use_clamp = True
    L(zmap.outputs[0], add.inputs[0]); L(mm.outputs[0], add.inputs[1])
    ramp = N.new('ShaderNodeValToRGB')
    el = ramp.color_ramp.elements
    el[0].position = 0.0; el[0].color = hexc(lo)
    el[1].position = 1.0; el[1].color = hexc(hi)
    e = el.new(0.55); e.color = hexc(col)
    ramp.color_ramp.interpolation = 'EASE'
    L(add.outputs[0], ramp.inputs[0])
    base_out = ramp.outputs['Color']
    if ytint:
        y0, y1, ycol, yamt = ytint
        sy = N.new('ShaderNodeSeparateXYZ'); L(P, sy.inputs[0])
        ym = N.new('ShaderNodeMapRange'); ym.interpolation_type = 'SMOOTHSTEP'
        L(sy.outputs['Y'], ym.inputs['Value'])
        ym.inputs['From Min'].default_value = y0; ym.inputs['From Max'].default_value = y1
        ym.inputs['To Min'].default_value = 0.0; ym.inputs['To Max'].default_value = yamt
        yx = N.new('ShaderNodeMixRGB'); yx.blend_type = 'MIX'
        L(ym.outputs[0], yx.inputs[0]); L(base_out, yx.inputs['Color1'])
        yx.inputs['Color2'].default_value = hexc(ycol)
        base_out = yx.outputs['Color']
    def radial(cx, cy, rad, top):
        """Smooth radial falloff (top at the centre -> 0 at rad) around (cx, cy) seen from above."""
        vm = N.new('ShaderNodeVectorMath'); vm.operation = 'SUBTRACT'
        L(P, vm.inputs[0]); vm.inputs[1].default_value = (cx, cy, 0.0)
        sx = N.new('ShaderNodeSeparateXYZ'); L(vm.outputs[0], sx.inputs[0])
        cx_ = N.new('ShaderNodeCombineXYZ'); L(sx.outputs['X'], cx_.inputs['X']); L(sx.outputs['Y'], cx_.inputs['Y'])
        ln = N.new('ShaderNodeVectorMath'); ln.operation = 'LENGTH'; L(cx_.outputs[0], ln.inputs[0])
        gm = N.new('ShaderNodeMapRange'); gm.interpolation_type = 'SMOOTHSTEP'
        L(ln.outputs['Value'], gm.inputs['Value'])
        gm.inputs['From Min'].default_value = 0.0; gm.inputs['From Max'].default_value = rad
        gm.inputs['To Min'].default_value = top; gm.inputs['To Max'].default_value = 0.0
        return gm.outputs[0]
    for (sx_, sy_), srad, scol, samt in (spots or []):
        sm = N.new('ShaderNodeMixRGB'); sm.blend_type = 'MIX'
        L(radial(sx_, sy_, srad, samt), sm.inputs[0]); L(base_out, sm.inputs['Color1'])
        sm.inputs['Color2'].default_value = hexc(scol)
        base_out = sm.outputs['Color']
    if attr:
        an, acol, aamt = attr
        at = N.new('ShaderNodeAttribute'); at.attribute_name = an
        am = N.new('ShaderNodeMath'); am.operation = 'MULTIPLY'; am.use_clamp = True
        L(at.outputs['Fac'], am.inputs[0]); am.inputs[1].default_value = aamt
        ax = N.new('ShaderNodeMixRGB'); ax.blend_type = 'MIX'
        L(am.outputs[0], ax.inputs[0]); L(base_out, ax.inputs['Color1'])
        ax.inputs['Color2'].default_value = hexc(acol)
        base_out = ax.outputs['Color']
    # cavity: ambient occlusion (+ pointiness) pulls the colour toward a deep saturated tone
    if cavity > 0:
        ao = N.new('ShaderNodeAmbientOcclusion'); ao.samples = 4
        ao.inputs['Distance'].default_value = ao_dist
        aom = N.new('ShaderNodeMapRange')
        L(ao.outputs['AO'], aom.inputs['Value'])
        aom.inputs['From Min'].default_value = 0.25; aom.inputs['From Max'].default_value = 1.0
        aom.inputs['To Min'].default_value = cavity; aom.inputs['To Max'].default_value = 0.0
        pm = N.new('ShaderNodeMapRange')
        L(geo.outputs['Pointiness'], pm.inputs['Value'])
        pm.inputs['From Min'].default_value = 0.42; pm.inputs['From Max'].default_value = 0.5
        pm.inputs['To Min'].default_value = cavity * 0.45; pm.inputs['To Max'].default_value = 0.0
        mx = N.new('ShaderNodeMath'); mx.operation = 'MAXIMUM'
        L(aom.outputs[0], mx.inputs[0]); L(pm.outputs[0], mx.inputs[1])
        mix = N.new('ShaderNodeMixRGB'); mix.blend_type = 'MIX'
        L(mx.outputs[0], mix.inputs[0]); L(base_out, mix.inputs['Color1'])
        mix.inputs['Color2'].default_value = hexc(deep)
        base_out = mix.outputs['Color']
    L(base_out, b.inputs['Base Color'])
    # fine organic bump (under the coat, which stays smooth -> wet glossy look)
    if bump > 0:
        bn = N.new('ShaderNodeTexNoise')
        bn.inputs['Scale'].default_value = bump_scale; bn.inputs['Detail'].default_value = 3.0
        bn.inputs['Roughness'].default_value = 0.5
        L(P, bn.inputs['Vector'])
        h = bn.outputs[0]
        if cells > 0:
            vo = N.new('ShaderNodeTexVoronoi'); vo.feature = 'SMOOTH_F1'
            vo.inputs['Scale'].default_value = cells_scale
            try: vo.inputs['Smoothness'].default_value = 0.6
            except Exception: pass
            L(P, vo.inputs['Vector'])
            cm = N.new('ShaderNodeMath'); cm.operation = 'MULTIPLY_ADD'
            L(vo.outputs['Distance'], cm.inputs[0]); cm.inputs[1].default_value = -cells
            L(h, cm.inputs[2])
            h = cm.outputs[0]
        if pores:
            pv = N.new('ShaderNodeTexVoronoi'); pv.feature = 'DISTANCE_TO_EDGE'
            pv.inputs['Scale'].default_value = pores[0]
            L(P, pv.inputs['Vector'])
            pr = N.new('ShaderNodeMapRange'); L(pv.outputs['Distance'], pr.inputs['Value'])
            pr.inputs['From Min'].default_value = 0.0; pr.inputs['From Max'].default_value = 0.06
            pr.inputs['To Min'].default_value = -pores[1]; pr.inputs['To Max'].default_value = 0.0
            pa = N.new('ShaderNodeMath'); pa.operation = 'ADD'
            L(h, pa.inputs[0]); L(pr.outputs[0], pa.inputs[1])
            h = pa.outputs[0]
        bp = N.new('ShaderNodeBump')
        bp.inputs['Strength'].default_value = bump; bp.inputs['Distance'].default_value = 0.02
        L(h, bp.inputs['Height'])
        L(bp.outputs['Normal'], b.inputs['Normal'])
    _set(b, 'Roughness', rough)
    _set(b, 'Specular IOR Level', spec)
    _set(b, 'Subsurface Weight', sss)
    _set(b, 'Subsurface Scale', sss_scale)
    sc = rgb(sss_col or tint(col, -0.3))
    _set(b, 'Subsurface Radius', (0.6 + sc[0], 0.25 + sc[1] * 0.7, 0.15 + sc[2] * 0.6))
    _set(b, 'Coat Weight', coat); _set(b, 'Coat Roughness', coat_rough)
    _set(b, 'Sheen Weight', sheen); _set(b, 'Sheen Roughness', 0.35)
    _set(b, 'Sheen Tint', hexc(sheen_col or tint(col, 0.7)))
    if film:
        _set(b, 'Thin Film Thickness', film); _set(b, 'Thin Film IOR', 1.45)
    # emission = constant + fresnel rim + optional radial inner glow
    em = None
    def emadd(cnode_out, fac_out):
        nonlocal em
        sc_ = N.new('ShaderNodeVectorMath'); sc_.operation = 'SCALE'
        L(cnode_out, sc_.inputs[0]); L(fac_out, sc_.inputs['Scale'])
        if em is None:
            em = sc_.outputs['Vector']
        else:
            ad = N.new('ShaderNodeVectorMath'); ad.operation = 'ADD'
            L(em, ad.inputs[0]); L(sc_.outputs['Vector'], ad.inputs[1])
            em = ad.outputs['Vector']
    def const_col(h):
        rg = N.new('ShaderNodeRGB'); rg.outputs[0].default_value = hexc(h)
        return rg.outputs[0]
    def const_val(v):
        vv = N.new('ShaderNodeValue'); vv.outputs[0].default_value = v
        return vv.outputs[0]
    if emit > 0:
        emadd(const_col(emit_col or col), const_val(emit))
    if rim > 0:
        lw = N.new('ShaderNodeLayerWeight'); lw.inputs['Blend'].default_value = 0.5
        pw = N.new('ShaderNodeMath'); pw.operation = 'POWER'
        L(lw.outputs['Facing'], pw.inputs[0]); pw.inputs[1].default_value = rim_pow
        mu = N.new('ShaderNodeMath'); mu.operation = 'MULTIPLY'
        L(pw.outputs[0], mu.inputs[0]); mu.inputs[1].default_value = rim
        emadd(const_col(rim_col or tint(col, 0.55)), mu.outputs[0])
    for g_ in ([glow] if glow else []) + list(glows or []):
        (gx, gy), gr, gcol, gs = g_
        emadd(const_col(gcol), radial(gx, gy, gr, gs))
    if em is not None:
        L(em, b.inputs['Emission Color']); _set(b, 'Emission Strength', 1.0)
    return m

def glow_mat(name, col, strength=3.0, core=None, rim=0.0):
    """Self-lit accent (nuclei, tips, pores): emissive, slightly glossy, brighter in the middle."""
    m, nt, b = _new_mat(name)
    N = nt.nodes; L = nt.links.new
    _set(b, 'Base Color', hexc(col)); _set(b, 'Roughness', 0.2)
    _set(b, 'Coat Weight', 0.6); _set(b, 'Coat Roughness', 0.08)
    lw = N.new('ShaderNodeLayerWeight'); lw.inputs['Blend'].default_value = 0.45
    mr = N.new('ShaderNodeMapRange')
    L(lw.outputs['Facing'], mr.inputs['Value'])
    mr.inputs['To Min'].default_value = strength; mr.inputs['To Max'].default_value = strength * 0.35
    mix = N.new('ShaderNodeMixRGB')
    L(lw.outputs['Facing'], mix.inputs[0])
    mix.inputs['Color1'].default_value = hexc(core or tint(col, 0.6))
    mix.inputs['Color2'].default_value = hexc(col)
    L(mix.outputs['Color'], b.inputs['Emission Color'])
    L(mr.outputs[0], b.inputs['Emission Strength'])
    return m

def plain(name, col, rough=0.3, coat=0.5, sss=0.2, emit=0.0):
    m, nt, b = _new_mat(name)
    _set(b, 'Base Color', hexc(col)); _set(b, 'Roughness', rough); _set(b, 'Coat Weight', coat)
    _set(b, 'Coat Roughness', 0.1); _set(b, 'Subsurface Weight', sss); _set(b, 'Subsurface Scale', 0.05)
    if emit:
        _set(b, 'Emission Color', hexc(col)); _set(b, 'Emission Strength', emit)
    return m

# ================================================================ geometry
def link(o):
    bpy.context.collection.objects.link(o)
    return o

def obj_from_bm(bm, m, name='o'):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me); bm.free()
    o = link(bpy.data.objects.new(name, me))
    if m is not None:
        for x in (m if isinstance(m, (list, tuple)) else [m]):
            me.materials.append(x)
    smooth(o)
    return o

def smooth(o):
    me = o.data
    if hasattr(me, 'polygons'):
        me.polygons.foreach_set('use_smooth', [True] * len(me.polygons))
        me.update()

def apply_all(o):
    """Bake transforms and modifiers into the mesh."""
    dg = bpy.context.evaluated_depsgraph_get()
    ev = o.evaluated_get(dg)
    me = bpy.data.meshes.new_from_object(ev)
    me.transform(o.matrix_world)
    o.modifiers.clear()
    old = o.data
    o.data = me
    o.matrix_world = Matrix()
    smooth(o)
    return o

def sphere(loc, r, m, scale=(1, 1, 1), seg=48, rot=None):
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=seg, v_segments=seg // 2, radius=r)
    S = Matrix.Diagonal((*scale, 1.0))
    R = rot.to_matrix().to_4x4() if rot is not None else Matrix()
    bmesh.ops.transform(bm, matrix=Matrix.Translation(Vector(loc)) @ R @ S, verts=bm.verts)
    return obj_from_bm(bm, m, 'sphere')

def icosphere(loc, r, m, scale=(1, 1, 1), sub=5):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=sub, radius=r)
    bmesh.ops.transform(bm, matrix=Matrix.Translation(Vector(loc)) @ Matrix.Diagonal((*scale, 1.0)), verts=bm.verts)
    return obj_from_bm(bm, m, 'ico')

def torus(loc, R, r, m, normal=(0, 0, 1), scale=(1, 1, 1), seg=48, mseg=16):
    bm = bmesh.new()
    verts = []
    for i in range(seg):
        a = 2 * math.pi * i / seg
        ring = []
        for j in range(mseg):
            b = 2 * math.pi * j / mseg
            ring.append(bm.verts.new(((R + r * math.cos(b)) * math.cos(a), (R + r * math.cos(b)) * math.sin(a), r * math.sin(b))))
        verts.append(ring)
    for i in range(seg):
        for j in range(mseg):
            bm.faces.new((verts[i][j], verts[(i + 1) % seg][j], verts[(i + 1) % seg][(j + 1) % mseg], verts[i][(j + 1) % mseg]))
    q = Vector(normal).normalized().to_track_quat('Z', 'Y')
    bmesh.ops.transform(bm, matrix=Matrix.Translation(Vector(loc)) @ q.to_matrix().to_4x4() @ Matrix.Diagonal((*scale, 1.0)), verts=bm.verts)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return obj_from_bm(bm, m, 'torus')

def metaball(elems, m, res=0.03, thr=0.6, stiff=2.0, name='MB'):
    """elems: (loc, visible_radius, (sx,sy,sz)[, rotation_z]) ; negative radius = subtract."""
    mb = bpy.data.metaballs.new(name)
    mb.resolution = res; mb.render_resolution = res; mb.threshold = thr
    k = math.sqrt(1 - (thr / stiff) ** (1 / 3))
    for el in elems:
        loc, vr, sz = el[0], el[1], el[2]
        e = mb.elements.new(type='ELLIPSOID')
        e.co = loc; e.radius = abs(vr) / k; e.stiffness = stiff
        e.size_x, e.size_y, e.size_z = sz
        e.use_negative = vr < 0
        if len(el) > 3 and el[3]:
            from mathutils import Euler
            e.rotation = Euler((0, 0, el[3])).to_quaternion()
    o = link(bpy.data.objects.new(name, mb))
    if m is not None:
        mb.materials.append(m)
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(o.evaluated_get(dg))
    bpy.data.objects.remove(o)
    o2 = link(bpy.data.objects.new(name, me))
    if m is not None and len(me.materials) == 0:
        me.materials.append(m)
    smooth(o2)
    return o2

def relax(o, iters=4, fac=0.5):
    bm = bmesh.new(); bm.from_mesh(o.data)
    for _ in range(iters):
        bmesh.ops.smooth_vert(bm, verts=bm.verts, factor=fac, use_axis_x=True, use_axis_y=True, use_axis_z=True)
    bm.to_mesh(o.data); bm.free(); o.data.update()
    return o

def subdivide(o, levels=1):
    md = o.modifiers.new('sd', 'SUBSURF'); md.levels = levels; md.render_levels = levels
    return apply_all(o)

def _vnp(o):
    import numpy as np
    me = o.data
    n = len(me.vertices)
    co = np.empty(n * 3); me.vertices.foreach_get('co', co)
    no = np.empty(n * 3); me.vertices.foreach_get('normal', no)
    return co.reshape(-1, 3), no.reshape(-1, 3)

def _vset(o, co):
    o.data.vertices.foreach_set('co', co.reshape(-1))
    o.data.update()

def set_attr(o, name, values):
    """Store one float per vertex as a point attribute (read by skin(attr=...))."""
    import numpy as np
    me = o.data
    a = me.attributes.get(name) or me.attributes.new(name, 'FLOAT', 'POINT')
    a.data.foreach_set('value', np.asarray(values, dtype=np.float32).ravel())
    me.update()
    return o

def deform(o, fn):
    """fn(co: Vector, normal: Vector) -> new co (world space; object must have identity transform).
    Positions and normals are read up front so every vertex sees the undeformed mesh."""
    co, no = _vnp(o)
    import numpy as np
    out = np.array([tuple(fn(Vector(c), Vector(nn))) for c, nn in zip(co, no)])
    _vset(o, out)
    return o

def deform_np(o, fn):
    """fn(co Nx3, normals Nx3) -> new co (numpy, fast)."""
    co, no = _vnp(o)
    _vset(o, fn(co, no))
    return o

def lumpy(o, amp=0.03, scale=2.0, seed=0.0):
    off = Vector((seed * 7.1, seed * 3.3, seed * 5.7))
    return deform(o, lambda c, n: c + n * amp * noise.noise(c * scale + off))

def poly_dist_np(xy, path_xy):
    """Distance from each 2D point (Nx2) to a 2D polyline."""
    import numpy as np
    P = np.array(path_xy, dtype=float)
    best = np.full(len(xy), 1e9)
    for a, b in zip(P[:-1], P[1:]):
        ab = b - a
        t = np.clip(((xy - a) @ ab) / max(ab @ ab, 1e-12), 0.0, 1.0)
        d = np.linalg.norm(xy - (a + t[:, None] * ab), axis=1)
        best = np.minimum(best, d)
    return best

def groove(o, path_xy, width=0.06, depth=0.05):
    """Carve a soft crease (sulcus) into a mesh along a 2D polyline (seen from above)."""
    import numpy as np
    pts = [(p.x, p.y) for p in catmull([(p[0], p[1], 0) for p in path_xy], 8)]
    def f(co, no):
        d = poly_dist_np(co[:, :2], pts)
        return co - no * (depth * np.exp(-(d / width) ** 2))[:, None]
    return deform_np(o, f)

def catmull(pts, per=8):
    P = [Vector(p) for p in pts]
    if len(P) == 2:
        return [P[0].lerp(P[1], k / per) for k in range(per + 1)]
    out = []
    for i in range(len(P) - 1):
        p0 = P[i - 1] if i > 0 else P[i] * 2 - P[i + 1]
        p1 = P[i]; p2 = P[i + 1]
        p3 = P[i + 2] if i + 2 < len(P) else P[i + 1] * 2 - P[i]
        for k in range(per):
            t = k / per; t2 = t * t; t3 = t2 * t
            out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (-p0 + 3 * p1 - 3 * p2 + p3) * t3))
    out.append(P[-1])
    return out

def sweep(pts, r, m, sides=20, per=10, flat=1.0, caps=(True, True), ribs=None, name='tube', smooth_path=True):
    """Tube along a smoothed path.  r: float | list per control point | callable(t 0..1).
    flat <1 squashes the cross-section vertically.  ribs=(period_length, amp[, phase]) ripples the radius."""
    path = catmull(pts, per) if smooth_path else [Vector(p) for p in pts]
    n = len(path)
    Ls = [0.0]
    for i in range(1, n):
        Ls.append(Ls[-1] + (path[i] - path[i - 1]).length)
    tot = max(Ls[-1], 1e-6)
    def rad(i):
        t = Ls[i] / tot
        if callable(r):
            v = r(t)
        elif isinstance(r, (list, tuple)):
            x = t * (len(r) - 1); k = min(int(x), len(r) - 2); f = x - k
            v = r[k] * (1 - f) + r[k + 1] * f
        else:
            v = r
        if ribs:
            period, amp = ribs[0], ribs[1]
            ph = ribs[2] if len(ribs) > 2 else 0.0
            v *= 1 + amp * math.cos(2 * math.pi * (Ls[i] + ph) / period)
        return v
    T = []
    for i in range(n):
        a = path[max(i - 1, 0)]; b = path[min(i + 1, n - 1)]
        T.append((b - a).normalized())
    bm = bmesh.new()
    rings = []
    prevN = None
    def frame(i):
        nonlocal prevN
        t = T[i]
        up = Vector((0, 0, 1))
        Nn = up - t * up.dot(t)
        if Nn.length < 1e-3:
            Nn = prevN if prevN is not None else Vector((1, 0, 0))
        Nn.normalize(); prevN = Nn
        Bn = t.cross(Nn).normalized()
        return Nn, Bn
    def ring(c, Nn, Bn, rr):
        out = []
        for j in range(sides):
            a = 2 * math.pi * j / sides
            out.append(bm.verts.new(c + Bn * math.cos(a) * rr + Nn * math.sin(a) * rr * flat))
        return out
    frames = [frame(i) for i in range(n)]
    capk = 5
    if caps[0]:
        Nn, Bn = frames[0]; r0 = rad(0)
        tip = bm.verts.new(path[0] - T[0] * r0 * 0.9)
        crs = []
        for k in range(1, capk):
            s = 1 - k / capk
            crs.append(ring(path[0] - T[0] * r0 * 0.9 * s, Nn, Bn, r0 * math.sqrt(1 - s * s)))
        rings.extend(crs)
        start_tip = tip
    for i in range(n):
        Nn, Bn = frames[i]
        rings.append(ring(path[i], Nn, Bn, rad(i)))
    if caps[1]:
        Nn, Bn = frames[-1]; r1 = rad(n - 1)
        for k in range(1, capk):
            s = k / capk
            rings.append(ring(path[-1] + T[-1] * r1 * 0.9 * s, Nn, Bn, r1 * math.sqrt(1 - s * s)))
        end_tip = bm.verts.new(path[-1] + T[-1] * r1 * 0.9)
    for a, b in zip(rings, rings[1:]):
        for j in range(sides):
            k = (j + 1) % sides
            bm.faces.new((a[j], a[k], b[k], b[j]))
    if caps[0]:
        for j in range(sides):
            bm.faces.new((start_tip, rings[0][(j + 1) % sides], rings[0][j]))
    else:
        bm.faces.new(rings[0])
    if caps[1]:
        for j in range(sides):
            bm.faces.new((rings[-1][j], rings[-1][(j + 1) % sides], end_tip))
    else:
        bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return obj_from_bm(bm, m, name)

class Surf:
    """Ray-cast helper over a set of objects (world space), looking straight down."""
    def __init__(self, objs):
        bm = bmesh.new()
        dg = bpy.context.evaluated_depsgraph_get()
        for o in objs:
            ev = o.evaluated_get(dg)
            me = ev.to_mesh()
            tmp = bmesh.new(); tmp.from_mesh(me)
            tmp.transform(o.matrix_world)
            tme = bpy.data.meshes.new('tmp'); tmp.to_mesh(tme); tmp.free()
            bm.from_mesh(tme); bpy.data.meshes.remove(tme)
            ev.to_mesh_clear()
        self.bvh = BVHTree.FromBMesh(bm)
        bm.free()
    def hit(self, x, y):
        loc, nrm, idx, d = self.bvh.ray_cast(Vector((x, y, 50)), Vector((0, 0, -1)))
        return (loc, nrm) if loc is not None else (None, None)
    def z(self, x, y, default=None):
        loc, _ = self.hit(x, y)
        return loc.z if loc is not None else default
    def drape(self, xy, off=0.0, sink=None):
        out = []
        for p in xy:
            loc, nrm = self.hit(p[0], p[1])
            if loc is None:
                continue
            out.append(loc + nrm * off if sink is None else Vector((loc.x, loc.y, loc.z + off)))
        return out

def fib_sphere(n):
    pts = []
    ga = math.pi * (3 - math.sqrt(5))
    for i in range(n):
        z = 1 - 2 * (i + .5) / n
        r = math.sqrt(1 - z * z)
        pts.append((math.cos(ga * i) * r, math.sin(ga * i) * r, z))
    return pts

def poisson_disc(rng, n, rmax, dmin, tries=4000, center=(0, 0), accept=None):
    pts = []
    for _ in range(tries):
        if len(pts) >= n:
            break
        a = rng.uniform(0, 2 * math.pi); rr = rmax * math.sqrt(rng.random())
        p = (center[0] + rr * math.cos(a), center[1] + rr * math.sin(a))
        if accept and not accept(p):
            continue
        if all((p[0] - q[0]) ** 2 + (p[1] - q[1]) ** 2 >= dmin * dmin for q in pts):
            pts.append(p)
    return pts

def rotz(a):
    from mathutils import Euler
    return Euler((0, 0, a))

def on(S, x, y, r, m, sink=0.45, sz=1.0, sx=1.0, sy=1.0, rot=0.0, seg=32, dz=0.0):
    """Sphere sitting on (half sunk into) the surface below (x, y)."""
    z = S.z(x, y)
    if z is None:
        return None
    return sphere((x, y, z - r * sz * sink + dz), r, m, scale=(sx, sy, sz), seg=seg, rot=rotz(rot) if rot else None)

def edge_r(S, ang, cx=0.0, cy=0.0, rmax=2.0, step=0.01):
    """Distance from (cx, cy) to the silhouette edge in direction ang (seen from above)."""
    r = rmax
    while r > 0:
        if S.z(cx + math.cos(ang) * r, cy + math.sin(ang) * r) is not None:
            return r
        r -= step
    return 0.0

def smoothstep(e0, e1, x):
    t = max(0.0, min(1.0, (x - e0) / (e1 - e0)))
    return t * t * (3 - 2 * t)

# ================================================================ crystals (enemies)
def crystal(base, tip, r, m_body, m_tip=None, sides=5, split=0.5, bulge=1.0):
    base = Vector(base); tip = Vector(tip)
    ax = tip - base; Ln = ax.length; ax.normalize()
    ref = Vector((0, 0, 1)) if abs(ax.z) < 0.9 else Vector((1, 0, 0))
    u = ax.cross(ref).normalized(); v = ax.cross(u).normalized()
    bm = bmesh.new()
    r0 = [bm.verts.new(base + (u * math.cos(2 * math.pi * i / sides) + v * math.sin(2 * math.pi * i / sides)) * r) for i in range(sides)]
    mid = base + ax * Ln * split
    r1 = [bm.verts.new(mid + (u * math.cos(2 * math.pi * (i + .5) / sides) + v * math.sin(2 * math.pi * (i + .5) / sides)) * r * bulge) for i in range(sides)]
    ap = bm.verts.new(tip)
    for i in range(sides):
        j = (i + 1) % sides
        f = bm.faces.new((r0[i], r0[j], r1[i])); f.material_index = 0
        f = bm.faces.new((r0[j], r1[j], r1[i])); f.material_index = 0
        f = bm.faces.new((r1[i], r1[j], ap)); f.material_index = 1 if m_tip else 0
    bm.faces.new(r0)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    me = bpy.data.meshes.new('cr'); bm.to_mesh(me); bm.free()
    o = link(bpy.data.objects.new('crystal', me))
    for x in ([m_body, m_tip] if m_tip else [m_body]):
        me.materials.append(x)
    return o

# ================================================================ scene
def mesh_bounds():
    dg = bpy.context.evaluated_depsgraph_get()
    lo = Vector((1e9, 1e9, 1e9)); hi = Vector((-1e9, -1e9, -1e9))
    for o in bpy.context.scene.objects:
        if o.type not in {'MESH', 'CURVE', 'META', 'FONT'} or o.get('nobounds'):
            continue
        ev = o.evaluated_get(dg)
        me = ev.to_mesh()
        mw = ev.matrix_world
        for v in me.vertices:
            w = mw @ v.co
            lo = Vector((min(lo.x, w.x), min(lo.y, w.y), min(lo.z, w.z)))
            hi = Vector((max(hi.x, w.x), max(hi.y, w.y), max(hi.z, w.z)))
        ev.to_mesh_clear()
    return lo, hi

def fit_zmaps(zmaps, objs):
    """Map the 'world' height ramps of a model's materials to the model's own z range (object space)."""
    lo, hi = 1e9, -1e9
    for o in objs:
        if o.type == 'MESH':
            for v in o.data.vertices:
                z = (o.matrix_world @ v.co).z
                lo = min(lo, z); hi = max(hi, z)
    if lo > hi:
        return
    for zm in zmaps:
        zm.inputs['From Min'].default_value = lo + (hi - lo) * 0.05
        zm.inputs['From Max'].default_value = hi

def sun(name, frm, energy, col=(1, 1, 1), angle=10):
    ld = bpy.data.lights.new(name, 'SUN'); ld.energy = energy; ld.angle = math.radians(angle); ld.color = col
    o = link(bpy.data.objects.new(name, ld))
    o.rotation_euler = (-Vector(frm)).normalized().to_track_quat('-Z', 'Y').to_euler()
    return o

def setup_render(fill, size, enemy=False, center=None, world_col=None, world_str=None, sun_energy=None):
    sc = bpy.context.scene
    if USE_EEVEE:
        sc.render.engine = 'BLENDER_EEVEE' if bpy.app.version >= (5, 0, 0) else 'BLENDER_EEVEE_NEXT'
        try:
            sc.eevee.taa_render_samples = 64
            sc.eevee.use_raytracing = True
        except Exception:
            pass
    else:
        sc.render.engine = 'CYCLES'
        cy = sc.cycles
        cy.device = 'CPU'
        cy.samples = SAMPLES
        cy.use_adaptive_sampling = True; cy.adaptive_threshold = 0.015
        # Linux distributions may ship Cycles without the CPU denoiser.
        import _cycles
        cy.use_denoising = bool(getattr(_cycles, 'with_openimagedenoise', False))
        try: cy.denoiser = 'OPENIMAGEDENOISE'
        except Exception: pass
        cy.max_bounces = 8; cy.diffuse_bounces = 3; cy.glossy_bounces = 3
        cy.transmission_bounces = 6; cy.transparent_max_bounces = 8
        cy.filter_width = 1.2
        try: cy.use_auto_tile = False
        except Exception: pass
    sc.render.resolution_x = size; sc.render.resolution_y = size
    sc.render.resolution_percentage = 100
    sc.render.film_transparent = True
    sc.render.image_settings.file_format = 'PNG'
    sc.render.image_settings.color_mode = 'RGBA'
    sc.render.image_settings.color_depth = '8'
    sc.view_settings.view_transform = 'Standard'
    try: sc.view_settings.look = 'None'
    except Exception: pass
    sc.view_settings.exposure = 0.0
    w = bpy.data.worlds.new('w')
    try: w.use_nodes = True
    except Exception: pass
    bg = node_of(w.node_tree, 'BACKGROUND')
    if enemy:
        bg.inputs[0].default_value = (0.75, 0.68, 0.95, 1); bg.inputs[1].default_value = 0.35
    else:
        bg.inputs[0].default_value = (1.0, 0.9, 0.95, 1); bg.inputs[1].default_value = 0.3
    if world_col is not None:       # legacy callers (make_branding.py)
        bg.inputs[0].default_value = (*world_col, 1)
    if world_str is not None:
        bg.inputs[1].default_value = world_str * 0.6
    sc.world = w
    # key light top-left, cool lilac fill, warm low rim from the bottom-right
    sun('key', (-1.0, 1.0, 1.35), 2.9 if sun_energy is None else sun_energy * 1.1, (1.0, 0.97, 0.93), angle=14)
    sun('fill', (0.9, -0.7, 1.1), 0.45, (0.82, 0.82, 1.0), angle=35)
    sun('rim', (1.0, -1.0, 0.32), 1.4 if not enemy else 1.2, (1.0, 0.86, 0.9) if not enemy else (0.8, 0.7, 1.0), angle=8)
    lo, hi = mesh_bounds()
    for zm in ZMAPS:
        zm.inputs['From Min'].default_value = lo.z + (hi.z - lo.z) * 0.05
        zm.inputs['From Max'].default_value = hi.z
    c = (lo + hi) / 2 if center is None else Vector((center[0], center[1], 0))
    ext = max(hi.x - lo.x, hi.y - lo.y)
    if center is not None:
        ext = 2 * max(abs(lo.x - c.x), abs(hi.x - c.x), abs(lo.y - c.y), abs(hi.y - c.y))
    cd = bpy.data.cameras.new('cam'); cd.type = 'ORTHO'; cd.ortho_scale = ext / fill
    cd.clip_start = 0.1; cd.clip_end = 200
    co = link(bpy.data.objects.new('cam', cd)); co.location = (c.x, c.y, hi.z + 20)
    sc.camera = co

def render(path):
    bpy.context.scene.render.filepath = path
    bpy.ops.render.render(write_still=True)


# ================================================================ ORGANS
def m_heart():
    col = '#f2879a'
    body = skin('heart', col, lo='#c94a6c', hi='#ffb0bf', deep='#9a2a55', sss=0.45, sss_scale=0.08,
                coat=0.9, coat_rough=0.07, rough=0.4, rim=0.25, rim_col='#ffc8d4',
                glow=((0.0, 0.14), 0.78, '#ff7e4c', 1.0), bump=0.2, bump_scale=5,
                ytint=(0.05, 0.55, '#ffa0a6', 0.45))
    cor = skin('coronary', '#d14f76', lo='#b23a62', hi='#f58fab', deep='#7a1c44', sss=0.3, coat=0.9,
               rim=0.25, bump=0.0, grad='local', cavity=0.3)
    node = glow_mat('node', '#ffb47a', 6.0, core='#fff4e0')
    ve = [((-0.55, 0.45, 0.02), 0.52, (1.0, 0.92, 0.82)),      # right atrium (image left top)
          ((0.55, 0.47, 0.02), 0.5, (1.0, 0.92, 0.82)),        # left atrium
          ((-0.42, -0.2, 0.0), 0.66, (1.0, 1.0, 0.8)),         # right ventricle
          ((0.4, -0.24, 0.03), 0.7, (1.0, 1.0, 0.82)),         # left ventricle
          ((0.04, -0.72, 0.0), 0.5, (1.25, 1.0, 0.72)),        # apex
          ((0.0, 1.0, 0.0), -0.3, (1.0, 1.0, 1.0))]            # top cleft
    b = metaball(ve, body, res=0.022)
    relax(b, 3, 0.5)
    av = [(-1.35, 0.1), (-0.7, 0.17), (-0.2, 0.22), (0.25, 0.22), (0.75, 0.16), (1.35, 0.06)]
    iv = [(-0.02, 0.22), (0.02, -0.2), (0.1, -0.6), (0.14, -1.2)]
    ia = [(0.0, 0.22), (0.0, 0.6), (0.0, 1.1)]
    groove(b, av, 0.1, 0.075)
    groove(b, iv, 0.09, 0.065)
    groove(b, ia, 0.09, 0.07)
    relax(b, 2, 0.5)
    S = Surf([b])
    def vessel(xy, rr, off=0.012):
        pts = S.drape(xy, off=off, sink=True)
        if len(pts) >= 2:
            sweep(pts, rr, cor, sides=14, per=6, flat=0.75)
    vessel([(-0.92, 0.12), (-0.6, 0.17), (-0.2, 0.22), (0.0, 0.23)], [0.012, 0.04, 0.055])
    vessel([(0.0, 0.23), (0.3, 0.21), (0.65, 0.16), (0.92, 0.08)], [0.055, 0.04, 0.012])
    vessel([(0.0, 0.21), (0.03, -0.15), (0.09, -0.55), (0.12, -0.9)], [0.055, 0.04, 0.012])
    for (sx, sy, ex, ey, bend) in ((0.05, -0.12, 0.5, -0.42, 0.06), (0.08, -0.5, 0.42, -0.78, 0.04),
                                   (0.03, -0.02, -0.45, -0.42, -0.06)):
        mx, my = (sx + ex) / 2 + bend, (sy + ey) / 2 + 0.04
        vessel([(sx, sy), (mx, my), (ex, ey)], [0.03, 0.022, 0.008])
    z = S.z(0.0, 0.22, 0.8)
    sphere((0.0, 0.22, z - 0.01), 0.11, node, scale=(1, 1, 0.6), seg=24)
    return 0.88

def m_pump():
    """A small heart on the vessel line: a plump muscle bulb whose fibres whirl into the apex vortex
    (vortex cordis) and a glowing three-leaflet valve in the middle."""
    import numpy as np
    col = '#ffa592'
    body = skin('pump', col, lo='#dc5458', hi='#ffc6b0', deep='#8a2042', sss=0.5, sss_scale=0.08,
                coat=0.95, coat_rough=0.07, rim=0.3, rim_col='#ffe2d6', bump=0.1, bump_scale=12,
                glow=((0.0, 0.0), 0.66, '#ff7a48', 0.65), cavity=1.0, ao_dist=0.2, mottle=0.12,
                attr=('groove', '#c43a52', 0.9))
    ring = skin('valve', '#ffd9c8', lo='#f6a690', hi='#fff4ee', deep='#c8605e', sss=0.45, coat=1.0,
                coat_rough=0.06, rim=0.35, rim_col='#fff0e8', bump=0.0, grad='local', cavity=0.5)
    leaf = skin('leaf', '#ffe6da', lo='#ffb6a0', hi='#fffaf6', deep='#e0807a', sss=0.6, coat=1.0,
                coat_rough=0.05, rim=0.35, bump=0.0, grad='local', cavity=0.4)
    core = glow_mat('core', '#ff8a4a', 3.2, core='#ffd9a0')
    o = icosphere((0, 0, 0), 1.0, body, scale=(1, 1, 0.56), sub=6)
    NB, K = 5, 2.6          # five muscle bands; K = how far a band winds (radians per unit radius)
    def whirl(co, no):
        x, y, z = co[:, 0], co[:, 1], co[:, 2]
        r = np.hypot(x, y); th = np.arctan2(y, x)
        ph = NB * (th + K * r)
        crest = (0.5 + 0.5 * np.cos(ph)) ** 0.55          # broad rounded bands, narrow grooves
        fib = np.cos(4 * ph + 0.7)                        # fine fibre striations along each band
        top = np.clip((z + 0.08) / 0.3, 0, 1)
        env = np.clip((r - 0.2) / 0.22, 0, 1)
        # bands bulge up and out (scalloped muscle silhouette), the apex dips into a valve crater
        kk = 1 + 0.045 * crest * np.clip(1 - np.abs(z) / 0.35, 0, 1) * env
        out = co.copy()
        out[:, 0] *= kk; out[:, 1] *= kk
        out[:, 2] += ((0.14 * (crest - 0.6) + 0.006 * fib) * env * top * (1.1 - 0.6 * r)
                      - 0.13 * np.exp(-(r / 0.27) ** 2) * top)
        # flatter underside so the silhouette edge is the plump equator
        out[:, 2] = np.where(out[:, 2] < 0, out[:, 2] * 0.5, out[:, 2])
        return out
    co0, _ = _vnp(o)
    r0 = np.hypot(co0[:, 0], co0[:, 1])
    ph0 = NB * (np.arctan2(co0[:, 1], co0[:, 0]) + K * r0)
    set_attr(o, 'groove', (1 - (0.5 + 0.5 * np.cos(ph0)) ** 0.55) ** 1.5 * np.clip((r0 - 0.24) / 0.2, 0, 1))
    deform_np(o, whirl)
    relax(o, 1, 0.3)
    S = Surf([o])
    # valve: a fleshy ring, a warm glowing core and three plump leaflets meeting in a Y
    z = S.z(0, 0, 0.3)
    torus((0, 0, z + 0.03), 0.28, 0.08, ring, scale=(1, 1, 0.8))
    sphere((0, 0, z - 0.03), 0.25, core, scale=(1, 1, 0.3), seg=40)
    from mathutils import Euler
    for k in range(3):
        a = k * 2 * math.pi / 3 + math.pi / 2
        sphere((math.cos(a) * 0.112, math.sin(a) * 0.112, z + 0.02), 0.128, leaf, scale=(1.0, 0.8, 0.36),
               rot=Euler((0, 0, a)), seg=32)
    return 0.88


def m_lung():
    col = '#9fd8f0'
    alv = skin('alv', '#94d2f0', lo='#4a7cd6', hi='#bce6fa', deep='#24358e', sss=0.55, sss_scale=0.1, coat=0.9,
               coat_rough=0.07, rim=0.4, rim_col='#d6f4ff', bump=0.14, bump_scale=10, cells=0.45, cells_scale=14,
               mottle=0.18, cavity=1.0, ao_dist=0.25,
               glows=[((s * 0.62, 0.08), 0.42, '#7ae4ff', 0.3) for s in (-1, 1)]
               + [((s * 0.66, -0.42), 0.36, '#86e8ff', 0.25) for s in (-1, 1)])
    bron = skin('bron', '#eaf8ff', lo='#a8cdef', hi='#ffffff', deep='#6a86cc', sss=0.35, coat=0.9, rim=0.25,
                grad='local', bump=0.0, cavity=0.35)
    tipm = glow_mat('ltip', '#c4f2ff', 2.4, core='#ffffff')
    rng = random.Random(7)
    elems = []
    for side in (-1, 1):
        cx = side * 0.63
        elems += [((cx - side * 0.04, 0.52, 0.0), 0.34, (1.0, 1.35, 0.74)),       # apex
                  ((cx + side * 0.02, 0.04, 0.0), 0.48, (1.0, 1.3, 0.78)),         # middle
                  ((cx + side * 0.06, -0.46, 0.0), 0.46, (1.12, 0.95, 0.74)),      # broad base
                  ((cx + side * 0.28, -0.14, 0.0), 0.3, (1.0, 1.45, 0.72))]        # lateral fullness
        # lobules: gentle swellings that give the surface an alveolar, cobbled read without bubbles
        for (x, y) in poisson_disc(rng, 12, 0.85, 0.3, center=(cx, 0.0),
                                   accept=lambda p_, c=cx: abs(p_[0] - c) < 0.3 and -0.62 < p_[1] < 0.55):
            elems.append(((x, y, 0.17), rng.uniform(0.19, 0.23), (1, 1, 0.7)))
    elems.append(((0.38, -0.4, 0.04), -0.17, (1.0, 1.3, 1.0)))                     # cardiac notch (left lung)
    # the two bases meet low over the diaphragm (so a vessel from below finds lung, not a gap)
    elems.append(((0.0, -0.6, -0.08), 0.3, (1.5, 0.85, 0.5)))
    b = metaball(elems, alv, res=0.02, thr=0.6, stiff=2.0)
    relax(b, 3, 0.5)
    lumpy(b, 0.012, 5.0, 2)
    # fissures: right lung (image left) horizontal + oblique, left lung oblique
    groove(b, [(-1.15, -0.42), (-0.78, -0.1), (-0.3, 0.32)], 0.04, 0.055)
    groove(b, [(-1.15, 0.12), (-0.82, 0.1), (-0.55, 0.04)], 0.035, 0.045)
    groove(b, [(1.15, -0.36), (0.78, -0.02), (0.3, 0.36)], 0.04, 0.055)
    S = Surf([b])
    def tube_on(xy, rr, ribs=None):
        pts = S.drape(xy, off=0.0, sink=True)
        pts = [p_ + Vector((0, 0, rr[0] * 0.2)) for p_ in pts]
        if len(pts) >= 2:
            sweep(pts, rr, bron, sides=14, per=8, flat=0.8, ribs=ribs)
        return pts
    # trachea: free-standing between the apexes (nothing to drape on there)
    zt = max(S.z(-0.25, 0.3, 0.3), S.z(0.25, 0.3, 0.3)) - 0.02
    sweep([(0.0, 0.7, zt - 0.03), (0.0, 0.52, zt - 0.01), (0.0, 0.3, zt)], [0.085, 0.092, 0.09], bron, sides=16,
          per=8, flat=0.85, ribs=(0.075, 0.13))
    tips = []
    def branch(p0, ang, length, r, depth):
        end = (p0[0] + math.cos(ang) * length, p0[1] + math.sin(ang) * length)
        bend = rng.uniform(-0.08, 0.08) * length
        mid = ((p0[0] + end[0]) / 2 - math.sin(ang) * bend, (p0[1] + end[1]) / 2 + math.cos(ang) * bend)
        if abs(p0[0]) < 0.3:    # main bronchi bridge the gap between the lungs: keep them up at trachea height
            pts = [Vector((p0[0], p0[1], zt)), Vector((mid[0], mid[1], (S.z(mid[0], mid[1], zt) + zt) / 2 + 0.03))]
            ez = S.z(end[0], end[1], zt)
            pts.append(Vector((end[0], end[1], ez + r * 0.2)))
            sweep(pts, [r, r * 0.78], bron, sides=14, per=8, flat=0.8)
        else:
            tube_on([p0, mid, end], [r, r * 0.78])
        if depth == 0:
            tips.append((end, r * 0.78))
            return
        spread = rng.uniform(0.42, 0.58)
        branch(end, ang + spread, length * 0.66, r * 0.72, depth - 1)
        branch(end, ang - spread * rng.uniform(0.85, 1.1), length * 0.66, r * 0.72, depth - 1)
    for side in (-1, 1):
        branch((0.0, 0.3), math.pi / 2 - side * (math.pi / 2 + 0.78), 0.38, 0.08, 2)
        branch((side * 0.2, 0.16), math.pi / 2 - side * 0.9, 0.3, 0.055, 1)
    for (x, y), r in tips:
        on(S, x, y, r * 1.5, tipm, sink=0.2, seg=20)
    return 0.88


def m_gut():
    """Classic gut read: a puffy haustrated colon framing the looping small intestine, all on a warm
    mesentery pad that glows softly between the loops (nutrients being absorbed)."""
    col = '#f6c27a'
    colon = skin('colon', '#f6b462', lo='#d6742e', hi='#ffd896', deep='#8a3414', sss=0.55, sss_scale=0.1, coat=0.9,
                 coat_rough=0.07, rim=0.3, rim_col='#fff0d0', bump=0.06, bump_scale=10, cavity=1.0, ao_dist=0.25)
    ileum = skin('ileum', '#ffd27c', lo='#ec9a3e', hi='#ffeab8', deep='#a8561c', sss=0.6, sss_scale=0.1, coat=0.95,
                 coat_rough=0.06, rim=0.3, rim_col='#fff4dc', bump=0.04, bump_scale=14, cavity=0.95)
    pad = skin('mesentery', '#ec9850', lo='#c0602c', hi='#f6b878', deep='#6a2a0c', sss=0.5, coat=0.5, rim=0.15,
               bump=0.1, emit=0.35, emit_col='#ff9030', glow=((0.0, -0.05), 0.75, '#ffb040', 1.3), cavity=0.6)
    rng = random.Random(3)
    # mesentery: a soft cushion tucked under the colon frame (only glows between the loops, never sticks out)
    pe = []
    for x in (-0.42, 0.0, 0.42):
        for y in (-0.42, 0.0, 0.42):
            pe.append(((x, y, -0.02), 0.4, (1, 1, 0.28)))
    metaball(pe, pad, res=0.03)
    # colon: cecum pouch bottom-left, up, across the top, down the right, sigmoid curl to the bottom middle
    cpath = [(-0.66, -0.5, 0.16), (-0.74, -0.05, 0.17), (-0.66, 0.5, 0.17), (-0.3, 0.73, 0.17), (0.15, 0.74, 0.17),
             (0.56, 0.62, 0.17), (0.74, 0.18, 0.17), (0.72, -0.3, 0.16), (0.5, -0.66, 0.15), (0.12, -0.76, 0.13)]
    sweep(cpath, lambda t: 0.205 * (1.18 - 0.22 * t) if t > 0.06 else 0.205 * (1.18 + 0.6 * (0.06 - t) / 0.06 * 0.3),
          colon, sides=28, per=8, flat=0.8, ribs=(0.2, 0.1))
    # small intestine: soft serpentine loops stacked inside the frame (wobbly rows joined by round U-turns)
    rows = (-0.43, -0.17, 0.09, 0.35)
    pts = [(-0.6, -0.5, 0.16), (-0.44, -0.45, 0.19)]
    for i, y0 in enumerate(rows):
        xs = [-0.42 + 0.12 * k for k in range(8)]
        if i % 2:
            xs = xs[::-1]
        for k, x in enumerate(xs):
            if (i == 0 and k == 0):
                continue
            y = y0 + 0.035 * math.sin(x * 8.0 + i * 1.7) + rng.uniform(-0.012, 0.012)
            pts.append((x, y, 0.2 + rng.uniform(-0.015, 0.015)))
        if i < len(rows) - 1:                     # round U-turn to the next row
            side = 0.5 if i % 2 == 0 else -0.5
            pts.append((side, (y0 + rows[i + 1]) / 2, 0.2))
    sweep(pts, lambda t: 0.118 + 0.008 * math.sin(t * 37.0), ileum, sides=24, per=7, flat=0.8)
    return 0.88

def m_liver():
    col = '#c99ae8'
    body = skin('liver', col, lo='#8a5cc8', hi='#e6cffa', deep='#4a2888', sss=0.45, sss_scale=0.1, coat=0.9,
                coat_rough=0.06, rim=0.3, rim_col='#efdcff', bump=0.18, bump_scale=6, cells=0.35, cells_scale=7)
    gall = skin('gall', '#b8dc5a', lo='#74a42c', hi='#e8f8a4', deep='#3a6a14', sss=0.6, coat=1.0, coat_rough=0.05,
                rim=0.4, rim_col='#f2ffc4', emit=0.12, emit_col='#c8f070', grad='local', bump=0.0, cavity=0.3)
    duct = skin('duct', '#d4ee7c', lo='#9cc442', hi='#f2ffbc', deep='#5a8a20', sss=0.4, coat=0.9, rim=0.3,
                grad='local', bump=0.0, cavity=0.3, emit=0.3, emit_col='#d8f080')
    ve = [((-0.42, 0.14, 0), 0.82, (1.1, 1.22, 0.66)),        # right lobe (image left), big and tall
          ((-0.52, -0.46, 0), 0.5, (1.1, 1.0, 0.6)),           # its rounded lower border
          ((0.42, 0.3, 0), 0.62, (1.3, 1.05, 0.6), -0.2),      # left lobe wedge
          ((0.9, 0.42, 0), 0.4, (1.2, 0.95, 0.5), -0.3),
          ((0.74, -0.22, 0), 0.36, (1.1, 1.0, 0.5)),
          ((-0.04, -0.44, 0), 0.56, (1.15, 1.0, 0.6)),         # quadrate
          ((0.08, 0.72, 0.03), 0.42, (1.3, 0.85, 0.6)),        # caudate
          ((0.3, -1.06, 0), -0.3, (1.2, 1.0, 1.0))]            # gallbladder fossa
    b = metaball(ve, body, res=0.022)
    relax(b, 2, 0.5)
    groove(b, [(0.25, 1.2), (0.2, 0.7), (0.12, 0.12), (0.16, -0.3)], 0.05, 0.05)
    groove(b, [(-1.1, -0.66), (-0.62, -0.46), (-0.22, -0.22)], 0.045, 0.035)
    S = Surf([b])
    # gallbladder: a glossy pear tucked into the fossa, neck pointing into the liver
    gz = (S.z(0.3, -0.66, 0.3) or 0.3) - 0.12
    metaball([((0.36, -0.8, gz), 0.27, (1.0, 1.25, 0.8), 0.35), ((0.26, -0.54, gz + 0.06), 0.16, (1.0, 1.3, 0.8), 0.35)],
             gall, res=0.015)
    def tube_on(xy, rr):
        pts = S.drape(xy, off=0.0, sink=True)
        pts = [p + Vector((0, 0, rr[0] * 0.25)) for p in pts]
        if len(pts) >= 2:
            sweep(pts, rr, duct, sides=12, per=8, flat=0.75)
    tube_on([(0.22, -0.46), (0.12, -0.2), (-0.15, 0.06), (-0.55, 0.3), (-0.88, 0.4)], [0.07, 0.05, 0.022])
    tube_on([(0.12, -0.2), (0.38, 0.08), (0.72, 0.26), (0.98, 0.38)], [0.058, 0.036, 0.016])
    tube_on([(-0.3, 0.15), (-0.48, -0.12), (-0.8, -0.3)], [0.04, 0.015])
    return 0.88


def squircle_r(th, p=4.0):
    """Radius of a unit squircle |x|^p + |y|^p = 1 in direction th."""
    return (abs(math.cos(th)) ** p + abs(math.sin(th)) ** p) ** (-1.0 / p)

def m_membrane():
    """1x1 living wall tile. In game the walls themselves are drawn in code as rounded peach cushions (bridged
    into one wall), so this sprite -- the build-bar / codex icon -- keeps that read: a soft jelly cushion with a
    warm nucleus glowing through it, wrapped in a glossy double rim (the lipid bilayer, its outer leaflet beaded
    with pearly lipid heads) and four little channel proteins plugged into the corners."""
    import numpy as np
    col = '#ffd9c7'
    P = 4.0
    body = skin('mem', '#ffc6ac', lo='#ec8e76', hi='#ffdccb', deep='#b84e52', sss=0.75, sss_scale=0.14, coat=0.9,
                coat_rough=0.08, rim=0.25, rim_col='#ffeee4', bump=0.04, bump_scale=6, sheen=0.15, mottle=0.16,
                cells=0.12, cells_scale=5, cavity=1.0, ao_dist=0.32, spec=0.4,
                glows=[((0.0, 0.0), 0.5, '#ff7a58', 0.75), ((0.0, 0.0), 0.95, '#ffa070', 0.22)])
    outer = skin('memrim', '#f2a08c', lo='#d8706c', hi='#ffc8b6', deep='#9a3e4c', sss=0.5, coat=0.95,
                 coat_rough=0.06, rim=0.35, rim_col='#ffd8cc', bump=0.0, grad='local', cavity=0.6)
    inner = skin('memrin', '#fff0e6', lo='#f6c4b0', hi='#ffffff', deep='#d88a7c', sss=0.6, coat=1.0, coat_rough=0.05,
                 rim=0.3, bump=0.0, grad='local', cavity=0.4)
    head = skin('lipid', '#fff4ec', lo='#f8cfc0', hi='#ffffff', deep='#e0a090', sss=0.4, coat=1.0, coat_rough=0.04,
                rim=0.25, bump=0.0, grad='local', cavity=0.2)
    chan = skin('channel', '#ff9a88', lo='#e0606a', hi='#ffd0c4', deep='#9a2a44', sss=0.5, coat=1.0, coat_rough=0.05,
                rim=0.4, rim_col='#ffe0d8', bump=0.0, grad='local', cavity=0.3)
    pore = glow_mat('mempore', '#ff7a5e', 1.5, core='#ffe0c8')
    nuc = skin('memnuc', '#f7a08c', lo='#e46c6c', hi='#ffd6c8', deep='#a0404c', sss=0.6, coat=1.0, coat_rough=0.04,
               grad='local', rim=0.35, emit=0.2, emit_col='#ff8a70', bump=0.0, cavity=0.2)
    def loop(R, z, n=192):
        pts = []
        for k in range(n + 1):
            th = 2 * math.pi * k / n + math.pi / 4          # the seam hides under a corner channel
            r = R * squircle_r(th, P)
            pts.append(Vector((math.cos(th) * r, math.sin(th) * r, z)))
        return pts
    # the cushion: a squircle jelly dome, softly flattened, with a dimple cradling the nucleus
    o = icosphere((0, 0, 0), 0.8, body, sub=6)
    def cushion(co, no):
        x, y, z = co[:, 0], co[:, 1], co[:, 2]
        rho = np.maximum(np.hypot(x, y), 1e-6); th = np.arctan2(y, x)
        R = (np.abs(np.cos(th)) ** P + np.abs(np.sin(th)) ** P) ** (-1.0 / P)
        k = (rho / 0.8) ** 0.7 * 0.8 * R / rho
        zn = np.clip(z / 0.8, -1, 1)
        zz = np.sign(zn) * np.abs(zn) ** 0.65
        out = co.copy()
        out[:, 0] = x * k; out[:, 1] = y * k
        out[:, 2] = np.where(zz > 0, zz * 0.44, zz * 0.16)
        out[:, 2] -= 0.09 * np.exp(-(rho / 0.27) ** 2) * (zz > 0)
        return out
    deform_np(o, cushion)
    S = Surf([o])
    z = S.z(0, 0, 0.3)
    sphere((0, 0, z - 0.03), 0.22, nuc, scale=(1, 1, 0.55), seg=48)
    sphere((-0.05, 0.05, z + 0.06), 0.06, glow_mat('memnucl', '#ffb090', 1.2, core='#fff0e0'), scale=(1, 1, 0.5),
           seg=16)                                                    # nucleolus glinting through
    # the bilayer: a fat glossy outer leaflet and a pale inner one hugging the cushion's foot
    sweep(loop(0.95, 0.0), 0.1, outer, sides=22, per=1, smooth_path=False, caps=(False, False))
    sweep(loop(0.82, 0.05), 0.055, inner, sides=16, per=1, smooth_path=False, caps=(False, False))
    # pearly lipid heads beaded along the outer leaflet (left clear around the corner channels)
    nb = 48
    for k in range(nb):
        th = 2 * math.pi * (k + 0.5) / nb
        dc = abs(th % (math.pi / 2) - math.pi / 4)            # angular distance to the nearest corner
        if dc < 0.18:
            continue
        r = 0.95 * squircle_r(th, P)
        sphere((math.cos(th) * r, math.sin(th) * r, 0.085), 0.038, head, scale=(1, 1, 0.8), seg=16)
    # four channel proteins spanning the bilayer at the corners, each with a glowing pore
    for k in range(4):
        th = math.pi / 4 + k * math.pi / 2
        r = 0.9 * squircle_r(th, P)
        c = Vector((math.cos(th) * r, math.sin(th) * r, 0.05))
        sphere(c, 0.11, chan, scale=(1, 1, 0.8), seg=32)
        torus(c + Vector((0, 0, 0.065)), 0.062, 0.022, chan, seg=32, mseg=10)
        sphere(c + Vector((0, 0, 0.075)), 0.045, pore, scale=(1, 1, 0.45), seg=16)
    return 0.92


def dome_z(x, y, R, sz):
    """Height of an ellipsoid dome (radius R, vertical scale sz) above (x, y) -- for placing swellings on it."""
    q = 1.0 - (x * x + y * y) / (R * R)
    return R * sz * math.sqrt(max(q, 0.0))

def m_mast_cell():
    """A plump rose cell whose big secretory granules glow magenta through the glossy membrane: two calm rings
    of smooth swellings (one skin, no loose beads), a pale pearly nucleus in the middle and a few granules
    bursting off the rim on the diagonals (histamine release)."""
    col = '#ff9fb8'
    R, SZ = 0.82, 0.5
    gran = []
    for k in range(6):
        a = k * math.pi / 3 + 0.26
        gran.append((math.cos(a) * 0.42, math.sin(a) * 0.42, 0.14))
    for k in range(11):
        a = k * 2 * math.pi / 11 + 0.12
        gran.append((math.cos(a) * 0.69, math.sin(a) * 0.69, 0.155))
    body = skin('mast', col, lo='#e05a8a', hi='#ffc2d2', deep='#86164e', sss=0.55, sss_scale=0.1, coat=0.95,
                coat_rough=0.06, rim=0.32, rim_col='#ffe0ea', bump=0.05, bump_scale=9, cavity=0.95, mottle=0.1,
                spots=[((x, y), r * 1.05, '#f2468e', 0.62) for x, y, r in gran],
                glows=[((x, y), r * 0.95, '#ff3c9a', 0.75) for x, y, r in gran]
                + [((0.0, 0.0), 0.5, '#ff7ab0', 0.18)])
    nucm = skin('mnuc', '#ffbcd0', lo='#ee8eb0', hi='#ffdce8', deep='#b8406e', sss=0.65, coat=1.0, coat_rough=0.04,
                grad='local', bump=0.0, rim=0.3, rim_col='#ffe8f0', emit=0.06, emit_col='#ffa8c8', cavity=0.25)
    glite = glow_mat('granl', '#ff3c98', 0.9, core='#ff8cc4')
    elems = [((0, 0, 0), R, (1, 1, SZ))]
    for x, y, r in gran:
        elems.append(((x, y, dome_z(x, y, R, SZ) - r * 0.5), r, (1, 1, 0.75)))
    o = metaball(elems, body, res=0.015)
    relax(o, 2, 0.5)
    S = Surf([o])
    on(S, 0.0, 0.0, 0.25, nucm, sink=0.58, sz=0.5, seg=48)
    # granules released at the rim -- only on the diagonals, so the edge midpoints stay solid body
    for a, dd, r in ((0.8, 0.07, 0.068), (0.66, 0.21, 0.04), (2.4, 0.07, 0.06), (3.9, 0.08, 0.066),
                     (4.08, 0.22, 0.036), (5.5, 0.07, 0.056)):
        rr = edge_r(S, a) + dd
        sphere((math.cos(a) * rr, math.sin(a) * rr, 0.05), r, glite, seg=24)
    return 0.88


def m_antibody_gland():
    col = '#7fe3c8'
    body = skin('plasma', col, lo='#3cb4a4', hi='#c4fff0', deep='#147474', sss=0.5, coat=0.85, rim=0.35,
                rim_col='#d8fff6', bump=0.1)
    ab = skin('ab', '#c4f8e6', lo='#74d4b8', hi='#f0fff8', deep='#2e8878', sss=0.35, coat=0.95, rim=0.3, grad='local',
              bump=0.0, cavity=0.35)
    tipm = glow_mat('abtip', '#7affd6', 3.0, core='#e8fff6')
    nucm = skin('pnuc', '#48c4ac', lo='#28968c', hi='#94eed8', deep='#0e6660', coat=1.0, grad='local', emit=0.15,
                emit_col='#6ff0d0', bump=0.0, rim=0.3, cavity=0.2)
    spk = glow_mat('spoke', '#c4fff2', 2.4)
    o = icosphere((0, 0, 0), 0.76, body, scale=(1, 1, 0.56), sub=6)
    import numpy as np
    def er(co, no):
        rho = np.hypot(co[:, 0], co[:, 1])
        a = 0.014 * np.cos(rho * 40.0) * np.clip((rho - 0.36) / 0.1, 0, 1) * np.clip((0.7 - rho) / 0.08, 0, 1)
        return co + no * a[:, None]
    deform_np(o, er)
    S = Surf([o])
    on(S, 0, 0, 0.3, nucm, sink=0.6, sz=0.45, seg=48)
    S2 = Surf([o] + [x for x in bpy.context.scene.objects if x.name.startswith('sphere')])
    for k in range(8):
        a = k * math.pi / 4 + 0.2
        pts = S2.drape([(math.cos(a) * 0.07, math.sin(a) * 0.07), (math.cos(a) * 0.16, math.sin(a) * 0.16),
                        (math.cos(a) * 0.24, math.sin(a) * 0.24)], off=0.0, sink=True)
        if len(pts) >= 2:
            sweep(pts, [0.022, 0.014], spk, sides=10, per=4, flat=0.6)
    on(S2, 0, 0, 0.055, spk, sink=0.3, seg=20)
    n = 12
    for i in range(n):
        a = (i + 0.5) * 2 * math.pi / n          # half a step off the axes: the edge midpoints meet the body
        d = Vector((math.cos(a), math.sin(a), 0)); pp = Vector((-d.y, d.x, 0))
        z0 = S.z(d.x * 0.6, d.y * 0.6, 0.2)
        root = d * 0.6 + Vector((0, 0, z0 - 0.03))
        top = d * 0.84 + Vector((0, 0, 0.16))
        sweep([root, d * 0.73 + Vector((0, 0, 0.2)), top], [0.068, 0.06], ab, sides=16, per=6)
        sphere(top, 0.064, ab, seg=20)                                   # the hinge, so the Y reads as one piece
        for sgn in (-1, 1):
            dd = (d * math.cos(0.6) + pp * math.sin(0.6) * sgn).normalized()
            end = top + dd * 0.18 + Vector((0, 0, 0.02))
            sweep([top, top + dd * 0.1 + Vector((0, 0, 0.03)), end], [0.056, 0.048], ab, sides=14, per=6)
            sphere(end + dd * 0.02, 0.058, tipm, seg=20)
    return 0.88


def m_lymph_node():
    """Kidney-bean node: a ring of cortical follicles bulging under the capsule with pale-gold germinal
    centres glowing through, and a soft hilum valley at the notch on the bottom."""
    col = '#b8f0a8'
    # cortical follicles: plump lobes around the convex border, each with a glowing pale-gold germinal centre
    foll = []
    n = 9
    for i in range(n):
        a = -math.pi / 2 + 0.6 + (2 * math.pi - 1.2) * i / (n - 1)
        foll.append((math.cos(a) * 0.76, math.sin(a) * 0.64 + 0.06, 0.3 if i % 2 else 0.27))
    inner = [(-0.3, 0.18, 0.2), (0.3, 0.18, 0.2), (0.0, 0.36, 0.19)]      # a few deeper follicles
    allf = foll + inner
    body = skin('lymph', '#9ee08c', lo='#4c9c66', hi='#d2f6bc', deep='#14563c', sss=0.55, sss_scale=0.1, coat=0.95,
                coat_rough=0.06, rim=0.32, rim_col='#eaffe0', bump=0.05, bump_scale=9, mottle=0.12, cavity=1.0,
                ao_dist=0.25,
                spots=[((x, y), r * 0.95, '#dcf89c', 0.7) for x, y, r in allf],
                glows=[((x, y), r * 0.7, '#fff27a', 0.55) for x, y, r in allf]
                + [((0.0, -0.42), 0.32, '#4adca0', 0.35)])
    R0, SZ = 0.74, 0.56
    elems = [((0.0, 0.04, 0), R0, (1.18, 1.02, SZ)),
             ((0.0, -0.98, 0), -0.24, (1.3, 1.0, 1.0))]                     # hilum notch (shallow)
    for x, y, r in foll:
        elems.append(((x, y, 0.12), r, (1, 1, 0.7)))
    for x, y, r in inner:
        elems.append(((x, y, 0.3), r, (1, 1, 0.7)))
    b = metaball(elems, body, res=0.016)
    relax(b, 2, 0.5)
    # creases between the follicles (trabeculae) and the soft hilum valley
    for i in range(n - 1):
        a = -math.pi / 2 + 0.6 + (2 * math.pi - 1.2) * (i + 0.5) / (n - 1)
        a2 = a + 0.08
        groove(b, [(math.cos(a) * 0.5, math.sin(a) * 0.42 + 0.06), (math.cos(a2) * 0.74, math.sin(a2) * 0.63 + 0.06),
                   (math.cos(a) * 1.0, math.sin(a) * 0.86 + 0.06)], 0.07, 0.032)
    groove(b, [(0.0, -0.8), (0.0, -0.5), (0.0, -0.22)], 0.1, 0.05)
    return 0.88


def m_nerve_node():
    """1x1 organ (about 40 px in game): a chunky glowing neuron. Four thick dendrites point at the four
    sides (vessels plug into their bulbous synaptic ends), four short ones fill the diagonals."""
    body = skin('soma', '#ffdf6e', lo='#e8921e', hi='#fff2b8', deep='#9a4c04', sss=0.5, coat=0.95, coat_rough=0.06,
                rim=0.45, rim_col='#ffe890', emit=0.14, emit_col='#ffc040', bump=0.05,
                glow=((0, 0), 0.56, '#ffa020', 0.7), cavity=0.9)
    dend_m = skin('dend', '#ffd65e', lo='#ec9a28', hi='#ffeaa0', deep='#a05a08', sss=0.45, coat=0.95, rim=0.45,
                  rim_col='#ffe27a', emit=0.18, emit_col='#ffc040', bump=0.0, grad='local', cavity=0.5)
    nuc = glow_mat('nnuc', '#ff9a2a', 2.6, core='#ffe0a0')
    knob = glow_mat('knob', '#ffc83a', 1.5, core='#fff0b0')
    elems = [((0, 0, 0), 0.48, (1, 1, 0.8))]
    for k in range(8):
        a = k * math.pi / 4
        rr = 0.34 if k % 2 == 0 else 0.29
        elems.append(((math.cos(a) * rr, math.sin(a) * rr, -0.02), 0.19 if k % 2 == 0 else 0.14, (1.5, 0.9, 0.7), a))
    b = metaball(elems, body, res=0.014)
    relax(b, 2, 0.5)
    S = Surf([b])
    on(S, 0.0, 0.0, 0.2, nuc, sink=0.55, sz=0.55, seg=32)
    rng = random.Random(5)
    for k in range(8):
        a = k * math.pi / 4
        main = k % 2 == 0
        d = Vector((math.cos(a), math.sin(a), 0)); pp = Vector((-d.y, d.x, 0))
        st = d * 0.34 + Vector((0, 0, 0.16))
        L = 0.66 if main else 0.24
        bend = rng.uniform(-0.05, 0.05)
        end = d * (0.34 + L) + pp * bend + Vector((0, 0, 0.05))
        mid = (st + end) / 2 + pp * (-bend * 0.8) + Vector((0, 0, 0.04))
        r0, r1 = (0.17, 0.095) if main else (0.12, 0.08)
        sweep([st, mid, end], [r0, r1], dend_m, sides=16, per=8)
        sphere(end + d * 0.02, r1 * (1.6 if main else 1.25), knob, scale=(1, 1, 0.8), seg=24)
        if main:      # one short side twig near the end
            sgn = 1 if k % 4 == 0 else -1
            p0 = st + (end - st) * 0.55
            e2 = p0 + (d * 0.75 + pp * sgn * 0.66).normalized() * 0.24 + Vector((0, 0, -0.02))
            sweep([p0, (p0 + e2) / 2 + Vector((0, 0, 0.02)), e2], [0.06, 0.04], dend_m, sides=12, per=6)
            sphere(e2, 0.055, knob, scale=(1, 1, 0.8), seg=16)
    return 0.92


def m_stem_cell():
    """The repair organ as a four-cell embryo (the stem cell at its most potent): four pearly mint blastomeres
    pressed together, a soft nucleus glowing in each, and the cleavage furrows between them glowing as a
    gentle healing "+"."""
    cells = [(0.43, 0.43), (-0.43, 0.43), (-0.43, -0.43), (0.43, -0.43)]
    pearl = skin('pearl', '#a2eac8', lo='#40b08a', hi='#ccf6e2', deep='#126a54', sss=0.6, sss_scale=0.12, coat=1.0,
                 coat_rough=0.05, sheen=0.2, sheen_col='#f0fff8', film=420, rim=0.4, rim_col='#dcfff0', bump=0.04,
                 glows=[(c, 0.34, '#3ee6a8', 0.35) for c in cells] + [((0.0, 0.0), 0.5, '#6effc4', 0.45)],
                 cavity=1.0, ao_dist=0.26)
    nucm = skin('snuc', '#62d6ae', lo='#3cb490', hi='#a6f0d2', deep='#16765c', sss=0.7, coat=0.6, coat_rough=0.12,
                rough=0.4, grad='local', emit=0.3, emit_col='#3cf0b0', bump=0.0, rim=0.3, rim_col='#d8fff0',
                cavity=0.1)
    seam = glow_mat('seam', '#2ee8aa', 1.4, core='#9cffd6')
    elems = [((x, y, 0.0), 0.47, (1.0, 1.0, 0.9)) for x, y in cells]
    elems.append(((0.0, 0.0, -0.12), 0.36, (1.0, 1.0, 0.6)))           # floor under the furrows (no hole)
    o = metaball(elems, pearl, res=0.014, thr=0.6, stiff=4.0)
    relax(o, 2, 0.5)
    S = Surf([o])
    for k, (x, y) in enumerate(cells):
        on(S, x * 0.92, y * 0.92, 0.17, nucm, sink=0.78, sz=0.4, sx=1.1, rot=0.6 + k * 1.3, seg=40)
    # glowing cleavage furrows: a soft "+" resting in the creases between the four cells
    for d in (Vector((1, 0, 0)), Vector((0, 1, 0))):
        pts = []
        for t in (-0.62, -0.4, -0.2, 0.0, 0.2, 0.4, 0.62):
            q = d * t
            z = S.z(q.x, q.y, 0.2)
            pts.append(Vector((q.x, q.y, z - 0.04)))
        sweep(pts, lambda t: 0.042 * (1 - abs(2 * t - 1)) ** 0.7 + 0.006, seam, sides=12, per=4)
    return 0.9


def m_macrophage():
    col = '#c9a6ff'
    body = skin('macro', col, lo='#8a68e0', hi='#ecdfff', deep='#46288e', sss=0.7, sss_scale=0.16, coat=0.75,
                rim=0.45, rim_col='#f0e6ff', bump=0.2, bump_scale=6)
    nucm = skin('mnucl', '#9a70e8', lo='#6a46c4', hi='#c6aaff', deep='#341c80', coat=1.0, grad='local', bump=0.0,
                rim=0.25, cavity=0.2)
    vac1 = skin('vac1', '#f6a6e0', lo='#d870c0', hi='#ffd6f2', deep='#9a3e88', coat=1.0, coat_rough=0.04,
                grad='local', rim=0.4, bump=0.0, sss=0.3, cavity=0.2, emit=0.35, emit_col='#ff8ad8')
    vac2 = glow_mat('vac2', '#ffb27a', 1.2, core='#ffe2c4')
    prey = skin('prey', '#5a3a8a', lo='#3a2266', hi='#8c64c4', deep='#1e1040', coat=0.9, grad='local', rim=0.5,
                rim_col='#b48cff', bump=0.0, cavity=0.2)
    pglow = glow_mat('preyg', '#c09cff', 2.2)
    rng = random.Random(21)
    elems = [((0, 0, 0), 0.62, (1.0, 1.0, 0.58))]
    cup = math.radians(48)
    for a in (cup - 0.5, cup + 0.5):
        elems.append(((math.cos(a) * 0.62, math.sin(a) * 0.62, 0), 0.3, (1.35, 0.85, 0.5), a))
        elems.append(((math.cos(a) * 0.88, math.sin(a) * 0.88, 0), 0.17, (1.2, 0.9, 0.5), a))
    for a in (1.85, 2.85, 3.75, 4.6, 5.55):
        a += rng.uniform(-0.12, 0.12)
        L = rng.uniform(0.6, 0.72)
        elems.append(((math.cos(a) * L, math.sin(a) * L, 0), rng.uniform(0.3, 0.36), (1.35, 0.95, 0.5), a))
        a2 = a + rng.uniform(-0.25, 0.25)
        elems.append(((math.cos(a2) * (L + 0.24), math.sin(a2) * (L + 0.24), 0), 0.17, (1.1, 1.0, 0.5)))
    elems.append(((math.cos(cup) * 0.86, math.sin(cup) * 0.86, 0), -0.2, (1, 1, 1)))
    b = metaball(elems, body, res=0.02)
    import numpy as np
    def ruffle(co, no):
        rho = np.hypot(co[:, 0], co[:, 1]); th = np.arctan2(co[:, 1], co[:, 0])
        a = 0.022 * np.sin(th * 23.0 + rho * 6) * np.clip((rho - 0.55) / 0.25, 0, 1)
        out = co.copy(); out[:, 2] += a
        return out
    deform_np(b, ruffle)
    S = Surf([b])
    # captured spore in the phagocytic cup
    px, py = math.cos(cup) * 0.84, math.sin(cup) * 0.84
    sp = icosphere((px, py, 0.1), 0.19, prey, sub=1)
    for v in sp.data.vertices:
        pass
    for k in range(5):
        a = k * 2 * math.pi / 5 + 0.3
        d = Vector((math.cos(a), math.sin(a), 0.6)).normalized()
        crystal(Vector((px, py, 0.12)) + d * 0.13, Vector((px, py, 0.12)) + d * 0.3, 0.055, prey, pglow)
    on(S, -0.12, -0.08, 0.24, nucm, sink=0.55, sz=0.5, sx=1.3, sy=0.85, rot=0.5, seg=40)
    on(S, 0.12, -0.22, 0.17, nucm, sink=0.55, sz=0.5, sx=1.1, sy=0.9, rot=-0.4, seg=32)
    # three digesting vacuoles glowing warm through the cytoplasm (calm at small sizes: no dotty sprinkles)
    for (x, y, r, m) in ((0.24, 0.2, 0.13, vac2), (-0.4, 0.26, 0.11, vac1), (0.4, -0.36, 0.1, vac1)):
        on(S, x, y, r, m, sink=0.62, sz=0.6, seg=32)
    return 0.9


def m_complement():
    col = '#ffd27f'
    gold = skin('cgold', col, lo='#ee9a38', hi='#fff0c4', deep='#a8540c', sss=0.45, coat=0.9, coat_rough=0.07,
                rim=0.4, rim_col='#fff4cc', bump=0.1)
    base = skin('cbase', '#f8b85c', lo='#e0862c', hi='#ffd894', deep='#9a4a08', sss=0.6, coat=0.8, rim=0.3, bump=0.05,
                emit=0.15, emit_col='#ffa830')
    stave = skin('stave', '#ffe6a8', lo='#f2b456', hi='#fff6dc', deep='#c07a20', coat=1.0, grad='local', bump=0.0,
                 rim=0.3, cavity=0.3)
    pore = glow_mat('pore', '#ffc860', 3.2, core='#fff6d0')
    disc = [((0, 0, -0.05), 0.68, (1, 1, 0.22))]
    metaball(disc, base, res=0.03)
    elems = []
    for i in range(6):
        a = i * math.pi / 3 + math.pi / 6
        def P(rr, z, r, s, rot=a):
            elems.append(((math.cos(a) * rr, math.sin(a) * rr, z), r, s, rot))
        P(0.56, 0.05, 0.25, (1.0, 1.15, 0.6))
        P(0.8, 0.02, 0.21, (1.0, 1.25, 0.58))
    b = metaball(elems, gold, res=0.02, stiff=2.4)
    S = Surf([b])
    for i in range(6):
        a = i * math.pi / 3 + math.pi / 6
        x, y = math.cos(a) * 0.74, math.sin(a) * 0.74
        z = S.z(x, y, 0.2)
        torus((x, y, z - 0.01), 0.085, 0.034, stave)
        sphere((x, y, z - 0.035), 0.075, pore, scale=(1, 1, 0.35), seg=24)
    # central membrane-attack pore: a crown of staves around a glowing hole
    n = 12
    for k in range(n):
        a = k * 2 * math.pi / n
        d = Vector((math.cos(a), math.sin(a), 0))
        sweep([d * 0.2 + Vector((0, 0, 0.05)), d * 0.24 + Vector((0, 0, 0.3)), d * 0.27 + Vector((0, 0, 0.42))],
              [0.062, 0.055], stave, sides=14, per=4)
    sphere((0, 0, 0.2), 0.2, pore, scale=(1, 1, 0.3), seg=40)
    return 0.88


def m_spleen():
    """A plump dusky-rose bean with the spleen's notched upper border, a deep berry hilum valley glowing softly
    along the concave side, and a string of pale white-pulp pearls swelling under the glossy capsule."""
    col = '#e58aa0'
    rot = math.radians(6)
    cr, sr = math.cos(rot), math.sin(rot)
    def R(u, v):
        return (u * cr - v * sr, u * sr + v * cr)
    SZ = 0.6
    # four plump lobes side by side (the spleen's notched border), bowed into a bean
    lobes = [(-0.62, 0.0, 0.5), (-0.2, 0.12, 0.56), (0.24, 0.12, 0.56), (0.64, -0.02, 0.48)]
    # white pulp: one big pale lantern swelling under the capsule of each lobe (+ a few small ones)
    pulp = [(-0.6, 0.06, 0.2), (-0.2, 0.22, 0.23), (0.24, 0.22, 0.23), (0.62, 0.04, 0.19), (-0.02, -0.16, 0.13),
            (0.44, -0.28, 0.11), (-0.42, -0.3, 0.11)]
    pp = [(*R(u, v), r) for u, v, r in pulp]
    hil = [R(u, -0.5 + 0.28 * (u / 0.7) ** 2) for u in (-0.6, -0.4, -0.2, 0.0, 0.2, 0.4, 0.6)]
    body = skin('spleen', col, lo='#b03a70', hi='#f8b0c4', deep='#4a0c38', sss=0.55, coat=0.95, coat_rough=0.06,
                rim=0.34, rim_col='#ffd0dc', bump=0.06, bump_scale=8, mottle=0.12, mottle_scale=3.0, cavity=1.0,
                ao_dist=0.26, cells=0.15, cells_scale=7.0, ytint=(-0.75, 0.0, '#b42a70', 0.55),
                spots=[((x, y), r * 1.05, '#ffd8e4', 0.8) for x, y, r in pp],
                glows=[((x, y), r * 0.85, '#ffc4dc', 0.45) for x, y, r in pp]
                + [(p, 0.17, '#ff2c84', 0.7) for p in hil])
    elems = []
    for u, v, r in lobes:
        x, y = R(u, v)
        elems.append(((x, y, 0), r, (1.0, 1.2, SZ)))
    x, y = R(0.0, -1.0)
    elems.append(((x, y, 0), -0.3, (1.8, 1.0, 1.0), rot))                   # concave hilum side
    for x, y, r in pp:
        elems.append(((x, y, 0.5 * SZ - r * 0.1), r, (1, 1, 0.72)))
    b = metaball(elems, body, res=0.016)
    relax(b, 3, 0.5)
    groove(b, hil, 0.1, 0.07)                                                # glowing hilum valley
    return 0.9


def m_nk_cell():
    """Natural killer on the hunt: a glossy teardrop whose striking end points +Y (the game turns the sprite
    toward its target), a crown of perforin spears there, cytotoxic granules polarised toward the tip and a
    kidney-shaped nucleus trailing behind."""
    col = '#ff7a9c'
    # cytotoxic granules: a loaded cluster polarised toward the striking end, glowing through the skin
    grans = [(0.0, 0.52, 0.15), (-0.2, 0.33, 0.14), (0.2, 0.33, 0.14), (0.0, 0.16, 0.13)]
    body = skin('nk', col, lo='#d23e78', hi='#ffb2c6', deep='#7a1042', sss=0.5, coat=0.95, coat_rough=0.06, rim=0.36,
                rim_col='#ffd6e0', bump=0.05, bump_scale=9, cavity=0.95, mottle=0.1,
                spots=[((x, y), r * 1.2, '#dc1f6c', 0.62) for x, y, r in grans]
                + [((0.0, -0.42), 0.36, '#ffa6bf', 0.45)],                  # the nucleus shows through at the back
                glows=[((x, y), r * 1.05, '#ff1e86', 1.0) for x, y, r in grans]
                + [((0.0, 0.36), 0.5, '#ff4a98', 0.35)])
    # perforin spears: glossy pink shafts with glowing white points
    spike = skin('spike', '#ffa6c2', lo='#ff6a98', hi='#ffe2ec', deep='#c0386a', sss=0.45, coat=1.0, coat_rough=0.04,
                 grad='local', bump=0.0, rim=0.5, rim_col='#fff0f4', emit=0.3, emit_col='#ff8cb4', cavity=0.2)
    tipg = glow_mat('nktip', '#ffd8e8', 4.0, core='#ffffff')
    # a teardrop: broad round back, narrowing to the striking end at +Y
    elems = [((0, -0.26, 0), 0.72, (1.12, 1.0, 0.6)),
             ((0, 0.18, 0.0), 0.54, (1.1, 1.05, 0.6)),
             ((0, 0.52, 0.0), 0.33, (1.0, 1.05, 0.56)),
             ((0, 0.76, 0.0), 0.18, (1.0, 1.0, 0.5))]
    for x, y, r in grans:
        elems.append(((x, y, 0.27), r, (1, 1, 0.7)))
    b = metaball(elems, body, res=0.016)
    relax(b, 2, 0.5)
    S = Surf([b])
    # perforin spears at the striking end (+Y): a compact, bright crown
    for off, L, r in ((0.0, 0.36, 0.1), (-0.42, 0.27, 0.085), (0.42, 0.27, 0.085), (-0.82, 0.16, 0.065),
                      (0.82, 0.16, 0.065)):
        a = math.pi / 2 + off
        er_ = edge_r(S, a, 0.0, 0.12)
        bx, by = math.cos(a) * (er_ - 0.16), 0.12 + math.sin(a) * (er_ - 0.16)
        bz = S.z(bx, by, 0.2) - 0.05
        d = Vector((math.cos(a), math.sin(a), 0))
        base = Vector((bx, by, bz))
        tip = base + d * (L + 0.16) + Vector((0, 0, -0.05))
        mid = base + d * (L + 0.16) * 0.5 + Vector((0, 0, 0.04))
        sweep([base, mid, tip], lambda t, r=r: r * 1.15 * (1 - t) ** 1.1 + 0.008, spike, sides=18, per=8)
        sphere(tip, 0.034, tipg, seg=16)
    return 0.88


# ---------------------------------------------------------------- legacy helpers (enemies, make_branding.py)
def add_obj(data, m=None, name='o'):
    o = link(bpy.data.objects.new(name, data))
    if m is not None:
        for x in (m if isinstance(m, (list, tuple)) else [m]):
            data.materials.append(x)
    return o

def ring_at(p, d, R, r, m):
    return torus(tuple(p), R, r, m, normal=tuple(d))

def halo(center, radii, col, alpha, z, strength=1.5):
    """Stack of faint translucent emissive discs -> soft radial glow (used by make_branding.py)."""
    for r in radii:
        bm = bmesh.new()
        bmesh.ops.create_circle(bm, cap_ends=True, radius=r, segments=48)
        bmesh.ops.translate(bm, vec=Vector((center[0], center[1], z)), verts=bm.verts)
        m = mat('halo', col, emit=strength, sss=0, coat=0, rough=1.0)
        try: m.node_tree.nodes['Principled BSDF'].inputs['Alpha'].default_value = alpha
        except Exception: pass
        o = obj_from_bm(bm, m, 'halo')
        try: o.visible_shadow = False
        except Exception: pass

def enemy_mats():
    """(dark, glow, mid) -- old three-material enemy palette, kept for make_branding.py."""
    dark = mat('dark', '#4a2a6a', emit=0.3, emit_col='#5a3590', sss=0.1, rough=0.25, coat=0.7)
    glow = mat('glow', '#b48cff', emit=1.0, rough=0.2, sss=0, coat=0)
    mid = mat('mid', '#5e3a86', emit=0.3, emit_col='#6a42a0', sss=0.1, rough=0.3, coat=0.6)
    return dark, glow, mid



def mat(name, col, emit=0.0, emit_col=None, sss=0.35, rough=0.45, coat=0.25, sss_scale=0.25):
    m, nt, b = _new_mat(name)
    _set(b, 'Base Color', hexc(col)); _set(b, 'Roughness', rough)
    _set(b, 'Subsurface Weight', sss); _set(b, 'Subsurface Scale', sss_scale * 0.3)
    _set(b, 'Subsurface Radius', (1.0, 0.45, 0.3))
    _set(b, 'Coat Weight', coat); _set(b, 'Coat Roughness', 0.2)
    _set(b, 'Emission Color', hexc(emit_col or col)); _set(b, 'Emission Strength', emit)
    return m

def ico(loc, r, m, scale=(1, 1, 1), sub=2, jitter=0.0, seed=1, flat=True):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=sub, radius=r)
    rng = random.Random(seed)
    if jitter:
        for v in bm.verts:
            v.co *= 1.0 + rng.uniform(-jitter, jitter)
    bmesh.ops.transform(bm, matrix=Matrix.Translation(Vector(loc)) @ Matrix.Diagonal((*scale, 1.0)), verts=bm.verts)
    me = bpy.data.meshes.new('ico'); bm.to_mesh(me); bm.free()
    o = link(bpy.data.objects.new('ico', me)); me.materials.append(m)
    if not flat: smooth(o)
    bpy.context.view_layer.objects.active = o
    return o

def tube(points, radius, m, radii=None, res=6):
    rr = [radius * x for x in radii] if radii else radius
    return sweep(points, rr, m, sides=max(8, res * 2), per=8)

def drill(base, length, R, m_dark, m_glow, n=5, rings=12, twist=2.6):
    base = Vector(base)
    bm = bmesh.new(); rs = []
    for k in range(rings + 1):
        t = k / rings
        rad = max(R * (1 - t) ** 0.8, 0.002)
        ring = []
        for i in range(2 * n):
            a = math.pi * i / n + twist * t * 2
            rr = rad * (1.0 if i % 2 == 0 else 0.5)
            ring.append(bm.verts.new((base.x + length * t, base.y + rr * math.cos(a), base.z + rr * math.sin(a))))
        rs.append(ring)
    for k in range(rings):
        for i in range(2 * n):
            j = (i + 1) % (2 * n)
            f = bm.faces.new((rs[k][i], rs[k][j], rs[k + 1][j], rs[k + 1][i]))
            f.material_index = 1 if k >= rings * 0.5 else 0
    bm.faces.new(rs[0])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    me = bpy.data.meshes.new('drill'); bm.to_mesh(me); bm.free()
    o = link(bpy.data.objects.new('drill', me))
    me.materials.append(m_dark); me.materials.append(m_glow)
    return o

# ================================================================ ENEMIES (face +X)
def inf_mats():
    """Dark violet crystalline infection: glossy body with a violet rim glow, faceted shards with lit tips."""
    body = skin('inf', '#4e2e7c', lo='#2c1654', hi='#7c56b8', deep='#120828', sss=0.25, sss_scale=0.05, coat=1.0,
                coat_rough=0.06, rough=0.32, rim=0.75, rim_col='#b48cff', rim_pow=2.4, bump=0.22, bump_scale=6,
                cells=0.45, cells_scale=7, mottle=0.2, cavity=0.6, sheen=0.2, sheen_col='#c8a8ff')
    shard = skin('shard', '#5a3690', lo='#2e1858', hi='#a07ce0', deep='#160a30', sss=0.1, coat=1.0, coat_rough=0.04,
                 rough=0.2, rim=1.0, rim_col='#caa8ff', rim_pow=1.6, bump=0.0, cavity=0.3, grad='local')
    tip = glow_mat('inftip', '#a878ff', 1.5, core='#c8a4ff')
    eye = glow_mat('eye', '#ff9ee6', 2.6, core='#ffe8fa')
    return body, shard, tip, eye

def shard(base, tip_pt, r, m_body, m_tip, sides=6, split=0.62):
    return crystal(base, tip_pt, r, m_body, m_tip, sides=sides, split=split, bulge=1.15)

def m_spore_mite():
    body, shd, tip, eye = inf_mats()
    b = metaball([((-0.2, 0, 0.32), 0.6, (1.15, 1.0, 0.72)), ((0.52, 0, 0.28), 0.34, (1.0, 1.05, 0.8)),
                  ((0.22, 0, 0.3), 0.3, (1.0, 0.9, 0.7))], body, res=0.02)
    S = Surf([b])
    # back crystals: a little crest swept backwards
    for (x, y, h, r) in ((0.0, 0.0, 0.55, 0.13), (-0.38, 0.2, 0.42, 0.1), (-0.38, -0.2, 0.42, 0.1),
                         (-0.66, 0.0, 0.38, 0.1), (-0.1, 0.32, 0.3, 0.08), (-0.1, -0.32, 0.3, 0.08)):
        z = S.z(x, y, 0.5)
        d = Vector((-1.0, y * 1.8, 0.5)).normalized()
        shard(Vector((x, y, z - 0.06)), Vector((x, y, z - 0.06)) + d * (h + 0.08), r, shd, tip)
    # six stubby legs with crystal claws
    for (a, ln) in ((40, 0.55), (90, 0.55), (140, 0.5)):
        for sgn in (-1, 1):
            ar = math.radians(a)
            st = Vector((0.1 + 0.3 * math.cos(ar), sgn * 0.36 * math.sin(ar), 0.25))
            dd = Vector((math.cos(ar) * 0.55, sgn * math.sin(ar), 0)).normalized()
            knee = st + dd * ln * 0.55 + Vector((0, 0, 0.18))
            foot = st + dd * ln + Vector((0, 0, -0.12))
            sweep([st, knee, foot], [0.075, 0.06, 0.045], body, sides=12, per=6)
            shard(foot - dd * 0.02, foot + dd * 0.16 + Vector((0, 0, -0.05)), 0.045, shd, tip, sides=5)
    # mandibles + eyes
    for sgn in (-1, 1):
        shard(Vector((0.78, sgn * 0.12, 0.25)), Vector((1.08, sgn * 0.04, 0.22)), 0.06, shd, tip, sides=5)
        sphere((0.74, sgn * 0.14, 0.42), 0.065, eye, seg=20)
    return 0.88

def m_driller():
    body, shd, tip, eye = inf_mats()
    plate = skin('plate', '#6a44a0', lo='#3a2068', hi='#a888e0', deep='#1a0c36', sss=0.2, coat=1.0, coat_rough=0.05,
                 rim=0.7, rim_col='#c0a0ff', bump=0.1, grad='local', cavity=0.4)
    segs = [(0.15, 0.5, 0.42), (-0.42, 0.46, 0.4), (-0.92, 0.4, 0.35), (-1.35, 0.32, 0.3), (-1.68, 0.22, 0.24)]
    b = metaball([((x, 0, h), r, (0.8, 1.0, 0.8)) for x, r, h in segs], body, res=0.02, stiff=2.6)
    S = Surf([b])
    for i, (x, r, h) in enumerate(segs):
        z = S.z(x, 0, h + r)
        # armour plate: a flattened shell across each segment + a back shard
        sphere((x - 0.04, 0, z - r * 0.32), r * 0.82, plate, scale=(0.55, 1.05, 0.45), seg=32)
        shard(Vector((x - 0.05, 0, z - 0.04)), Vector((x - 0.34, 0, z + 0.12 + 0.05 * (i == 0))), 0.07, shd, tip, sides=5)
        for sgn in (-1, 1):
            shard(Vector((x, sgn * r * 0.75, h)), Vector((x - 0.1, sgn * (r + 0.26), h - 0.1)), 0.06, shd, tip, sides=5)
    # spiral drill head pointing +X
    drill((0.55, 0, 0.42), 0.85, 0.4, shd, tip, n=5, twist=2.4)
    sphere((0.5, 0.18, 0.62), 0.05, eye, seg=16); sphere((0.5, -0.18, 0.62), 0.05, eye, seg=16)
    return 0.9

def m_phage():
    body, shd, tip, eye = inf_mats()
    core = glow_mat('phcore', '#b890ff', 2.2, core='#f0e4ff')
    head = skin('phhead', '#44267a', lo='#24104a', hi='#7656b8', deep='#120626', sss=0.15, coat=1.0, coat_rough=0.03,
                rough=0.15, rim=0.3, rim_col='#b890ff', rim_pow=2.2, bump=0.0, cavity=0.2, grad='local')
    # faceted icosahedral head (flat shaded) with a glowing core
    h = ico((-0.55, 0, 0.75), 0.72, head, scale=(1.0, 1.0, 1.0), sub=1)
    sphere((-0.55, 0, 1.0), 0.36, core, scale=(1, 1, 0.55), seg=32)
    for v in h.data.vertices:
        w = h.matrix_world @ v.co
        if 0.45 < w.z < 1.2:
            d = (w - Vector((-0.55, 0, 0.75))).normalized()
            shard(w - d * 0.04, w + d * 0.24, 0.06, shd, tip, sides=5)
    # collar, ribbed tail
    sweep([(-0.05, 0, 0.55), (0.3, 0, 0.5), (0.72, 0, 0.45)], 0.12, body, sides=16, ribs=(0.11, 0.18))
    torus((0.02, 0, 0.55), 0.16, 0.07, body, normal=(1, 0, 0))
    torus((0.8, 0, 0.45), 0.2, 0.07, body, normal=(1, 0, 0))
    # six jointed legs splayed forward (+X), crystal feet
    for sgn in (-1, 1):
        for (a, l1) in ((25, 0.5), (65, 0.55), (110, 0.48)):
            ar = math.radians(a)
            dv = Vector((math.cos(ar), sgn * math.sin(ar), 0))
            st = Vector((0.82, sgn * 0.08, 0.45))
            knee = st + dv * l1 + Vector((0, 0, 0.3))
            foot = knee + dv * 0.3 + Vector((0.12, 0, -0.62))
            sweep([st, knee], [0.05, 0.04], body, sides=10, per=2, smooth_path=False)
            sweep([knee, foot], [0.04, 0.03], body, sides=10, per=2, smooth_path=False)
            sphere(knee, 0.055, body, seg=16)
            shard(foot, foot + dv * 0.1 + Vector((0.05, 0, -0.05)), 0.04, shd, tip, sides=5)
    shard(Vector((0.85, 0, 0.45)), Vector((1.25, 0, 0.4)), 0.07, shd, tip)
    return 0.9

def m_spore_mother():
    body, shd, tip, eye = inf_mats()
    pod = skin('pod', '#8a5ad0', lo='#4a2a8a', hi='#d6b8ff', deep='#26104a', sss=0.6, sss_scale=0.15, coat=1.0,
               coat_rough=0.04, rim=0.9, rim_col='#e0c8ff', bump=0.0, grad='local', cavity=0.2,
               glow=((-0.2, 0.0), 1.2, '#b48cff', 0.25))
    spore = glow_mat('spore', '#c49cff', 2.0, core='#efe2ff')
    b = metaball([((-0.25, 0, 0.7), 1.0, (1.08, 1.0, 0.75)), ((0.9, 0, 0.55), 0.46, (1.0, 1.0, 0.8)),
                  ((0.45, 0, 0.6), 0.5, (1.0, 0.95, 0.75))], body, res=0.025)
    S = Surf([b])
    rng = random.Random(11)
    # translucent spore pods clustered on her back, each with a glowing spore inside
    pts = poisson_disc(rng, 14, 0.72, 0.34, center=(-0.3, 0.0))
    for i, (x, y) in enumerate(pts):
        r = rng.uniform(0.17, 0.22)
        z = S.z(x, y, 1.2)
        sphere((x, y, z - r * 0.35), r, pod, scale=(1, 1, 0.85), seg=32)
        sphere((x, y, z - r * 0.35 + r * 0.45), r * 0.45, spore, scale=(1, 1, 0.6), seg=16)
    # perimeter crystal ring
    n = 16
    for i in range(n):
        a = i * 2 * math.pi / n + 0.1
        if abs(math.atan2(math.sin(a), math.cos(a))) < 0.55:
            continue
        er_ = edge_r(S, a, -0.25, 0)
        base = Vector((-0.25 + math.cos(a) * (er_ - 0.18), math.sin(a) * (er_ - 0.18), 0.55))
        tp = base + Vector((math.cos(a), math.sin(a), 0.2)).normalized() * rng.uniform(0.45, 0.65)
        shard(base, tp, 0.12, shd, tip)
    # mandibles + eyes
    for sgn in (-1, 1):
        shard(Vector((1.2, sgn * 0.2, 0.5)), Vector((1.75, sgn * 0.28, 0.42)), 0.1, shd, tip)
        sphere((1.12, sgn * 0.22, 0.85), 0.09, eye, seg=20)
    for sgn in (-1, 1):
        for (a, ln) in ((60, 0.55), (100, 0.6), (140, 0.55)):
            ar = math.radians(a)
            st = Vector((-0.1 + 0.6 * math.cos(ar), sgn * 0.8 * math.sin(ar), 0.4))
            dd = Vector((math.cos(ar) * 0.4, sgn * math.sin(ar), 0)).normalized()
            foot = st + dd * ln + Vector((0, 0, -0.3))
            sweep([st, st + dd * ln * 0.5 + Vector((0, 0, 0.12)), foot], [0.1, 0.08, 0.06], body, sides=12, per=6)
            shard(foot, foot + dd * 0.2, 0.06, shd, tip, sides=5)
    return 0.9

def m_spore_sac():
    body, shd, tip, eye = inf_mats()
    root = skin('root', '#5a3688', lo='#2e1858', hi='#9070c8', deep='#160a30', sss=0.3, coat=0.9, rim=0.6,
                rim_col='#b48cff', bump=0.0, grad='local', cavity=0.3)
    pore = glow_mat('pore', '#b88cff', 2.0, core='#e8d8ff')
    rng = random.Random(7)
    # creeping roots
    for k in range(11):
        a = k * 2 * math.pi / 11 + rng.uniform(-0.12, 0.12)
        d = Vector((math.cos(a), math.sin(a), 0)); p = Vector((-d.y, d.x, 0))
        w = rng.uniform(-0.2, 0.2); L = rng.uniform(1.05, 1.2)
        pts = [d * 0.5 + Vector((0, 0, 0.15)), d * 0.8 + p * w + Vector((0, 0, 0.09)),
               d * (L * 0.88) - p * w * 0.6 + Vector((0, 0, 0.05)), d * L + Vector((0, 0, 0.03))]
        sweep(pts, lambda t: 0.11 * (1 - t) ** 0.8 + 0.018, root, sides=12, per=8)
        sphere(pts[-1], 0.04, tip, seg=12)
        if k % 2 == 0:
            bb = pts[2]; dd = (d * 0.7 + p * (0.7 if k % 4 == 0 else -0.7)).normalized()
            sweep([bb, bb + dd * 0.17, bb + dd * 0.32], lambda t: 0.05 * (1 - t) + 0.012, root, sides=10, per=6)
    b = metaball([((0, 0, 0.45), 0.72, (1, 1, 0.85)), ((0.1, 0.12, 0.85), 0.35, (1, 1, 0.8))], body, res=0.02)
    S = Surf([b])
    for i in range(9):
        a = i * 2 * math.pi / 9 + 0.3
        er_ = edge_r(S, a)
        base = Vector((math.cos(a) * (er_ - 0.14), math.sin(a) * (er_ - 0.14), 0.5))
        shard(base, base + Vector((0.38 * math.cos(a), 0.38 * math.sin(a), 0.25)), 0.1, shd, tip)
    for i, (x, y, r) in enumerate(((0.05, 0.08, 0.16), (0.33, -0.12, 0.1), (-0.26, 0.26, 0.11), (-0.12, -0.32, 0.1),
                                   (0.3, 0.3, 0.09), (-0.36, -0.06, 0.09))):
        z = S.z(x, y, 1.0)
        torus((x, y, z - 0.02), r, r * 0.4, root)
        sphere((x, y, z - 0.03), r * 0.85, pore, scale=(1, 1, 0.4), seg=24)
    return 0.88


def m_tumor():
    """A tumour: a glossy cauliflower mass of swollen mauve nodules, rooted into the tissue by creeping
    tendrils, a few infection shards breaking through and hot pink pores glowing between the lobes."""
    body, shd, tip, eye = inf_mats()
    mass = skin('tumor', '#c86a9a', lo='#8a3a78', hi='#f0b0cc', deep='#3a0e3a', sss=0.55, sss_scale=0.1, coat=0.95,
                coat_rough=0.06, rim=0.45, rim_col='#ffc8e0', bump=0.12, bump_scale=10, cells=0.35, cells_scale=9,
                mottle=0.2, cavity=1.0, ao_dist=0.25, glow=((0.0, 0.0), 0.6, '#ff4aa0', 0.35))
    root = skin('troot', '#7a3a78', lo='#4a1a50', hi='#b070b0', deep='#1e0828', sss=0.3, coat=0.9, rim=0.5,
                rim_col='#e0a0e0', bump=0.0, grad='local', cavity=0.3)
    pore = glow_mat('tpore', '#ff5aa8', 2.0, core='#ffd0e8')
    rng = random.Random(17)
    for k in range(9):                                  # creeping roots
        a = k * 2 * math.pi / 9 + rng.uniform(-0.15, 0.15)
        d = Vector((math.cos(a), math.sin(a), 0)); p = Vector((-d.y, d.x, 0))
        wv = rng.uniform(-0.18, 0.18); L = rng.uniform(1.0, 1.15)
        pts = [d * 0.45 + Vector((0, 0, 0.12)), d * 0.75 + p * wv + Vector((0, 0, 0.07)),
               d * (L * 0.9) - p * wv * 0.6 + Vector((0, 0, 0.04)), d * L + Vector((0, 0, 0.02))]
        sweep(pts, lambda t: 0.1 * (1 - t) ** 0.8 + 0.016, root, sides=12, per=8)
        sphere(pts[-1], 0.035, pore, seg=12)
    # the mass: a central dome crowded with swollen nodules of different sizes
    elems = [((0, 0, 0.25), 0.66, (1, 1, 0.75))]
    nod = []
    for k in range(7):
        a = k * 2 * math.pi / 7 + 0.3
        nod.append((math.cos(a) * 0.46, math.sin(a) * 0.46, rng.uniform(0.2, 0.25)))
    for k in range(4):
        a = k * math.pi / 2 + 0.8
        nod.append((math.cos(a) * 0.18, math.sin(a) * 0.18, rng.uniform(0.2, 0.24)))
    for x, y, r in nod:
        elems.append(((x, y, 0.25 + dome_z(x, y, 0.66, 0.75) - r * 0.4), r, (1, 1, 0.85)))
    b = metaball(elems, mass, res=0.016)
    relax(b, 2, 0.5)
    S = Surf([b])
    for k in range(5):                                  # infection shards breaking out between the lobes
        a = k * 2 * math.pi / 5 + 0.62
        x, y = math.cos(a) * 0.32, math.sin(a) * 0.32
        z = S.z(x, y, 0.6)
        dd = Vector((math.cos(a) * 0.5, math.sin(a) * 0.5, 1.0)).normalized()
        shard(Vector((x, y, z - 0.05)), Vector((x, y, z - 0.05)) + dd * 0.3, 0.07, shd, tip)
    for k in range(6):                                  # hot pores in the creases
        a = k * 2 * math.pi / 6 + 0.05
        x, y = math.cos(a) * 0.62, math.sin(a) * 0.62
        on(S, x, y, 0.05, pore, sink=0.5, seg=16)
    return 0.88


MODELS = {
    'heart': ('organs', m_heart), 'pump': ('organs', m_pump), 'lung': ('organs', m_lung), 'gut': ('organs', m_gut),
    'liver': ('organs', m_liver), 'membrane': ('organs', m_membrane), 'mast_cell': ('organs', m_mast_cell),
    'antibody_gland': ('organs', m_antibody_gland), 'lymph_node': ('organs', m_lymph_node),
    'nerve_node': ('organs', m_nerve_node), 'stem_cell': ('organs', m_stem_cell),
    'macrophage': ('organs', m_macrophage), 'complement': ('organs', m_complement),
    'spleen': ('organs', m_spleen), 'nk_cell': ('organs', m_nk_cell),
    'spore_mite': ('enemies', m_spore_mite), 'driller': ('enemies', m_driller), 'phage': ('enemies', m_phage),
    'spore_mother': ('enemies', m_spore_mother), 'spore_sac': ('enemies', m_spore_sac),
    'tumor': ('enemies', m_tumor),
}

def main():
    global SAMPLES, USE_EEVEE
    argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
    size = 512; out = None; names = []
    i = 0
    while i < len(argv):
        if argv[i] == '--size': size = int(argv[i + 1]); i += 2
        elif argv[i] == '--out': out = argv[i + 1]; i += 2
        elif argv[i] == '--samples': SAMPLES = int(argv[i + 1]); i += 2
        elif argv[i] == '--eevee': USE_EEVEE = True; i += 1
        else: names.append(argv[i]); i += 1
    if not names or 'all' in names: names = list(MODELS)
    try: here = os.path.dirname(os.path.abspath(__file__))
    except NameError: here = os.path.join(os.getcwd(), 'tools', 'blender')
    root = out or os.path.normpath(os.path.join(here, '..', '..', 'assets', 'sprites'))
    import time
    import traceback
    for n in names:
        try:
            _render_one(n, size, root, time)
        except Exception:
            traceback.print_exc()
            print('FAILED', n)

def _render_one(n, size, root, time):
    t0 = time.time()
    sub, fn = MODELS[n]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    ZMAPS.clear()
    res = fn()
    t1 = time.time()
    fill, center = (res if isinstance(res, tuple) else (res, None))
    setup_render(fill, size, enemy=(sub == 'enemies'), center=center)
    d = os.path.join(root, sub); os.makedirs(d, exist_ok=True)
    render(os.path.join(d, n + '.png'))
    print('rendered', n, 'model %.1fs total %.1fs' % (t1 - t0, time.time() - t0))

import builtins
if not getattr(builtins, 'PW_IMPORT', False):
    main()
