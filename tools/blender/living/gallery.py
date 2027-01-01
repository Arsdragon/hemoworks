"""An editable, self-contained specimen tray. Appended, local collection assets.
The original rigs, face groups, shape keys and actions stay native to Blender.
"""
from math import cos, sin, pi, tau, radians
import time
import bpy
import numpy as np
from mathutils import Euler, Vector
import pigment
import motion
import sculpt

from catalogue import ORDER, LABELS, FAMILIES

FILENAME = "HEMOWORKS.blend"
MAT = {}
BOARD = "00    /    Instrument"
LIGHT = sculpt.STUDIO
RACK = "01    /    Specimens"


def collection(title, parent):
    c = bpy.data.collections.new(title)
    parent.children.link(c)
    return c


def put(c, name, data, pos=(0,0,0)):
    o = bpy.data.objects.new(name, data)
    c.objects.link(o)
    o.location = pos
    return o


def material(label, color, rough=.42, metal=.16, emission=.0):
    m = MAT[label] = bpy.data.materials.new("Tray   /   "+label)
    m.use_nodes = True
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    col = (*pigment.linear(color), 1)
    m.diffuse_color, m.metallic, m.roughness = col, metal, rough
    b.inputs["Base Color"].default_value = col
    b.inputs["Metallic"].default_value = metal
    b.inputs["Roughness"].default_value = rough
    b.inputs["Emission Color"].default_value = col
    b.inputs["Emission Strength"].default_value = emission


def mesh(c, name, vertices, faces, mat, pos, bevel=0):
    me = bpy.data.meshes.new(name)
    me.from_pydata(vertices,[],faces)
    me.materials.append(MAT[mat])
    me.update()
    o = put(c, name, me, pos)
    if bevel:
        edge = o.modifiers.new("Silk radius", "BEVEL")
        edge.width, edge.segments = bevel, 4
        edge.harden_normals = True
        o.modifiers.new("Planar caps","WEIGHTED_NORMAL")
    return o


def slab(c, name, mat, pos, w, h, depth, cut=.14, bevel=.038):
    x,y = w*.5,h*.5
    rim = [(-x+cut,-y),(x-cut,-y),(x,-y+cut),(x,y-cut),
           (x-cut,y),(-x+cut,y),(-x,y-cut),(-x,-y+cut)]
    v = [(x,y,z) for z in (-depth/2,depth/2) for x,y in rim]
    f = [list(range(7,-1,-1)),list(range(8,16))]
    for i in range(8):
        j = (i+1)%8
        f.append([i,j,j+8,i+8])
    return mesh(c,name,v,f,mat,pos,bevel)


def spin(c, name, mat, pos, path, steps=96):
    # Closed radial section around the well axis.
    v = [(r*cos(i*tau/steps),r*sin(i*tau/steps),z) for i in range(steps) for r,z in path]
    n = len(path)
    f = []
    for i in range(steps):
        a,b = i*n,((i+1)%steps)*n
        for k in range(n):
            h = (k+1)%n
            f.append([a+k,b+k,b+h,a+h])
    o = mesh(c,name,v,f,mat,pos)
    for poly in o.data.polygons:
        poly.use_smooth = True
    return o


def line(c, name, mat, points, radius):
    cu = bpy.data.curves.new(name,"CURVE")
    cu.dimensions = "3D"
    cu.resolution_u = 1
    cu.bevel_depth = radius
    cu.bevel_resolution = 2
    cu.use_fill_caps = True
    cu.materials.append(MAT[mat])
    for pts in points:
        spine = cu.splines.new("POLY")
        spine.points.add(len(pts)-1)
        for p,co in zip(spine.points,pts):
            p.co = (*co,1)
    return put(c, name, cu)


def text(c, words, size, pos, mat, align="CENTER", spacing=1.0, depth=.001):
    cu = bpy.data.curves.new(words, "FONT")
    cu.body = words
    cu.size = size
    cu.extrude = depth
    cu.space_character = spacing
    cu.align_x = align
    cu.align_y = "CENTER"
    cu.resolution_u = 5
    cu.materials.append(MAT[mat])
    return put(c, words, cu, pos)


