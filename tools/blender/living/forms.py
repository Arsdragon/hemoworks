"""Tools for modelling raised vascular trees, soft sockets and closed crystal plates."""
from math import cos, sin, tau, pi
from random import Random

import bpy
import bmesh
import numpy as np
from mathutils import Vector
import make_sprites as base


def material(key):
    return bpy.data.materials.get(key) or bpy.data.materials.new(key)


def skins(key=None):
    return [o for o in bpy.context.scene.objects if o.type == "MESH" and
            (key is None or o.data.materials[0].name == key)]


def remove(*objs):
    for o in objs:
        bpy.data.objects.remove(o, do_unlink=True)


def named(o, name, group="03  •  Microstructure"):
    o.name = name
    o.data.name = o.name
    o["group"] = group
    return o


def unit(a, z=0):
    return Vector((cos(a), sin(a), z))


def center(o):
    return sum((Vector(p) for p in o.bound_box), Vector()) / 8


def pearl(p, r, dye, name, shape=(1, 1, 1), normal=None, seg=16, **kw):
    q = Vector(normal).normalized().to_track_quat("Z", "Y") if normal is not None else None
    return named(base.sphere(p, r, material(dye), scale=shape, rot=q, seg=seg), name, **kw)


def ring(p, r, thickness, dye, name, normal=(0, 0, 1), count=32, **kw):
    return named(base.torus(p, r, thickness, material(dye), normal=normal, seg=count, mseg=10), name, **kw)


def trace(pts, r, dye, name, sides=10, per=4, flat=1.0, **kw):
    return named(base.sweep(pts, r, material(dye), sides=sides, per=per, flat=flat), name, **kw)


def bead(surf, x, y, r, dye, name, scale=.73, rise=.15, **kw):
    p, n = surf.hit(x, y)
    if p is None:
        return None
    return pearl(p + n*r*rise, r, dye, name, shape=(1, 1, scale), normal=n, **kw)


def vein(surf, path, r, dye, name, lift=.17, sides=10, **kw):
    """Sample a Catmull curve on the actual curved surface and embed the stalk."""
    xy = base.catmull([(x, y, 0) for x, y in path], 6)
    pts = []
    for i, p in enumerate(xy):
        pos, normal = surf.hit(p.x, p.y)
        if pos is None:
            continue
        z = pos.z + r * lift * (1 - .86 * i / len(xy))
        v = Vector((pos.x, pos.y, z))
        if not pts or (pts[-1] - v).length > .001:
            pts.append(v)
    if len(pts) < 2:
        return
    return named(base.sweep(pts, lambda t: r * (.13 + .87 * (1-t)**.81), material(dye),
                            sides=sides, flat=.82, smooth_path=False), name, **kw)


def sparks(surf, pairs, color="sun", label="Photophores", scale=.5):
    for x, y, r in pairs:
        bead(surf, x, y, r, color, label, scale=scale, rise=.04, seg=12)


def plate(points, index, key, normal, width=.05, thickness=.055, padding=.10, bulge=.018):
    """A closed, individually editable bevelled triangle, suspended above the core."""
    c = sum(points, Vector()) / 3
    vs = [c+(v-c)*(1-padding) for v in points]
    bm = bmesh.new()
    rings = []
    for level, scale in ((-thickness, .94), (-.017, 1), (0, 1-width), (.016, .77)):
        rings.append([bm.verts.new(c+(v-c)*scale+normal*level) for v in vs])
    bm.faces.new(rings[0])
    peak = bm.verts.new(c + normal*(.016+bulge))
    for k in range(3):
        j = (k+1) % 3
        for a, b in zip(rings, rings[1:]):
            bm.faces.new((a[k], a[j], b[j], b[k]))
        bm.faces.new((rings[-1][k], rings[-1][j], peak))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    obj = named(base.obj_from_bm(bm, material(key)), f"Capsid • plate {index:02}",
                "02  •  Capsid")
    obj.data.polygons.foreach_set("use_smooth", [False]*len(obj.data.polygons))
    return obj


def heart():
    """Coronary tree, layered pacemaker and short rear vascular trunks."""
    tissue = skins("heart")[0]
    surf = base.Surf([tissue])
    remove(*skins("node"), *skins("coronary"))
    group = "02  •  Coronary tree"
    for side in (-1, 1):
        vein(surf, [(0, .224), (.225*side, .22), (.48*side, .205),
                    (.74*side, .169), (1.014*side, .08)], .058, "coronary", "Circumflex", .64, group=group)
        vein(surf, [(.46*side, .204), (.61*side, .30), (.8*side, .39)], .018, "rose",
             "Atrial tributary", group=group)
        vein(surf, [(.74*side, .17), (.87*side, .105), (.93*side, -.028)], .017, "opal",
             "Atrial tributary", group=group)
    vein(surf, [(0, .23), (.004, .033), (.039, -.248), (.088, -.57), (.111, -.88),
                (.085, -1.087)], .065, "coronary", "Descending artery", .58, 14, group=group)
    for path, r in [
        ([(.019, -.038), (-.178, -.109), (-.37, -.282), (-.515, -.525)], .041),
        ([(.038, -.169), (.264, -.19), (.457, -.306), (.637, -.517)], .039),
        ([(.089, -.51), (.263, -.59), (.424, -.737)], .032),
        ([(.104, -.738), (-.096, -.845), (-.22, -1.032)], .023),
        ([(-.313, -.226), (-.491, -.212), (-.647, -.246)], .019),
        ([(.388, -.25), (.489, -.25), (.637, -.192)], .018),
        ([(-.187, -.118), (-.24, -.285), (-.272, -.41)], .018),
    ]:
        vein(surf, path, r, "coronary" if r>.024 else "rose", "Coronary branch", .46, group=group)
    # A glint of warm plasma travels inside the main vessel.
    for sign in (-1, 1):
        vein(surf, [(.16*sign, .228), (.32*sign, .218), (.58*sign, .19)], .012, "aurum",
             "AV filament", lift=4.8, group=group)
    z = max(surf.z(.117, .232), surf.z(-.117, .232)) + .014
    g = "04  •  Pacemaker"
    pearl((0,.225,z-.052), .177, "coronary", "Nodal sinus", (1, .95, .75), seg=32, group=g)
    ring((0,.225,z+.01), .125, .024, "aurum", "Pacemaker • lip", count=48, group=g)
    pearl((0,.225,z+.021), .103, "amber", "Pacemaker • sinus", (1, 1, .82), seg=32, group=g)
    pearl((0,.225,z+.083), .057, "sun", "Pacemaker • impulse", (1, 1, .53), seg=20, group=g)
    for k in range(7):
        a = tau*k/7+.36
        pearl(Vector((0,.225,z+.024)) + unit(a)*.147, .017, "opal", "Sinoatrial rosette", seg=12, group=g)
    # Small clusters with deliberate negative space.
    for side in (-1, 1):
        sparks(surf, [(side*x, y, r) for x, y, r in [
            (.834, -.322, .033), (.76, -.442, .022), (.827, -.407, .014),
            (.51, .702, .024), (.627, .706, .038), (.723, .636, .020),
            (.219, -.689, .017)]], "opal")
        sparks(surf, [(side*.882, -.215, .021), (side*.674, .65, .015)], "sun")
    # The underside gets a separate root network. It stays behind the game silhouette.
    for side in (-1, 1):
        pts = [(side*.56, -.41, -.18), (side*.43, -.17, -.525), (side*.308, .30, -.449),
               (side*.36, .51, -.321), (side*.53, .59, -.12)]
        trace(pts, [.092,.101,.13,.114,.08], "rose", "Dorsal aorta", sides=16, per=7, group=group)
        for t in (0,1,2):
            ring((side*(.326+.008*t),.30-.065*t,-.452-.019*t),.119,.012,"opal",
                 "Elastic lamella", normal=(.13*side,-.93,-.33),count=28, group=group)


