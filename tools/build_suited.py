"""Builds Wormrider's desert people: GameCommon's boy (models/boy_tp.glb, his skeleton and skin weights) dressed in
a desert suit of our own, for the people who run about the dunes (scripts/people.gd).

Run from the project root (Blender 4.3):
    blender -b --factory-startup --python tools/build_suited.py
    blender -b --factory-startup --python tools/build_suited.py -- <folder>     # and pictures from four sides

Writes models/suited.glb and the editable art/suited.blend (picture art/suited_colour.png, glow art/suited_glow.png).

The suit (Claude's design, 2026-12-20, after the coordinator's brief: pale matte ceramic-and-cloth layers like the
harvester, a smooth hood with a dark visor slit, trailing wraps; not any book's or film's desert suit):
- a close cloth suit the colour of grey sand over the whole body, wrapped in bands on the shins and forearms, with
  pale ceramic plates on the chest, the back, the shoulders, the forearms (bracers) and the shins; dark gloves and
  dark wrapped boots; a dark belt;
- a smooth ceramic hood over the whole head, no face: a dark visor slit across it with a thin line of turquoise light;
- a ceramic cowl round the neck where the hood meets the shoulders;
- three long pale cloth wraps: one from the back of the hood down past the waist, and one from each hip down the back
  of the leg to the calf, which swing with the legs.
Every piece is a mesh of its own named suit_*, on the boy's own bones (`boy`): the close suit and the hood are his
body, arms, feet and head grown outward (so they bend as he does), the cowl and the wraps are built here and weighted
along his bones. One material, one 512 picture (numpy) and its glow. CharacterRig poses it (or plays clips baked
from that, tools/bake_people.gd): nothing is keyed here.
"""

import math
import os
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import prop_kit as kit  # noqa: E402

SOURCE = os.path.join(ROOT, "models", "boy_tp.glb")
OUT_GLB = os.path.join(ROOT, "models", "suited.glb")
OUT_BLEND = os.path.join(ROOT, "art", "suited.blend")
PIC_COLOUR = os.path.join(ROOT, "art", "suited_colour.png")
PIC_GLOW = os.path.join(ROOT, "art", "suited_glow.png")

kit.ATLAS = 512
kit.CELL = 128
kit.PAD = 3
T = kit.Tile
TILES = {
    "torso": T(0, 0), "arm": T(1, 0), "leg": T(2, 0), "foot": T(3, 0),
    "hood": T(0, 1), "cowl": T(1, 1), "wrap": T(2, 1), "plain": T(3, 1),
}
GROW_BODY = 0.012
GROW_FEET = 0.016
HOOD_CENTRE = Vector((0.0, -0.012, 1.118))


# ---------------------------------------------------------------- from the boy

def grown(name, new_name, grow, smooth=0, scale=1.0, centre=None):
    """A copy of the boy's mesh `name`, every point pushed out along its normal by `grow` (after `smooth` passes
    of smoothing, and scaled about `centre`), keeping his weights."""
    src = bpy.data.objects[name]
    ob = src.copy()
    ob.data = src.data.copy()
    ob.name = new_name
    ob.data.name = new_name
    bpy.context.scene.collection.objects.link(ob)
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    for _ in range(smooth):
        bmesh.ops.smooth_vert(bm, verts=bm.verts, factor=0.6, use_axis_x=True, use_axis_y=True, use_axis_z=True)
    bm.normal_update()
    for v in bm.verts:
        co = v.co + v.normal * grow
        if centre is not None:
            co = centre + (co - centre) * scale
        v.co = co
    bm.to_mesh(ob.data)
    bm.free()
    return ob


def angle_u(dx, dfront):
    """0..1 round an axis, 0.5 straight ahead (the boy faces -Y), the seam behind."""
    return (math.atan2(dx, dfront) / (2 * math.pi)) + 0.5


