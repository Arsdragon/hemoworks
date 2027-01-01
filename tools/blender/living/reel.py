"""Animated microscope stage. Everything in the saved file is native Blender data."""
from math import cos, sin, tau, radians
from pathlib import Path
import time
import bpy
import numpy as np
from mathutils import Vector

import gallery as g
import motion
import pigment
import sculpt
from catalogue import ORDER
from reel_data import SHOTS, KEYS, LENGTH, END, FPS, SCENE, AUDIO


X = .925
LENS = 5.2
BASIN = -.24
FACE = -6.0
BASE = Path(__file__).resolve().parents[3]


def key(o, field, value, f):
    setattr(o,field,value)
    o.keyframe_insert(data_path=field, frame=f)


def fixed(o):
    for track in o.animation_data.action.fcurves:
        for pt in track.keyframe_points:
            pt.interpolation = "CONSTANT"


def show(o, start, stop):
    for path in ("hide_render","hide_viewport"):
        if start > 1:
            key(o,path,True,1)
        key(o,path,False,start)
        if stop < END:
            key(o,path,True,stop+1)
    fixed(o)


def ink(label, hexcode, strength=1.):
    mat = g.MAT[label] = bpy.data.materials.new("Optic   /   "+label)
    mat.diffuse_color = (*pigment.linear(hexcode), 1)
    mat.use_nodes = True
    tree = mat.node_tree
    tree.nodes.clear()
    light = tree.nodes.new("ShaderNodeEmission")
    light.inputs[0].default_value = mat.diffuse_color
    light.inputs[1].default_value = strength
    out = tree.nodes.new("ShaderNodeOutputMaterial")
    out.location.x = 280
    tree.links.new(light.outputs[0], out.inputs[0])


def plate(o, parent):
    # The illuminated markings face the lens, without lighting the scene.
    o.parent = parent
    o.visible_shadow = False
    o.visible_diffuse = False
    o.visible_glossy = False
    o.visible_transmission = False
    o.visible_volume_scatter = False
    return o


def label(c, parent, message, x, y, height, col, spacing=1., width=1.94, align="LEFT"):
    o = g.text(c, message, height, (x,y,FACE),col,align,spacing,0)
    o.data.font = bpy.data.fonts["Onest"]
    if align == "LEFT": o.data.align_x = "LEFT"
    if width:
        bpy.context.view_layer.update()
        if o.dimensions.x > width:
            o.data.size *= width/o.dimensions.x
    return plate(o,parent)


def mark(c, parent, name, mat, path, r=.007):
    return plate(g.line(c,name,mat,[[(x,y,FACE) for x,y in path]],r),parent)


def arc(r, start, end, z, n=96):
    return [(r*cos(a),r*sin(a),z) for a in np.linspace(start,end,n)]


def rotor(c, name, mat, radii, z, angle):
    geom = []
    for group in range(3):
        base = group*tau/3.
        for r,span in radii:
            geom.append(arc(r,base+.029,base+span,0))
    o = g.line(c,name,mat,geom,.006)
    o.location = (X,0,z)
    key(o,"rotation_euler",(0,0,.2),1)
    key(o,"rotation_euler",(0,0,.2+angle),END+1)
    for p in o.animation_data.action.fcurves[-1].keyframe_points:
        p.interpolation = "LINEAR"