def lung():
    """Two aerating fields, sculpted tracheal rim and secondary capillary fans."""
    surf = base.Surf(skins("alv"))
    g = "02  •  Bronchial tree"
    for o in skins("bron"):
        named(o, "Bronchiole", g)
    trachea = max(skins("bron"), key=lambda o: center(o).y)
    trachea.name = "Trachea"
    z = center(trachea).z
    for i in range(5):
        ring((0,.367+.072*i,z+.01-.006*i), .091, .022, "milk", "Cartilage rib",
             normal=(0,1,-.068), count=24, group=g)
    remove(*(o for o in skins("bron") if o != trachea), *skins("ltip"))
    # Real airway junctions, the terminal coordinates are shared by stalk and alveolus.
    for s in (-1, 1):
        meet = (s*.345, .071, surf.z(s*.345,.071,.29)+.046)
        trace([(0,.307,z+.008),(.15*s,.196,z+.066),meet], [.091,.078,.071], "bron",
              "Main bronchus", sides=16, per=8, group=g)
        high = (.481*s,.321,surf.z(.481*s,.321,.3)+.038)
        trace([(s*.194,.163,z+.064),(.32*s,.197,high[2]+.025),high], [.057,.054,.047],
              "bron","Upper lobe",sides=14,per=7,group=g)
        low = (.491*s,-.199,surf.z(.491*s,-.199,.3)+.026)
        trace([meet,(.385*s,-.055,meet[2]+.008),low],[.07,.064,.045],"bron",
              "Lower lobe",sides=14,per=7,group=g)
        for start, elbow, end, r in (
                (high,(.531,.487),(.626,.679),.044),
                (high,(.678,.357),(.836,.45),.039),
                (meet,(.637,.031),(.91,-.085),.056),
                (low,(.668,-.353),(.771,-.563),.041),
                (low,(.448,-.354),(.489,-.49),.04)):
            xy = [(start[0],start[1]),(s*elbow[0],elbow[1]),(s*end[0],end[1])]
            pts = surf.drape(xy,off=.025,sink=True)
            pts[0] = Vector(start)
            trace(pts,[r,r*.83,.018],"bron","Terminal bronchiole",sides=12,per=7,group=g)
        # Repeated alveoli intersect the lung surface along its varying normals.
        for j, (cx, cy, r) in enumerate(((.836,.45,.115),(.91,-.085,.134),(.771,-.563,.111),
                                         (.626,.679,.094),(.489,-.49,.082))):
            a = (.88, -.6, .18, 1.16, -.56)[j]
            x = cx*s
            bead(surf,x,cy,r,"aqua","Alveolar cup",.65,.018,seg=22)
            for k, dr in enumerate((.47,.32,.38)):
                aa = a+tau*k/3
                p = (cx+cos(aa)*r*.91)*s, cy+sin(aa)*r*.91
                bead(surf,*p,r*dr,"aqua" if k else "ltip","Air sac",.69,.13)
            bead(surf,x,cy,r*.48,"ice","Gas exchange",.75,1.04,seg=14)
        sparks(surf, [(s*x,y,r) for x,y,r in ((.37,.702,.027),(.41,.761,.017),
                (1.026,-.406,.035), (1.108,-.315,.026), (1.113,-.23,.013),
                (.618,-.76,.02),(.642,.34,.029),(.656,.40,.015))], "milk")
        # Paired arterial roots on the underside.
        trace([(0,.088,.275), (.31*s,.08,-.24), (.69*s,.018,-.376), (.81*s,-.12,-.192)],
              [.048, .096,.078,.036], "azure", "Pulmonary return", sides=12, per=8, group=g)