def region_uv(ob, chooser):
    """UVs by projection: chooser(point) -> (tile, u, v) for each corner. Faces across the seam behind are pulled
    to one side of it."""
    me = ob.data
    uvl = me.uv_layers.active or me.uv_layers.new(name="UVMap")
    for poly in me.polygons:
        corners = []
        centre = sum((me.vertices[i].co for i in poly.vertices), Vector()) / len(poly.vertices)
        tile, _, _ = chooser(centre)
        for li in poly.loop_indices:
            co = me.vertices[me.loops[li].vertex_index].co
            _, u, v = chooser(co, tile)
            corners.append([li, u, v])
        us = [c[1] for c in corners]
        if max(us) - min(us) > 0.5:
            for c in corners:
                if c[1] < 0.5:
                    c[1] += 1.0
        for li, u, v in corners:
            uvl.data[li].uv = TILES[tile].uv(min(u, 1.0), v)


def body_chooser(co, tile=None):
    x, y, z = co
    if tile is None:
        if abs(x) > 0.17 and z > 0.8:
            tile = "arm"
        elif z < 0.6:
            tile = "leg"
        else:
            tile = "torso"
    if tile == "arm":
        u = angle_u(z - 0.895, -y)
        v = (abs(x) - 0.12) / 0.5
    elif tile == "leg":
        cx = 0.074 if x > 0 else -0.074
        u = angle_u(x - cx, -y)
        v = z / 0.62
    else:
        u = angle_u(x, -y)
        v = (z - 0.55) / 0.52
    return tile, u, min(max(v, 0.0), 1.0)


def feet_chooser(co, tile=None):
    x, y, z = co
    return "foot", 0.5 + x / 0.3, 0.5 - y / 0.3


def hood_chooser(co, tile=None):
    d = co - HOOD_CENTRE
    return "hood", angle_u(d.x, -d.y), min(max((co.z - 0.97) / 0.3, 0.0), 1.0)


# ---------------------------------------------------------------- built here

def strip(part, path, widths, side, thick=0.008):
    """A flat band along `path` (points), `widths` across it along `side`, `thick` through it: a closed solid."""
    rings = []
    for k, p in enumerate(path):
        a = path[max(k - 1, 0)]
        b = path[min(k + 1, len(path) - 1)]
        along = (b - a).normalized()
        across = (side - along * side.dot(along)).normalized()
        through = along.cross(across).normalized()
        w = widths[k] / 2
        t = thick / 2
        rings.append([p - across * w - through * t, p + across * w - through * t, p + across * w + through * t,
                      p - across * w + through * t])
    kit.loft(part, rings, TILES["wrap"], TILES["wrap"])


def smooth_path(points, per=4):
    out = []
    for i in range(len(points) - 1):
        p0 = points[max(i - 1, 0)]
        p1, p2 = points[i], points[i + 1]
        p3 = points[min(i + 2, len(points) - 1)]
        for s in range(per):
            t = s / per
            # Catmull-Rom
            out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t +
                              (-p0 + 3 * p1 - 3 * p2 + p3) * t * t * t))
    out.append(points[-1])
    return out


def blend(z, bands):
    """Weights by height: bands = [(z_top, bone), ...] from the top down; between two bands' heights the weight
    goes from one bone to the next."""
    if z >= bands[0][0]:
        return {bands[0][1]: 1.0}
    for (z0, b0), (z1, b1) in zip(bands, bands[1:]):
        if z1 <= z <= z0:
            f = (z0 - z) / (z0 - z1)
            f = f * f * (3 - 2 * f)
            return {b0: 1 - f, b1: f}
    return {bands[-1][1]: 1.0}


def to_object(part, name, arm, weights):
    kit.finish(part)
    me = bpy.data.meshes.new(name)
    part.bm.to_mesh(me)
    part.bm.free()
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    groups = {}
    for v in me.vertices:
        for bone, w in weights(v.co).items():
            if bone not in groups:
                groups[bone] = ob.vertex_groups.new(name=bone)
            if w > 0:
                groups[bone].add([v.index], w, "REPLACE")
    ob.parent = arm
    mod = ob.modifiers.new("skin", "ARMATURE")
    mod.object = arm
    return ob


