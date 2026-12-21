"""Builds Wormrider's things to eat, and the lure beacon, from tiny to huge (the user, 2026-12-20: "And add more things
to eat"; the beacon after their ask for people who plant a device that draws the worm). All Claude's designs, our
own, in the austere far-future look of the harvester, the flyer and the suits: pale matte ceramic, dark joints, thin
lines of turquoise light.

Run from the project root (Blender 4.3):
    blender -b --factory-startup --python tools/build_prey.py -- <kind|all> [picture folder]

Kinds (sizes in metres as they stand in the game: nothing is scaled at run time):
- skimmer: a sand grazer, a flat ceramic lens shell on six thin legs, 2.3 long, 1.9 across the legs, 1.1 tall.
  Herds. Actions: idle, walk (0.6 s, 1.6 m/s), run (0.36 s, 5 m/s).
- delver: a burrowing armoured crawler, six overlapping banded plates and two prongs, 7.4 long, 2.2 wide. Comes up
  out of the sand, flees, dives. Actions: idle, crawl (1 s, 3 m/s).
- skiff: the suited people's sand skiff, a ceramic hull hovering half a metre up, a canopy, a swept fin sail; 8.4
  long, 3.4 wide, 4.6 tall. Action: hover (2 s).
- tripod: a survey walker, a lens pod on three legs with a glowing eye under it; 8.2 tall, feet 8 apart. Actions:
  idle (4 s), walk (1.5 s, 2.4 m/s).
- crawler: a car of a caravan, a long ceramic capsule on eight drum wheels, a glowing roof line and window bands;
  18.6 long, 9 wide, 7.6 tall. Action: roll (one turn of the wheels, 2.83 s, 4 m/s).
- colossus: a slow giant beast, a banded pale carapace on six column legs, a long low head, three tall glowing-tipped
  spines; about 54 long, 27 wide, 35 tall to the spine tips. Actions: idle (8 s, grazing), walk (5 s, 1.7 m/s).
- beacon: the lure beacon, a tuning-fork pylon of ceramic planted in the sand: a stem, a glowing collar, two tines
  with glowing tips; 5.8 tall. Action: beat (1 s: the tines struck apart, ringing down, the collar jumping).

Writes models/prey_<kind>.glb and art/prey_<kind>.blend; one shared atlas art/prey_colour.png and glow
art/prey_glow.png (one material per model, the same picture in all). Every part is a closed solid checked for
inside-out faces. Axes as prop_kit: Blender +Y is the front (Godot -Z), the ground at z = 0.
"""

import math
import os
import sys

import bpy
import numpy as np
from mathutils import Quaternion, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import prop_kit as kit  # noqa: E402

PIC_COLOUR = os.path.join(ROOT, "art", "prey_colour.png")
PIC_GLOW = os.path.join(ROOT, "art", "prey_glow.png")
X = Vector((1, 0, 0))
Y = Vector((0, 1, 0))
Z = Vector((0, 0, 1))
V = Vector

T = kit.Tile
TILES = {
    "shell": T(0, 0), "spine": T(1, 0), "hide": T(2, 0), "dark": T(3, 0),
    "eye": T(0, 1), "drum": T(1, 1), "band": T(2, 1), "cloth": T(3, 1),
    "glow": T(0, 2), "carapace": T(1, 2), "leghide": T(2, 2), "car": T(3, 2),
    "pod": T(0, 3), "glass": T(1, 3), "plain": T(2, 3), "hub": T(3, 3),
}

# ---------------------------------------------------------------- painting

IVORY = np.array([0.90, 0.87, 0.80])
HIDE = np.array([0.70, 0.60, 0.49])
DARK = np.array([0.21, 0.20, 0.20])
TEAL = np.array([0.45, 0.98, 0.92])
OCHRE = np.array([0.76, 0.62, 0.44])
VIOLET = np.array([0.40, 0.36, 0.40])


def noisy(base, S, rng, cells=(6, 6), amount=0.06):
    h, w = S.shape
    return base * (1 - amount + 2 * amount * kit.vnoise(h, w, cells[0], cells[1], rng))[..., None]


def lines(rgb, mask, k=0.74):
    return np.where(mask[..., None], rgb * k, rgb)


