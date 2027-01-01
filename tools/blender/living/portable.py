"""Compact Blender → glTF 2.0 export. Run only on a disposable open copy.
Blender's decimator interpolates point-domain morph offsets alongside the painted
pigment. Combine the results into one primitive per material, a rotating cutter
and a single named clip. No image, shader, compression extension or plugin needed.
"""
from collections import defaultdict
import json
from math import sin, cos, tau, sqrt
from struct import pack

import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

import motion
import pigment
from catalogue import FOCUS


def field(data, key, n=3, dtype="f"):
    buf = np.empty(n*len(data),dtype=dtype)
    data.foreach_get(key,buf)
    return buf.reshape(-1,n)


def simplify(o, factor):
    mesh = o.data
    rest = field(mesh.vertices,"co")
    if mesh.shape_keys:
        for i,k in enumerate(mesh.shape_keys.key_blocks[1:]):
            delta = field(k.data,"co")-rest
            attr = mesh.attributes.new("offset"+str(i),"FLOAT_VECTOR","POINT")
            attr.data.foreach_set("vector",delta.ravel())
        o.shape_key_clear()
        mesh.vertices.foreach_set("co",rest.ravel())
        mesh.update()
    # Protect small details. For the main organ, proportionally reduce the dense isosurface.
    n = len(mesh.loop_triangles)
    fraction = min(1.,factor*(1.9 if n < 800 else 1))
    if n > 64 and not o.get("rotor"):
        mod = o.modifiers.new("Field reduction","DECIMATE")
        mod.ratio = max(44/n,fraction)
        mod.use_collapse_triangulate = True


def normals(p, f, flat):
    d = p[f]
    c = np.cross(d[:,1]-d[:,0],d[:,2]-d[:,0])
    if flat:
        nv = np.repeat(c,3,axis=0)
    else:
        nv = np.zeros_like(p)
        for k in range(3):
            np.add.at(nv,f[:,k],c)
    mag = np.linalg.norm(nv,axis=1)
    nv[mag<1e-12] = (0,0,1)
    return nv/np.linalg.norm(nv,axis=1)[:,None]


def batches(name,objects):
    """Emit the same topology in the neutral, first and second pose of each piece."""
    dg = bpy.context.evaluated_depsgraph_get()
    chunks = defaultdict(list)
    for o in objects:
        me = o.evaluated_get(dg).data
        xyz = field(me.vertices,"co")
        rgb = field(me.color_attributes["Pigment"].data,"color",4)
        offsets = [field(me.attributes[f"offset{i}"].data,"vector") if me.attributes.get(f"offset{i}")
                   else np.zeros_like(xyz) for i in range(2)]
        tris = field(me.loop_triangles,"vertices",3,"i")
        mi = field(me.loop_triangles,"material_index",1,"i").ravel()
        rotor = bool(o.get("rotor"))
        flat = not me.polygons[0].use_smooth
        for slot, material in enumerate(me.materials):
            f = tris[mi==slot]
            if not len(f):
                continue
            if flat:
                indices = f.ravel()
                f = np.arange(len(indices),dtype="i").reshape(-1,3)
            else:
                indices, new = np.unique(f,return_inverse=True)
                f = new.reshape(-1,3)
            p = xyz[indices]
            n = normals(p,f,flat)
            c = rgb[indices].copy()
            if slot:
                c[:,:3] = .42*c[:,:3] + .58*pigment.linear(pigment.DYES[material.name][2])
            delta = [v[indices] for v in offsets]
            dn = [normals(p+d,f,flat)-n for d in delta]
            chunks[rotor,material.name,o.name.startswith(FOCUS[name])].append((p,n,c,*delta,*dn,f))
    for k in sorted(chunks):
        parts = chunks[k]
        data = [np.concatenate(v) for v in list(zip(*parts))[:-1]]
        counts = [len(t[0]) for t in parts]
        faces = np.vstack([v[-1]+offset for v,offset in zip(parts,np.cumsum([0]+counts))])
        yield k,(*data,faces)


def crease_shade(pieces):
    """Very local occlusion in rest space, to keep small crevices readable without screen-space AO."""
    xyz,faces = [],[]
    length = 0
    for p,n,c,da,db,na,nb,f in pieces.values():
        xyz.extend(p.tolist())
        faces.extend((f+length).tolist())
        length += len(p)
    bvh = BVHTree.FromPolygons(xyz,faces,all_triangles=True)
    rays = []
    for i in range(22):
        z = (i+.5)/11-1
        radius = sqrt(1-z*z)
        rays.append(Vector((radius*cos(i*2.39996),radius*sin(i*2.39996),z)))
    for (rotor,key,feature),(p,n,c,*_) in pieces.items():
        if rotor or pigment.DYES[key][-1] in ("light","facet"):
            continue
        occ = []
        for v,no in zip(p,n):
            nor = Vector(no)
            pos = Vector(v)+nor*.002
            shade = 0
            for ray in rays:
                lambert = nor.dot(ray)
                if lambert < .14:
                    continue
                hit = bvh.ray_cast(pos,ray,.196)[3]
                if hit is not None:
                    shade += lambert*(1-hit/.196)
            occ.append(1-min(.58,.14*shade))
        c[:,:3] *= np.array(occ,dtype="f")[:,None]


def y_up(v):
    return np.column_stack((v[:,0],v[:,2],-v[:,1])).astype("<f4")