def build_cowl(arm):
    part = kit.Part("suit_cowl")
    rings = [kit.ring(Vector((0, 0.004, z)), Vector((0, 0, 1)), rx, ry, n=16)
             for z, ry, rx in ((0.915, 0.18, 0.1), (0.95, 0.14, 0.095), (0.99, 0.095, 0.085), (1.03, 0.078, 0.076),
                               (1.055, 0.07, 0.07))]  # (ring: rx runs front to back, ry side to side)
    kit.loft(part, rings, TILES["cowl"], TILES["plain"])
    return to_object(part, "suit_cowl", arm, lambda co: blend(co.z, [(1.04, "neck"), (0.97, "chest")]))


def build_wraps(arm):
    obs = []
    # one from the back of the hood down past the waist
    part = kit.Part("suit_wrap_back")
    path = smooth_path([Vector((0.0, 0.098, 1.07)), Vector((0.006, 0.128, 0.96)), Vector((0.014, 0.112, 0.82)),
                        Vector((0.022, 0.118, 0.66)), Vector((0.03, 0.14, 0.52))])
    widths = [0.09 - 0.035 * k / (len(path) - 1) for k in range(len(path))]
    strip(part, path, widths, Vector((1, 0, 0)))
    obs.append(to_object(part, "suit_wrap_back", arm,
                         lambda co: blend(co.z, [(1.03, "head"), (0.98, "neck"), (0.86, "chest"), (0.72, "spine"),
                                                 (0.6, "hips")])))
    # one from each hip down the back of the leg
    for side, tag in ((1, "l"), (-1, "r")):
        part = kit.Part("suit_wrap_" + tag)
        path = smooth_path([Vector((side * 0.075, 0.082, 0.68)), Vector((side * 0.084, 0.098, 0.56)),
                            Vector((side * 0.086, 0.094, 0.42)), Vector((side * 0.084, 0.098, 0.28)),
                            Vector((side * 0.082, 0.118, 0.17))])
        widths = [0.06 - 0.025 * k / (len(path) - 1) for k in range(len(path))]
        strip(part, path, widths, Vector((1, 0, 0)))
        obs.append(to_object(part, "suit_wrap_" + tag, arm,
                             lambda co, t=tag: blend(co.z, [(0.64, "hips"), (0.5, "thigh_" + t), (0.36, "thigh_" + t),
                                                            (0.27, "shin_" + t)])))
    return obs


# ---------------------------------------------------------------- the picture

CLOTH = np.array([0.64, 0.59, 0.51])
CERAMIC = np.array([0.90, 0.87, 0.80])
DARK = np.array([0.22, 0.20, 0.19])
TEAL = np.array([0.45, 0.98, 0.92])


def cloth(S, T, rng, cells=8):
    h, w = S.shape
    return CLOTH * (0.92 + 0.12 * kit.vnoise(h, w, cells, cells, rng))[..., None]


def plate(rgb, mask, rng=None):
    rgb = np.where(mask[..., None], CERAMIC, rgb)
    return rgb


def outline(rgb, mask):
    """A dark engraved edge round a plate (where the mask's neighbours differ)."""
    edge = np.zeros_like(mask)
    edge[1:, :] |= mask[1:, :] != mask[:-1, :]
    edge[:, 1:] |= mask[:, 1:] != mask[:, :-1]
    return np.where(edge[..., None], rgb * 0.7, rgb)


def bands(S, T, every, slope=0.0):
    return np.abs((((T + S * slope) * every) % 1) - 0.5) > 0.43


def p_torso(S, T, rng):
    rgb = cloth(S, T, rng)
    front = np.abs(S - 0.5) < 0.17
    back = np.abs(S - 0.5) > 0.36
    chest = front & (T > 0.66) & (T < 0.9)
    backplate = back & (T > 0.62) & (T < 0.92)
    m = chest | backplate
    rgb = outline(plate(rgb, m), m)
    belt = (T > 0.08) & (T < 0.17)
    rgb = np.where(belt[..., None], DARK * 1.3, rgb)
    rgb = np.where((bands(S, T, 16) & ~m & ~belt & (T < 0.6))[..., None], rgb * 0.88, rgb)
    return rgb, None