def p_shell(S, T, rng):
    rgb = noisy(IVORY, S, rng)
    rgb = lines(rgb, (np.abs(((T * 5) % 1) - 0.5) > 0.485))
    rgb = lines(rgb, np.abs(S - 0.25) < 0.004)
    belly = np.clip(np.cos((S - 0.75) * 2 * math.pi), 0, 1)
    rgb = rgb * (1 - 0.18 * belly)[..., None] + HIDE * (0.18 * belly)[..., None]
    return rgb, None


def p_spine(S, T, rng):
    """Ivory with a glowing line down the top (S 0.25) along the middle of the length."""
    rgb, _ = p_shell(S, T, rng)
    line = (np.abs(S - 0.25) < 0.018) & (T > 0.12) & (T < 0.88)
    edge = (np.abs(S - 0.25) < 0.032) & (T > 0.1) & (T < 0.9) & ~line
    rgb = lines(rgb, edge, 0.68)
    rgb = np.where(line[..., None], TEAL, rgb)
    glow = np.where(line[..., None], TEAL * 0.9, np.zeros(S.shape + (3,)))
    return rgb, glow


def p_hide(S, T, rng):
    rgb = noisy(HIDE, S, rng, (10, 10), 0.1)
    rgb = lines(rgb, np.abs(((T * 9 + 0.2 * np.sin(S * 12)) % 1) - 0.5) > 0.46, 0.85)
    return rgb, None


def p_dark(S, T, rng):
    return noisy(DARK, S, rng, (8, 8), 0.12), None


def p_eye(S, T, rng):
    """A flat cap: ivory with a dark slit across the middle and a line of light in it."""
    rgb = noisy(IVORY, S, rng)
    slit = (np.abs(T - 0.5) < 0.07) & (np.abs(S - 0.5) < 0.36)
    rgb = lines(rgb, (np.abs(T - 0.5) < 0.09) & (np.abs(S - 0.5) < 0.38) & ~slit, 0.7)
    rgb = np.where(slit[..., None], np.array([0.07, 0.08, 0.09]), rgb)
    line = slit & (np.abs(T - 0.5) < 0.02)
    rgb = np.where(line[..., None], TEAL, rgb)
    return rgb, np.where(line[..., None], TEAL * 0.9, np.zeros(S.shape + (3,)))


def p_drum(S, T, rng):
    rgb = noisy(DARK * 1.4, S, rng)
    bars = np.abs(((S * 12) % 1) - 0.5) < 0.18
    rgb = np.where(bars[..., None], IVORY * 0.8, rgb)
    return rgb, None


def p_band(S, T, rng):
    """Banded armour: ochre plates with dark joins across the length, a pale crest."""
    rgb = noisy(OCHRE, S, rng, (8, 8), 0.08)
    crest = np.clip(np.cos((S - 0.25) * 2 * math.pi), 0, 1) ** 3
    rgb = rgb * (1 - 0.5 * crest)[..., None] + IVORY * (0.5 * crest)[..., None]
    rgb = lines(rgb, np.abs(((T * 3) % 1) - 0.5) > 0.44, 0.6)
    belly = np.clip(np.cos((S - 0.75) * 2 * math.pi), 0, 1)
    rgb = rgb * (1 - 0.4 * belly)[..., None] + DARK * (0.4 * belly)[..., None]
    return rgb, None


def p_cloth(S, T, rng):
    rgb = noisy(np.array([0.86, 0.82, 0.73]), S, rng, (4, 10), 0.05)
    rgb = lines(rgb, np.abs(((T * 6) % 1) - 0.5) > 0.47, 0.86)
    return rgb, None


def p_glow(S, T, rng):
    return TEAL * np.ones(S.shape + (3,)), TEAL * np.ones(S.shape + (3,))


def p_carapace(S, T, rng):
    """S round the body (0.25 the top), T along it: pale ceramic plates over the back, hide below the waist."""
    rgb = noisy(IVORY * 0.96, S, rng, (8, 14), 0.06)
    rgb = lines(rgb, np.abs(((T * 7) % 1) - 0.5) > 0.48, 0.7)
    rgb = lines(rgb, (np.abs(((S * 10) % 1) - 0.5) > 0.485) & (np.cos((S - 0.25) * 2 * math.pi) > 0.1), 0.8)
    under = np.clip(-np.cos((S - 0.25) * 2 * math.pi) * 2.5 + 0.4, 0, 1)
    hide = noisy(VIOLET, S, rng, (10, 10), 0.1)
    rgb = rgb * (1 - under)[..., None] + hide * under[..., None]
    dust = np.clip(np.sin(S * 2 * math.pi) * -1, 0, 1)
    rgb = rgb * (1 - 0.12 * dust)[..., None] + OCHRE * (0.12 * dust)[..., None]
    return rgb, None


