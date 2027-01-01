"""Two named blend shapes per specimen driven by a single editable, looping action.
Coordinates are in the same rest space for the source sculpture and the LOD export.
"""
from math import tau, cos, sin
import numpy as np
import bpy
from mathutils import Vector
import make_sprites as base


# Play [1, duration]. The matching boundary pose at [1+duration] is present but not played twice.
CYCLES = {
    "heart": (36, "Atria", "Ventricles"),
    "lung": (84, "Inhale", "Diaphragm"),
    "gut": (60, "Circular muscle", "Longitudinal muscle"),
    "liver": (72, "Drainage", "Bile reservoir"),
    "membrane": (60, "Bilayer", "Exchange"),
    "mast_cell": (54, "Histamine", "Secretion"),
    "antibody_gland": (60, "Expand", "Receptor hinge"),
    "lymph_node": (72, "Afferent", "Efferent"),
    "nerve_node": (36, "Potential", "Conduction"),
    "pump": (36, "Systole", "Open valve"),
    "stem_cell": (84, "Cleavage", "Repair"),
    "macrophage": (66, "Reach", "Engulf"),
    "complement": (48, "Assemble", "Open pore"),
    "spleen": (72, "Filter", "Recycle"),
    "nk_cell": (48, "Prime", "Perforin"),
    "spore_mite": (24, "Step A", "Step B"),
    "driller": (48, "Compress", "Advance"),
    "phage": (36, "Capsid", "Inject"),
    "spore_mother": (60, "Brood", "Stride"),
    "spore_sac": (72, "Swell", "Release"),
    "tumor": (84, "Feed", "Propagate"),
    "vessel": (48, "Lumen", "Carry"),
    "artery": (36, "Pulse", "Carry"),
    "valve": (72, "Close", "Pressurise"),
    "mite_armor": (30, "March A", "March B"),
    "mite_fast": (18, "Stride A", "Stride B"),
    "mite_split": (30, "Divide A", "Divide B"),
    "mite_regen": (30, "Restore A", "Restore B"),
}
ROTOR = Vector((.55,0,.42))


def weights(name, t):
    """The loop parameters are phase in [0,1] and dimensionless morph weights."""
    def pulse(x, w):
        d = (x+.5) % 1-.5
        return (.5+.5*cos(tau*min(.5,abs(d)/w)))
    if name=="valve":
        return pulse(t-.5,.8),.5-.5*cos(tau*t)
    if name in ("heart","pump"):
        # Two complete cardiac cycles in 1.5 s, including a slower relaxation.
        return pulse(2*t-.135,.365), pulse(2*t-.376,.516)
    if name == "lung":
        return .5-.5*cos(tau*t), .5-.5*cos(tau*t-.54)
    if name in ("spore_mite","spore_mother") or name.startswith("mite_"):
        n = 2 if name=="spore_mite" else 1
        return max(0,sin(n*t*tau))**1.25,max(0,-sin(n*t*tau))**1.25
    if name in ("mast_cell","nk_cell","nerve_node","phage","spore_sac"):
        return pulse(t-.329,.618),pulse(t-.579,.47)
    if name in ("macrophage","complement","antibody_gland","membrane","lymph_node"):
        return .5-.5*cos(t*tau),pulse(t-.636,.58)
    return .5-.5*cos(t*tau),.5+.5*sin(t*tau)


def fade(x, a, b):
    t = np.clip((x-a)/(b-a),0,1)
    return t*t*(3-2*t)