def phage():
    """An articulated bacteriophage. Twenty separate bevelled plates let the core shine through."""
    h = skins("phhead")[0]
    center_pt = Vector((-.55,0,.75))
    verts = [v.co.copy() for v in h.data.vertices]
    remove(*skins("phcore"))
    for i,f in enumerate(h.data.polygons):
        pts = [verts[k] for k in f.vertices]
        obj = plate(pts, i+1, "phhead" if i%4 else "shard", f.normal.copy(), padding=.126, bulge=.039)
        obj["opening"] = list(f.normal)
        # Face-centre inlays are visible in orthographic and reverse views.
        if i%3==0:
            pos = sum(pts,Vector())/3 + f.normal*.053
            pearl(pos,.037,"electrum","Capsomer • inlay",(1,1,.46),f.normal,12,group="02  •  Capsid")
    remove(h)
    pearl(center_pt, .539, "phcore", "Viral genome", seg=36, group="04  •  Genome")
    for p in verts:
        d = (p-center_pt).normalized()
        pearl(p - d*.041,.067, "socket","Capsid joint",seg=12)
        pearl(p + d*.014,.041, "electro","Capsid • azure studs",seg=12)
    # Independent rings, not a texture on the tail sheath.
    for j in range(6):
        ring((.125+.101*j,0,.524-.012*j),.132,.020 if j%2 else .025,
             "electrum" if j%2==0 else "shard","Contractile sheath",normal=(1,0,-.116),count=24)
    ring((.781,0,.45),.21,.042,"electro","Baseplate",normal=(1,0,0))
    for s in (-1,1):
        for i,(degrees,l) in enumerate(((25,.5),(65,.55),(110,.48))):
            a = degrees*pi/180
            d = Vector((cos(a),s*sin(a),0))
            joint = Vector((.82,s*.08,.45))+d*l+Vector((0,0,.3))
            foot = joint+d*.3+Vector((.12,0,-.62))
            pearl(joint,.078,"socket","Fibre joint",seg=16)
            pearl(joint + Vector((0,0,.054)),.049,"inftip","Hinge light",seg=12)
            pearl(foot,.052,"electrum","Tarsus",seg=12)
            trace([Vector((.82,s*.08,.45))+d*.045+Vector((0,0,.075)),
                   joint+Vector((0,0,.036))], [.024,.014],"electro","Filament")
            trace([joint + Vector((0,0,.02)), foot+Vector((0,0,.02))],
                  [.020,.013],"electro","Filament")


def seat(surf, x, y, r, lip, light, title, inset=0, thickness=.17):
    """Socket aligned to the actual normal, with a second layer of geometry inside."""
    p,n = surf.hit(x,y)
    if p is None:
        return
    g = "03  •  Microstructure"
    ring(p+n*r*(.02+inset),r,r*thickness,lip,title+" • collar",n,count=24,group=g)
    pearl(p+n*r*(.055+inset), r*(1-thickness*.65), light, title+" • lumen",
          (1,1,.54),n,20,group=g)


def gut():
    """Segmented wall, scattered glucose granules and a folded collecting duct beneath."""
    colon = skins("colon")[0]
    ileum = skins("ileum")[0]
    named(colon,"Haustra","01  •  Body")
    named(ileum,"Ileum","01  •  Body")
    # Tag the original sweep rings with arc length, used by the peristaltic shape keys.
    for o, sides in ((colon,28),(ileum,24)):
        co = base._vnp(o)[0]
        rings = co[1:-1].reshape(-1,sides,3)
        spine = rings.mean(axis=1)
        arc = np.cumsum(np.r_[0,np.linalg.norm(np.diff(spine,axis=0),axis=1)])
        base.set_attr(o,"progress",np.r_[0,np.repeat(arc/arc[-1],sides),1])
        if o == ileum:
            for k, ind in enumerate([20,53,92,134,173,210]):
                p = Vector(spine[ind])
                p.z = rings[ind,:,2].max()-.009
                pearl(p,.039 if k%2 else .045,"sun","Glucose",(1,.88,.54),seg=12)
                pearl(p+Vector((.056,.016,.005)),.018,"amber","Glucose",seg=12)
    # Resolve each haustral fold above the Nyquist limit of a high-resolution render.
    for o in (colon,ileum):
        base.subdivide(o,1)
    surf = base.Surf([colon])
    # Mesenteric vessels follow the outer edge, well below the top of the folds.
    trace([(-.51,-.47,.07),(-.52,-.22,-.125),(-.44,.37,-.128),(.05,.46,-.146),
           (.46,.30,-.128),(.57,-.27,-.11),(.246,-.54,.088)],
          [.054,.086,.07,.07,.066,.059,.044],"aurum","Mesenteric arch",sides=14,per=7)
    for x,y in [(-.695,.32),(.732,-.21),(.31,.706)]:
        sparks(surf,[(x,y,.028),(x+.057,y-.05,.017),(x+.066,y+.013,.012)],"milk")
    seat(surf,-.659,-.519,.096,"aurum","amber","Cecal valve",.01,.22)


def liver():
    """Y-shaped bile duct with fine lateral canals and a field of lobules."""
    surf = base.Surf(skins("liver"))
    for o in skins("duct"):
        named(o,"Biliary duct","02  •  Bile ducts")
    for path in [
        [(-.523,.295),(-.684,.444),(-.711,.622)],
        [(-.542,.304),(-.58,.16),(-.801,.073)],
        [(-.528,-.149),(-.717,-.178),(-.868,-.129)],
        [(.51,.165),(.614,.398),(.849,.543)],
        [(.71,.262),(.814,.17),(.995,.11)],
        [(.34,.04),(.478,-.016),(.598,-.162)]
    ]:
        vein(surf,path,.025,"duct","Bile canaliculus",.44)
    for x,y,rad in [(-.81,.70,.119),(-.912,.492,.075),(-.753,-.569,.14),
                    (-.53,-.695,.087),(.815,.646,.077),(.977,.494,.057),(.687,-.262,.093)]:
        p,n = surf.hit(x,y)
        if p:
            pearl(p-n*rad*.12,rad,"violet","Hepatic lobule",(1,1,.46),n,20)
            pearl(p+n*rad*.302,rad*.28,"iris","Central vein",(1,1,.68),n,12)
    gall = base.Surf(skins("gall"))
    sparks(gall,[(.213,-.713,.033),(.255,-.826,.05),(.291,-.939,.021)],"sun")
    sparks(surf,[(-.529,.699,.042),(-.464,.759,.019),(.032,.651,.036),(.037,.537,.022),
                 (-.455,-.449,.027),(-.36,-.535,.04)],"iris")


def membrane():
    """Double lipid border and four tension cables running from its nucleus."""
    surf = base.Surf(skins("mem"))
    for j in range(4):
        a = pi/4+j*pi/2
        d = unit(a)
        # The radial strands stay clear of neighbouring tiles, including when stretched.
        vein(surf,[(d.x*.14,d.y*.14),(.38*unit(a+.17).x,.38*unit(a+.17).y),
                   (.656*d.x,.656*d.y),(.925*d.x,.925*d.y)],.026,"opal","Cytoskeleton",lift=.47)
        for t in (0,1,2):
            r = .535+t*.054
            a1 = a-.21-.035*t
            bead(surf,r*cos(a1),r*sin(a1),(.025,.018,.012)[t],"milk","Vesicle",.57)
        at = .9*base.squircle_r(a)*d
        ring(at+Vector((0,0,.074)),.121,.018,"aurum","Channel seal",count=24)
    ring((0,0,.388),.217,.026,"memrin","Nuclear envelope",count=40)
    pearl((0,0,-.14),.42,"memrim","Basal body",(1,1,.21),seg=32)
    ring((0,0,-.158),.33,.037,"opal","Basal loop",count=36)