def platform(c):
    g.material("Void","041022",.54,.18)
    g.material("Glass","0f2341",.29,.49)
    g.material("Titanium","3f5a72",.31,.91)
    g.material("Enamel","08132b",.45,.38)
    g.material("Petri","19375b",.56,.42)
    ink("Ice","eaf6ff",1.33)
    ink("Mint","83f3ec",1.06)
    ink("Smoke","93b5cc",1.01)
    ink("Low","435d77",.87)
    for name,_,_,hexcode,*_ in SHOTS:
        ink(name,hexcode,1.33)
    g.slab(c,"Velvet","Void",(0,0,BASIN-.16),14,11,.17)
    x,y,z = X,0,BASIN
    # A machined recessed chamber, two different rotating scales and a dark lip.
    g.spin(c,"Bed","Petri",(x,y,z),[(.0001,-.06),(1.225,-.06),(1.223,.012),(.0001,.012)],192)
    g.spin(c,"Lip","Titanium",(x,y,z),[(1.185,-.01),(1.375,-.01),(1.375,.024),
        (1.340,.048),(1.294,.049),(1.279,.044),(1.222,.052),(1.2,.041)],256)
    g.spin(c,"Dark band","Enamel",(x,y,z),[(1.234,.032),(1.316,.033),(1.316,.061),(1.239,.061)],192)
    for r in (1.462,1.62,1.91,2.10,2.169):
        # The outer grooves stop before the type and phase trace on the left.
        upper = 2.45 if r < 1.63 else 2.19
        groove = g.line(c,"Groove","Glass",[arc(r,-upper,upper,.002,156)],.009)
        groove.location = (x,y,z-.067)
    ticks = []
    for i in range(120):
        a = i*tau/120
        ticks.append([(x+r*cos(a),y+r*sin(a),z+.066) for r in (1.248,1.301 if i%5==0 else 1.271)])
    g.line(c,"Dial","Smoke",ticks,.0024)
    rotor(c,"Polariser A","Mint",[(1.212,1.502)],z+.078,-2.61)
    rotor(c,"Polariser B","Smoke",[(1.39,.654),(1.425,.076)],z+.022,1.82)


def optical_bench(cam):
    sc = bpy.context.scene
    sculpt.prepare("Reel", Vector((X,0,.64)),1.)
    for o in list(sc.objects):
        if o.type=="LIGHT":
            bpy.data.objects.remove(o,do_unlink=True)
    for name, xyz, watts, hue, w, h in (
        ("Silk",(-1.35,2.74,4.52),355,"ffead8",2.67,.82),
        ("Amber",(-2.51,.55,1.35),70,"ff9589",.68,2.15),
        ("Ice",(3.15,2.17,1.15),210,"76e9ff",.7,3.54),
        ("Opal",(3.14,-2.92,2.57),184,"dbd7ff",1.61,.62),
        ("Heartlight",(.19,-1.69,.357),28,"fd6f97",.82,.35)):
        sculpt.panel(name,xyz,watts,hue,w,h,(X,0,.64))
    bpy.data.collections[sculpt.STUDIO].name = "03    /    Light banks"
    angle = radians(12.5)
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = LENS
    cam.data.passepartout_alpha = 1.
    cam.rotation_euler = (angle,0,0)
    cam.location = (0,-sin(angle)*10,-.18+cos(angle)*10)
    sc.camera = cam
    sc.render.resolution_x = 1280
    sc.render.resolution_y = 720
    sc.render.resolution_percentage = 100
    sc.render.fps = FPS
    sc.frame_start,sc.frame_end = 1,END
    sc.render.film_transparent = False
    sc.render.filepath = "//render/Atlas-"
    sc.render.use_persistent_data = True
    sc.cycles.use_animated_seed = False
    sc.cycles.max_bounces = 3
    sc.cycles.diffuse_bounces = 1
    sc.cycles.glossy_bounces = 2
    sc.cycles.samples = 32
    sc.view_settings.look = "None"
    sc.view_settings.view_transform = "Khronos PBR Neutral"
    sc.view_settings.exposure = -.44
    sc.sync_mode = "FRAME_DROP"
    for screen in bpy.data.screens:
        for area in screen.areas:
            if area.type == "VIEW_3D":
                sp = area.spaces.active
                sp.shading.type = "SOLID"
                sp.shading.color_type = "MATERIAL"
                sp.shading.show_cavity = True
                sp.overlay.show_overlays = False
                sp.camera = cam
                sp.region_3d.view_perspective = "CAMERA"
                sp.region_3d.view_camera_zoom = 11


def brand(c,cam):
    label(c,cam,"HEMOWORKS",-2.315,1.172,.180,"Ice",1.14)
    mark(c,cam,"Pulse","Mint",[(x,1.17+y) for x,y in [(-.968,0),(-.86,0),(-.81,.044),
        (-.766,-.008),(-.69,-.008),(-.64,.124),(-.579,-.075),(-.531,0),(-.396,0)]],.008)
    label(c,cam,"L I V I N G    A T L A S",-2.307,-1.156,.11,"Smoke",1.065)
    line = [(-2.305,-.974),(-.48,-.974)]
    mark(c,cam,"Divider","Low",line,.0025)
    for i in range(6):
        x = -2.302+i*.306
        mark(c,cam,"Index","Low",[(x,.84),(x+.267,.84)],.009)