def displacement(o, name, co, no, progress=None):
    """A common displacement field keeps neighbouring vessels, cartilage, tips and tissue attached."""
    m = o["pigment"]
    x,y,z = co.T
    r = np.hypot(x,y)
    angle = np.arctan2(y,x)
    axial = np.array([0.,0.,1.])
    a = np.zeros_like(co)
    b = np.zeros_like(co)
    if name == "heart":
        zone = fade(y,-.073,.417)
        a[:,0] = -.083*x*zone
        a[:,1] = -.132*(y-.15)*zone
        a[:,2] = .099*z*zone
        b[:,0] = (-.113*x-.024*y)*(1-zone)
        b[:,1] = (-.084*y+.033*x)*(1-zone)
        b[:,2] = -.096*z*(1-zone)
        if o["group"].startswith("04"):
            a += (co-np.array((0,.225,.338)))*.19
    elif name == "lung":
        lateral = fade(abs(x),.094,.471)
        a[:,0] = .056*x*lateral
        a[:,1] = .044*(y+.17)*lateral
        a[:,2] = .129*z*lateral
        b[:,1] = -.094*(1-fade(y,-.85,.23))
        b[:,2] = .052*z
    elif name == "gut":
        if progress is not None:
            phase = (3 if m=="ileum" else 4)*tau*progress
            a = no*(.025*np.sin(phase))[:,None]
            b = no*(.025*np.cos(phase))[:,None]
        else:
            a = no*.008
            b = no*.006
        a[:,0] += .017*x
        b[:,1] -= .021*y
    elif name == "liver":
        a[:,2] = .047*z + .019*np.sin(4*x-3*y)
        a[:,0] = .025*x
        weight = fade(-y,.42,.8)*fade(x,.01,.23)
        b[:,0] = .124*(x-.345)*weight
        b[:,1] = .105*(y+.54)*weight
        b[:,2] = .077*(z-.15)*weight
    elif name == "membrane":
        # Fix the four seams so a bank of adjacent wall cells stays continuous.
        u = 1-fade(np.maximum(abs(x),abs(y)),.29,.818)
        a[:,2] = .064*u
        a[:,0] = -.063*x*u
        a[:,1] = -.063*y*u
        b = co*(.17*(1-fade(r,.19,.365)))[:,None]
        if m in ("mempore","channel"):
            b = (co-co.mean(axis=0))*.15
    elif name == "mast_cell":
        a = co*np.array((.046,.046,.069))
        if o.get("drift"):
            b = co*.125+axial*.063
        else:
            b = co*(.087*(1-fade(r,.202,.542)))[:,None]
    elif name == "antibody_gland":
        a = co*np.array((.041,.041,.086))
        # Spread the two prongs of each antibody about its own local axis.
        phase = angle*12
        h = fade(r,.796,1.012)
        b[:,0] = y*np.cos(phase*.5)*np.sin(phase)*h*.061
        b[:,1] = -x*np.cos(phase*.5)*np.sin(phase)*h*.061
        b[:,2] = h*.093
    elif name == "lymph_node":
        a = co*(.039*fade(r,.284,.822))[:,None]
        b[:,2] = .059*np.exp(-2.01*r*r)
        b[:,0] = -.029*x
        b[:,1] = -.031*fade(-y,.056,.525)
    elif name == "nerve_node":
        a = co*(.149*(1-fade(r,.239,.66)))[:,None]
        b[:,0] = .067*x*fade(r,.29,1)
        b[:,1] = .067*y*fade(r,.29,1)
        b[:,2] = .053*fade(r,.42,.977)
    elif name == "pump":
        s = 1-fade(r,.23,1.1)
        a[:,0] = -.061*x-.34*y*s
        a[:,1] = -.061*y+.34*x*s
        a[:,2] = .115*z
        if m == "leaf":
            u = co.mean(axis=0)
            b = np.multiply(u,(.414,.414,.034))-(co-u)*.151
        elif m=="core":
            b = (co-co.mean(axis=0))*(.072,.072,.16)
    elif name == "stem_cell":
        a[:,0] = .043*np.tanh(5*x)
        a[:,1] = .043*np.tanh(5*y)
        a[:,2] = -.058*z
        b[:,2] = .091*z + .026*np.sin(3*x)*np.sin(3*y)
        b[:,0] = -.042*y
        b[:,1] = .042*x
    elif name == "macrophage":
        d = np.array((cos(tau*48/360),sin(tau*48/360),0))
        left = np.array((-d[1],d[0],0))
        u = fade(co@d,.284,.783)[:,None]
        a = d*.144*u
        b = -(co@left)[:,None]*left*u*.396
        if o["group"].startswith("04"):
            a = np.zeros_like(co)+.024*d
            b = np.zeros_like(co)-.129*d+axial*.053
        else:
            b[:,2] += .055*z
    elif name == "complement":
        a[:,0] = .051*x+.053*y
        a[:,1] = .051*y-.053*x
        a[:,2] = .043*z
        v = (1-fade(r,.33,.495))*fade(z,.129,.44)
        b[:,0] = .23*x*v
        b[:,1] = .23*y*v
        b[:,2] = .061*v
    elif name == "spleen":
        a[:,0] = -.053*x
        a[:,1] = .044*y+.062*(1-x*x)
        a[:,2] = .057*z
        b[:,2] = .03*np.sin(4*x+2*y)+.028*z
        b[:,1] = .018*y
    elif name == "nk_cell":
        a = co*np.array((.043,-.063,.077))
        b[:,1] = fade(y,.21,1.101)*.126
        b[:,0] = -.083*x*fade(y,.08,.54)
        b[:,2] = .052*z
    elif name in ("spore_mite","spore_mother") or name.startswith("mite_"):
        scale = 1.52 if name=="spore_mother" else 1.0
        # The front and rear feet lift together, opposite the middle foot across the body.
        leg = fade(abs(y)/scale,.36,.78)*(1-fade(z/scale,.22,.555))
        side = np.sign(y)*np.where(abs(x/scale-.08)<.246,-1,1)
        for hand, delta in ((-1,a),(1,b)):
            active = (side==hand)*leg
            delta[:,0] = scale*(.114*active-.049*(leg-active))
            delta[:,2] = .098*active+.022*(1-leg)
            delta[:,1] = hand*.024*(1-leg)
        if name=="spore_mother":
            a[:,2] += .083*fade(z,.68,1.46)
            b[:,2] += .021*fade(z,.68,1.46)
        if o.get("halo"):
            a[:,0] = -.053*y
            a[:,1] = .053*x
            a[:,2] = .065
            b = -a
        if o.get("brood"):
            a += .097*(co-co.mean(axis=0))
            b -= .044*(co-co.mean(axis=0))
    elif name in ("vessel","artery","valve"):
        if name=="valve":
            if o.get("gate"):
                edge = .703*np.sqrt(np.maximum(.001,1-(x/.706)**2))
                start = edge*(.336+.039*np.cos(6*x))
                t = np.clip((abs(y)-start)/(edge-start),0,1)
                a[:,1] = -np.sign(y)*(start-.007)*(1-t)
                a[:,2] = edge*.089*(1-t)
            elif m=="blood":
                a[:,0] -= .047
            b[:,2] = .069*z
            b[:,1] = .021*y
        else:
            influence = 1-fade(abs(x),.788,.991)
            phase = 2.73*x
            a[:,1] = .063*y*influence*np.cos(phase)
            a[:,2] = .066*z*influence*np.cos(phase)
            b[:,1] = .063*y*influence*np.sin(phase)
            b[:,2] = .066*z*influence*np.sin(phase)
            if m=="blood":
                a = np.broadcast_to(np.array((.147,0,.039)),co.shape).copy()
                b = np.broadcast_to(np.array((-.057,.043,0)),co.shape).copy()
    elif name == "driller":
        u = 1-fade(x,-.358,.351)
        a[:,1] = u*.104*np.sin(x*5+.529)
        b[:,1] = u*.104*np.cos(x*5+.529)
        a[:,2] = .067*u
        b[:,0] = -.064*x*u
    elif name == "phage":
        d = co-(-.55,0,.75)
        h = 1-fade(x,.01,.58)
        a = d*(.061*h)[:,None]
        # The shaft telescopes while the tips stay planted.
        b[:,0] = .131*(1-fade(x,-.05,.77))
        b[:,2] = -.082*(1-fade(x,.22,.757))
        v = fade(x,.634,.916)*fade(z,.175,.742)
        a[:,2] += .072*v
        b[:,1] += .158*y*v
        b[:,2] -= .063*v
        if o.get("opening"):
            a += np.asarray(o["opening"])*.026
    elif name in ("spore_sac","tumor"):
        v = fade(z,.01,.78)
        a[:,2] = .093*z*v
        a[:,0] = .056*x*v
        a[:,1] = .056*y*v
        w = fade(r,.514,1.09)
        b[:,0] = -.105*y*w*np.sin(4*angle+2*r)
        b[:,1] = .105*x*w*np.sin(4*angle+2*r)
        b[:,2] = w*(.061+.033*np.cos(5*angle))
        if name == "tumor":
            a[:,2] += .031*v*np.sin(4*angle+5*r)
            b[:,2] += .031*v*np.cos(4*angle+5*r)
    else:
        raise KeyError(name)
    return a,b