def p_leghide(S, T, rng):
    rgb = noisy(VIOLET * 0.95, S, rng, (8, 8), 0.1)
    rgb = lines(rgb, np.abs(((T * 14) % 1) - 0.5) > 0.44, 0.78)
    rgb = np.where((T > 0.86)[..., None], DARK * 1.2, rgb)
    return rgb, None


def p_car(S, T, rng):
    """The caravan car's body: ivory, a band of glowing windows along each side, seams."""
    rgb, _ = p_shell(S, T, rng)
    glow = np.zeros(S.shape + (3,))
    for c in (0.08, 0.42):
        band = (np.abs(S - c) < 0.03) & (T > 0.18) & (T < 0.82)
        rgb = lines(rgb, band, 0.25)
        win = band & (np.abs(((T * 14) % 1) - 0.5) < 0.32) & (np.abs(S - c) < 0.018)
        rgb = np.where(win[..., None], TEAL * 0.9, rgb)
        glow = np.where(win[..., None], TEAL * 0.7, glow)
    return rgb, glow


def p_pod(S, T, rng):
    """A revolved pod: S along the profile, T round it. A glowing band round the rim."""
    rgb = noisy(IVORY, S, rng)
    band = np.abs(S - 0.43) < 0.025
    rgb = lines(rgb, (np.abs(S - 0.43) < 0.04) & ~band, 0.6)
    rgb = np.where(band[..., None], TEAL, rgb)
    rgb = lines(rgb, np.abs(((T * 6) % 1) - 0.5) > 0.49, 0.75)
    return rgb, np.where(band[..., None], TEAL * 0.8, np.zeros(S.shape + (3,)))


def p_glass(S, T, rng):
    rgb = noisy(np.array([0.08, 0.10, 0.11]), S, rng, (4, 4), 0.2)
    sheen = np.clip(np.cos((S - 0.2) * 2 * math.pi), 0, 1) ** 6
    rgb = rgb + TEAL * 0.25 * sheen[..., None]
    return rgb, TEAL * 0.08 * sheen[..., None]


def p_plain(S, T, rng):
    return noisy(IVORY, S, rng), None


def p_hub(S, T, rng):
    """A wheel's face (projected flat): an ivory disc with dark spokes and a dark hub, so it is seen to turn."""
    rgb = noisy(IVORY * 0.9, S, rng)
    dx, dy = S - 0.5, T - 0.5
    r = np.sqrt(dx * dx + dy * dy)
    a = np.arctan2(dy, dx)
    spokes = (np.abs(((a / (2 * math.pi) * 5) % 1) - 0.5) < 0.09) & (r > 0.12) & (r < 0.4)
    rgb = lines(rgb, spokes, 0.45)
    rgb = lines(rgb, r < 0.1, 0.3)
    rgb = lines(rgb, np.abs(r - 0.44) < 0.015, 0.6)
    return rgb, None


PAINTERS = [("shell", p_shell), ("spine", p_spine), ("hide", p_hide), ("dark", p_dark), ("eye", p_eye),
            ("drum", p_drum), ("band", p_band), ("cloth", p_cloth), ("glow", p_glow), ("carapace", p_carapace),
            ("leghide", p_leghide), ("car", p_car), ("pod", p_pod), ("glass", p_glass), ("plain", p_plain), ("hub", p_hub)]


# ---------------------------------------------------------------- shapes

def along_y(name, bone, stations, tile, cap=None, n=10, x=0.0):
    """A closed body lofted along Y through stations (y, half width, half height, z of its middle)."""
    part = kit.Part(name, bone)
    rings = [kit.ring(V((x, y, zc)), Y, hw, hh, n=n) for y, hw, hh, zc in stations]
    kit.loft(part, rings, TILES[tile], TILES[cap] if cap else None)
    return part


