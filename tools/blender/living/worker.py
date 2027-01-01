"""Blender worker. Invoked by the local MCP server in background mode."""
import builtins
import json
from pathlib import Path
import sys
import time
import bpy

HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE), str(HERE.parent)]
sys.dont_write_bytecode = True
builtins.PW_IMPORT = True
import make_sprites as base


def stats():
    sc = bpy.context.scene
    objs = [o for o in sc.objects if o.type == "MESH"]
    return dict(meshes=len(objs), faces=sum(len(o.data.polygons) for o in objs),
                vertices=sum(len(o.data.vertices) for o in objs),
                materials=len([m for m in bpy.data.materials if m.users]),
                camera=sc.camera.name if sc.camera else "", frames=[sc.frame_start, sc.frame_end])


def inspect():
    """Summarise the saved geometry, including topology and animated controls."""
    import bmesh
    from mathutils import Vector
    from collections import Counter
    groups = {}
    parts = Counter()
    degenerate = boundary = 0
    sc = bpy.context.scene
    mats = Counter()
    for o in sc.objects:
        if o.type != "MESH":
            continue
        me = o.data
        bm = bmesh.new()
        bm.from_mesh(me)
        degenerate += sum(f.calc_area() < 1e-10 for f in bm.faces)
        boundary += sum(not e.is_manifold for e in bm.edges)
        bm.free()
        key = ",".join(m.name for m in me.materials if m)
        mats[key] += 1
        parts[(o.get("group",""), o.name.split(".")[0], key)] += 1
        if key not in groups:
            groups[key] = {"lo": [1e6] * 3, "hi": [-1e6] * 3, "faces": 0}
        g = groups[key]
        g["faces"] += len(me.polygons)
        for corner in o.bound_box:
            for i, x in enumerate(o.matrix_world @ Vector(corner)):
                g["lo"][i] = min(g["lo"][i], round(x, 4))
                g["hi"][i] = max(g["hi"][i], round(x, 4))
    return dict(by_material=dict(mats), groups=groups, parts=[[*k,n] for k,n in sorted(parts.items())],
                degenerate=degenerate,
                nonmanifold_edges=boundary, actions=len(bpy.data.actions),
                cameras=[o.name for o in sc.objects if o.type == "CAMERA"],
                collections=[c.name for c in sc.collection.children])


def motion_audit():
    import numpy as np
    sc = bpy.context.scene
    objs = [o for o in sc.objects if o.type == "MESH"]
    cameras = [o for o in sc.objects if o.type == "CAMERA"]
    bounds = {c["view"]: 0. for c in cameras}
    first = None
    peak = 0.
    deformation = {}
    for frame in range(1, sc.frame_end+2):
        sc.frame_set(frame)
        dg = bpy.context.evaluated_depsgraph_get()
        points = []
        for obj in objs:
            ev = obj.evaluated_get(dg)
            xyz = np.empty(3*len(ev.data.vertices),dtype="f")
            ev.data.vertices.foreach_get("co",xyz)
            mw = np.array(ev.matrix_world,dtype="f")
            points.append(xyz.reshape(-1,3) @ mw[:3,:3].T + mw[:3,3])
        xyz = np.concatenate(points)
        if not np.isfinite(xyz).all():
            raise ValueError(f"Nonfinite vertex at frame {frame}")
        if first is None:
            first = xyz
        distance = float(np.sqrt(np.sum((xyz-first)**2,axis=1).max()))
        peak = max(distance,peak)
        if frame <= sc.frame_end:
            for c in cameras:
                view = np.array(c.matrix_world.inverted(),dtype="f")
                pct = (xyz @ view[:2,:3].T + view[:2,3]) * (2/c.data.ortho_scale)
                bounds[c["view"]] = max(bounds[c["view"]],float(np.abs(pct).max()))
        for o in objs:
            sk = o.data.shape_keys
            if sk is not None:
                for k in sk.key_blocks[1:]:
                    lo,hi = deformation.get(k.name,(1.,0.))
                    deformation[k.name] = min(lo,k.value),max(hi,k.value)
                break
    return dict(boundary_delta=round(distance,8), travel=round(peak,5),
                morph_ranges={k:[round(v,5) for v in vs] for k,vs in deformation.items()},
                coverage={k:round(p,5) for k,p in bounds.items()},
                ok=bool(peak>.005 and distance<.00005 and max(bounds.values())<.986
                        and len(deformation)==2 and all(b-a>.85 for a,b in deformation.values())))


