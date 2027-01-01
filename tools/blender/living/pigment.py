"""HEMOWORKS pigment library. Linear point colours travel with the mesh and into glTF."""
import bpy
import numpy as np
import make_sprites as base

# Name, shadow / midtone / pearl, emissive tint and strength, surface.
DYES = {}


def dye(names, dark, main, light, glow=None, power=0, finish="gel"):
    for name in names.split():
        DYES[name] = (dark, main, light, glow or main, power, finish)


# Auricles, gill fields and shared lab glass.
dye("heart", "8b1846", "ed2358", "ff8496", "ff3f3d", .045)
dye("coronary", "520d46", "a7124c", "e24459", "fa1a41", .035, "lacquer")
dye("node amber", "e44134", "ff912a", "fff2aa", "ffac32", 1.65, "light")
dye("aurum", "872543", "f57341", "ffce6c", "ff632e", .24, "foil")
dye("opal", "cd626d", "fea68d", "ffe3c3", "ffb56b", .18, "lacquer")
dye("alv", "332c92", "2371e2", "6be9fa", "28adff", .055)
dye("bron milk", "764180", "ffd2c6", "fff8e2", "ffd9b2", .11, "lacquer")
dye("ltip ice", "2e87cc", "74f7ff", "d3fffa", "6be9ff", 1.0, "light")
dye("azure", "202d90", "2652ab", "30becf", "1746d1", .06, "lacquer")
dye("aqua", "1550b4", "19c6d9", "8bfaff", "19dfff", .21, "lacquer")
dye("sun", "fb7745", "ffd687", "fff5c3", "ffe2ae", 1.5, "light")
dye("rose", "721348", "d8275f", "ff7790", "ff2155", .12, "lacquer")
dye("pink", "ce2072", "fa579d", "ffb1e3", "ff5395", 1.2, "light")
dye("mint", "086879", "2bdeb4", "b2ffe3", "3dfad2", .52, "light")
dye("jade", "0e465f", "09988b", "5ce8af", "13a687", .12, "lacquer")
dye("citrus", "706414", "bbd33a", "fffba1", "f0de24", .23, "lacquer")
dye("violet", "3b164c", "923797", "e791e9", "bd35d3", .09, "lacquer")
dye("iris", "563ba4", "b585fe", "edd0ff", "bb8eff", .62, "light")

# Infection. Near-black amethyst sockets make the emissive tips readable at 24 px.
dye("inf", "170c35", "37175e", "8341b6", "8121ad", .025, "lacquer")
dye("socket", "0b102b", "201339", "502483", "490779", .04, "foil")
dye("shard", "240b4c", "572491", "c17cfc", "8826fc", .13, "facet")
dye("inftip", "631094", "b939fd", "ffb2fa", "d339ff", .63, "facet")
dye("eye", "bb145a", "ff307a", "ff9fdb", "ff1e77", 2.4, "light")
dye("phhead", "230f49", "7435ac", "d689ff", "722db0", .22, "facet")
dye("phcore", "561189", "ff539f", "fff067", "ff47bc", 1.9, "light")
dye("electrum", "5d135e", "db377e", "ffa7c8", "f8509d", .45, "foil")
dye("electro", "47159a", "9976ff", "d2fcff", "748bff", .57, "facet")

STYLE = {
    # roughness, coat, coat roughness, subsurface, metallic, coloured edge
    "gel":     (.31, .75, .108, .27, .02, .48),
    "lacquer": (.28, .52, .12, .09, .04, .23),
    "foil":    (.27, .38, .12, 0, .48, .17),
    "facet":   (.22, .39, .09, 0, .31, .29),
    "light":   (.20, .49, .10, .03, 0, .21),
}


def linear(h):
    return np.array(base.hexc(h)[:3])