def blob(name, bone, centre, r, tile, n=8, squash=1.0):
    """A small closed ellipsoid round `centre` (its length along Y)."""
    c = V(centre)
    st = [(c.y + r * math.cos(a), max(r * math.sin(a), 0.02 * r), max(r * math.sin(a), 0.02 * r) * squash, c.z)
          for a in (math.pi * 0.98, math.pi * 0.75, math.pi * 0.5, math.pi * 0.25, math.pi * 0.02)]
    return along_y(name, bone, st, tile, n=n, x=c.x)


def tube(name, bone, pts, radii, tile, cap=None, n=8):
    part = kit.Part(name, bone)
    kit.tube_path(part, [V(p) for p in pts], radii, n=n, tile=TILES[tile], cap_tile=TILES[cap] if cap else None)
    return part


def upright(name, bone, stations, tile, n=8):
    """A closed fin lofted up Z through stations (z, y of its middle, half chord along Y, half thickness along X)."""
    part = kit.Part(name, bone)
    rings = [kit.ring(V((0, y, z)), Z, hc, ht, n=n) for z, y, hc, ht in stations]
    kit.loft(part, rings, TILES[tile])
    return part


def revolved(name, bone, profile, tile, segments=16):
    part = kit.Part(name, bone)
    kit.revolve(part, profile, segments, TILES[tile])
    return part


# ---------------------------------------------------------------- keying

def key_action(arm, name, frames, pose):
    """An action of `frames` frames (30 a second): pose(t) for t in 0..1 gives {bone: (rotations, offset)}, the
    rotations a list of (armature axis, angle) applied in order, the offset an armature-space Vector or None. Every
    bone is keyed in every frame (identity where not named), so clips never leave a bone where another put it."""
    if arm.animation_data is None:
        arm.animation_data_create()
    act = bpy.data.actions.new(name)
    act.use_fake_user = True
    arm.animation_data.action = act
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="POSE")
    for pb in arm.pose.bones:
        pb.rotation_mode = "QUATERNION"
    for frame in range(frames + 1):
        t = frame / frames
        poses = pose(t)
        for pb in arm.pose.bones:
            rots, off = poses.get(pb.name, ([], None))
            m3 = pb.bone.matrix_local.to_3x3().inverted()
            q = Quaternion()
            for axis, ang in rots:
                q = q @ Quaternion((m3 @ axis).normalized(), ang)
            pb.rotation_quaternion = q
            pb.location = m3 @ off if off is not None else V((0, 0, 0))
            pb.keyframe_insert("rotation_quaternion", frame=frame)
            pb.keyframe_insert("location", frame=frame)
    bpy.ops.object.mode_set(mode="OBJECT")
    kit.stack_action(arm, act)
    return act


def bones_up(z=0.5):
    return ("body", V((0, -0.5, z)), V((0, 0.5, z)), None, Z, False)


TAU = 2 * math.pi


# ---------------------------------------------------------------- the kinds

def skimmer():
    legs = []
    parts = [along_y("shell", "body", [(-1.1, 0.06, 0.03, 0.72), (-0.9, 0.5, 0.17, 0.72), (-0.5, 0.78, 0.28, 0.74),
                                       (0.0, 0.84, 0.32, 0.76), (0.5, 0.72, 0.28, 0.76), (0.9, 0.42, 0.18, 0.74),
                                       (1.1, 0.06, 0.03, 0.72)], "spine", n=12),
             along_y("head", "body", [(0.95, 0.12, 0.1, 0.66), (1.1, 0.24, 0.17, 0.64), (1.3, 0.22, 0.15, 0.62),
                                      (1.42, 0.12, 0.08, 0.6)], "plain", cap="eye", n=8)]
    bones = [bones_up(0.7)]
    for i, y in enumerate((0.55, 0.0, -0.55)):
        for side, tag in ((1, "R"), (-1, "L")):
            hip = V((side * 0.62, y, 0.68))
            foot = V((side * 1.0, y + 0.1, 0.0))
            name = "leg_%s%d" % (tag, i)
            bones.append((name, hip, foot, "body", Y, False))
            parts.append(tube(name, name, [hip, hip.lerp(foot, 0.4) + V((side * 0.1, 0, 0.12)), foot],
                              [0.06, 0.045, 0.025], "dark", n=5))
            legs.append((name, i, side))

    def gait(amp, lift, bob):
        def pose(t):
            out = {"body": ([], V((0, 0, bob * math.sin(2 * TAU * t))))}
            for name, i, side in legs:
                ph = TAU * (t + (0.5 if (i + (side > 0)) % 2 else 0.0))
                swing = amp * math.sin(ph)
                up = lift * max(0.0, math.cos(ph))
                out[name] = ([(X, swing), (Y, -side * up)], None)
            return out
        return pose

    acts = [("idle", 60, lambda t: {"body": ([(X, 0.03 * math.sin(TAU * t))], V((0, 0, 0.02 * math.sin(TAU * t))))}),
            ("walk", 18, gait(0.35, 0.3, 0.03)),
            ("run", 11, gait(0.55, 0.45, 0.06))]
    return bones, parts, acts


