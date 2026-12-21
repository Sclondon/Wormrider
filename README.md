# Wormrider (placeholder name)

Be a giant sand worm in a desert 4160 m across that loops both ways (plains, a great erg of star dunes, linear dunes, sandstone
massifs in red rock country, a salt pan). Steer it by swiping, speed it up, dive (worm sense:
only vibrations), breach, and swallow what fits your mouth (people, prey, harvesters, smaller worms) to grow. Sand
storms roll through. Online: up to 10 players in one drop-in room, AI worms fill it; offline it plays alone with AI
worms. No rider any more (retired). No score, menus or story. Godot 4.8, GL Compatibility, Jolt, phone first (portrait), local
repo Sclondon/Wormrider. Started 2026-12-20.

## Controls

Gestures, nothing drawn on screen (the user's call); keys and a pad are extra. The mouse works as a finger.

| | Touch / mouse | Keys | Pad |
| --- | --- | --- | --- |
| Steer | a finger down anywhere, slid left or right (further turns harder) | A / D, Left / Right | left stick |
| Boost (hold) | a second finger down (right mouse button) | W, Up, Shift | right trigger |
| Dive under / back up | a quick flick down | S, Down | B |
| Breach (again after 3 s) | a quick flick up (also from a dive) | Space | A |

A slow drag only steers; only a quick short flick dives or breaches. Breach or dive with the head near a harvester to
swallow it.

## What is in it

- `scripts/main.gd` (on `main.tscn`): builds everything, reads input into the worm, moves the world back a whole
  square when the head leaves the repeating square of dunes.
- `scripts/desert.gd` (`Desert`): the desert from GameCommon `godot/sand`: one 768 m SandGround square repeating
  for ever, laid out as four biomes by a soft region map (`Biome`, `share`, `biome_at`): tall mixed dunes 3-13 m,
  short dunes 0.8-2.6 m, salt flats (painted DIRT + PACKED, the DIRT colour set to salt white), red sand with rocks.
  Heights are each biome's heights weighted by its share; SandWind breeze, sky, sun, haze; the web renderer's sun fix.
- `scripts/rocks.gd` (`Rocks`): mesas, spires and outcrops from `models/rocks.glb` in the red country, a MultiMesh
  per kind over the square and the eight round it, each with a convex collider; `push` turns worms (and the camera)
  aside at a rock.
- `scripts/props.gd` (`Props`): the harvesters (a 152 m ceramic halo on four legs, walking and working, a furrow
  from the stem, legs that turn worms aside) and the blade-winged flyers, a few at a time round the player
  (`models/harvester.glb`, `models/ornithopter.glb`, built by `tools/build_harvester.py`, `tools/build_ornithopter.py`).
- `scripts/wild_worms.gd` (`WildWorms`): three smaller wild worms in other skins, kept 160-420 m round the player:
  wander, dive, breach, steer clear of the player's worm and each other.
- `scripts/worm.gd` (`Worm`): the worm. (Also the wild ones, with `size`.) Every point of the body rides at
  the sand's height under it, at a riding depth (back out) or a diving depth (back just under), eased between; `breach()` throws it up in an arc. The 60 m body is laid along the path the head
  took, one bone every 2.5 m; spray off the bow, a furrow behind the tail, a ring of sand on leaving and landing; the
  three plates of its head fold back to open the mouth in the air.
- `scripts/gestures.gd` (`Gestures`): the touch and mouse gestures. `scripts/chase_camera.gd` (`ChaseCamera`):
  behind and above the head, in the worm's own radii.
- `scripts/people.gd` (`People`, the art agent's): small groups of suited people that wander, jog and run from worms.
- Retired, kept unused: `scripts/rider.gd` (`Rider`), `models/rider.glb`, `tools/build_rider.py` (the rider);
  `scripts/hud.gd` (`Hud`) and `scripts/pad_button.gd` (`PadButton`) (the on-screen buttons).
- `models/worm.glb` (and the wild skins `models/worm_skin_dusk.png`, `worm_skin_pale.png`) from `tools/build_worm.py`;
  `models/rocks.glb` from `tools/build_rocks.py`; `models/rider.glb` from `tools/build_rider.py` (both save their
  editable `.blend` in `art/`).

From GameCommon (copies, installed with `kit.sh install`): `godot/sand` (all of it) and `godot/character-controller`
(for the boy's model, `CharacterLook`, `Toon`; the Player and CharacterRig are installed but not used).

## Commands

```sh
G="/c/Program Files (x86)/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe"
B="/c/Program Files/Blender Foundation/Blender 4.3/blender.exe"
"$B" -b --factory-startup --python tools/build_worm.py [-- <picture folder>]    # the worm (+ pictures from all sides)
"$B" -b --factory-startup --python tools/build_rocks.py [-- <picture folder>]   # the rocks (+ pictures)
"$B" -b --factory-startup --python tools/build_rider.py [-- <picture folder>]   # the rider (+ pictures)
cp art/worm_skin.png models/worm_worm_skin.png                                   # after a worm rebuild (see CLAUDE.md)
"$G" --headless --path . --import
"$G" --headless --path . --audio-driver Dummy --fixed-fps 60 -s res://tests/smoke.gd </dev/null
"$G" --headless --path . --audio-driver Dummy -s res://tools/winding_check.gd </dev/null      # every .glb in models/ wound right
"$G" --path . --audio-driver Dummy --position 400,1500 --resolution 390x844 -s res://tests/shot.gd -- --out=<dir> [--wait=6] [--breach=3] [--name=x] [--at=x,z,yaw] [--wild] [--props]
node tools/web_perf.js build <out.txt> 390x844 3 30 perf=1                              # frame rate of the web build in the real Chrome (an iPhone; 1600x900 1 a desktop)
"$G" --path .                                                                    # play
```

## Tests

- `tests/smoke.gd`: the autopilot rides 40 s (weave, boost, breaches, a dive); PASSED if it covered 300 m, left
  the sand by 4 m, the rider stayed on, the body stayed within 0.6 m of its riding height wherever it was not in a
  breach, and the camera kept 1 m off the sand and outside the worm. Prints those numbers and how close a wild worm came.
- `tests/shot.gd`: one picture after a few seconds of the autopilot (`--breach=<s>` to breach at that time, `--at=x,z,yaw` to start
  somewhere, e.g. in a biome, `--wild` to put a wild worm breaching ahead, `--props` a harvester and a flyer ahead).
- Tests still owed are listed in `CLAUDE.md`.

## On the arcade

Open to everyone, featured (5), no scores, since site PR #302 (merged 2026-12-20, build `?v=8fe2548`), which also
put the online arena live on the site server (`/wormrider/ws`). The world loops again and the churn stays where the worm passed in PR #307 (`?v=18acb6d`). Before that a secret early-access cart (code WORM). Build
served from GitHub Pages: https://sclondon.github.io/Wormrider/build/index.html (repo Sclondon/Wormrider, public).
Cart added in site PR #291 (merged 2026-12-20), `?v=185271c`; second round (biomes, wild worms, new head,
harvesters and flyers) in PR #292, `?v=85b1486`; the three-plate head, bigger worms, new rocks and the swallow in PR #293; the desert people in PR #294; gestures,
no rider, the worm at 240 m, harvesters swallowed whole and no pop-in in PR #299. Export: `"$G" --headless --path . --export-release "Web"
build/index.html`; film: `tests/attract.gd` under Movie Maker at 480x810 (temporary `override.cfg`, deleted after),
three 16 s columns side by side.