def shader(mat, key):
    """Readable node layout. No external images, world-space tricks or baked-in highlights."""
    lo, mid, hi, glow, strength, finish = DYES[key]
    rough, coat, sheen, scatter, metal, rim = STYLE[finish]
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    def node(typ, label, x, y):
        n = nt.nodes.new("ShaderNode" + typ)
        n.label = label
        n.location = (x, y)
        return n

    link = nt.links.new
    out = node("OutputMaterial", "Material", 530, 400)
    bs = node("BsdfPrincipled", "Culture  /  " + finish, 170, 400)
    link(bs.outputs[0], out.inputs[0])
    mat.diffuse_color = (*linear(mid), 1)
    mat.roughness = rough
    mat.metallic = metal
    mat["finish"] = finish
    mat["light"] = list(linear(glow) * strength)
    base._set(bs, "Metallic", metal)
    base._set(bs, "Roughness", rough)
    base._set(bs, "Specular IOR Level", .42)
    base._set(bs, "Coat Weight", coat)
    base._set(bs, "Coat Roughness", sheen)
    base._set(bs, "Coat IOR", 1.4)
    base._set(bs, "Subsurface Weight", scatter)
    base._set(bs, "Subsurface Scale", .052)
    base._set(bs, "Subsurface Radius", (.65, .38, .31))
    color = node("VertexColor", "Pigment  /  point colour", -900, 460)
    color.layer_name = "Pigment"
    if finish in ("gel", "lacquer", "foil"):
        ao = node("AmbientOcclusion", "Creases", -900, 270)
        ao.samples = 4
        ao.inputs["Distance"].default_value = .135
        shade = node("MapRange", "Depth", -690, 410)
        shade.inputs["To Min"].default_value = .36
        link(ao.outputs["AO"], shade.inputs[0])
        tint = node("MixRGB", "Depth dye", -360, 480)
        tint.blend_type = "MULTIPLY"
        tint.inputs[0].default_value = .86
        link(color.outputs[0], tint.inputs[1])
        link(shade.outputs[0], tint.inputs[2])
        link(tint.outputs[0], bs.inputs["Base Color"])
    else:
        link(color.outputs[0], bs.inputs["Base Color"])
    # Independent emissive Fresnel. The real lights supply the sharp reflection shapes.
    facing = node("LayerWeight", "Film", -890, -30)
    facing.inputs["Blend"].default_value = .49
    power = node("Math", "Edge", -670, -30)
    power.operation = "POWER"
    power.inputs[1].default_value = 2.35
    link(facing.outputs["Facing"], power.inputs[0])
    silk = node("MixRGB", "Iridescent rim", -370, -10)
    silk.blend_type = "ADD"
    silk.inputs[1].default_value = (*linear(glow) * strength, 1)
    silk.inputs[2].default_value = (*((linear(hi) * .68 + np.array((.09, .12, .32))) * rim), 1)
    link(power.outputs[0], silk.inputs[0])
    link(silk.outputs[0], bs.inputs["Emission Color"])
    bs.inputs["Emission Strength"].default_value = 1.0
    if finish == "gel":
        tex = node("TexCoord", "Local space", -890, -310)
        noise = node("TexNoise", "Cytoplasm", -650, -340)
        noise.inputs["Scale"].default_value = 19
        noise.inputs["Detail"].default_value = 2
        bump = node("Bump", "Subtle grain under coat", -330, -310)
        bump.inputs["Strength"].default_value = .105
        bump.inputs["Distance"].default_value = .009
        link(tex.outputs["Generated"], noise.inputs["Vector"])
        link(noise.outputs["Fac"], bump.inputs["Height"])
        link(bump.outputs["Normal"], bs.inputs["Normal"])
    return mat


def paint(o, name, key):
    """Apply soft pigment variation on the real surface. All animation uses rest-pose coordinates."""
    me = o.data
    xyz, n = base._vnp(o)
    x, y, z = xyz.T
    lo, mid, hi, glow, strength, finish = DYES[key]
    h = (z - z.min()) / max(.001, np.ptp(z))
    # Dark edge and saturated side, a lighter cap. No dependence on viewing angle.
    small = np.sin(11*x + 7*y + 5*z) * np.cos(9*y - 15*z + 3*x)
    broad = np.sin(5.15*x + 3.3*y - 1.68*z + .67*np.sin(7*y)) * np.sin(3.35*y - 2.19*z)
    v = h * .53 + .24 + n[:, 2] * .105 + n[:, 1] * .045 - n[:, 0] * .034
    if finish == "gel":
        v -= .018
        v += .134 * broad + .067 * small + .028 * np.sin(18*y + 5*np.sin(4*x + 1.8*z))
    if finish == "facet":
        v = .13 + .77 * h
    if key == "pump" and me.attributes.get("groove"):
        depth = np.empty(len(x), dtype="f")
        me.attributes["groove"].data.foreach_get("value", depth)
        v -= .41 * depth
    if key == "heart":
        v += .17 * np.exp(-6 * (x*x + (y-.25)**2))
        v -= .095 * np.exp(-90 * (y - .21 + .11 * x*x)**2)
    if key in ("inf", "shard", "plate"):
        v -= .10
    v = np.clip(v, 0, 1)[:, None]
    l, m, u = map(linear, (lo, mid, hi))
    c = l + np.minimum(v / .61, 1) * (m-l) + np.maximum((v-.61) / .39, 0) * (u-m)
    attrs = me.color_attributes
    layer = attrs.new(name="Pigment", type="FLOAT_COLOR", domain="POINT")
    layer.data.foreach_set("color", np.column_stack((c, np.ones(len(c)))).astype("f").ravel())
    attrs.active_color_index = attrs.find("Pigment")
    attrs.render_color_index = attrs.active_color_index
    me.update()