def sample(root, c, keyname):
    # All geometry and its native actions are appended, not linked to disk.
    data = bpy.data.collections.new("Source   /   "+keyname)
    with bpy.data.libraries.load(str(root/(keyname+".blend")),link=False) as (source,dest):
        dest.collections = [n for n in source.collections if n != sculpt.STUDIO]
    for part in dest.collections:
        data.children.link(part)
    cloud = []
    for ob in data.all_objects:
        if ob.type != "MESH":
            continue
        coords = np.empty(3*len(ob.data.vertices),dtype="f")
        ob.data.vertices.foreach_get("co",coords)
        cloud.append(coords.reshape(-1,3))
    pts = np.concatenate(cloud)
    center = (pts.min(axis=0)+pts.max(axis=0))*.5
    data.instance_offset = center
    hero = g.put(c,"Rig   /   "+keyname,None)
    hero.empty_display_size = .22
    hero.instance_type = "COLLECTION"
    hero.instance_collection = data
    hero["specimen"] = keyname
    hero["period"] = motion.CYCLES[keyname][0]
    return hero, 1.07/np.linalg.norm(pts-center,axis=1).max()


def chapter(root, board, cam, i, shot):
    name, title, caption, color, azimuth, swing, pitch, roll = shot
    first = i*LENGTH+1
    last = first+LENGTH-1
    sc = bpy.context.scene
    sc.timeline_markers.new(caption,frame=first)
    c = g.collection(f"{i+1:02d}   /   {caption}",board)
    hero,scale = sample(root,c,name)
    hero["first"] = first
    hero["last"] = last
    # An illuminated sector follows the colour of the specimen.
    inlay = g.line(c,"Spectrum",name,[arc(1.335,a+.067,a+1.23,.036,80) for a in (0,tau*.25,tau*.5,tau*.75)],.006)
    inlay.location=(X,0,BASIN+.055)
    for f in range(first,last+1):
        t = (f-first)/(LENGTH-1)
        # Keep the model turning through each cut. A short arc lets the
        # light travel along the real mesh, even in a quiet pose.
        weight = (t-.5)*.8 - .1*cos(t*tau*.5)
        height = .84+.056*sin(t*tau+1.6*i)
        key(hero,"location",(X, -.22-.035*cos(t*tau*.5),height),f)
        key(hero,"rotation_euler",(pitch+.219*sin(t*tau*.5-.69),roll*cos(t*tau*.5),azimuth+swing*weight),f)
        key(hero,"scale",(float(scale)*(.971+.066*sin(t*3.14159)),)*3,f)
    # The upper counter refers directly to each position in the 28-place tray.
    label(c,cam,f"{ORDER.index(name)+1:02d}   /   28",-2.30,.554,.14,name,1.10)
    label(c,cam,title,-2.323,.211,.326,"Ice",.99,1.733)
    label(c,cam,caption,-2.30,-.084,.146,name,1.24,1.91)
    x = -2.302+i*.306
    cursor = mark(c,cam,"Cut",name,[(x,.84),(x+.267,.84)],.011)
    cursor.location.z += .011
    # Plot both shape drives from the source action, sampled at the very
    # same integer frame as the moving model.
    begin,span = -2.3,1.811
    period = motion.CYCLES[name][0]
    keys = [motion.weights(name,((f-1)%period)/period) for f in range(first,last+1)]
    for channel,tone in [(1,"Smoke"),(0,name)]:
        path = [(begin+span*j/(LENGTH-1),-.764+value[channel]*.31) for j,value in enumerate(keys)]
        trace = mark(c,cam,"Phase "+str(channel+1),tone,path,.005 if channel else .009)
        trace.location.z -= .01*channel
    index = mark(c,cam,"Time","Ice",[(0,-.851),(0,-.365)],.0027)
    for f in [first,last]:
        key(index,"location",(begin if f==first else begin+span,0,.014),f)
    for o in c.objects:
        show(o,first,last)
        for curve in o.animation_data.action.fcurves:
            if curve.data_path not in ("hide_render","hide_viewport"):
                for pt in curve.keyframe_points:
                    pt.interpolation = "LINEAR"