def pump():
    """Five filaments curl toward the three movable valve leaflets."""
    surf = base.Surf(skins("pump"))
    for i in range(5):
        phase = i*tau/5
        p = []
        for j in range(12):
            r = .393+.05*j
            angle = phase+pi/5-2.53*r
            p.append((r*cos(angle),r*sin(angle)))
        vein(surf,p,.025,"aurum","Spiral fibre",.37)
        for j in range(3):
            r = .516+.09*j
            a = phase-2.57*r+.23
            bead(surf,r*cos(a),r*sin(a),.024-.004*j,"opal","Pacemaker fleck")
    for leaf in skins("leaf"):
        named(leaf,"Mobile leaflet","02  •  Valve")
    # Dorsal inlet.
    ring((0,0,-.254),.355,.069,"rose","Inflow valve",count=48)
    ring((0,0,-.275),.283,.039,"aurum","Inflow lip",count=40)
    pearl((0,0,-.271),.245,"core","Inflow",(1,1,.143),seg=28)


def lymph_node():
    """Afferent branches end in follicle sockets; the single efferent trunk exits at the notch."""
    s = base.Surf(skins("lymph"))
    for i in range(9):
        a = -pi/2+.6+(tau-1.2)*i/8
        x,y = .748*cos(a),.63*sin(a)+.061
        r = .112 if i%2 else .092
        seat(s,x,y,r,"citrus","sun" if i%2 else "citrus","Follicle",-.014)
        u = unit(a+.22)
        bead(s,x-.134*u.x,y-.129*u.y,r*.34,"mint","Lymphocyte")
    for side in (-1,1):
        for path,r in [
            ([(.006,-.49),(.158,-.19),(.249,.052),(.317,.248)],.046),
            ([(.148,-.19),(.27,-.11),(.52,-.088)],.026),
            ([(.233,.022),(.143,.19),(.062,.329)],.019)]:
            vein(s,[(x*side,y) for x,y in path],r,"jade","Collecting vessel",.31)
    for x,y in ((-.28,.21),(.28,.21),(0,.347)):
        bead(s,x,y,.089,"mint","Medullary follicle",.48,.006)
    p = Vector((0,-.43,s.z(0,-.43,0)))
    trace([p,(0,-.55,.144),(0,-.59,-.068),(0,-.413,-.293),(0,-.08,-.28)],
          [.049,.066,.063,.078,.09],"jade","Efferent trunk",sides=14,per=6)


def spleen():
    """Four splenic lobules, uneven pearl clusters and a concave visceral groove."""
    surf = base.Surf(skins("spleen"))
    def pos(x,y):
        a = pi/30
        return x*cos(a)-y*sin(a),x*sin(a)+y*cos(a)
    for i,(x,y,r) in enumerate([(-.6,.06,.142),(-.2,.22,.174),(.24,.22,.148),(.62,.04,.122),
                                (-.02,-.16,.075),(.44,-.28,.071),(-.42,-.3,.063)]):
        cx,cy = pos(x,y)
        bead(surf,cx,cy,r,"rose","White pulp",scale=.55,rise=.05,seg=22)
        bead(surf,cx,cy,r*.52,"granl","Germinal centre",scale=.57,rise=1.04,seg=18)
        if i<4:
            for j in range(3):
                a = (1.67 if i%2==0 else .03)+.46*j
                bead(surf,cx+r*cos(a)*1.31,cy+r*sin(a)*1.32,.031-j*.007,"opal","Pulp satellite",.55)
    for u,v,r in ((-.37,-.43,.037),(-.132,-.46,.045),(.073,-.449,.044),(.282,-.419,.042)):
        p = [pos(u,v),pos(u+.001,v+.107),pos(u-.091,v+.197)]
        vein(surf,p,r,"rose","Splenic branch",.38)
    for sign in (-1,1):
        path = [pos(sign*x,-.5+.28*(x/.7)**2) for x in (0,.16,.29,.43,.52,.62,.75)]
        vein(surf,path,.033,"rose","Splenic hilum",.51)
        path = [pos(sign*x,-.49+.28*(x/.7)**2+.073) for x in (0,.19,.33,.41)]
        vein(surf,path,.019,"granl","Return tract",.56)


def mast_cell():
    """Concentric secretory granules, distinct from the loose vesicles being shed."""
    s = base.Surf(skins("mast"))
    for o in skins("granl"):
        named(o,"Released histamine","04  •  Secretion")
        o["drift"] = True
    for i,(r,n,off) in enumerate(((.424,6,.26),(.685,11,.12))):
        for k in range(n):
            a = tau*k/n+off
            x,y = r*cos(a),r*sin(a)
            bead(s,x,y,.113 if i else .117,"granl" if k%3==0 else "mnuc","Secretory granule",
                 .74,-.08,seg=22)
            if k%2==0:
                bead(s,x-.052,y+.039,.031,"opal","Histamine",.75,1.43,seg=14)
    ring((0,0,.411),.228,.025,"aurum","Mast nucleus • ring",count=44)
    pearl((0,0,.443),.137,"granl","Histamine reservoir",(1,1,.49),seg=28)
    pearl((0,0,.499),.057,"sun","Signal",(1,1,.48),seg=16)


def antibody_gland():
    """Secretory cup, radial carriers and twelve Y-shaped receptor hinges."""
    s = base.Surf(skins("plasma"))
    for i in range(12):
        a = (i+.5)*tau/12
        u = unit(a)
        p = u*.776+Vector((0,0,.186))
        ring(p,.064,.017,"jade","Receptor collar",u,count=16)
        p = u*.844+Vector((0,0,.213))
        pearl(p,.039,"sun","Variable region",seg=12)
        bead(s,.514*u.x,.514*u.y,.069,"mint","Plasma vesicle",.57,.013)
        if i%2==0:
            v = unit(a-.21)
            vein(s,[(.309*u.x,.309*u.y),(.393*v.x,.393*v.y),(.544*v.x,.544*v.y)],.021,
                 "ab","Antibody track",.32)
    ring((0,0,.398),.304,.026,"mint","Secretory annulus",count=56)
    ring((0,0,.367),.361,.014,"aqua","Outer annulus",count=56)
    # A receptor rosette remains visible when the camera rotates below the cell.
    ring((0,0,-.372),.34,.04,"jade","Proximal stalk",count=44)
    pearl((0,0,-.391),.29,"pnuc","Rear nucleus",(1,1,.29),seg=28)


