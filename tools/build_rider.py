"""Builds Wormrider's rider: GameCommon's boy (models/boy_tp.glb, every slot of his look kept) posed riding the
# RETIRED (2026-12-20): the rider is gone from the game ("you should just be the worm itself"). Kept, unused.
worm, keyed in Blender as a looping action, with the two ropes he holds on by.

Run from the project root (Blender 4.3):
    blender -b --factory-startup --python tools/build_rider.py
    blender -b --factory-startup --python tools/build_rider.py -- <folder>     # and pictures from four sides

Writes models/rider.glb and the editable art/rider.blend.

The pose: standing on the worm's back as a surfer stands, feet apart, the left a little ahead, knees bent, leaning
back against two ropes that run from his fists down to the plates ahead of him. The action `ride` (48 frames at 24
a second, two seconds, looping) sways him: a bob in the knees, the body rolling a little side to side. His skeleton
is the boy's (CharacterRig would pose it in code; here nothing does but this clip). The rope is one
unskinned piece 1 m long (`rider_rope`) that the game stretches from each fist to the worm's back.

Forward is Blender -Y (Godot +Z, as the boy's model faces): the game turns him to face the way the worm goes.
"""

import math
import os
import sys

import bmesh
import bpy
from mathutils import Matrix, Quaternion, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
SOURCE = os.path.join(ROOT, "models", "boy_tp.glb")
OUT_GLB = os.path.join(ROOT, "models", "rider.glb")
OUT_BLEND = os.path.join(ROOT, "art", "rider.blend")
FRAMES = 48


def rx(deg):
    return Quaternion((1, 0, 0), math.radians(deg))


def ry(deg):
    return Quaternion((0, 1, 0), math.radians(deg))


def rz(deg):
    return Quaternion((0, 0, 1), math.radians(deg))


def toward(rest_dir, d):
    return Vector(rest_dir).rotation_difference(Vector(d).normalized())


def pose_at(t):
    """World rotations (applied to each bone's rest, about its own joint) and the hips' drop, at t (0..1 of the loop)."""
    w = 2 * math.pi * t
    bob = 0.025 * math.sin(2 * w)
    roll = 3.0 * math.sin(w)
    lean = -14.0 + 2.5 * math.sin(2 * w + 0.6)
    sway = ry(roll) @ rx(lean * 0.25)
    rot = {}
    rot["hips"] = ry(roll * 0.5) @ rx(6.0)
    rot["spine"] = ry(roll) @ rx(lean * 0.5)
    rot["chest"] = ry(roll) @ rx(lean)
    rot["neck"] = ry(roll * 0.6) @ rx(lean * 0.4)
    rot["head"] = ry(roll * 0.3) @ rx(-2.0)
    k = 1.0 + 0.12 * math.sin(2 * w)          # the knees give with the bob
    for side, s, flex, knee, splay in (("l", 1, -40.0, 72.0, -9.0), ("r", -1, -18.0, 62.0, 9.0)):
        thigh = ry(splay) @ rx(flex * k)
        shin = ry(splay) @ rx(flex * k + knee * k)
        rot["thigh_" + side] = thigh
        rot["seat_" + side] = thigh
        rot["shin_" + side] = shin
        rot["knee_" + side] = shin
        rot["foot_" + side] = rz(-s * 14.0)
        # arms: forward and down to the ropes, elbows a little bent
        upper = sway @ toward((s, 0, 0), (s * 0.32, -0.78, -0.42))
        fore = sway @ toward((s, 0, 0), (s * 0.1, -0.95, -0.2))
        twist = Quaternion(Vector((s * 0.1, -0.95, -0.2)).normalized(), math.radians(s * -80.0))
        rot["upper_arm_" + side] = upper
        rot["forearm_" + side] = twist @ fore
        rot["hand_" + side] = twist @ fore
        grip = twist @ fore
        for f in range(4):
            for j, amount in (("a", 55.0), ("b", 115.0), ("c", 160.0)):
                rot["finger%d%s_%s" % (f, j, side)] = grip @ ry(s * amount)
        rot["thumba_" + side] = grip @ ry(s * 25.0) @ rz(s * 20.0)
        rot["thumbb_" + side] = grip @ ry(s * 60.0) @ rz(s * 20.0)
    return rot, bob


# The bones in the order to pose them, each with the bone its joint rides on (its parent in this tree, not always
# in the skeleton: the boy's legs are all children of the hips).
TREE = [("hips", None), ("spine", "hips"), ("chest", "spine"), ("neck", "chest"), ("head", "neck")]
for _s in ("l", "r"):
    TREE += [("upper_arm_" + _s, "chest"), ("forearm_" + _s, "upper_arm_" + _s), ("hand_" + _s, "forearm_" + _s)]
    for _f in range(4):
        TREE += [("finger%da_%s" % (_f, _s), "hand_" + _s), ("finger%db_%s" % (_f, _s), "finger%da_%s" % (_f, _s)),
                 ("finger%dc_%s" % (_f, _s), "finger%db_%s" % (_f, _s))]
    TREE += [("thumba_" + _s, "hand_" + _s), ("thumbb_" + _s, "thumba_" + _s)]
    TREE += [("thigh_" + _s, "hips"), ("seat_" + _s, "hips"), ("shin_" + _s, "thigh_" + _s),
             ("knee_" + _s, "thigh_" + _s), ("foot_" + _s, "shin_" + _s)]