def _loop(action):
    for f in action.fcurves:
        for pt in f.keyframe_points:
            pt.interpolation = "LINEAR"
        f.modifiers.new("CYCLES")


def rig(name, objects):
    """Share one action between all key blocks. It plays with script execution disabled."""
    sc = bpy.context.scene
    frames, first, second = CYCLES[name]
    sc.frame_start = 1
    sc.frame_end = frames
    sc.sync_mode = "FRAME_DROP"
    sc["cycle"] = first + "  /  " + second
    root = base.link(bpy.data.objects.new("HEMOWORKS  •  "+name, None))
    root.empty_display_size = .35
    root.empty_display_type = "PLAIN_AXES"
    drive = None
    if name=="driller":
        drive = base.link(bpy.data.objects.new("Drive  •  60 RPM", None))
        drive.empty_display_size = .14
        drive.parent = root
        drive.location = ROTOR
        for frame,value in ((1,0),(frames+1,tau*2)):
            drive.rotation_euler.x = value
            drive.keyframe_insert(data_path="rotation_euler",index=0,frame=frame)
        drive.animation_data.action.name = "Auger  /  continuous"
        _loop(drive.animation_data.action)
    shared = None
    for o in objects:
        if o.get("rotor"):
            o.parent = drive
            o.location = -ROTOR
            continue
        o.parent = root
        co,no = base._vnp(o)
        progress = None
        if o.data.attributes.get("progress"):
            progress = np.empty(len(co),dtype=np.float32)
            o.data.attributes["progress"].data.foreach_get("value",progress)
        a,b = displacement(o,name,co,no,progress)
        if max(abs(a).max(),abs(b).max()) < 1e-6:
            continue
        o.shape_key_add(name="Rest",from_mix=False)
        keys = []
        for label,delta in zip((first,second),(a,b)):
            key = o.shape_key_add(name=label,from_mix=False)
            key.data.foreach_set("co",np.asarray(co+delta,dtype="f").ravel())
            keys.append(key)
        bank = o.data.shape_keys
        bank.name = o.name
        if shared is None:
            for i in range(frames+1):
                for key,value in zip(keys,weights(name,i/frames)):
                    key.value = value
                    key.keyframe_insert(data_path="value",frame=i+1)
            shared = bank.animation_data.action
            shared.name = sc["cycle"]
            _loop(shared)
        else:
            bank.animation_data_create().action = shared
    for channel,title in enumerate((first,second)):
        peak = max(range(frames),key=lambda i: weights(name,i/frames)[channel])
        sc.timeline_markers.new(title,frame=peak+1)
    sc.frame_set(1)
    return root, drive