def instrument(c):
    material("Abyss","050c1b",.73,.0)
    material("Nickel","324969",.31,.83)
    material("Ink","07152b",.48,.57)
    material("Lacquer","0f2341",.33,.32)
    material("Chamber","112648",.53,.25)
    material("Text","ddefff",.45,.02,.97)
    material("Mist","b2cced",.37,.16,.93)
    for title,hue in zip(FAMILIES,["4af3de","ff6b94","b68aff","ffbb5a"]):
        material(title,hue,.29,.26,1.08)
    slab(c,"Velvet","Abyss",(0,0,-.55),46,34,.1)
    slab(c,"Base","Nickel",(0,0,-.25),19.85,13.55,.45,.48,.085)
    slab(c,"Inner lip","Lacquer",(0,0,-.045),19.66,13.37,.13,.43,.045)
    slab(c,"Enamel","Ink",(0,0,.009),19.49,13.2,.087,.38,.032)
    text(c,"HEMOWORKS",.535,(-9.28,5.977,.063),"Text","LEFT",1.17,.003)
    text(c,"LIVING   ATLAS",.25,(-4.54,5.963,.069),"Tissue","LEFT",1.16)
    text(c,"VOL. 01",.25,(9.28,5.998,.067),"Text","RIGHT",1.1)
    line(c,"Divider","Nickel",[[(-9.25,5.43,.063),(9.25,5.43,.063)]],.013)
    # A pulse, machined into the instrument, echoes the heart monitor in play.
    beat = [(-1.48,0),(-.83,0),(-.695,.091),(-.593,0),(-.34,0),(-.28,-.091),
            (-.163,.298),(-.063,-.192),(.04,.023),(.42,.023),(.59,.114),(.77,0),(1.2,0)]
    line(c,"Pulse","Circulation",[[ (x,5.975+y,.08) for x,y in beat ]],.018)
    for x,kind,word in zip([1.51,3.07,4.87,6.54],FAMILIES,["TISSUE","FLOW","INFECTION","ELITE"]):
        line(c,kind+" key",kind,[[(x,5.876,.097),(x,6.075,.097)]],.029)
        text(c,word,.187,(x+.137,5.97,.071),"Mist","LEFT",1.025)
    for side in (-1,1):
        for y in (-6.14,6.13):
            spin(c,"Cap","Nickel",(side*9.504,y,.068),[(.015,0),(.081,0),(.081,.036),(.074,.05),(.015,.05)],24)


def mount(c, ident, accent, x, y):
    pos = (x,y,.054)
    spin(c,"Chamber","Chamber",pos,[(.003,0),(1.112,0),(1.112,.025),(.003,.025)])
    spin(c,"Retainer","Nickel",pos,[(1.075,.008),(1.158,.006),(1.181,.044),(1.178,.072),
                                  (1.157,.101),(1.108,.103),(1.083,.076)])
    arcs, ticks = [], []
    for j in range(4):
        base = j*pi/2
        arc = [(x+1.128*cos(a),y+1.128*sin(a),.16) for a in np.linspace(base+.07,base+1.428,28)]
        arcs.append(arc)
    for i in range(40):
        a = i*tau/40
        ticks.append([(x+r*cos(a),y+r*sin(a),.112) for r in (1.017 if i%5==0 else 1.046,1.075)])
    line(c,"Sectors",accent,arcs,.009)
    line(c,"Scale","Mist",ticks,.005)
    text(c,f"{ident+1:02d}",.184,(x-.915,y-.978,.109),accent)
    text(c,LABELS[ident],.223,(x,y-1.304,.073),"Text","CENTER",1.034)


