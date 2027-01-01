"""HEMOWORKS atelier. Build a self-contained, editable Blender study for each specimen."""
from math import radians
import bpy
import bmesh
import numpy as np
from mathutils import Vector
import make_sprites as base
import forms
import pigment
import motion

STUDIO = "05  •  Studio"
LABELS = {
    "heart": "Myocardium", "alv": "Air fields", "bron": "Bronchi",
    "ltip": "Alveolar duct", "inf": "Violet chitin", "shard": "Spine",
    "plate": "Armoured tergite", "eye": "Eye", "root": "Rhizoid"
}
VIEWS = ("sprite", "portrait", "side", "reverse")


def organize(o, group):
    c = bpy.data.collections.get(group)
    if c is None:
        c = bpy.data.collections.new(group)
        bpy.context.scene.collection.children.link(c)
    if c not in o.users_collection:
        c.objects.link(o)
    for old in list(o.users_collection):
        if old != c:
            old.objects.unlink(o)


def panel(name, pos, watts, hue, size, height=None, target=(0, 0, 0)):
    light = bpy.data.lights.new(name, "AREA")
    light.energy = watts
    light.color = pigment.linear(hue)
    light.shape = "DISK" if height is None else "RECTANGLE"
    light.size = size
    if height is not None:
        light.size_y = height
    o = base.link(bpy.data.objects.new(name, light))
    o.location = pos
    o.rotation_euler = (Vector(target)-Vector(pos)).to_track_quat("-Z","Y").to_euler()
    organize(o, STUDIO)


def prepare(name, origin, scale):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.render.fps = 24
    sc.render.resolution_x = sc.render.resolution_y = 768
    sc.render.resolution_percentage = 100
    sc.render.film_transparent = True
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_mode = "RGBA"
    sc.render.image_settings.color_depth = "8"
    sc.render.filepath = "//render/"+name+"-"
    sc.render.use_file_extension = True
    cy = sc.cycles
    cy.samples = 72
    cy.use_adaptive_sampling = True
    cy.adaptive_threshold = .012
    cy.max_bounces = 5
    cy.diffuse_bounces = 2
    cy.glossy_bounces = 3
    cy.sample_clamp_indirect = 4
    cy.filter_width = 1.28
    import _cycles
    cy.use_denoising = bool(getattr(_cycles,"with_openimagedenoise",False))
    if cy.use_denoising:
        cy.denoiser = "OPENIMAGEDENOISE"
    cy.use_auto_tile = False
    sc.view_settings.view_transform = "AgX"
    sc.view_settings.look = "AgX - Punchy"
    sc.view_settings.exposure = .31
    w = bpy.data.worlds.new("Abyss • ambient")
    w.use_nodes = True
    bg = base.node_of(w.node_tree, "BACKGROUND")
    bg.inputs[0].default_value = (.77,.72,1.0,1.0)
    bg.inputs[1].default_value = .18
    sc.world = w
    # Softbox, a warm reflected strip, a thin cyan edge and the cool return.
    for title, offset, power, hue, width, length in [
        ("Pearl • softbox",(-2.8, 2.85, 3.7),338,"fff1e0",2.62,.92),
        ("Dawn • strip",(-3.4, 1.08, .74),65,"ffad9b",.48,2.1),
        ("Current • rim",(2.22, 2.71, .35),243,"81eaff",.75,2.64),
        ("Ripple • fill",(2.8, -2.74, 2.76),114,"efc3ff",1.82,.57),
        ("Echo • bounce",(-1.16,-3.15,-1.89),216,"ff7a91",2.5,None),
        ("Lagoon • return",(1.58,.22,-3.12),82,"81acff",2.1,None),
    ]:
        panel(title, origin+Vector(offset)*scale, power*scale*scale, hue,
              width*scale, length*scale if length else None, origin)