class GLB:
    def __init__(self,name):
        self.body = bytearray()
        self.doc = dict(asset=dict(version="2.0",generator="HEMOWORKS • Blender MCP"),
                        scene=0,scenes=[dict(name=name,nodes=[0])],nodes=[],meshes=[],materials=[],
                        bufferViews=[],accessors=[],animations=[])
        self.materials = {}

    def add(self,v, *, bounds=False, target=None):
        data = np.ascontiguousarray(v)
        dim = 1 if data.ndim==1 else data.shape[1]
        typ = {1:"SCALAR",3:"VEC3",4:"VEC4"}[dim]
        comp = {"f":5126,"H":5123,"I":5125,"B":5121}[data.dtype.char]
        view = dict(buffer=0,byteOffset=len(self.body),byteLength=data.nbytes)
        if target:
            view["target"]=target
        ac = dict(bufferView=len(self.doc["bufferViews"]),count=len(data),type=typ,componentType=comp)
        if bounds:
            ac.update(min=np.atleast_1d(data.min(axis=0)).tolist(),max=np.atleast_1d(data.max(axis=0)).tolist())
        if comp==5121:
            ac["normalized"] = True
        self.doc["bufferViews"].append(view)
        self.doc["accessors"].append(ac)
        self.body.extend(data.tobytes())
        self.body.extend(bytes(-len(self.body)%4))
        return len(self.doc["accessors"])-1

    def material(self,key,feature):
        label = (key + "_study") if feature else key
        if label not in self.materials:
            mat = bpy.data.materials[key]
            self.materials[label] = len(self.doc["materials"])
            self.doc["materials"].append(dict(name=label,
                pbrMetallicRoughness=dict(metallicFactor=mat.metallic,roughnessFactor=mat.roughness),
                emissiveFactor=np.clip(mat["light"],0.,1.).tolist()))
        return self.materials[label]

    def save(self,path):
        self.doc["buffers"] = [dict(byteLength=len(self.body))]
        header = json.dumps(self.doc,separators=(",",":"),allow_nan=False).encode("utf-8")
        header += b" "*(-len(header)%4)
        with path.open("wb") as stream:
            stream.write(pack("<4sII",b"glTF",2,28+len(header)+len(self.body)))
            stream.write(pack("<I4s",len(header),b"JSON"))
            stream.write(header)
            stream.write(pack("<I4s",len(self.body),b"BIN\0"))
            stream.write(self.body)


def export(name,path,factor=.115):
    """Re-open the master first. This operation never saves the changes into the .blend file."""
    sc = bpy.context.scene
    objs = sorted([o for o in sc.objects if o.type=="MESH"],key=lambda o:o.name)
    frames,key1,key2 = motion.CYCLES[name]
    ts = np.arange(frames+1,dtype="<f4")/float(sc.render.fps)
    sample = next(o.data.shape_keys.animation_data.action for o in objs if o.data.shape_keys)
    curves = [sample.fcurves.find('key_blocks["'+label+'"].value') for label in (key1,key2)]
    weights = np.array([[fc.evaluate(i+1) for fc in curves] for i in range(frames+1)],dtype="<f4")
    for o in objs:
        simplify(o,factor)
    bpy.context.view_layer.update()
    pieces = dict(batches(name,objs))
    if {k[2] for k in pieces} != {False,True}:
        raise ValueError(f"No study layer for {name}")
    crease_shade(pieces)
    xyz = np.vstack([v[0] for v in pieces.values()])
    center = (xyz.min(axis=0)+xyz.max(axis=0))*.5
    scale = 2./np.ptp(xyz,axis=0).max()
    rotor_center = np.asarray(motion.ROTOR,dtype="f")
    glb = GLB(name)
    body = dict(name=name,primitives=[],weights=weights[0].tolist(),
                extras=dict(targetNames=[key1,key2]))
    cutter = dict(name="Auger",primitives=[])
    totals = [0,0]
    for (rotor,key,feature),(p,n,c,da,db,dna,dnb,f) in pieces.items():
        indices = f.ravel().astype("<u2" if len(p)<65536 else "<u4")
        prim = dict(attributes={
            "POSITION":glb.add(y_up((p-(rotor_center if rotor else center))*scale),bounds=True,target=34962),
            "NORMAL":glb.add(y_up(n),target=34962),
            "COLOR_0":glb.add(np.clip(np.round(c*255),0,255).astype("B"),target=34962)},
            material=glb.material(key,feature),indices=glb.add(indices,target=34963))
        if not rotor:
            prim["targets"] = [dict(POSITION=glb.add(y_up(d*scale),bounds=True,target=34962),
                                    NORMAL=glb.add(y_up(dn),target=34962))
                               for d,dn in ((da,dna),(db,dnb))]
        (cutter if rotor else body)["primitives"].append(prim)
        totals[0] += len(p)
        totals[1] += len(f)
    glb.doc["meshes"].append(body)
    glb.doc["nodes"].append(dict(name=name,mesh=0))
    times = glb.add(ts,bounds=True)
    channels = [dict(sampler=0,target=dict(node=0,path="weights"))]
    samplers = [dict(input=times,output=glb.add(weights.ravel()),interpolation="LINEAR")]
    if cutter["primitives"]:
        glb.doc["meshes"].append(cutter)
        glb.doc["nodes"].append(dict(name="Drive",mesh=1,
            translation=y_up(((rotor_center-center)*scale)[None,:])[0].tolist()))
        glb.doc["scenes"][0]["nodes"].append(1)
        quats = np.array([(sin(tau*i/frames),0,0,cos(tau*i/frames)) for i in range(frames+1)],dtype="<f4")
        samplers.append(dict(input=times,output=glb.add(quats),interpolation="LINEAR"))
        channels.append(dict(sampler=1,target=dict(node=1,path="rotation")))
    glb.doc["animations"].append(dict(name="Life",samplers=samplers,channels=channels))
    glb.save(path)
    return dict(glb_bytes=path.stat().st_size,lod_vertices=totals[0],lod_triangles=totals[1],
                primitives=len(pieces),duration=float(ts[-1]))