def create(root):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.name = "HEMOWORKS    /    Optical bench"
    stage = g.collection("00    /    Projection", sc.collection)
    board = g.collection("01    /    Chapters", sc.collection)
    desk = g.collection("02    /    Instrument", sc.collection)
    platform(desk)
    lens = bpy.data.cameras.new("Laboratory camera")
    cam = g.put(stage,"Camera",lens)
    optical_bench(cam)
    font = bpy.data.fonts.load(str(BASE/"assets/fonts/Onest.ttf"))
    font.name = "Onest"
    font.pack()
    font.filepath = "//assets/fonts/Onest.ttf"
    brand(stage,cam)
    for i,shot in enumerate(SHOTS):
        chapter(root,board,cam,i,shot)
    score = root / AUDIO
    if score.is_file():
        # A packed stereo sound strip plays with the editable 3D timeline.
        seq = sc.sequence_editor_create()
        strips = getattr(seq, "strips", None)
        if strips is None:
            strips = seq.sequences
        audio = strips.new_sound("Living Atlas   /   Sound", str(score), 1, 1)
        sc.render.use_sequencer = False
        bpy.ops.file.pack_all()
        assert audio.sound.packed_file
        audio.sound.filepath = "//"+AUDIO
    sc.frame_set(1)
    bpy.context.view_layer.update()
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = None
    bpy.ops.outliner.orphans_purge(do_recursive=True)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(root/SCENE),compress=True,check_existing=False)


def verify():
    sc = bpy.context.scene
    models = [o for o in sc.objects if "specimen" in o]
    assert set(o["specimen"] for o in models)==set(KEYS)
    assert sc.frame_start==1 and sc.frame_end==END and sc.render.fps==FPS
    assert len(sc.timeline_markers)==len(SHOTS) and sc.camera
    assert not bpy.data.libraries
    assert bpy.data.fonts["Onest"].packed_file
    packed = 0
    seq = sc.sequence_editor
    if seq:
        strips = getattr(seq, "strips", None)
        if strips is None:
            strips = seq.sequences
        sounds = [x for x in strips if x.type == "SOUND"]
        assert len(sounds) == 1
        sound = sounds[0]
        assert sound.frame_final_start == 1 and sound.frame_final_duration == END
        assert sound.sound.packed_file
        packed = sound.sound.packed_file.size
    points = {}
    for i,name in enumerate(KEYS):
        for f in range(1,LENGTH+1):
            sc.frame_set(i*LENGTH+f)
            active = [o for o in models if not o.hide_render and not o.hide_viewport]
            assert len(active)==1 and active[0]["specimen"]==name, (name,f)
            if f in (1,LENGTH//2,LENGTH):
                points.setdefault(name,[]).append(round(active[0].rotation_euler.z,4))
    assert all(abs(values[-1]-values[0]) > .45 for values in points.values())
    return dict(models=len(models),native_frames=END,fps=FPS,angles=points,links=0,audio_bytes=packed)


def work(root, job):
    start = time.monotonic()
    action = job["action"]
    file = root/SCENE
    if action=="reel":
        create(root)
    bpy.ops.wm.open_mainfile(filepath=str(file),load_ui=False,use_scripts=False)
    result = dict(file=SCENE,bytes=file.stat().st_size)
    if action=="reel_render":
        sc = bpy.context.scene
        size = job["width"]
        sc.render.resolution_x = size
        sc.render.resolution_y = size*9//16
        sc.cycles.samples = job["samples"]
        folder = root/"reel"/f"{size}-{job['samples']}"
        folder.mkdir(exist_ok=True,parents=True)
        for f in job["frames"]:
            sc.frame_set(f)
            sc.render.filepath = str(folder/f"{f:04d}.png")
            bpy.ops.render.render(write_still=True)
        result.update(frames=job["frames"],directory=str(folder.relative_to(root)))
    else:
        result.update(verify())
    result["seconds"]=round(time.monotonic()-start,1)
    return result