def asset(root, parent, index, name, x, y, accent):
    fromfile = root / (name+".blend")
    with bpy.data.libraries.load(str(fromfile),link=False) as (src,dst):
        dst.collections = [n for n in src.collections if n != sculpt.STUDIO]
    folder = collection(f"{index+1:02d}   /   {LABELS[index]}", parent)
    for part in sorted(dst.collections, key=lambda a:a.name):
        folder.children.link(part)
    ctrl = next(o for o in folder.all_objects if o.type=="EMPTY" and o.parent is None)
    # Centre using real surface points. The empty root preserves editable
    # local motion, including the independent drill drive and its pivot.
    ctrl.rotation_euler = Euler((-.175 if index<18 else -.334, .014, -.166 if index<18 else -.208))
    q = np.array(ctrl.rotation_euler.to_matrix())
    cloud = []
    for ob in folder.all_objects:
        if ob.type != "MESH":
            continue
        coords = np.empty(3*len(ob.data.vertices),dtype="f")
        ob.data.vertices.foreach_get("co",coords)
        cloud.append(coords.reshape(-1,3))
    pts = np.concatenate(cloud) @ q.T
    pivot = (pts.min(axis=0)+pts.max(axis=0))*.5
    scale = .94 / np.linalg.norm((pts - pivot)[:,:2],axis=1).max()
    shift = np.array((x,y,.189))-scale*np.array((pivot[0],pivot[1],pts[:,2].min()))
    shift[1] -= .144*scale*(pivot[2]-pts[:,2].min())
    ctrl.scale = (scale,)*3
    ctrl.location = shift
    ctrl["model"] = name
    ctrl["period"] = motion.CYCLES[name][0]
    folder.instance_offset = (x,y,.189)
    folder["specimen"] = name
    folder.asset_mark()
    data = folder.asset_data
    data.author = "HEMOWORKS"
    data.description = "%s. %d frames at 24 fps. %s and %s." % (LABELS[index],*motion.CYCLES[name])
    for tag in ("HEMOWORKS",accent,"Animated"):
        data.tags.new(tag)
    folder.color_tag = ("COLOR_05","COLOR_01","COLOR_06","COLOR_03")[FAMILIES.index(accent)]
    preview = next((p for p in (root/"portrait-896-1"/(name+".png"),root/"sprite-512-1"/(name+".png")) if p.exists()),None)
    if preview:
        with bpy.context.temp_override(id=folder):
            bpy.ops.ed.lib_id_load_custom_preview(filepath=str(preview))


def lights():
    sc = bpy.context.scene
    sculpt.prepare("Atlas",Vector((0,0,.7)),5.)
    for o in list(sc.objects):
        if o.type == "LIGHT":
            bpy.data.objects.remove(o,do_unlink=True)
    for title, pos, watts, hue, width, length in [
        ("Pearl",(-8,6,9),1950,"ffebd4",9,3.8),
        ("Dawn",(-11,-1,3.3),640,"ff9fb2",2.,8),
        ("Current",(2,8,4.7),1500,"7beaff",16.5,1.09),
        ("Milk",(9,2,9.3),1760,"ffedfe",7.5,3.8),
        ("Lagoon",(12,-4,4.9),550,"94aaff",2.5,6.6),
        ("Softbox",(0,-7.3,9),870,"c5e1ff",14,3),
    ]:
        sculpt.panel(title+"    /    Field",pos,watts,hue,width,length,(0,0,.4))
    rig = bpy.data.collections[LIGHT]
    rig.name = "02    /    Lights and camera"
    camera = bpy.data.cameras.new("Plate 01")
    camera.type = "ORTHO"
    camera.ortho_scale = 20.86
    cam = put(rig,"Atlas  /  Full",camera)
    angle = radians(9)
    cam.rotation_euler.x = angle
    cam.location = (0,-sin(angle)*24,.07+cos(angle)*24)
    camera.passepartout_alpha = 1.
    sc.camera = cam
    # Full wall of 28 specimens. Keep Cycles and the denoiser within the
    # memory budget of a workstation shared by the game and Blender.
    sc.cycles.use_auto_tile = True
    sc.cycles.tile_size = 1024
    sc.render.resolution_x, sc.render.resolution_y = 3000, 2040
    sc.render.film_transparent = False
    sc.frame_start = 1
    sc.frame_end = 240
    sc.sync_mode = "FRAME_DROP"
    sc.view_settings.look = "None"
    sc.view_settings.view_transform = "Khronos PBR Neutral"
    sc.view_settings.exposure = -.53
    next(n for n in sc.world.node_tree.nodes if n.type=="BACKGROUND").inputs[1].default_value = .145
    sc.render.filepath = "//render/Living-"
    for screen in bpy.data.screens:
        for area in screen.areas:
            if area.type != "VIEW_3D":
                continue
            sp = area.spaces.active
            sp.shading.type = "SOLID"
            sp.shading.color_type = "MATERIAL"
            sp.shading.light = "STUDIO"
            sp.shading.show_cavity = True
            sp.shading.cavity_type = "BOTH"
            sp.shading.show_shadows = True
            sp.shading.background_type = "VIEWPORT"
            sp.shading.background_color = (.007,.013,.028)
            sp.overlay.show_overlays = False
            sp.region_3d.view_distance = 15.
            sp.region_3d.view_rotation = cam.rotation_euler.to_quaternion()
            sp.region_3d.view_location = (0,0,0)
            sp.region_3d.view_perspective = "ORTHO"