def delver():
    bones, parts = [], []
    scale = [1.0, 1.0, 0.95, 0.85, 0.7, 0.52]
    prev = None
    segs = []
    for k, s in enumerate(scale):
        y = 2.6 - k * 1.15
        zc = 0.8 * s
        name = "seg_%d" % k
        bones.append((name, V((0, y + 0.6, zc)), V((0, y - 0.6, zc)), prev, Z, False))
        prev = name
        segs.append(name)
        st = [(y - 0.7, 0.62 * s, 0.48 * s, zc), (y - 0.5, 1.02 * s, 0.78 * s, zc), (y + 0.45, 1.1 * s, 0.84 * s, zc),
              (y + 0.75, 0.74 * s, 0.56 * s, zc)]
        if k == 0:
            st += [(y + 1.0, 0.4, 0.3, zc - 0.05)]
        parts.append(along_y(name, name, st, "band", cap="eye" if k == 0 else "dark", n=10))
    for side in (1, -1):
        parts.append(tube("prong", "seg_0", [(side * 0.45, 3.4, 0.55), (side * 0.65, 4.0, 0.4), (side * 0.3, 4.4, 0.28)],
                          [0.18, 0.11, 0.04], "shell", n=6))
    parts.append(along_y("tail", "seg_5", [(-3.5, 0.3, 0.22, 0.42), (-4.2, 0.18, 0.12, 0.36), (-4.8, 0.03, 0.03, 0.3)],
                         "band", n=8))

    def wave(amp_yaw, amp_pitch, lag):
        def pose(t):
            out = {}
            for k, name in enumerate(segs):
                ph = TAU * (t - lag * k)
                out[name] = ([(Z, amp_yaw * math.sin(ph)), (X, amp_pitch * math.cos(ph))], None)
            return out
        return pose

    acts = [("idle", 90, wave(0.03, 0.02, 0.1)), ("crawl", 30, wave(0.14, 0.05, 0.14))]
    return bones, parts, acts


def skiff():
    bones = [bones_up(1.0), ("fin", V((0, -2.6, 1.6)), V((0, -2.8, 3.0)), "body", Y, False)]
    parts = [along_y("hull", "body", [(-4.1, 0.25, 0.15, 1.0), (-3.7, 1.15, 0.48, 1.0), (-2.0, 1.6, 0.64, 1.0),
                                      (0.0, 1.7, 0.7, 1.0), (2.0, 1.42, 0.6, 1.0), (3.5, 0.8, 0.38, 1.0),
                                      (4.3, 0.08, 0.06, 1.0)], "spine", n=14),
             along_y("canopy", "body", [(-0.5, 0.08, 0.06, 1.55), (-0.2, 0.55, 0.36, 1.6), (0.8, 0.72, 0.48, 1.62),
                                        (1.7, 0.5, 0.32, 1.6), (2.1, 0.06, 0.05, 1.55)], "glass", n=10),
             upright("fin", "fin", [(1.45, -2.4, 1.2, 0.07), (2.4, -2.6, 1.0, 0.07), (3.4, -2.85, 0.7, 0.06),
                                    (4.3, -3.1, 0.38, 0.05), (4.65, -3.2, 0.08, 0.03)], "cloth", n=8)]
    for side in (1, -1):
        parts.append(blob("pod", "body", (side * 1.25, -3.1, 0.82), 0.32, "glow", n=6))
        parts.append(along_y("rail", "body", [(-3.2, 0.06, 0.06, 0.38), (-3.0, 0.14, 0.12, 0.36), (2.6, 0.14, 0.12, 0.36),
                                              (3.0, 0.06, 0.06, 0.38)], "dark", n=6, x=side * 1.1))

    def hover(t):
        return {"body": ([(Y, 0.04 * math.sin(TAU * t)), (X, 0.02 * math.sin(TAU * t + 1))],
                         V((0, 0, 0.12 * math.sin(TAU * t)))),
                "fin": ([(Z, 0.06 * math.sin(TAU * t * 2))], None)}

    return bones, parts, [("hover", 60, hover)]