def solve(arm, t):
    """Each bone's matrix in the armature's space at t: its joint carried by its parent, turned as pose_at says."""
    rot, bob = pose_at(t)
    rest = {b.name: b.matrix_local.copy() for b in arm.data.bones}
    joint = {n: rest[n].to_translation() for n in rest}
    placed = {}
    for name, parent in TREE:
        j = joint[name]
        if parent is None:
            at = j + Vector((0, 0.04, 0))
        else:
            at = placed[parent] @ j
        q = rot.get(name, Quaternion())
        placed[name] = Matrix.Translation(at) @ q.to_matrix().to_4x4() @ Matrix.Translation(-j)
    # down onto his feet: the lower ankle where it stood
    low = min((placed["foot_l"] @ joint["foot_l"]).z, (placed["foot_r"] @ joint["foot_r"]).z)
    drop = Matrix.Translation((0, 0, joint["foot_l"].z - low + bob))
    return {n: drop @ m for n, m in placed.items()}, rest, joint


def build():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=SOURCE)
    for ob in list(bpy.data.objects):
        if ob.type == "MESH" and ob.parent is None:
            bpy.data.objects.remove(ob)
    arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    arm.name = "rider"
    # the action
    arm.animation_data_create()
    act = bpy.data.actions.new("ride")
    arm.animation_data.action = act
    bpy.ops.object.mode_set(mode="POSE")
    for pb in arm.pose.bones:
        pb.rotation_mode = "QUATERNION"
    for frame in range(1, FRAMES + 2):
        t = (frame - 1) / FRAMES
        mats, rest, joint = solve(arm, t)
        for name, _p in TREE:
            pb = arm.pose.bones[name]
            pb.matrix = mats[name] @ rest[name]
            bpy.context.view_layer.update()
        for name, _p in TREE:
            pb = arm.pose.bones[name]
            pb.keyframe_insert("location", frame=frame)
            pb.keyframe_insert("rotation_quaternion", frame=frame)
    bpy.ops.object.mode_set(mode="OBJECT")
    act.frame_range = (1, FRAMES + 1)

    # the rope: one piece 1 m long from y 0 to y 1 (Godot 0 to -1 on z), not skinned: the game stretches a copy from
    # each fist to the worm's back every frame (Rider.gd), which is the one thing here that must follow live
    mesh = bpy.data.meshes.new("rope")
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=6, radius1=0.014, radius2=0.014, depth=1.0)
    bmesh.ops.rotate(bm, verts=bm.verts, cent=(0, 0, 0), matrix=Matrix.Rotation(math.radians(-90), 3, "X"))
    bmesh.ops.translate(bm, verts=bm.verts, vec=(0, 0.5, 0))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    rope = bpy.data.objects.new("rider_rope", mesh)
    bpy.context.collection.objects.link(rope)
    mat = bpy.data.materials.new("rope")
    mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (0.16, 0.1, 0.06, 1.0)
    mesh.materials.append(mat)
    rope.hide_render = True

    os.makedirs(os.path.dirname(OUT_BLEND), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=OUT_BLEND)
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.gltf(filepath=OUT_GLB, export_format="GLB", use_selection=False, export_animations=True,
                              export_animation_mode="ACTIONS", export_skins=True, export_yup=True)
    print("BUILT rider: %d bones" % len(arm.data.bones))
    return arm


def pictures(folder, arm):
    os.makedirs(folder, exist_ok=True)
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.display.shading.light = "STUDIO"
    scene.display.shading.color_type = "MATERIAL"
    scene.render.resolution_x = 480
    scene.render.resolution_y = 480
    # show only his plain turn-out: one of each slot
    for ob in bpy.data.objects:
        if ob.type == "MESH" and "__" in ob.name:
            ob.hide_render = not (ob.name.endswith("__base") or ob.name.endswith("__sculpt"))
            if ob.name.startswith("boy_face__"):
                ob.hide_render = True
        if ob.name in ("boy_cap",):
            ob.hide_render = True
    cam_data = bpy.data.cameras.new("cam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = 2.4
    cam = bpy.data.objects.new("cam", cam_data)
    scene.collection.objects.link(cam)
    scene.camera = cam
    centre = Vector((0, -0.5, 0.5))
    for name, d in (("front", (0, -1, 0.15)), ("back", (0, 1, 0.25)), ("left", (1, 0, 0.1)), ("right", (-1, 0, 0.1)),
                    ("top", (0.01, 0.0, 1))):
        scene.frame_set(1)
        dv = Vector(d).normalized()
        cam.location = centre + dv * 6.0
        cam.rotation_euler = (-dv).to_track_quat("-Z", "Y" if name == "top" else "Y").to_euler()
        scene.render.filepath = os.path.join(folder, "rider_%s.png" % name)
        bpy.ops.render.render(write_still=True)
        print("PICTURE", scene.render.filepath)


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    arm = build()
    if argv:
        pictures(argv[0], arm)