def nerve_node():
    """Myelin cuffs on long axons. The warm core stays visible in the four-way silhouette."""
    s = base.Surf(skins("soma"))
    for k in range(8):
        d = unit(k*pi/4)
        if k%2==0:
            for j in range(3):
                r = .588+.095*j
                p = d*r+Vector((0,0,.143-.016*j))
                ring(p,.142-.01*j,.021,"opal" if j==1 else "aurum","Myelin sheath",
                     Vector((d.x,d.y,-.18)),count=28)
        a = .24+k*pi/4
        bead(s,.34*cos(a),.34*sin(a),.04,"sun","Nissl body",.7,.1)
        vein(s,[(.16*d.x,.16*d.y),(.286*d.x,.286*d.y),(.424*d.x,.424*d.y)],.031,
             "aurum","Axonal bridge",lift=.42)
    ring((0,0,.351),.213,.031,"aurum","Soma",count=44)
    pearl((0,0,.43),.105,"sun","Action potential",(1,1,.67),seg=24)


def stem_cell():
    """A four-cell clover with daughter nuclei and a bright central repair cross."""
    s = base.Surf(skins("pearl"))
    for o in skins("snuc"):
        key = center(o)
        # Bring the nuclei into the dome, keeping their rims attached.
        p,n = s.hit(key.x,key.y)
        o.data.transform(base.Matrix.Translation(Vector((0,0,p.z-key.z-.022))))
        ring(p+n*.012,.187,.021,"jade","Daughter nucleus",n,count=28)
        pearl(p+n*.034,.103,"jade","Chromatin",(1,1,.53),n,20)
        pearl(p+n*.078,.04,"mint","Nucleolus",(1,1,.74),n,14)
    for i in range(4):
        a = pi*.5*i+pi*.25
        for j in range(3):
            c = unit(a+.34+j*.142)*(.774-.043*j)
            bead(s,c.x,c.y,.038-.008*j,"milk","Stem vesicle",.62,.0)
    bead(s,0,0,.071,"seam","Furrow",.81,.18)


def macrophage():
    """Raised pseudopod ridges converge on an actual captive crystal."""
    s = base.Surf(skins("macro"))
    for o in skins("prey"):
        named(o,"Captured pathogen","04  •  Engulfment")
    ang = 48*pi/180
    p = unit(ang)*.84+Vector((0,0,.275))
    pearl(p,.07,"eye","Captured pathogen • core",seg=16,group="04  •  Engulfment")
    for a in (ang-.50,ang+.50,1.87,2.77,3.8,4.55,5.55):
        reach = min(1.09,base.edge_r(s,a))
        pts = [(r*cos(a+b),r*sin(a+b)) for r,b in ((.42,-.135),(.59,.005),(.74,.055),(reach-.069,0))]
        vein(s,pts,.038,"iris","Actin ridge",.17)
        for k in range(2):
            r = reach-.145-.094*k
            b = a-.055-.072*k
            bead(s,r*cos(b),r*sin(b),.042-.016*k,"milk" if k else "iris","Ruffle",.51,.02)
    for x,y,r in ((-.4,.26,.115),(.4,-.36,.097),(.24,.2,.13)):
        p,n = s.hit(x,y)
        ring(p,r,.015,"violet","Phagosome",n,count=20)
    pearl((-.13,-.087,.39),.072,"violet","Lysosome",(1,1,.62),seg=16)


def complement():
    """Six saddles around a protein crown that opens and closes its central pore."""
    material("pore").name = "cpore"
    s = base.Surf(skins("cgold"))
    for k in range(6):
        a = k*pi/3+pi/6
        u = unit(a)
        for j in (-1,1):
            v = unit(a+j*.244)
            mid = unit(a+j*.16)
            vein(s,[(.397*u.x,.397*u.y),(.526*mid.x,.526*mid.y),(.732*v.x,.732*v.y)],
                 .029,"aurum","C6 bridge",.54)
            bead(s,.75*v.x,.75*v.y,.03,"sun","C9 protein",.72,.092)
        p = .74*u
        p.z = s.z(p.x,p.y,.16)
        pearl(p,.048,"sun","Outer pore",(1,1,.8),seg=12)
    ring((0,0,.073),.365,.044,"aurum","Complement • base",count=48)
    ring((0,0,.232),.145,.021,"rose","Lytic pore",count=40)
    pearl((0,0,.250),.106,"sun","Lytic pore • lumen",(1,1,.45),seg=20)


def nk_cell():
    """Crown of perforin, crescent nucleus and polarized lytic granules."""
    s = base.Surf(skins("nk"))
    for x,y,r in ((0,.53,.095),(-.201,.35,.091),(.201,.35,.091),(0,.149,.081)):
        seat(s,x,y,r,"violet","pink","Lytic granule",.018,.205)
    # A crescent, shaped to follow the basal dome.
    pts = s.drape([(-.328,-.166),(-.28,-.352),(-.15,-.448),(.018,-.466),
                   (.242,-.395),(.343,-.21)],off=-.022)
    trace(pts,[.062,.129,.124,.144,.101,.04],"rose","Crescent nucleus",sides=18,per=7,flat=.78)
    for sign in (-1,1):
        vein(s,[(.175*sign,-.374),(.419*sign,-.22),(.497*sign,.072),(.45*sign,.315)],.027,
             "opal","Cytolytic fibre",.53)
        sparks(s,[(.567*sign,-.437,.039),(.624*sign,-.308,.028),(.595*sign,-.227,.019),
                  (.367*sign,.164,.021)],"milk")


def eyes(surf, x, spacing, r, slope=.4):
    """Face +X. Tilt the lenses just enough for the pupils to read from the sprite camera."""
    remove(*skins("eye"))
    for sign in (-1,1):
        p,n = surf.hit(x,sign*spacing)
        if p is None:
            raise ValueError("Eye socket beyond body")
        normal = n.lerp(Vector((slope,.18*sign,1)).normalized(),.63).normalized()
        g = "04  •  Sensory organs"
        pearl(p,r*1.35,"socket","Orbital cup",(1,1.3,.77),normal,22,group=g)
        pearl(p+normal*r*.57,r,"eye","Ocellus",(1,1.24,.63),normal,20,group=g)
        pearl(p+normal*r*1.12,r*.37,"milk","Ocellus • highlight",(1,.76,.53),normal,14,group=g)