def tripod():
    bones = [("body", V((0, 0, 6.4)), V((0, 0, 7.4)), None, Y, False)]
    parts = [revolved("pod", "body", [(0.05, 6.15), (0.9, 6.28), (1.6, 6.7), (1.85, 7.05), (1.5, 7.55), (0.7, 7.9),
                                      (0.05, 7.98)], "pod"),
             revolved("eye", "body", [(0.02, 5.75), (0.38, 5.84), (0.5, 6.05), (0.32, 6.24), (0.02, 6.28)], "glow", 10)]
    legs = []
    for i, a in enumerate((90, 210, 330)):
        d = V((math.cos(math.radians(a)), math.sin(math.radians(a)), 0))
        hip = d * 1.3 + V((0, 0, 6.6))
        knee = d * 3.3 + V((0, 0, 7.7))
        foot = d * 4.6
        up, lo = "leg_%d_upper" % i, "leg_%d_lower" % i
        bones += [(up, hip, knee, "body", Z, False), (lo, knee, foot, up, Z, False)]
        parts += [tube(up, up, [hip, knee], [0.24, 0.17], "shell", n=8),
                  blob("knee", up, knee, 0.28, "dark", n=6),
                  tube(lo, lo, [knee, knee.lerp(foot, 0.5) + d * 0.15, foot + V((0, 0, 0.12))], [0.15, 0.1, 0.05],
                       "dark", n=6)]
        legs.append((up, lo, d, i))

    def walk(t):
        out = {"body": ([], V((0, 0, 0.12 * math.sin(3 * TAU * t))))}
        for up, lo, d, i in legs:
            ph = (t - i / 3.0) % 1.0
            side = Z.cross(d)
            if ph < 1 / 3:              # swinging forward, lifted
                f = ph * 3
                fwd = -0.18 + 0.36 * (0.5 - 0.5 * math.cos(math.pi * f))
                lift = 0.25 * math.sin(math.pi * f)
            else:                        # on the ground, pushing back
                f = (ph - 1 / 3) * 1.5
                fwd = 0.18 - 0.36 * f
                lift = 0.0
            out[up] = ([(X, -fwd), (side, lift)], None)
            out[lo] = ([(side, -lift * 1.4)], None)
        return out

    def idle(t):
        return {"body": ([(Z, 0.25 * math.sin(TAU * t)), (X, 0.03 * math.sin(2 * TAU * t))], None)}

    return bones, parts, [("idle", 120, idle), ("walk", 45, walk)]


def crawler():
    bones = [bones_up(4.4)]
    parts = [along_y("body", "body", [(-9.1, 1.0, 0.8, 4.3), (-8.7, 3.4, 2.2, 4.4), (-7.6, 4.1, 2.6, 4.4),
                                      (7.0, 4.2, 2.7, 4.5), (8.4, 3.6, 2.3, 4.4), (9.3, 1.2, 0.9, 4.3)], "car", n=14),
             along_y("roof", "body", [(-6.4, 0.1, 0.1, 7.0), (-6.0, 0.32, 0.36, 7.05), (6.0, 0.32, 0.36, 7.05),
                                      (6.4, 0.1, 0.1, 7.0)], "glow", n=6),
             tube("coupler", "body", [(0, 8.8, 2.4), (0, 10.2, 2.4)], [0.35, 0.3], "dark", n=6),
             tube("hitch", "body", [(0, -8.8, 2.4), (0, -10.0, 2.4)], [0.45, 0.45], "dark", n=6)]
    wheels = []
    for side, tag in ((1, "R"), (-1, "L")):
        for i, y in enumerate((-6.2, -2.1, 2.1, 6.2)):
            name = "wheel_%s%d" % (tag, i)
            c = V((side * 3.9, y, 1.8))
            bones.append((name, c, c + V((side * 1.0, 0, 0)), "body", Z, False))
            part = kit.Part(name, name)
            kit.cylinder(part, c - V((0.62, 0, 0)), c + V((0.62, 0, 0)), 1.8, n=16, tile=TILES["drum"],
                         cap_tile=TILES["hub"])
            parts.append(part)
            wheels.append(name)

    def roll(t):
        out = {"body": ([(Y, 0.012 * math.sin(2 * TAU * t))], V((0, 0, 0.05 * math.sin(4 * TAU * t))))}
        for name in wheels:
            out[name] = ([(X, TAU * t)], None)
        return out

    return bones, parts, [("roll", 85, roll)]