def assemble(root):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.name = "HEMOWORKS    /    Living Atlas"
    tray = collection(BOARD,sc.collection)
    rack = collection(RACK,sc.collection)
    instrument(tray)
    wells = collection("Specimen wells",tray)
    for i,name in enumerate(ORDER):
        x = (i%7 - 3)*2.69
        y = 4.044 - (i//7)*2.93
        accent = FAMILIES[0 if i<15 else (1 if i<18 else 2 if i<24 else 3)]
        mount(wells,i,accent,x,y)
        asset(root,rack,i,name,x,y,accent)
    lights()
    sc.frame_set(1)
    bpy.context.view_layer.update()
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = None
    bpy.ops.outliner.orphans_purge(do_recursive=True)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(root/FILENAME),compress=True,check_existing=False)


def audit():
    sc = bpy.context.scene
    assets = bpy.data.collections[RACK].children
    records = {}
    for c in assets:
        name = c["specimen"]
        ctrl = next(o for o in c.all_objects if o.type=="EMPTY" and o.parent is None)
        shapes = [o.data.shape_keys for o in c.all_objects if o.type=="MESH" and o.data.shape_keys]
        actions = {a.animation_data.action for a in shapes if a.animation_data}
        assert len(actions) == 1 and c.asset_data is not None, c.name
        assert ctrl["period"] == motion.CYCLES[name][0], name
        assert next(iter(actions)).frame_range[1] == ctrl["period"]+1, name
        entries = [o for o in c.all_objects if o.type=="MESH"]
        assert all(o.data.color_attributes.get("Pigment") for o in entries)
        records[name] = dict(meshes=len(entries),shape_banks=len(shapes),period=ctrl["period"],
                             preview=list(c.preview_ensure().image_size))
    assert set(records) == set(ORDER)
    # Check that every bank still responds to time after the append.
    def sample(f):
        sc.frame_set(f)
        return {c["specimen"]: tuple(b.value for b in next(o.data.shape_keys for o in c.all_objects
            if o.type=="MESH" and o.data.shape_keys).key_blocks[1:]) for c in assets}
    first = sample(1)
    tests = [sample(f) for f in (7,14,24,33,45,63,101)]
    assert all(any(abs(a-b)>.1 for values in tests for a,b in zip(first[name],values[name])) for name in ORDER)
    assert not bpy.data.libraries and all(not o.library for o in sc.objects)
    assert not any(i.filepath for i in bpy.data.images if i.source == "FILE" and not i.packed_file)
    return dict(models=len(records),meshes=sum(i["meshes"] for i in records.values()),
        external_links=len(bpy.data.libraries),actions=len(bpy.data.actions),specimens=records)


def work(root, job):
    path = root/FILENAME
    action = job["action"]
    start = time.monotonic()
    if action == "gallery":
        if set(ORDER)!=set(job["names"]):
            raise ValueError("Gallery needs all 28 living masters.")
        assemble(root)
    bpy.ops.wm.open_mainfile(filepath=str(path),load_ui=False,use_scripts=False)
    result = {"file":FILENAME, "bytes":path.stat().st_size}
    if action=="gallery_render":
        sc = bpy.context.scene
        sc.frame_set(job["frame"])
        w = job["width"]
        sc.render.resolution_x = w
        sc.render.resolution_y = round(w*.68)
        sc.cycles.samples = job["samples"]
        sc.cycles.use_auto_tile = True
        sc.cycles.tile_size = 1024
        image = f"HEMOWORKS-{w}-{job['frame']}.png"
        sc.render.filepath = str(root/image)
        bpy.ops.render.render(write_still=True)
        result["render"] = image
    else:
        result.update(audit())
    result["seconds"] = round(time.monotonic()-start,1)
    return result
