# Wormrider: notes for the next session

Read `README.md` first (controls, files, commands). Placeholder name.

## The user's brief, in their words

"Lets make a sand worm riding godot project, we already have a sand dune and shader system" (2026-12-20). That is the
whole brief. The "sand dune and shader system" is GameCommon `godot/sand`; it is installed, not rewritten.

## Claude's picks (2026-12-20), not the user's: any may change

- The name **Wormrider** (placeholder), the folder; public repo Sclondon/Wormrider (Pages from main /).
- The cart (coordinator's defaults, 2026-12-20, after the user's "Put it on the arcade so I can test"): secret,
  code WORM, early access, no scores, phone, 9:16; tagline "Ride a sand worm."
- Godot 4.8 (what is installed), GL Compatibility, Jolt, **phone first** (portrait 390x844, then landscape and desktop),
  every control on screen with keys and a pad as extras.
- First playable scope: ride, steer, boost, dive, breach. No score, menus, story, sounds or other props.
- The worm's design: 60 m long, 3 m in radius, armour plates 1.8 m long overlapping backwards, a collar, a three-petal
  mouth with teeth, weathered ochre. Not any film's worm. Speeds: 19 m/s cruising, 32 boosting; turns 0.75 rad/s.
- The rider stands surfer-style on the worm's back holding two ropes (Dune's riders stand; the ropes are what he holds
  on by). He is GameCommon's boy at 1.3 times his size, in a fixed placeholder turn-out (bowl cut, mannequin face,
  shirt, dark trousers and braces).
- Diving keeps the rider on: the worm's back runs just under the sand and he skims on it to the ankles.
- Breach: up at 17 m/s (22 from a dive), gravity 16, 3 s to come back; the mouth opens in the air.
- The dunes: one 768 m square of mixed dunes repeating for ever; the world is moved back a square when the head leaves it.
- Button symbols and look: dark discs with a sand-gold rim, drawn in code (no font glyphs, no words).

## Decisions

### The worm is one skinned mesh on unparented spine bones, laid along the head's path (Claude's pick)

- **What:** `tools/build_worm.py` makes one mesh weighted to 25 spine bones 2.5 m apart that have no parent bone, plus
  three lip bones under the head bone. Each frame `Worm._pose` sets every spine bone straight in the skeleton's space
  from the frame at that distance back along the path (pose = S^-1 * W_i * F_i^-1 * Rest_i). The mouth is the Blender
  action `gape`, held at a point of its length (`AnimationPlayer.seek`); its spine tracks (if any) are dropped at load.
- **Why:** the user's rules: "Characters are animated in Blender", "Models in Blender", code only for what must react
  live. The body following the path is the live part; the mouth opening is a keyed clip.
- **Best practice:** follow-the-leader path sampling with a bone chain (the usual way snakes, centipedes and trains are
  done; GameCommon's giant-worm and centipede and Warren's sandworm lay segments along the head's trail the same way).
  Unparented bones avoid walking a parent chain to set world poses.
- **Alternatives:** a MultiMesh of rigid segments (Warren's sandworm, GameCommon giant-worm: cheaper to bend, but the
  joints show as separate rings); bending in a vertex shader (fast, but a shader of its own, against the
  textures-not-shaders rule).
- **Not reused:** Warren's `SandWorm` and GameCommon `giant-worm` are hunters/earthworms drawn as MultiMesh segments
  coloured by their own shaders; this worm needed to be a single rigged mesh coloured by a texture and ridden.

### Colour in one painted picture (Claude's pick, after the user's rule)

`art/worm_skin.png` (512 x 2048) is painted by numpy in the build and packed into the .glb; the game uses the imported
plain material. The rider uses the boy's `Toon` materials as everywhere else.

## Gotchas

- **After a worm rebuild, copy `art/worm_skin.png` over `models/worm_worm_skin.png` before `--import`**: Godot extracts
  the embedded picture beside the .glb and may keep a stale copy (GOTCHAS: "A rebuilt .glb can keep stale extracted
  pictures").
- The boy's leg bones are all children of the hips, not a chain: `build_rider.py` poses every bone by its own joint
  (`TREE`, `solve`) in armature space.
- Processing order matters: the worm moves (priority 0), then the rider takes his place (1), then the camera (2).
- `rider.glb` keeps every slot of the boy's look; `Rider._dress` shows one per slot (CharacterRig.restyle's rules).

## State (2026-12-20)

First playable. Seen: one portrait picture riding, one landscape picture mid-breach, one from the side mid-breach;
the smoke test passes. The worm was looked at from front, back, side, top and open-mouthed; no inside-out faces (the
build checks every closed part). The rider was looked at from front, back, both sides and above.

Known rough edges: the open petals part from the collar at their sides (they hinge rigidly on a curved base); the
sand spray off the bow is hard to see from the chase camera; the far dunes wash out pale in the haze.

## Tests owed (the user's rule: no test batteries while the game is still being shaped)

- In a real browser: frame rate and load time (it was loaded once in Chrome on 2026-12-20: it starts and draws, no
  console errors), and on a real phone.
- Frame rate on a phone-size window over a minute of riding (one picture run reported 37 fps early on desktop, later 60+:
  measure properly).
- Touch: fake touches on each button in a real window (several fingers, sliding between buttons).
- Layout at 720x1170 (the arcade iframe on a phone), 844x390 and 1280x720.
- The rider's pose for clipping with the worm's back over a whole sway loop, from all sides, and ropes meeting the
  fists.
- Wrapping round the square: ride past an edge and check nothing jumps (camera, spray, furrows).
- Winding check of the imported meshes in Godot (the Blender build checks before export).