def colossus():
    bones = [bones_up(16.0), ("head", V((0, 18, 13)), V((0, 24, 11)), "body", Z, False)]
    parts = [along_y("carapace", "body", [(-24.5, 2.0, 1.5, 15.0), (-21, 9, 6, 15.5), (-14, 12.5, 8.5, 16),
                                          (-4, 13.2, 9, 16.5), (6, 12, 8.5, 16.5), (14, 9, 6.5, 16), (19, 4, 3, 15.5),
                                          (20.5, 1, 1, 15)], "carapace", n=16),
             tube("head", "head", [(0, 17, 13.2), (0, 22, 11.6), (0, 27, 9.6), (0, 30.5, 8.6)], [4.2, 3.3, 2.4, 0.9],
                  "hide", cap="eye", n=12)]
    for side in (1, -1):
        parts.append(blob("eye", "head", (side * 2.15, 25.0, 10.7), 0.55, "glow", n=6))
    for k, y in enumerate((-12.0, 0.0, 11.0)):
        parts.append(tube("spine", "body", [(0, y, 24.6), (0, y - 1.5, 30), (0, y - 3.5, 34.2)], [0.6, 0.35, 0.14],
                          "shell", n=6))
        parts.append(blob("tip", "body", (0, y - 3.6, 34.4), 0.45, "glow", n=6))
    legs = []
    for i, y in enumerate((-12.0, 0.0, 12.0)):
        for side, tag in ((1, "R"), (-1, "L")):
            name = "leg_%s%d" % (tag, i)
            hip = V((side * 9.0, y, 10.5))
            foot = V((side * 12.0, y, 0.0))
            bones.append((name, hip, foot, "body", Y, False))
            parts.append(tube(name, name, [hip, V((side * 12.6, y, 6.0)), foot + V((0, 0, 0.2))], [2.7, 2.0, 2.5],
                              "leghide", n=10))
            legs.append((name, i, side))

    def walk(t):
        out = {"body": ([(Y, 0.015 * math.sin(TAU * t))], V((0, 0, 0.25 * math.sin(2 * TAU * t)))),
               "head": ([(Z, 0.05 * math.sin(TAU * t)), (X, 0.03 * math.sin(2 * TAU * t))], None)}
        for name, i, side in legs:
            ph = TAU * (t + (0.5 if (i + (side > 0)) % 2 else 0.0))
            out[name] = ([(X, 0.2 * math.sin(ph)), (Y, -side * 0.08 * max(0.0, math.cos(ph)))], None)
        return out

    def idle(t):
        graze = 0.5 - 0.5 * math.cos(TAU * t)
        return {"body": ([], V((0, 0, 0.15 * math.sin(2 * TAU * t)))),
                "head": ([(X, -0.3 * graze), (Z, 0.08 * math.sin(TAU * t))], None)}

    return bones, parts, [("idle", 240, idle), ("walk", 150, walk)]


