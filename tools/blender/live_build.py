"""Build one sprite model inside the user's OPEN Blender window, so the work can be watched live.

  python tools/blender/bmcp.py code "HW_MODELS=['lung']; exec(open(r'<repo>/tools/blender/live_build.py', encoding='utf-8').read())"
  HW_MODELS=['lung','gut'] lays several models out in a row.

Never resets the user's file: everything goes into a dedicated scene 'HEMOWORKS' (re-created on every call),
which becomes the window's active scene; the 3D view looks straight down (like the game camera) with
EEVEE rendered shading. make_sprites.py is re-imported each time, so edits show up immediately.
"""
import bpy, os, sys, builtins, importlib.util, math

builtins.PW_IMPORT = True
_REPO = globals().get('HW_REPO') or os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(
    globals().get('__file__', '') or '.')), '..', '..'))
_here = os.path.join(_REPO, 'tools', 'blender')
_spec = importlib.util.spec_from_file_location('ms_live', os.path.join(_here, 'make_sprites.py'))
ms = importlib.util.module_from_spec(_spec); _spec.loader.exec_module(ms)

names = list(globals().get('HW_MODELS') or ['heart'])

# fresh scene (and drop the meshes/materials the previous live build left behind)
old = bpy.data.scenes.get('HEMOWORKS')
if old is not None:
    for o in list(old.objects):
        bpy.data.objects.remove(o, do_unlink=True)
    bpy.data.scenes.remove(old)
for coll in (bpy.data.meshes, bpy.data.materials, bpy.data.metaballs, bpy.data.lights, bpy.data.cameras,
             bpy.data.worlds, bpy.data.node_groups):
    for x in list(coll):
        if x.users == 0:
            coll.remove(x)
sc = bpy.data.scenes.new('HEMOWORKS')
win = bpy.context.window_manager.windows[0]
win.scene = sc
vl = sc.view_layers[0]

def _in_scene(fn):
    with bpy.context.temp_override(window=win, scene=sc, view_layer=vl, collection=sc.collection):
        return fn()

ms.ZMAPS.clear()
step = 2.6
x0 = -(len(names) - 1) * step / 2
for k, n in enumerate(names):
    before = set(sc.objects)
    z0 = len(ms.ZMAPS)
    _in_scene(ms.MODELS[n][1])
    new = [o for o in sc.objects if o not in before]
    _in_scene(lambda: ms.fit_zmaps(ms.ZMAPS[z0:], new))
    emp = bpy.data.objects.new(n, None); sc.collection.objects.link(emp)
    emp.location = (x0 + k * step, 0, 0)
    for o in new:
        o.parent = emp

# the sprite lighting rig + a soft pink world
def _lights():
    w = bpy.data.worlds.new('hw_world'); w.use_nodes = True
    bg = ms.node_of(w.node_tree, 'BACKGROUND'); bg.inputs[0].default_value = (1.0, 0.9, 0.95, 1); bg.inputs[1].default_value = 0.3
    sc.world = w
    ms.sun('key', (-1.0, 1.0, 1.35), 3.2, (1.0, 0.97, 0.93), angle=14)
    ms.sun('fill', (0.9, -0.7, 1.1), 0.45, (0.82, 0.82, 1.0), angle=35)
    ms.sun('rim', (1.0, -1.0, 0.32), 1.4, (1.0, 0.86, 0.9), angle=8)
_in_scene(_lights)
try:
    sc.render.engine = 'BLENDER_EEVEE'
except Exception:
    pass
sc.view_settings.view_transform = 'Standard'

# top-down view, rendered shading, framed on the models
for area in win.screen.areas:
    if area.type != 'VIEW_3D':
        continue
    sp = area.spaces.active
    sp.shading.type = 'RENDERED'
    sp.overlay.show_floor = False; sp.overlay.show_axis_x = False; sp.overlay.show_axis_y = False
    sp.overlay.show_extras = False; sp.overlay.show_relationship_lines = False
    r3 = sp.region_3d
    r3.view_perspective = 'ORTHO'
    r3.view_rotation = (1, 0, 0, 0)
    r3.view_location = (0, 0, 0)
    r3.view_distance = max(3.2, len(names) * step * 0.75)
    area.tag_redraw()
print('live build:', names)