def crawler(surf, mother=False):
    """Joint shells and tarsi on the walking legs. The shell follows the animated knee."""
    scale = 1.24 if mother else 1
    for o in skins("inf"):
        if len(o.data.vertices)>1500:
            continue
        coords = base._vnp(o)[0]
        seg = coords[1:-1].reshape(-1,12,3).mean(axis=1)
        knee,foot = Vector(seg[len(seg)//2]),Vector(seg[-5])
        g = "02  •  Walking legs"
        named(o,"Femur",g)
        pearl(knee,.091*scale,"shard","Knee guard",seg=16,group=g)
        pearl(knee+Vector((0,0,.065*scale)),.045*scale,"electro","Hinge",seg=12,group=g)
        pearl(foot,.069*scale,"electrum","Tarsus",seg=12,group=g)
        p = knee.lerp(foot,.67)
        ring(p,.055*scale,.016*scale,"electro","Tibial cuff",foot-knee,count=16,group=g)
    if mother:
        eyes(surf,1.135,.22,.102)
    else:
        eyes(surf,.679,.152,.073)


def spore_mite():
    """Six articulated walking legs, a trailing crystal fan and a pair of beacon eyes."""
    s = base.Surf([max(skins("inf"),key=lambda o:len(o.data.vertices))])
    crawler(s)
    for sign in (-1,1):
        vein(s,[(.564,sign*.109),(.412,sign*.168),(.213,sign*.182),(.016,sign*.25)],
             .031,"electrum","Cephalic sweep",.44)
        sparks(s,[(.446,.041*sign,.022),(.19,.132*sign,.027),(.086,sign*.142,.018)],"inftip")
        trace([(.503,sign*.189,.344),(.684,sign*.307,.277),(.812,sign*.243,.216)],
              [.071,.047,.022],"shard","Maxilla",sides=10)
        for k,r in enumerate((.072,.061,.049)):
            x = -.109-.175*k
            y = sign*(.495-.023*k)
            bead(s,x,y,r,"inftip","Flank organ",.69,.06)
    seat(s,.25,0,.082,"socket","electro","Median plate")


def driller():
    """Closed cutting head with helical cutting edges, protective opercula, dorsal ornament."""
    surf = base.Surf(skins("inf"))
    eyes(surf,.427,.161,.065)
    # Replace the coarse, open legacy tip with a tightly sampled closed shaft.
    original = next(o for o in skins("shard") if o.name.startswith("drill"))
    remove(original)
    axis = Vector((.55,0,.42))
    g = "04  •  Rotary mouth"
    drill = base.drill(axis,.87,.389,material("shard"),material("inftip"),n=5,rings=46,twist=2.48)
    named(drill,"Spiral drill",g)
    drill["rotor"] = True
    for j in range(5):
        points = []
        for k in range(23):
            t = k*.043
            r = .389*(1-t)**.8
            a = tau*j/5+4.96*t
            points.append(axis + Vector((.87*t,r*cos(a),r*sin(a))))
        cutter = trace(points,[.019,.015,.006],"inftip" if j%2 else "electro",
                       "Cutting edge",sides=8,per=2,group=g)
        cutter["rotor"] = True
    for x,r,thick,dye in ((.476,.304,.084,"socket"),(.533,.331,.033,"electrum"),(.578,.285,.025,"shard")):
        ring((x,0,.42),r,thick,dye,"Drill collar",(1,0,0),count=40,group=g)
    for k,(x,r,z) in enumerate(((.15,.5,.42),(-.42,.46,.4),(-.92,.4,.35),(-1.35,.32,.3),(-1.68,.22,.24))):
        for sign in (-1,1):
            bead(surf,x+.018,sign*r*.694,r*.109,"electrum","Spiracle",.56,.075)
            pearl((x-.012,sign*r*.862,z),r*.132,"socket","Plate • hinge",seg=12)
        coat = base.Surf(skins("plate"))
        pts = [(x-.017,.672*r),(x+.085,.44*r),(x+.118,.015)]
        for sign in (-1,1):
            vein(coat,[(px,y*sign) for px,y in pts],.021,"electro","Armour • arc",.44)


def spore_mother():
    """A nest of independent brood capsules with a peripheral crystal carapace."""
    s = base.Surf([max(skins("inf"),key=lambda o:len(o.data.vertices))])
    crawler(s,True)
    # Original inner spores were hidden under an opaque sphere.
    remove(*skins("spore"))
    for i,o in enumerate(skins("pod")):
        g = "03  •  Brood"
        named(o,f"Brood sac {i+1:02}",g)
        p = center(o)
        r = (max(v.co.x for v in o.data.vertices)-min(v.co.x for v in o.data.vertices))*.5
        ring(p+Vector((0,0,.677*r)),r*.582,r*.102,"electrum" if i%4==0 else "shard",
             "Hatch lip",count=20,group=g)
        pearl(p+Vector((0,0,r*.795)),r*.421,"eye" if i%4==0 else "spore",
              "Embryo",(1,1,.6),seg=16,group=g)
    for sign in (-1,1):
        vein(s,[(1.026,.144*sign),(.858,.319*sign),(.56,.43*sign),(.236,.644*sign)],
             .058,"electrum","Crown ridge",.44)
        for j in range(3):
            p = Vector((.756-j*.147,sign*(.063+j*.093),0))
            bead(s,p.x,p.y,.052-.01*j,"inftip","Sensory cilia")
        trace([(.81,sign*.246,.55),(1.205,sign*.373,.472),(1.537,sign*.379,.539)],
              [.14,.089,.023],"shard","Mandible sheath",sides=14,per=7)
    seat(s,.944,0,.103,"electrum","electro","Median eye",.025)


def spore_sac():
    """Vertical, fluted fruiting body, with open cups facing along their own growth axes."""
    s = base.Surf(skins("inf"))
    remove(*skins("pore"),*(o for o in skins("root") if o.name.startswith("torus")))
    for k,(x,y,r) in enumerate(((.05,.08,.173),(.331,-.12,.096),(-.26,.26,.115),
                               (-.12,-.32,.109),(.332,.313,.094),(-.366,-.06,.091))):
        p,n = s.hit(x,y)
        ring(p+n*.013,r,.039 if k else .064,"root","Sporangium",n,count=32)
        ring(p+n*.042,r*.81,r*.103,"electrum","Pore • cuff",n,count=24)
        pearl(p+n*.029,r*.74,"eye" if k==0 else "pore","Spore pore",(1,1,.44),n,20)
    for k in range(9):
        a = k*tau/9+.3
        u = unit(a)
        v = unit(a+.174)
        vein(s,[(.625*u.x,.625*u.y),(.523*v.x,.523*v.y),(.407*v.x,.407*v.y)],
             .036,"shard","Lateral seam",.45)
        bead(s,.569*v.x,.569*v.y,.031,"electro","Conidium")
    for o in skins("inftip"):
        if len(o.data.vertices)<98:
            named(o,"Root tip","02  •  Holdfasts")


def tumor():
    """Inflamed rosette, split-off nodules and long grasping filaments."""
    s = base.Surf(skins("tumor"))
    for k in range(7):
        a = tau*k/7+.3
        p = unit(a)*.447
        r = .083 if k%2 else .072
        seat(s,p.x,p.y,r,"troot","tpore","Necrotic focus",.049)
        v = unit(a+.29)
        bead(s,.496*v.x,.496*v.y,.047,"granl","Aberrant growth")
        bead(s,.58*v.x,.58*v.y,.022,"opal","Aberrant growth")
    seat(s,0,0,.096,"violet","pink","Proliferation centre",.047,.236)
    for o in skins("troot"):
        if not o.name.startswith("tube"):
            continue
        pts = base._vnp(o)[0][1:-1].reshape(-1,12,3).mean(axis=1)
        middle = Vector(pts[len(pts)//2])
        pearl(middle,.068,"violet","Root ganglion",seg=14)
        pearl(middle+Vector((0,0,.045)),.035,"pink","Tendril spot",seg=12)


def erythrocyte(p, r, angle, tilt):
    """Biconcave, watertight disc with a raised rim on both faces."""
    o = base.sphere((0,0,0),r,material("blood"),seg=28)
    from mathutils import Euler
    rot = Euler((tilt,-.08,angle)).to_matrix()
    for v in o.data.vertices:
        x,y,z = v.co
        u = (x*x+y*y)/(r*r)
        v.co = Vector(p)+rot @ Vector((1.08*x,.89*y,z*(.19+.913*u)))
    named(o,"Erythrocyte","02  •  Flow")


def conduit(name):
    """Cutaway vessel. A continuous shell follows the rounded lumen on its inside and outside."""
    valve = name=="valve"
    radius = {"vessel":.293,"artery":.433,"valve":.281}[name]
    length = 1.172
    ax = Vector((1,0,0))
    def profile(x):
        return radius*(1+.065*cos(7*x)**5) if name=="artery" else (
            radius+.471*max(0,1-(x/.834)**2)**1.43 if valve else radius)
    def at(x,u,t=0):
        v = profile(x)
        return Vector((x,(v+t)*sin(u), (v+t)*cos(u)*(.598 if valve else 1)))
    # Shell is a closed strip. The top window shows the lumen, not a row of painted discs.
    bm = bmesh.new()
    grid = []
    end = 1.128 if not valve else 1.296
    steps = 42
    for i in range(61):
        x = length*(i/30-1)
        vtx = []
        for j in range(steps+1):
            u = end+(tau-2*end)*j/steps
            vtx.append(bm.verts.new(at(x,u)))
        for j in reversed(range(steps+1)):
            u = end+(tau-2*end)*j/steps
            vtx.append(bm.verts.new(at(x,u,-.091)))
        grid.append(vtx)
    for a,b in zip(grid,grid[1:]):
        for k in range(len(a)):
            j = (k+1)%len(a)
            f = bm.faces.new([a[k],b[k],b[j],a[j]])
            f.material_index = int(steps<k<len(a)-1)
    for row in (grid[0],grid[-1]):
        for j in range(steps):
            bm.faces.new([row[j],row[j+1],row[-j-2],row[-j-1]])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    named(base.obj_from_bm(bm,[material("wall"),material("inner")]),"Lumen","01  •  Vessel wall")
    for s in (-1,1):
        if valve:
            # Tubes and valve leaflets meet under a flexible shoulder.
            collar = ring((s*length,0,0),radius-.04,.062,"opal","Endothelium",ax,count=48)
            for vertex in collar.data.vertices:
                vertex.co.z *= .614
        else:
            ring((s*length,0,0),radius-.04,.071 if name=="artery" else .053,
                 "rose" if name=="artery" else "opal","Endothelium",ax,count=48)
            ring((s*(length-.044),0,0),radius+.006,.021,"aurum","Rim capillary",ax,count=40)
        trace([at(length*(i/14-1),s*end,-.03) for i in range(29)],.042 if valve else .036,
              "opal","Endothelial ridge",sides=12,per=2)
        if name=="artery":
            path = []
            for j in range(29):
                x = length*(j/14-1)
                path.append(at(x,s*(1.85+.246*cos(7*x)),.018))
            trace(path,.061,"aurum","Helical fibre",sides=12,per=3)
            for k in (-1,1):
                u = at(k*.556,s*1.174,.02)
                pearl(u,.067,"opal","Elastic body",seg=16)
                pearl(u+Vector((0,0,.048)),.031,"sun","Implant",seg=12)
    if name=="artery":
        for row in (-1,1):
            for i in range(3):
                erythrocyte((-.69+i*.596+.079*row,row*.158,-.013),.148,.23*row,.356)
    elif name=="vessel":
        for j in range(3):
            erythrocyte((-.663+.599*j,.023*cos(j*2.7),.009),.154,.079*j,.419*(-1)**j)
    else:
        for i in range(5):
            erythrocyte((-.834+.411*i,.032*(-1)**i,-.003),.138,.14*i,.379*(-1)**i)
        ring((0,0,.121),.736,.066,"jade","Annulus",count=72)
        ring((0,0,.173),.736,.028,"mint","Flexible seal",count=72)
        for side in (-1,1):
            g = "04  •  Leaflets"
            # A double-skin cusp attached to the full circumference of the annulus.
            def point(a,t):
                x = .706*sin(a)
                q = cos(a)
                arch = .703*q
                y = arch*(t+(1-t)*(.336+.039*cos(6*x)))
                z = .147+q*(.112*sin(pi*t)+.042*(1-t))
                return Vector((x,side*y,z))
            bm = bmesh.new()
            n_steps = 40
            strip = []
            for j in range(n_steps+1):
                a = (2*j/n_steps-1)*(pi*.5-.041)
                front = [point(a,k/12) for k in range(13)]
                row = front+[p-Vector((0,0,.052)) for p in reversed(front)]
                strip.append([bm.verts.new(p) for p in row])
            for a,b in zip(strip,strip[1:]):
                for i in range(len(a)):
                    j = (i+1)%len(a)
                    bm.faces.new([a[i],a[j],b[j],b[i]])
            for row in (strip[0],strip[-1]):
                for j in range(12):
                    bm.faces.new([row[j],row[j+1],row[-j-2],row[-j-1]])
            bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
            o = named(base.obj_from_bm(bm,material("silk")),"Semilunar valve",g)
            o["gate"] = True
            pts = [point((2*j/30-1)*1.53,0) for j in range(31)]
            trace(pts,.021,"aurum","Valve lip",sides=12,per=2,group=g)["gate"] = True
            for i in (-2,-1,0,1,2):
                pts = [point(.29*i*(1-.23*t),t) for t in (.05,.23,.49,.73,.92)]
                trace(pts,[.008,.015,.017,.007],
                      "opal","Valvular chord",group=g)["gate"] = True
            pearl((.71*side,0,.151),.075,"aurum","Commissure",seg=18,group=g)


def elite(name):
    """The four mite phenotypes have different profiles, not just different paint."""
    s = base.Surf([max(skins("inf"),key=lambda o:len(o.data.vertices))])
    group = "04  •  Adaptation"
    if name=="mite_armor":
        for sign in (-1,1):
            # Overlapping nacre shields. Each one has a raised keel and a dark lip.
            for j,(x,y,rad) in enumerate(((.424,.279,.192),(.163,.409,.262),(-.195,.471,.229),(-.492,.384,.219))):
                p,n = s.hit(x,sign*y)
                n = (n+Vector((0,.14*sign,.56))).normalized()
                pearl(p,rad,"scale","Pectoral plate",(1,.88,.53),n,20,group=group)
                q = n.to_track_quat("Z","Y")
                u = q @ Vector((rad,0,0))
                v = q @ Vector((0,rad*.81,0))
                a,b,c,d = p+u,p-u,p+v,p-v
                # Four closed folded faces form a convex shield.
                bm = bmesh.new()
                rim = [bm.verts.new(t+n*.044) for t in (a,c,b,d)]
                peak = bm.verts.new(p+n*rad*.82)
                back = bm.verts.new(p-n*.021)
                for k in range(4):
                    bm.faces.new((rim[k],rim[(k+1)%4],peak))
                    bm.faces.new((rim[k],rim[(k+1)%4],back))
                bmesh.ops.recalc_face_normals(bm,faces=bm.faces[:])
                shield = named(base.obj_from_bm(bm,material("armor")),"Nacre • scute",group)
                shield.data.polygons.foreach_set("use_smooth",[False]*8)
                pearl(p+n*rad*.81,.029,"sun","Keel stud",seg=12,group=group)
                trace([b+n*.046,p+n*rad*.824,a+n*.046],[.006,.015,.006],"electro","Keel",group=group)
    elif name=="mite_fast":
        for k in (-1,0,1):
            p = Vector((-.615,.224*k,.424))
            target = Vector((-1.58+.14*abs(k),k*.303,.368))
            socket = p.lerp(target,.279)
            ring(socket,.093,.027,"scale","Propulsor",target-p,count=28,group=group)
            ring(socket-Vector((.037,0,0)),.079,.02,"ice","Vent",target-p,count=20,group=group)
            named(base.crystal(p,target,.098,material("spindle"),material("ice"),sides=6,
                   split=.322,bulge=.914),"Stream fin",group)
            trace([socket+Vector((0,0,.068)),socket.lerp(target,.435)+Vector((0,0,.078)),
                   target],[.024,.018,.004],"ice","Wake filament",group=group)
        for k in (-1,1):
            vein(s,[(.489,k*.214),(.282,k*.274),(.128,k*.361),(-.17,k*.472)],
                 .041,"spindle","Race stripe",.42,group=group)
    elif name=="mite_split":
        for sign in (-1,1):
            for x,y,z in ((.538,.796,.174),(-.318,.766,.212)):
                p = Vector((x,y*sign,z))
                # Attach a budding cluster to the outer articulated foot.
                start = Vector((x*.819,sign*.561,.304))
                trace([start,p.lerp(start,.48)+Vector((0,0,.061)),p],
                      [.082,.061,.092],"shard","Brood pedicle",group=group)
                pearl(p,.155,"acid","Fission sac",seg=24,group=group)["brood"] = True
                for j in (-1,1):
                    q = p+Vector((j*.064,j*.047*sign,.119))
                    pearl(q,.062,"citrus","Twin",seg=16,group=group)["brood"] = True
                ring(p+Vector((0,0,.034)),.151,.017,"citrus","Pericarp",
                     normal=(.481,.07,1),count=24,group=group)["brood"] = True
    elif name=="mite_regen":
        # Suspended four-piece halo. Leave gaps around the crosses so they remain legible.
        for k in range(4):
            a = k*pi*.5
            d = unit(a)
            u = unit(a+pi/2)
            center_of_ring = Vector((-.042,0,.415))
            for r,thick,dye in ((1.179,.027,"pink"),(1.132,.013,"electrum")):
                pts = [center_of_ring+unit(a+.127+(pi/2-.254)*i/16)*r for i in range(17)]
                trace(pts,thick,dye,"Regeneration ring",sides=10,per=2,group=group)["halo"] = True
            at = center_of_ring+d*1.155
            pearl(at,.127,"socket","Shield bead",(1,1,.4),seg=20,group=group)["halo"] = True
            for v in (u,d):
                trace([at-.088*v+Vector((0,0,.046)),at+.088*v+Vector((0,0,.046))],
                      .031,"pink","Restoration marker",group=group)["halo"] = True
    else:
        raise KeyError(name)