def beacon():
    bones = [("base", V((0, 0, 0)), V((0, 0, 1)), None, Y, False),
             ("collar", V((0, 0, 1.6)), V((0, 0, 2.0)), "base", Y, False),
             ("tine_L", V((-0.2, 0, 3.1)), V((-0.5, 0, 5.6)), "base", Y, False),
             ("tine_R", V((0.2, 0, 3.1)), V((0.5, 0, 5.6)), "base", Y, False)]
    parts = [tube("stake", "base", [(0, 0, -1.0), (0, 0, 0.2), (0, 0, 3.0), (0, 0, 3.25)], [0.04, 0.22, 0.13, 0.2],
                  "shell", n=8),
             revolved("collar", "collar", [(0.17, 1.62), (0.34, 1.68), (0.36, 1.8), (0.3, 1.9), (0.17, 1.9)], "glow", 12),
             revolved("foot", "base", [(0.15, 0.0), (0.7, 0.02), (0.6, 0.16), (0.2, 0.42)], "dark", 12)]
    for side, tag in ((-1, "L"), (1, "R")):
        name = "tine_" + tag
        parts.append(tube(name, name, [(side * 0.05, 0, 3.1), (side * 0.42, 0, 3.5), (side * 0.5, 0, 4.6),
                                       (side * 0.46, 0, 5.55)], [0.13, 0.1, 0.08, 0.06], "shell", n=6))
        parts.append(blob("tip", name, (side * 0.46, 0, 5.62), 0.13, "glow", n=6))

    def beat(t):
        ring = 0.16 * math.exp(-5.0 * t) * math.cos(TAU * 6 * t)
        return {"tine_L": ([(Y, ring)], None), "tine_R": ([(Y, -ring)], None),
                "collar": ([], V((0, 0, 0.5 * math.exp(-7.0 * t) * math.sin(math.pi * min(t * 4, 1.0)))))}

    return bones, parts, [("beat", 30, beat)]


KINDS = {"skimmer": skimmer, "delver": delver, "skiff": skiff, "tripod": tripod, "crawler": crawler,
         "colossus": colossus, "beacon": beacon}


def build(kind, folder=None):
    kit.clean_scene()
    rng = np.random.default_rng(31)
    colour, glow = kit.paint_atlas([(TILES[k], fn) for k, fn in PAINTERS], rng)
    os.makedirs(os.path.dirname(PIC_COLOUR), exist_ok=True)
    img_c = kit.to_image("prey_colour", colour, PIC_COLOUR)
    img_g = kit.to_image("prey_glow", glow, PIC_GLOW)
    mat = kit.make_material("prey", img_c, img_g)
    bones, parts, acts = KINDS[kind]()
    arm = kit.make_armature(kind, bones)
    whole, report = kit.join_parts(kind + "_mesh", parts, arm, mat)
    bad = [(n, w, c) for n, w, c in report if w]
    for n, w, c in bad:
        print("INSIDE-OUT %s %s: %d of %d faces" % (kind, n, w, c))
    made = [key_action(arm, name, frames, pose) for name, frames, pose in acts]
    bpy.context.scene.frame_start = 0
    tris = kit.export(arm, whole, os.path.join(ROOT, "models", "prey_%s.glb" % kind),
                      os.path.join(ROOT, "art", "prey_%s.blend" % kind))
    co = [whole.matrix_world @ v.co for v in whole.data.vertices]
    lo = V((min(p.x for p in co), min(p.y for p in co), min(p.z for p in co)))
    hi = V((max(p.x for p in co), max(p.y for p in co), max(p.z for p in co)))
    print("BUILT %s: %d parts, %d triangles, %d parts inside out; x %.1f..%.1f, y %.1f..%.1f, z %.1f..%.1f; "
          "actions %s" % (kind, len(report), tris, len(bad), lo.x, hi.x, lo.y, hi.y, lo.z, hi.z,
                          [a.name for a in made]))
    if folder:
        mid = (lo + hi) / 2
        span = max(hi.x - lo.x, hi.y - lo.y, hi.z - lo.z) * 1.15
        far = span * 4
        views = [("front", (mid.x, mid.y + far, mid.z), mid, span), ("back", (mid.x, mid.y - far, mid.z), mid, span),
                 ("side", (mid.x + far, mid.y, mid.z), mid, span),
                 ("three_quarter", (mid.x + far * 0.6, mid.y + far * 0.6, mid.z + far * 0.45), mid, span)]
        moving = made[-1]
        n = int(moving.frame_range[1])
        kit.pictures(folder, kind, arm, moving, views, [0, n // 2])


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else ["all"]
    kinds = list(KINDS) if argv[0] == "all" else [argv[0]]
    for k in kinds:
        build(k, argv[1] if len(argv) > 1 else None)