def exposures(name, root, samples):
    """Sample the actual Blender rig including floating-point subframes."""
    from catalogue import FIELD_PIXELS
    import sculpt
    import tempfile
    import subprocess
    import shutil
    exe = shutil.which("magick")
    if not exe:
        raise RuntimeError("ImageMagick 7 is needed to place frames into sheets.")
    destination = root / "motion"
    destination.mkdir(exist_ok=True)
    file = destination / (name+".png")
    sc = bpy.context.scene
    sculpt.select_view(name, "field")
    size = FIELD_PIXELS[name]
    sc.render.resolution_x = sc.render.resolution_y = size
    sc.render.resolution_percentage = 100
    sc.render.film_transparent = True
    sc.render.use_persistent_data = True
    sc.cycles.use_animated_seed = False
    sc.cycles.samples = samples
    # These three native loops contain two equal beats/strides.
    period = sc.frame_end / (2 if name in {"heart", "pump", "spore_mite"} else 1)
    times = [1+i*period/16 for i in range(16)]
    with tempfile.TemporaryDirectory(prefix="expose-", dir=destination) as tmp:
        frames = []
        for i,t in enumerate(times):
            sc.frame_set(int(t), subframe=t-int(t))
            path = Path(tmp)/f"{i:02}.png"
            sc.render.filepath = str(path)
            bpy.ops.render.render(write_still=True)
            frames.append(path)
        # Pixel placement only. Preserve alpha and sRGB, no resizing.
        sheet = Path(tmp)/"sheet.png"
        subprocess.run([exe, "montage", *map(str,frames), "-tile", "4x4",
                        "-geometry", "+0+0", "-background", "none", "-strip",
                        "PNG32:"+str(sheet)], check=True)
        sheet.replace(file)
    return dict(image=str(file.relative_to(root)), pixels=size, times=times, image_bytes=file.stat().st_size)


def work(p):
    if p["action"] == "info":
        import numpy
        import _cycles
        return dict(version=bpy.app.version_string, numpy=numpy.__version__,
                    engines=[e.identifier for e in bpy.types.RenderSettings.bl_rna.properties["engine"].enum_items]
                            + (["CYCLES"] if bpy.app.build_options.cycles else []),
                    cycles=bpy.app.build_options.cycles,
                    denoise=bool(getattr(_cycles, "with_openimagedenoise", False)),
                    generators=list(base.MODELS))
    original = p.get("original", False)
    root = Path(p["output"]) / ("original" if original else "studio")
    root.mkdir(exist_ok=True)
    records = {}
    if not original:
        import sculpt
    if p["action"].startswith("reel"):
        import reel
        return reel.work(root, p)
    if p["action"].startswith("gallery"):
        import gallery
        return gallery.work(root, p)
    for name in p["names"]:
        start = time.monotonic()
        path = root / (name+".blend")
        if p["action"] == "make":
            bpy.ops.wm.read_factory_settings(use_empty=True)
            base.ZMAPS.clear()
            if original:
                category, build = base.MODELS[name]
                config = build()
                fill, center = config if isinstance(config, tuple) else (config, None)
                base.setup_render(fill, 512, enemy=category == "enemies", center=center)
            else:
                sculpt.build(name)
            bpy.context.preferences.filepaths.save_version = 0
            bpy.ops.wm.save_as_mainfile(filepath=str(path), compress=True, check_existing=False)
        else:
            bpy.ops.wm.open_mainfile(filepath=str(path), load_ui=False, use_scripts=False)
        record = stats()
        if p["action"] == "export":
            import portable
            dest = root / "glb"
            dest.mkdir(exist_ok=True)
            record.update(portable.export(name, dest / (name+".glb"), p["reduction"]))
        if p["action"] == "motion":
            record.update(motion_audit())
        if p["action"] == "inspect":
            record.update(inspect())
        if p["action"] == "motion_sheet":
            record.update(exposures(name, root, p["samples"]))
        if p["action"] == "render":
            sc = bpy.context.scene
            if not original:
                sculpt.select_view(name, p["view"])
            sc.frame_set(p["frame"])
            sc.render.resolution_x = sc.render.resolution_y = p["size"]
            sc.render.resolution_percentage = 100
            sc.render.film_transparent = True
            sc.cycles.samples = p["samples"]
            dest = root / (p["view"] + "-" + str(p["size"]) + "-" + str(p["frame"]))
            dest.mkdir(exist_ok=True)
            target = dest / (name + ".png")
            sc.render.filepath = str(target)
            bpy.ops.render.render(write_still=True)
            record["image"] = str(target.relative_to(root))
        record.update(seconds=round(time.monotonic() - start, 2), bytes=path.stat().st_size)
        records[name] = record
    return records


params, result = sys.argv[sys.argv.index("--") + 1:]
Path(result).write_text(json.dumps(work(json.loads(params))), encoding="utf-8")