def p_arm(S, T, rng):
    rgb = cloth(S, T, rng)
    top = np.abs(S - 0.5) < 0.3
    shoulder = (T < 0.2) & (np.abs(S - 0.5) > 0.0) & (np.cos((S - 0.25) * 2 * math.pi) > 0.1) & (T > 0.02)
    bracer = (T > 0.5) & (T < 0.76)
    m = shoulder | bracer
    rgb = outline(plate(rgb, m), m)
    rgb = np.where((bands(S, T, 12, 0.15) & (T > 0.2) & (T < 0.5))[..., None], rgb * 0.86, rgb)
    rgb = np.where((T > 0.79)[..., None], DARK, rgb)
    del top
    return rgb, None


def p_leg(S, T, rng):
    rgb = cloth(S, T, rng)
    shin = (np.abs(S - 0.5) < 0.2) & (T > 0.14) & (T < 0.46)
    knee = (np.abs(S - 0.5) < 0.13) & (T > 0.49) & (T < 0.57)
    m = shin | knee
    rgb = outline(plate(rgb, m), m)
    rgb = np.where((bands(S, T, 12, 0.2) & ~m & (T < 0.5))[..., None], rgb * 0.84, rgb)
    rgb = np.where((T < 0.12)[..., None], DARK * 1.2, rgb)
    return rgb, None


def p_foot(S, T, rng):
    h, w = S.shape
    rgb = DARK * (0.9 + 0.25 * kit.vnoise(h, w, 6, 6, rng))[..., None]
    rgb = np.where(bands(S, T, 10, 0.3)[..., None], rgb * 1.35, rgb)
    return rgb, None


def p_hood(S, T, rng):
    h, w = S.shape
    rgb = CERAMIC * (0.96 + 0.05 * kit.vnoise(h, w, 6, 6, rng))[..., None]
    glow = np.zeros(S.shape + (3,))
    visor = (np.abs(S - 0.5) < 0.15) & (T > 0.43) & (T < 0.51)
    rim = (np.abs(S - 0.5) < 0.165) & (T > 0.42) & (T < 0.52) & ~visor
    rgb = np.where(rim[..., None], rgb * 0.7, rgb)
    rgb = np.where(visor[..., None], np.array([0.07, 0.09, 0.1]), rgb)
    line = visor & (np.abs(T - 0.47) < 0.008) & (np.abs(S - 0.5) < 0.12)
    rgb = np.where(line[..., None], TEAL, rgb)
    glow = np.where(line[..., None], TEAL * 0.8, glow)
    ridge = (np.abs(S - 0.5) < 0.006) & (T > 0.56)
    rgb = np.where(ridge[..., None], rgb * 0.75, rgb)
    rgb = np.where((T < 0.2)[..., None], rgb * 0.92, rgb)
    return rgb, glow


def p_cowl(S, T, rng):
    h, w = S.shape
    rgb = CERAMIC * (0.95 + 0.05 * kit.vnoise(h, w, 6, 6, rng))[..., None]
    rgb = np.where((np.abs(T - 0.35) < 0.03)[..., None], rgb * 0.7, rgb)
    return rgb, None


def p_wrap(S, T, rng):
    h, w = S.shape
    pale = np.array([0.86, 0.81, 0.70])
    rgb = pale * (0.92 + 0.1 * kit.vnoise(h, w, 4, 10, rng))[..., None]
    rgb = np.where((np.abs(((T * 9) % 1) - 0.5) > 0.45)[..., None], rgb * 0.85, rgb)
    rgb = np.where((T > 0.9)[..., None], rgb * 0.8, rgb)
    return rgb, None


def p_plain(S, T, rng):
    return CERAMIC * np.ones(S.shape + (3,)), None