def cameras(name, coords, origin, fill):
    # Fit the projected geometry rather than a world-space bounding box.
    sc = bpy.context.scene
    enemy = name.startswith("mite_") or (name in base.MODELS and base.MODELS[name][0] == "enemies")
    directions = {
        "sprite": (0,0,1),
        "portrait": (.58 if enemy else .32, -1.0 if enemy else -.82, .91 if enemy else 1.39),
        "side": (0,-1,.16), "reverse": (-.15,-.33,-1)
    }
    for i, (view, direction) in enumerate(directions.items()):
        title = f"{i+1}  /  {view.title()}"
        cd = bpy.data.cameras.new(title)
        cd.type = "ORTHO"
        cd.clip_start, cd.clip_end = .01, 100
        cam = base.link(bpy.data.objects.new(title, cd))
        cam["view"] = view
        rot = (-Vector(direction)).normalized().to_track_quat("-Z","Y")
        if view == "sprite":
            from mathutils import Quaternion
            rot = Quaternion()
        cam.rotation_euler = rot.to_euler()
        projected = (coords-np.asarray(origin)) @ np.asarray(rot.to_matrix())
        low, high = projected.min(axis=0), projected.max(axis=0)
        mid = (low+high)*.5
        aim = origin + rot @ Vector((mid[0],mid[1],0))
        cam.location = aim + Vector(direction).normalized()*9.0
        cd.ortho_scale = float(max((high-low)[:2]))/(min(fill,.866) if i == 0 else .798)
        if name in ("mast_cell","nk_cell"):
            cd.ortho_scale *= 1.058
        cd.passepartout_alpha = .94
        organize(cam, STUDIO)
    select_view(name,"portrait")
    # Open framed, unselected, using pigment in solid view. Rendering is optional.
    for screen in bpy.data.screens:
        for area in screen.areas:
            if area.type != "VIEW_3D":
                continue
            sp = area.spaces.active
            sp.shading.type = "SOLID"
            sp.shading.color_type = "VERTEX"
            sp.shading.light = "STUDIO"
            sp.shading.show_cavity = True
            sp.shading.cavity_type = "BOTH"
            sp.shading.background_type = "VIEWPORT"
            sp.shading.background_color = (.013,.019,.042)
            sp.overlay.show_overlays = False
            sp.region_3d.view_distance = sc.camera.data.ortho_scale*.99
            sp.region_3d.view_rotation = sc.camera.rotation_euler.to_quaternion()
            sp.region_3d.view_location = origin
            sp.region_3d.view_perspective = "ORTHO"


def select_view(name, view):
    sc = bpy.context.scene
    if view == "field":
        # At 32–64 pixels soft studio highlights disappear. Work from the
        # exact same camera with a brighter film response and a broad rim.
        view = "sprite"
        sc.view_settings.look = "None"
        sc.view_settings.view_transform = "Khronos PBR Neutral"
        sc.view_settings.exposure = .08 if name in ("lymph_node", "complement", "mast_cell", "antibody_gland", "stem_cell") else .33
        for mat in bpy.data.materials:
            if not mat.use_nodes or "finish" not in mat:
                continue
            for node in mat.node_tree.nodes:
                if node.label == "Edge":
                    node.inputs[1].default_value = 1.77
                if node.label == "Iridescent rim":
                    col = node.inputs[2].default_value
                    node.inputs[2].default_value = tuple(v*1.27 for v in col[:3])+(1,)
        panel("Crown  /  field",(-.4,1.4,4.2),115,"fff0fa",2.4,.61)
    sc.camera = next(o for o in sc.objects if o.type=="CAMERA" and o.get("view")==view)


def tidy(o):
    """Heal tiny slivers left by the conversion of iso-surfaces. Keep islands editable."""
    me = o.data
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=.00019)
    bmesh.ops.dissolve_degenerate(bm, edges=bm.edges[:], dist=.00005)
    holes = [e for e in bm.edges if e.is_boundary]
    if holes:
        bmesh.ops.holes_fill(bm, edges=holes)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.to_mesh(me)
    bm.free()
    me.update()


def build(name):
    sc = bpy.context.scene
    label = name.replace("_"," ").title()
    sc.name = "HEMOWORKS  •  " + label
    sc["model"] = name
    if name in base.MODELS:
        config = base.MODELS[name][1]()
        fill = config[0] if isinstance(config,tuple) else config
        getattr(forms, name)()
    elif name.startswith("mite_"):
        base.m_spore_mite()
        forms.spore_mite()
        forms.elite(name)
        fill = .88
    else:
        forms.conduit(name)
        fill = .89
    bpy.context.view_layer.update()
    objs = forms.skins()
    for o in objs:
        key = o.data.materials[0].name
        if not o.get("group"):
            group = "01  •  Body" if len(o.data.vertices)>1500 else "02  •  Anatomy"
            forms.named(o, LABELS.get(key,key.replace("_"," ").title()), group)
        organize(o,o["group"])
        tidy(o)
        o["pigment"] = key
        pigment.paint(o,name,key)
    for mat in list(bpy.data.materials):
        if mat.users:
            pigment.shader(mat,mat.name)
    bpy.context.view_layer.update()
    coords = np.concatenate([base._vnp(o)[0] for o in objs])
    origin = Vector((coords.min(axis=0)+coords.max(axis=0))*.5)
    prepare(name, origin, float(max(np.ptp(coords,axis=0)))/2.25)
    cameras(name, coords, origin, fill)
    root, drive = motion.rig(name, objs)
    organize(root,"00  •  Controls")
    if drive:
        organize(drive,"00  •  Controls")
    bpy.context.view_layer.update()
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = max(objs, key=lambda o: len(o.data.vertices))
    bpy.ops.outliner.orphans_purge(do_recursive=True)
    sc.frame_set(1)
