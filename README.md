# Wormrider (placeholder name)

Ride a giant sand worm across an open dune sea. Steer it, speed it up, take it under the sand and burst up out of it.
First playable only: no score, menus or story yet. Godot 4.8, GL Compatibility, Jolt, phone first (portrait), local
repo only (no remote yet). Started 2026-12-20.

## Controls

Every control is on screen; keys and a pad are extra.

| | Screen | Keys | Pad |
| --- | --- | --- | --- |
| Steer | the two arrow buttons, bottom left | A / D, Left / Right | left stick |
| Boost (hold) | the big double chevron, bottom right | W, Up, Shift | right trigger |
| Dive under / back up (toggle) | the wave with an arrow under it | S, Down | B |
| Breach (comes back after 3 s; its rim refills) | the arc above the boost | Space | A |

Several fingers at once work; a finger slid from one button to another moves the press with it.

## What is in it

- `scripts/main.gd` (on `main.tscn`): builds everything, reads input into the worm, moves the world back a whole
  square when the head leaves the repeating square of dunes.
- `scripts/desert.gd` (`Desert`): the dune sea from GameCommon `godot/sand` (SandDunes field of mixed dunes 3-13 m,
  wrapped; an endless SandGround 768 m square repeating; SandWind breeze), sky, sun, haze. Sets the web renderer's sun
  fix from the sand README.
- `scripts/worm.gd` (`Worm`): the worm. Head steered, sprung to the smoothed sand height at a riding depth (back out)
  or a diving depth (back just under); `breach()` throws it up in an arc. The 60 m body is laid along the path the head
  took, one bone every 2.5 m; spray off the bow, a furrow behind the tail, a ring of sand on leaving and landing; the
  mouth opens in the air.
- `scripts/rider.gd` (`Rider`): GameCommon's boy (1.3 times his size), turned out with `CharacterLook` and `Toon`,
  playing the Blender-keyed `ride` clip; two ropes stretched each frame from his fists to the worm's back.
- `scripts/chase_camera.gd` (`ChaseCamera`), `scripts/hud.gd` (`Hud`), `scripts/pad_button.gd` (`PadButton`: the
  drawn round buttons).
- `models/worm.glb` from `tools/build_worm.py`; `models/rider.glb` from `tools/build_rider.py` (both save their
  editable `.blend` in `art/`).

From GameCommon (copies, installed with `kit.sh install`): `godot/sand` (all of it) and `godot/character-controller`
(for the boy's model, `CharacterLook`, `Toon`; the Player and CharacterRig are installed but not used).

## Commands

```sh
G="/c/Program Files (x86)/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe"
B="/c/Program Files/Blender Foundation/Blender 4.3/blender.exe"
"$B" -b --factory-startup --python tools/build_worm.py [-- <picture folder>]    # the worm (+ pictures from all sides)
"$B" -b --factory-startup --python tools/build_rider.py [-- <picture folder>]   # the rider (+ pictures)
cp art/worm_skin.png models/worm_worm_skin.png                                   # after a worm rebuild (see CLAUDE.md)
"$G" --headless --path . --import
"$G" --headless --path . --audio-driver Dummy --fixed-fps 60 -s res://tests/smoke.gd </dev/null
"$G" --path . --audio-driver Dummy --position 400,1500 --resolution 390x844 -s res://tests/shot.gd -- --out=<dir> [--wait=6] [--breach=3] [--name=x]
"$G" --path .                                                                    # play
```

## Tests

- `tests/smoke.gd`: the autopilot rides 25 s (weave, boost, two breaches, a dive); PASSED if it covered 300 m, left
  the sand by 4 m, and the rider stayed on.
- `tests/shot.gd`: one picture after a few seconds of the autopilot (`--breach=<s>` to breach at that time).
- Tests still owed are listed in `CLAUDE.md`.

## On the arcade

Secret, early-access cart (no scores): type **WORM** into WaysideOS on scareathon.rip / waysidestation.com. Build
served from GitHub Pages: https://sclondon.github.io/Wormrider/build/index.html (repo Sclondon/Wormrider, public).
Cart added in site PR #291 (merged 2026-12-20), `?v=185271c`. Export: `"$G" --headless --path . --export-release "Web"
build/index.html`; film: `tests/attract.gd` under Movie Maker at 480x810 (temporary `override.cfg`, deleted after),
three 16 s columns side by side.