PAINTERS = [("torso", p_torso), ("arm", p_arm), ("leg", p_leg), ("foot", p_foot), ("hood", p_hood),
            ("cowl", p_cowl), ("wrap", p_wrap), ("plain", p_plain)]


# ---------------------------------------------------------------- the build

def build():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=SOURCE)
    arm = next(ob for ob in bpy.data.objects if ob.type == "ARMATURE")
    rng = np.random.default_rng(17)
    colour, glow = kit.paint_atlas([(TILES[k], fn) for k, fn in PAINTERS], rng)
    os.makedirs(os.path.dirname(PIC_COLOUR), exist_ok=True)
    img_c = kit.to_image("suited_colour", colour, PIC_COLOUR)
    img_g = kit.to_image("suited_glow", glow, PIC_GLOW)
    mat = kit.make_material("suit", img_c, img_g)

    body = grown("boy_body__bare", "suit_body", GROW_BODY)
    arms = grown("boy", "suit_arms", GROW_BODY)
    feet = grown("boy_feet__bare", "suit_feet", GROW_FEET)
    hood = grown("boy_head__mannequin", "suit_hood", 0.018, smooth=30, scale=1.1, centre=HOOD_CENTRE)
    region_uv(body, body_chooser)
    region_uv(arms, body_chooser)
    region_uv(feet, feet_chooser)
    region_uv(hood, hood_chooser)
    made = [body, arms, feet, hood, build_cowl(arm)] + build_wraps(arm)
    for ob in made:
        ob.data.materials.clear()
        ob.data.materials.append(mat)
        for poly in ob.data.polygons:
            poly.use_smooth = True
    # (everything of the boy's own goes: the suit is the whole figure)
    for ob in list(bpy.data.objects):
        if ob.type == "MESH" and ob not in made:
            bpy.data.objects.remove(ob)
    # inside-out check on the pieces built here (the grown ones keep the boy's own winding)
    bad = 0
    for ob in made:
        bm = bmesh.new()
        bm.from_mesh(ob.data)
        wrong, counted = kit.inside_out(bm)
        bm.free()
        closed = ob.name in ("suit_cowl", "suit_wrap_back", "suit_wrap_l", "suit_wrap_r")
        print("WINDING %s: %d of %d faces point in%s" % (ob.name, wrong, counted, "" if closed else " (open piece)"))
        if closed:
            bad += wrong
    os.makedirs(os.path.dirname(OUT_BLEND), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=OUT_BLEND)
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.gltf(filepath=OUT_GLB, export_format="GLB", use_selection=True, export_skins=True,
                              export_animations=False, export_yup=True, export_image_format="AUTO")
    tris = sum(sum(len(p.vertices) - 2 for p in ob.data.polygons) for ob in made)
    print("BUILT suited: %d pieces, %d triangles, %d faces of built pieces inside out" % (len(made), tris, bad))
    return arm, made


def pictures(folder, arm):
    os.makedirs(folder, exist_ok=True)
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.display.shading.light = "STUDIO"
    scene.display.shading.color_type = "TEXTURE"
    scene.render.resolution_x = 500
    scene.render.resolution_y = 700
    world = bpy.data.worlds.new("w")
    world.color = (0.55, 0.5, 0.45)
    scene.world = world
    cam_data = bpy.data.cameras.new("cam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = 1.45
    cam = bpy.data.objects.new("cam", cam_data)
    scene.collection.objects.link(cam)
    scene.camera = cam
    target = Vector((0, 0, 0.64))
    for name, at in (("front", (0, -4, 0.64)), ("back", (0, 4, 0.64)), ("side", (4, 0, 0.64)),
                     ("three_quarter", (2.6, -2.6, 1.6))):
        cam.location = Vector(at)
        cam.rotation_euler = (target - Vector(at)).to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = os.path.join(folder, "suited_%s.png" % name)
        bpy.ops.render.render(write_still=True)
        print("PICTURE", scene.render.filepath)


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    arm, made = build()
    if argv:
        pictures(argv[0], arm)