# The warm factory line.
dye("mesentery", "671326", "a32422", "e46420", "ff7521", .12)
dye("colon", "8b2731", "ed642e", "ffb25c", "ff7c26", .095)
dye("ileum", "a13d19", "f89328", "ffdb75", "ffc144", .12)
dye("liver", "472279", "aa53d7", "e3a8ff", "b45cff", .045)
dye("gall duct", "618208", "a3d014", "fbff82", "d3fc51", .19, "lacquer")
dye("mem", "aa334e", "f77865", "ffcfaa", "ff7c60", .076)
dye("memrim channel", "731e42", "e44c5a", "ffa780", "fa5d4a", .06, "lacquer")
dye("memrin lipid", "af4866", "ffac94", "fff0d6", "ffccc4", .24, "lacquer")
dye("memnuc", "ad1f4a", "eb4656", "ff856c", "ff3420", .14)
dye("mempore memnucl", "f05c1d", "ffa955", "ffedb9", "ffbb61", 1.4, "light")
dye("pump", "7c1936", "f05045", "ff9980", "ff4028", .12)
dye("valve leaf", "b02c37", "ff9971", "ffebbb", "ff9180", .14, "lacquer")
dye("core", "d81d1f", "ff653a", "ffdb50", "ff790a", 1.64, "light")
# The defence line.
dye("mast", "79144c", "dc2366", "ff86b3", "ff1272", .05)
dye("granl", "8c2c56", "ff4697", "ffd6ba", "ff5778", .48, "light")
dye("mnuc", "990c62", "fb4a9d", "ffb6e4", "ec3399", .17, "lacquer")
dye("plasma", "063768", "109b9a", "64e9c5", "00b0c1", .073)
dye("pnuc", "112868", "114e92", "2fb8c8", "0988c4", .11, "lacquer")
dye("ab", "33607a", "72ebca", "ecffe2", "7cffdd", .057, "lacquer")
dye("spoke abtip", "32b798", "adffce", "fffdea", "b6ffd8", .89, "light")
dye("lymph", "157367", "6ec449", "d1f383", "78e02a", .077)
dye("knob nnuc", "a23212", "f98909", "fff56c", "ff9311", .52, "light")
dye("dend soma", "a62430", "ff7700", "ffcf46", "fc7200", .087)
dye("pearl", "125574", "18cb95", "a2ffd9", "4fcf95", .073)
dye("snuc", "08424b", "029480", "46ecac", "06b795", .084, "lacquer")
dye("seam", "129181", "80ebd7", "e0fff8", "80ffe6", 1.42, "light")
dye("macro", "422889", "8e64e9", "d6adff", "8255e0", .065)
dye("mnucl", "392577", "794ac1", "bc75ed", "7f39dc", .082, "lacquer")
dye("prey", "171344", "41185b", "8d59c6", "6011b3", .05, "facet")
dye("preyg vac1", "962387", "e153ba", "ff95f6", "e72fa4", .74, "facet")
dye("vac2", "bd6631", "ffac70", "fffacd", "f99c1a", .75, "light")
dye("cbase", "8f2441", "cc4630", "ff9a37", "ff7222", .06)
dye("cgold", "a42c28", "f67622", "ffb94e", "ff7d32", .14)
dye("stave", "aa3842", "f9a263", "ffe893", "ffa930", .21, "lacquer")
dye("cpore", "c22a19", "fd6723", "ffeb98", "ff9849", 1.15, "light")
dye("spleen", "550d40", "a80e44", "e43b6e", "f71347", .045)
dye("nk", "930449", "f82c70", "ff8397", "fd1757", .074)
dye("spike", "a50a60", "fd3284", "ff90d9", "ff259a", .28, "lacquer")
dye("nktip", "f6538b", "ff8eca", "fffbfd", "ffa9ee", 1.56, "light")
dye("plate", "2e0c52", "562380", "ba5ef4", "681abc", .044, "lacquer")
dye("pod", "321459", "8738ca", "ce9ff6", "8a34dd", .11)
dye("spore", "6b32ba", "dda6fc", "ffe4ff", "d88eff", 1.1, "light")
dye("root", "210a4c", "522982", "b573ea", "9120dd", .057, "lacquer")
dye("pore", "4f0e70", "a256fb", "ffccf6", "e352ed", 1.18, "light")
dye("tumor", "5a115d", "ba296b", "fc8faf", "fc1466", .081)
dye("troot", "300644", "81256d", "da63e5", "db19a3", .05, "lacquer")
dye("tpore", "a91582", "fb2c93", "ffaecc", "ff3f97", 1.3, "light")

# The cutaway vessel kit and the four elite phenotypes.
dye("wall", "66103b", "ca2157", "fc9782", "ff315e", .052)
dye("inner", "4d083c", "a21543", "d73548", "ee2342", .044, "lacquer")
dye("blood", "690b2f", "d80e29", "ff513c", "eb1607", .12, "lacquer")
dye("silk", "492863", "a871c5", "fbd5f7", "bb85fa", .10)
dye("armor", "303356", "647eb8", "d5e6ff", "79b5ea", .026, "foil")
dye("scale", "191941", "2e3c81", "8ba9ed", "4234af", .05, "foil")
dye("spindle", "215b8f", "15a1cf", "69ffff", "05b5ff", .7, "facet")
dye("acid", "266638", "71cc15", "edfa4d", "a5ff19", .47, "lacquer")
