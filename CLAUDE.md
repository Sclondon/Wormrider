# Wormrider: notes for the next session

Read `README.md` first (controls, files, commands). Placeholder name.

## The user's brief, in their words

"Lets make a sand worm riding godot project, we already have a sand dune and shader system" (2026-12-20). That is the
whole brief. The "sand dune and shader system" is GameCommon `godot/sand`; it is installed, not rewritten.

Later the same day, after playing it:
- "The distnant dunes are way too bright you can see anything, and the worm doesn't properly stay on the surface when
  you go over dunes and stuff. When you jump the camera clips into the worm and ground when you land" (fixed, below).
- "There should be different \"biomes\" a dune sea, short sandy, salt flats, red sand stone rock outcroppings".
- "Lets add other worms as well".
- After the spade head: "I like the tri fold mouth more" (a three-part mouth back, our own way, joined properly).
- "The harvesters are way too big, and the worms too small"; "The rock formations need to more otherworldly";
  "We need to be able to swallow the harvesters, and there should be people in suits running about the desert and
  stuff" (people: the art agent's `scripts/people.gd`, in `main.gd`).
- "The controls should be like swiping and moving your finger, with no ui": **the user's own call for this game,
  over the "every control on screen" default.** Gestures, nothing drawn (below).
- "the harvesters are supposed to small enough to swallow, and the rider is still way too big relative to the worm,
  or the worm is too small"; then "Rather than having a rider you should just be the worm itself" (the rider is
  retired: `scripts/rider.gd`, `models/rider.glb`, `tools/build_rider.py`, kept unused).
- "Also whats with things spawning in the distance?" (fixed: below).
- The third round (2026-12-20, built: "Round three" below): "The more you eat the bigger your worm gets"; "We also
  need sand storms"; "And a wake and more sand thrown up, and liquifactions effects as well"; "When you go
  underground you should go into \"worm sense\" mode, and we need a screen filter effect, and you should be able see
  only vibrations"; "the biomes are too small or we need to rethink it ... lets do a pass on the world to make it look
  like a real desert world"; asked about the world's size: "Just make the play area bigger" (one bounded arena).
- The coordinator, after a turntable of the old worm: the petals floated off the body when open, and a three-petal
  mouth with rings of teeth read as a copy of a famous film's worm. Redesign the head; less plain body.
- Spice harvesters and ornithopters (concepts, then models, then redesigned as weird far-future sci-fi): made by the
  art agent, placed here.

**Tabled** (the user, 2026-12-20: "Meh lets table that idea for now"): the world as "a giant sphere". The options
were A, curve the flat world when drawn (the sand's `curved` setting plus the wrapping world), or B, a real round
planet (a new spherical ground replacing most of SandGround). Nothing built.

## Claude's picks (2026-12-20), not the user's: any may change

- The name **Wormrider** (placeholder), the folder; public repo Sclondon/Wormrider (Pages from main /).
- The cart (coordinator's defaults, 2026-12-20, after the user's "Put it on the arcade so I can test"): secret,
  code WORM, early access, no scores, phone, 9:16. Released to everyone after the user's "release it" (site PR
  #302, 2026-12-20, build 8fe2548): featured 5, tagline "Be the sand worm. Eat and grow.", back note "Swipe to
  steer. Flick up to breach, down to dive." (wording Claude's), the arena live. Checked after the deploy: a headless
  copy joined the live `/wormrider/ws` and hosted the AI worms; the build loads in Chrome with no console errors
  (desert built in 4.3 s there).
- Godot 4.8 (what is installed), GL Compatibility, Jolt, **phone first** (portrait 390x844, then landscape and desktop),
  gestures with nothing on screen (the user's call, above), keys and a pad as extras.
- First playable scope: ride, steer, boost, dive, breach. No score, menus, story or sounds.
- **Sizes (2026-12-20, coordinator's defaults after the user's "worms too small", twice)**: the player's worm is
  drawn at `size` 4 (about 240 m long, 12 m in radius; the node is scaled, the rig and `gape` untouched); everything
  measured off it scales (path step, spray, rock and leg pushes, camera). Speeds scale with the square root of size
  (cruise 38 m/s, boost 64), the breach climb too. Wild worms are 2.48-3.12. People stay their size (tiny).
  Rocks are drawn at twice their model (`Rocks.SCALE`). The harvester is drawn at 0.12 of its model (`Props.SCALE`):
  the open mouth's throat measures about 20.6 m across and the ring of plate tips about 41 m, so the 18.2 m halo goes
  down the throat whole, with no shrinking. The dunes were not rescaled: next to the worm they read as low swells
  (left for the world pass).
- **Gestures (2026-12-20; details Claude's picks)**: steer by sliding a finger left or right from where it touched
  down (dead zone 1.2% of the short side, full turn at a quarter of it, eased, straight again on lift); a quick flick
  up breaches (from a dive too), a quick flick down dives or comes back up; a second finger boosts (picked over "hold
  still, then drag", which a steering finger would trigger by accident). A flick is over within 0.3 s, at least 7%
  of the short side, mostly vertical: a slow drag only ever steers. The mouse is a finger (the project turns mouse
  presses into touches); its right button boosts. No first-ride hint: the user asked for no UI. Checked by
  `tests/gesture_test.gd` (fake touches in a window).
- **Camera (2026-12-20, Claude's pick after the rider went)**: behind the head by 6 of the worm's radii (5 in
  landscape) and 3.2 up, looking 3 radii ahead of the head; it swings out a little in turns (0.3 of the steer, eased)
  and keeps the old clearance rules.
- **No pop-in (2026-12-20)**: depth fog whole at `Desert.FOG_END` (1050 m), the camera's far plane just past it.
  Rocks are laid in the world (always there). Harvesters and the wandering flyers are put down just past the haze
  and walk or fly in out of it; taken away past it. Wild worms are put down under the sand (`Worm.submerge`) and
  surface when their dive ends. People are put down at 0.6-0.95 of the haze distance, where a 2.4 m figure is a
  pixel or two.
- The worm's design (the model, at size 1): 60 m long, 3 m in radius, armour plates 1.8 m long overlapping backwards, two low ridges along
  the back with the rider standing in the channel between, a darker saddle band every sixth plate carrying a strip of
  worn engraved marks, weathered ochre. Speeds: 19 m/s cruising, 32 boosting; turns 0.75 rad/s.
- **The head (2026-12-20, third design, after the user's "I like the tri fold mouth more")**: the head is one
  smooth cone of weathered stone-bronze with a faded pale-green inlay in its grooves, split by three dark seams into
  three heavy plates (top, and either side below) that fold back 72 degrees from the snout to open the mouth.
  Inside: a dark violet mouth and throat, short glassy pegs on the plates' insides (no rings of needle teeth). The
  three parts are the head shield itself, which keeps it clear of the film's worm. **Joined:** each plate's base is
  the collar's own ring of points (the head bone alone), its next row half the plate's bone, so the skin bends across
  the fold and cannot part; the build counts 0 open edges in the whole skin. Measured posed: the fold row moves 0.00 m
  shut and open; the skin across the fold stretches by at most 0.87 m wide open (0.00 shut). Retired, kept: the first
  head (three petals, in the history) and the second, the spade snout with a jaw (`art/build_worm_spade.py`,
  `art/worm_spade.blend`, `art/worm_spade.glb`, `art/worm_skin_spade.png`).
- (Retired) The rider stood surfer-style on the worm's back holding two ropes (standing is our pick; the ropes are what he
  holds on by). He is GameCommon's boy at 1.3 times his size, in a fixed placeholder turn-out (bowl cut, mannequin face,
  shirt, dark trousers and braces).
- Diving: the worm's back runs just under the sand.
- Breach: up at 17 m/s (22 from a dive), gravity 16, 3 s to come back; the jaw opens in the air.
- **Biomes**: four in a 2 x 2 checker over the repeating 768 m square (each about 384 m, some 20 s of riding), borders
  bent by repeating noise, blended over about 140 m. The start is in the dune sea. Short sandy: low linked crescents
  0.8-2.6 m. Salt flats: nearly level, the sand painted DIRT (its colour set to salt white) and PACKED. Red rock: red
  sand, gentle rolls, and the second set of rocks (below).
- **A worm at a rock is turned aside** along the rock's foot (it can't swim through stone); it is not stopped and
  doesn't dive under. The camera is pushed out of rocks too.
- **Wild worms**: three at a time, 0.62-0.78 the player's size (1.24-1.56 in model terms), in a dusk, a pale and the plain skin (the picture
  swapped on a copy of the imported material, no shader). Put down 260-400 m ahead and to the side, taken away past
  650 m. They wander, dive 10 s in 40, breach every 23 s or so; they don't hunt. They steer away from any worm body
  within 90 m and, if still closer than both radii, their head is pushed out; the player's worm is never pushed.
- **Harvesters and flyers placed** (scripts/props.gd): two harvesters in the dune sea and short sand, put down
  300-450 m off and taken away past 700 m; they walk at 1 m/s (2 m/s in model metres) with `walk`
  for 40 s, then stand and `work` for 12 s; the stem's foot leaves an ordinary furrow (nothing glows on the sand: that
  would need a shader). Four flyers 15-40 m up, two circling the harvesters outside their legs, two wandering ahead.
  **Worms pass under the halo, between the legs**; each leg and the stem turn a worm aside as a rock does, and each
  lower leg carries a capsule collider (52.5 m, 1.25 m radius). Legs are found by bone name (`*_lower`), clips by
  name or else the first clip.
- Far dunes: the haze is a dusty tan darker than lit sand (0.72, 0.62, 0.52), fog density 0.0009 not touching the
  sky, exposure 0.9, the sun lower (24 degrees) so dunes have a shaded side, the breeze at 0.22 (SandWind thickens the
  fog with the wind).
- The dunes: one 768 m square of mixed dunes repeating for ever; the world is moved back a square when the head leaves it.
- (Retired) Button symbols: dark discs with a sand-gold rim, drawn in code.

### Red rock, second set (2026-12-20, after "The rock formations need to more otherworldly"; shapes Claude's pick)

`tools/build_rocks.py`: an arch (48 m between its feet, its underside about 18 m up: the worm goes through), a
leaning blade 60 m, a mushroom hoodoo 36 m, a needle 72 m, a stack of four balanced stones, a huge curved horn 58 m
rising and arching over; 4/5/7/8/6/3 of them. Swept closed tubes, 0 inside-out faces, seen from four sides and
above. Painted strata by height (deep reds with bone, violet and rust beds, dark lines between, varnish streaks),
the same beds on every rock. Colliders are each rock's exact shape (an arch is open under); worms are turned aside
only at each kind's posts in the sand (`Rocks.KINDS`), so they thread arches. At least 20 m between rocks' clear
rings. Retired, kept: `art/build_rocks_v1.py`, `art/rocks_v1.blend`, `art/rocks_v1.glb`, `art/rock_skin_v1.png`.

### Swallowing a harvester (2026-12-20, how is Claude's pick)

A set piece, as games do eat-the-big-thing moves: the player's worm breaching or diving with its head within 30 m
of a harvester's middle takes it. 2.6 s: the mouth held wide (`Worm.maw`); the harvester, whole and its own size, is
drawn feet first to the open mouth while it turns to line up with the throat, then goes down the throat inside the
body (moved in code, no keyed `collapse`); a ring of sand at the start and as it goes under, spray, a camera shake.
(The first version swelled the plates and shrank the harvester; dropped once it fitted.) Its circling
flyers wander off. It comes back far off 25 s later. No score, no words; wild worms don't swallow.

### Harvester and flyer (2026-12-20, second designs)

After the user's "Why do they look lowtech instead of weird dune scifi?", both were redesigned as austere far-future
machines of seamless matte ceramic. The low-tech walker and bamboo kite are retired as `*_v1` (tools, blends and
models in `art/`). Concepts (gitignored): `conceptArt/harvester_halo.jpg` and `conceptArt/flyer_comb.jpg`, each
with its prompt. The designs are Claude's picks.
- Harvester: a halo 152 m across, 103 m up, on four tusk-like legs, with an inner ring and a glowing core on a stem
  rising from the sand. Built by `tools/build_harvester.py`, 3.8k triangles. Actions: `work` (6 s, stands) and
  `walk` (12 s, steps on the spot, matched to 2 m/s).
- Flyer: an ivory spindle 26 m long with ten blade-wings on each flank. Built by `tools/build_ornithopter.py`, 3.7k
  triangles. Action: `flap` (0.6 s, a wave running down the blades).
- How they are built: closed parts lofted or revolved in bmesh (`tools/prop_kit.py`), each checked for inside-out
  faces. One painted atlas and one material each, with an emission picture for the glow. Keyed actions live in the
  .blend; code only moves them.
- Rebuilding: let Godot reimport afterwards. The extracted `models/*_colour.jpg` and `*_glow.jpg` files can go stale.

## Round three (2026-12-20): growth, worm sense, wake, storms, the bounded world

All of the how is Claude's pick (with the coordinator's and the net agent's numbers where said), the asks the user's.

- **Growth and eating** (`main._eat`, `main.swallowed`): the worm starts at size 3 (the server's START_SIZE; the
  coordinator's brief said 1.5, overridden by the agreed numbers) and grows by area, new = sqrt(size^2 + food):
  a worm 0.5 x its size^2, a harvester 1.5, a person 0.12, prey by kind (the art agent's); largest 14. `set_size`
  eases at 0.5 a second; everything measured off `size` follows live (length, girth, speeds, camera, spray, wake,
  churn), the path lengthened behind when it grows. Swallowing is one verb: anything in the group `edible` whose
  `size` (metres across) fits the throat (5.15 m x size: 15.5 m at the start; the harvester's 18.2 m halo needs size
  3.6) and is within reach of the mouth is claimed (`arena.claim`; judged by the server online, by the arena at once
  offline); small things are drawn into the mouth over 0.35 s; the mouth opens for food just ahead (`Worm.bite`).
  A worm's width eaten is `girth()`, set so eating a worm needs 1.2 x its size. A harvester only from under it
  (breaching or diving).
- **Worm sense** (`scripts/worm_sense.gd`): a dive takes the worm fully under (its middle 1.7 radii down) and the
  sense eases in over 0.5 s, edges first. One full-screen canvas pass reading the screen (works on Compatibility):
  deep blue-black, a faint pale outline where the picture's brightness changes, a slow swell, crawling grain. Every
  `desert.pulse` is a ring of light spreading over the sand, drawn in 2D from points on the sand (not darkened, seen
  through dunes): teal when light, warm white when heavy. Senders: people's steps and beacons (the art agent), the
  harvesters' stamps every 1.4 s (strength 1), other worms a rumble every 0.45 s, the player's own faintly. The
  camera rises over the sand while sensing. No text.
- **Wake, spray, churn** (`scripts/wake.gd`): GameCommon's sand shader was not changed (its dents stop at 6.4 cm).
  Berms either side of each near worm's path, a mesh with the sand's own material (`Sand.surface`), a sixth of the
  radius tall, settling over 22 s, none on hard ground; a second SandSpray of the worms' own (bow fans, flank
  sheets, a curtain on breaching, a ring on landing) in a darker sand colour (bright clumps read as white paper);
  longer-lived dust clouds (`Wake.Cloud`, the boy's Dust living 2.4 s). The churned sand: a ribbon over the ground
  round the front 40 bones, one small shader of its own (a live effect): wet dark sand, churning noise, rings
  running out, the surface heaving; slopes beside it slump (`SandGround.disturb`). `desert.liquefied(x, z)`
  (0..1): people sink in it (the art agent), harvesters sag up to 3 m.
- **Storms** (`scripts/storms.gd`): a haboob every 140-240 s (the first after 70-110): a towering wall of billowing
  dust (two curved bands, one picture of domed billows painted in code once, on a plain StandardMaterial3D, slid
  each frame; no storm shader) shows upwind and rolls in over 45 s; inside 50 s the haze closes to 230 m and fogs the
  sky, everything tints, the sun dims to a third, SandWind blows STORM; 22 s to pass. The same wall stands for ever
  round the world's edge (`make_edge`), and the storm air closes in within 350 m of it.
- **The world** (`scripts/desert.gd`, after the user's "Just make the play area bigger"; the coordinator's
  option B): one round arena, the storm wall at r 2000 m (`Desert.EDGE`), ground 4160 m a side at 4 m (1.08 million
  corners), no repeat (`PERIOD` 0; `main._wrap` kept for a repeating world, a no-op now). Regions, nearest site
  wins softly (blend ~280 m, borders bent 260 m): plains in the middle (the start) and west and north (low crescents
  2.5-8 m); NE a great erg (mixed dunes 18-55 m and three star dunes 80-150 m); SE linear dunes 22-45 m (ridges
  lying along the wind); NW rock country, six sandstone massifs 70-180 m tall (steep sides, domed tops, painted
  SANDSTONE, worms turned aside at their foot) among three times the old strange rocks; S a salt pan 5 m down. The
  worm is turned towards the middle within 220 m of the wall and never passes 1980 m. The sky is pale and dusty,
  the sun low (15 degrees) and warm, shadows to 420 m, the haze whole at 1800 m (depth fog, density 1). Built in
  2.3 s on the desktop (most of it SandDunes baking and SandGround's own build); the shares, swells and big dunes
  are worked out on coarser grids and filled in natively (`Image.resize`). **No change to GameCommon's
  SandGround was needed**: its drawn mesh is already rings coarser each step out (a clipmap), which covers the
  far ground at any size. Not done: heat shimmer (it would cost a full-screen pass all the time on phones).
- **The world loops again** (the user, 2026-12-20, after the release: "The map should still loop, not be rimmed by
  sandstorms"): the same 4160 m square repeats both ways (a torus, `Desert.PERIOD` = `SIDE`; `main.world_period`,
  `play_area` the whole square, `is_playable` off the massifs only). Seamless by construction: region distances
  wrapped (`Desert._apart`), swells of whole waves to the side, the dune fields `SandDunes.wrap`ped, the heights'
  last row and column made the first again, the ground keeps the next square under its own
  (`SandGround.far_heights`, `paint_far`; +38 MB), rocks drawn on the squares round it within the haze (bodies only
  within 250 m of the edge). `main._wrap` moves everything back a square when the head passes an edge (people and
  prey by their own `shift`, the arena its worms). The storm wall (`Storms.make_edge`) and the worm's turn-back
  are kept, unused. Checked: smoke passes; pictures across the seam east, west and north show no seam; a probe
  crossed it (head 2080 to -2079, height unchanged, body trailing onto the next square). 133 fps mean at 390x844.
- **The churn is laid in the world** (the user, playing on an iPhone: "These wake effects follow the worm which doesnt
  make sense"): it was a ribbon rebuilt round the body's front 40 bones every frame, so it rode along with the worm.
  Now pieces are put down a little ahead of the head every 0.6 radii and stay where they were made, fading over
  4.5 s (the shader ages them from their birth time, so the one mesh is rebuilt only when a piece comes or goes);
  the pattern runs with the distance travelled; softer, wandering edges, lifted clear of the ground. The berms
  were already laid in the world. The sharp saw-toothed dark band along the sun side is the plates' own shadow in
  the low sun (told the perf agent, which owns shadow settings).
- **Performance pass** (`tests/perf.gd`: a minute of play with the whole offline room, 9 worms, at 390x844 on
  Compatibility, desktop, vsync off; `--off=<parts>` shows what each costs). Before: 34.9 fps mean, worst 1% of
  frames 37.7 ms, script time ~35 ms a frame, nearly all of it the eight AI worms laying their bones (2.7 ms each:
  every bone walked the path from the head three times and read 18 sand heights). After rewriting `Worm._pose`
  (one walk, one height a bone, the way along from the neighbouring bones): 101 fps mean, worst 1% 17.9 ms, 214 MB.
  Nothing cut or lowered. People, prey, wake, sense, props, storms and the ground each cost under 2 ms.
- **Hooks** for the net and art agents (agreed, 2026-12-20): `Worm.brain` (`Worm.Brain`: steer, boost, dive
  held, breach one-off) shared by touch, `WormBot` and the network; `Worm.puppet`; `set_size`; `main.spawn_worm`
  / `drop_worm` / `make_bot` / `input_enabled` / `world_period` / `play_area` / `is_playable`;
  `props.set_time` (harvesters walk fixed rounds by the room clock) and `set_gone`; `desert.pulse`;
  `desert.liquefied`; the edible contract (`size`, `food`, `kind`, `slot`, `uid`, `seize`, `release`,
  `swallowed`, optional `can_take` and `reach`). WildWorms is made only with no arena (tests' `no_arena`).

## Decisions

### The worm is one skinned mesh on unparented spine bones, laid along the head's path (Claude's pick)

- **What:** `tools/build_worm.py` makes one mesh weighted to 97 spine bones 0.625 m apart (in the model; 2.5 m at size 4) that have no parent bone, plus
  three plate bones (`lip_0`..`lip_2`) under the head bone. Each frame `Worm._pose` sets every spine bone straight in the skeleton's space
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

### (Retired by the bounded world, round three) Biomes are a soft region map over the one repeating square (Claude's pick, 2026-12-20)

- **What:** `Desert._weights` gives each of four biomes a share at every point (they add to 1): nearest-centre on the
  square (centres in a 2 x 2 checker, distances wrapped), softened as exp(-(d - nearest)/36 m), borders bent by
  noise made of waves whose lengths divide the square, so the square still joins itself. Heights are a repeating
  floor roll (flattened on salt) plus each biome's heights times its share; the kinds are painted by share
  (`paint_all`, then `paint_far` for the repeats).
- **Why / best practice:** weighted height blending under a biome-weight map that sums to 1 is the common way
  (forum write-ups on biome blending; the Utopia engine keeps the top weights per point). It needs no change to
  GameCommon's sand.
- **Trade-off, open:** the biomes repeat every 768 m, as the dunes always did. A world that doesn't repeat needs
  ground that streams (new height tiles built round the player as it goes): a big change to SandGround's endless
  ground, not done; ask the user first. A larger square costs memory and build time on phones.
- Also fixed: `SandDunes.floor_at` is noise that doesn't repeat, so the old square had a step of up to ~2 m where it
  joined; the floor is now Desert's own repeating waves (`floor_roll` 0).

### Salt flats from the sand shader as it is (Claude's pick)

Real salt flats (Uyuni, Badwater) are white crust broken into polygons 1-2 m across, their edges raised ridges. The sand
shader's DIRT kind gives: flat, no ripples, no prints, mottled, a net of cracks (colour set to salt white). It can't
give: raised ridges (the cracks are dark lines), polygons the right size (they are about a third of a metre, set in
the shader), or the shine of wet salt. A new shader program was not added (it needs asking).

### Every point of the body rides on the sand under it (2026-12-20 fix)

The path keeps only where the head went over the ground and, in y, how far it was above its riding height then (0 on
the sand, the arc in a breach). Every bone is put at the sand's height under itself (smoothed over 1.2 m) plus the
depth, plus that lift. Before, the body followed the head's own heights, so it floated over troughs and cut crests.

### The camera keeps clear by being pushed, not by a collider (2026-12-20 fix)

The point it eases to is pushed 3 m over the sand and 3 m outside every bone of the worm; where the easing lags it is
pushed again to 1.6 m and 1.4 m. No physics: the worm's body is a list of bone centres (`Worm.centres`).

## Gotchas

- **After a worm rebuild, copy `art/worm_skin.png` over `models/worm_worm_skin.png` before `--import`**: Godot extracts
  the embedded picture beside the .glb and may keep a stale copy (GOTCHAS: "A rebuilt .glb can keep stale extracted
  pictures").
- The boy's leg bones are all children of the hips, not a chain: `build_rider.py` poses every bone by its own joint
  (`TREE`, `solve`) in armature space.
- Processing order matters: the worm moves (priority 0), then the rider takes his place (1), then the camera (2).
- `rider.glb` keeps every slot of the boy's look; `Rider._dress` shows one per slot (CharacterRig.restyle's rules).

## State (2026-12-20, second round)

The user's three fixes, the biomes, the wild worms, the new head, the harvesters and the flyers are in and pushed
(see README, On the arcade). Measured by the smoke test over 40 s: the body's worst gap to its riding height 0.13 m;
the camera at least 3.5 m over the sand and 2.2 m outside the worm's skin, including the 3 s after each landing; a
wild worm no closer than 14.6 m skin to skin. The jaw's back edge stays within 0.11 m of the skin shut and 0.18 m
open (measured in the build). Seen: one picture per biome and one of a blend (Compatibility renderer), one with a wild
worm breaching, the new worm and the rocks from several sides; no inside-out faces in either. Every imported model
in `models/` passes `tools/winding_check.gd` in Godot (worm, rocks, rider, the second harvester and flyer). One picture with a harvester and a flyer in view.

### Earlier (first round)

First playable. Seen: one portrait picture riding, one landscape picture mid-breach, one from the side mid-breach;
the smoke test passes. The worm was looked at from front, back, side, top and open-mouthed; no inside-out faces (the
build checks every closed part). The rider was looked at from front, back, both sides and above.

Known rough edges then (both since fixed: the petals are gone, the far dunes darkened): the open petals parted from the collar; the
far dunes washed out pale. Still: the sand spray off the bow is hard to see from the chase camera.

## Tests owed (the user's rule: no test batteries while the game is still being shaped)

- Round three: smoke passes on the bounded world (40 s, 1.6 km, body worst -0.05 m, camera 18 m over the sand and
  2.8 m outside the skin); a probe ate an AI worm, people and skimmers and grew 5 to 6.3. Seen: worm sense (one
  picture with harvesters and prey pulsing), the wake from above, a breach sequence, a storm coming and inside, the
  plains, the erg and the rock country, a biome map. Owed: worm sense, spray and churn on a real phone and in a
  browser; growth over a long ride (camera and spray at size 10-14); a worm turned back at the wall from every side;
  a harvester swallowed by an AI worm; a storm all the way through; build time on a phone (2.3 s on the desktop);
  the wall seen from the far side of the arena.

- The size-4 round (gestures, no rider, swallow whole, no pop-in): smoke passes: body worst -0.13 m to its riding
  height, closest wild worm 11.4 m skin to skin, camera 19 m over the sand and 2.7 m outside the skin. The gesture
  test passes (both steers, boost, dive on and off, breach from a dive, slow drags fire nothing). Seen: phone-size
  riding pictures (people as specks 120 m off), a side view mid-swallow with the halo at the mouth. Owed: gestures
  on a real phone; the swallow from a dive; frame rate with 97 bones on four worms on a phone.
- The bigger round (sizes, rocks, swallow): smoke passes (after the fixes: 49 spine bones 2.5 m apart in the world
  instead of 25 at 5 m, body worst -0.16 m to its riding height (-0.42 before); wild worms kept 6 m off the skin at
  the last and turned away within 120 m, closest 4.9 m skin to skin (-0.3 before); camera 4.3 m over the sand, 2.6 m
  outside the skin). Seen: one riding picture at
  phone size, one with a harvester, one in the red rock, a 2.6 s swallow. Owed: a worm threading an arch; the
  swallow from a dive and from the side; frame rate in the rocks (47 posts, 33 rocks x 9) on a phone.

- In a real browser: frame rate and load time (it was loaded once in Chrome on 2026-12-20: it starts and draws, no
  console errors), and on a real phone.
- Frame rate on a real phone and in a browser (desktop at phone size: 101 fps mean, see Performance pass).
- Layout at 720x1170 (the arcade iframe on a phone), 844x390 and 1280x720.
- The rider's pose for clipping with the worm's back over a whole sway loop, from all sides, and ropes meeting the
  fists.
- Wrapping round the square: ride past an edge and check nothing jumps (camera, spray, furrows).
- Harvesters and flyers: a worm under the halo and turned aside by a leg or the stem; the legs' colliders following
  the stride; feet planted while it walks at 2 m/s; the walk/work change; flyers banking and circling; frame rate
  with them on a phone (one picture run read 34-53 fps on desktop with a harvester close: measure).
- Biomes: ride through every border and check for seams in height or paint; the repeat edge of the square; frame
  rate in the red rock country (39 rocks x 9 copies, 351 colliders) on a phone.
- Rocks: worm turned aside at each kind from several angles (a mesa's long side, a spire); the camera never inside
  one; the rider on a worm sliding along a mesa.
- Wild worms: frame rate with three on a phone; their furrows and spray near the player; two wild worms meeting;
  one breaching across the player's path; the skins in the web build.
- The head: the plates through a whole open/shut in game from all sides (seen in Blender from six views, and once
  in game from the side mid-breach); the stretched band across the fold up close; the rider standing in the channel between the ridges over a sway loop.
- Far dunes on a real phone and in the browser.

## Decision: the online arena (2026-12-20; the user asked for "an online io arena"; the how is Claude's pick)

- **What:** a drop-in room on the site server, `/wormrider/ws` (`server/wormrider/arena.js`, `server/routes/wormrider.js`
  in scareathon-v3), like Waddle Waltz's: no rounds, join and play, up to 10 players, AI worms fill it to 9 worms.
  Client: `scripts/net.gd` (`NetLink`, the socket) and `scripts/net_arena.gd` (`NetArena`, the room).
- **Who decides what:** each game moves its own worm and sends its head 10 times a second (19 bytes a worm); other
  players' worms are puppets (`Worm.puppet`) drawn 0.15 s behind, between snapshots. The room's host (the game in
  longest) runs the AI worms (`WormBot`) and sends them with its own. **The server judges every swallow and owns
  every size**: a game asks (`arena.claim(eater, kind, target)`), the server checks it (eater alive, past its 3 s
  of safety, at least 1.2 times a worm it eats, close enough by its last snapshots; a thing not already eaten) and
  tells the whole room (`ate`), and only then does any game play it (`Main.swallowed`). First claim wins (Gulp's
  rule), so two worms can never eat each other.
- **Why the server and not the host:** the server already sees every snapshot, so judging there costs a few lines,
  needs no hand-over when the host leaves, and a host on a slow phone doesn't delay everyone's swallows. Movement
  stays with each game (io-style), so steering never waits on the network.
- **Shared things:** harvesters, people and prey are fixed slots in the world (Props, People, Prey), walking by the
  room's shared clock (`set_time`); eaten ones are gone by slot (`set_gone`) for 25 s (harvesters) or 40 s. Each
  person's running about is local.
- **Growth (Claude's picks):** sizes in the game's `size`; start 3, at most 14; by area, new = sqrt(size^2 + gain):
  a worm gives 0.5 x its size^2, a harvester 1.5, a person 0.12, the prey kinds their own (`GAINS`, the same table
  on the server).
- **Swallowed:** the screen fades to black, the worm comes up at size 3 somewhere clear of other worms 1.8 s later,
  fades in. No words, no leaderboard. Where it comes up: clear of other worms' heads, and inside `Main.play_area`
  (and `Main.is_playable`) once the world has edges.
- **Checked (2026-12-20):** the two-copy test passes with the real Main (`--game`): both see each other move, one swallow
  played once on both screens, growth seen on both, the swallowed one fades and comes back small, the AI worms
  handed over when the host leaves, and the offline room; rerun on the bounded 4 km world and again on the looping
  4160 m square (AI worms drawn at their nearest copies, the swallowed worm back on open sand in the play area, a
  person and a skimmer gone on both screens). With the real game in a looping world the test starts A and B 180 m
  short of the edge: A crosses it on B's screen with no jump (worst 66 m/s between frames, its boost 66) and bites B
  33 m past the seam, agreed on both screens. Not yet: a web build, a phone, the live server.
- **The repeating world:** positions on the wire are the world's metres wrapped into the square; remote worms are
  drawn at the copy nearest your worm. Only `_to_wire`, `_from_wire`, `_apart` and `_keep_near` know of it
  (`period` 0: a world that doesn't repeat).
- **Offline:** if the server can't be reached or drops, `NetArena` is the room: it runs 8 AI worms and judges claims
  at once with the same rules. `--server=off` plays alone; `--server=<url>` picks a server.
- **Best practice:** client-side movement with snapshot interpolation and an authoritative judge for hits is the
  usual io-game shape (agar.io-style servers judge eating); our Gulp and Waddle Waltz rooms did the same pieces.
- **Test:** `sh tools/arena_net_test.sh <scareathon-v3/server> [out dir] [--game]` runs the route alone
  (`tools/dev_relay.mjs`, port 3117), two copies and one with no server. Without `--game` it uses a stand-in Main
  (`tests/net/stub_main.gd`), which tests the net layer alone.

## Decision: the web and phone performance pass (2026-12-20, after the user's "The framerate is quite bad"; the how is Claude's pick)

The user plays on an iPhone (the arcade in mobile Safari: WebGL 2 on WebKit, 3 pixels to the point). Measured in the
real Chrome (`tools/web_perf.js`: headless, ANGLE D3D11 on the RTX 4080, frame cap off, the offline room of 8 AI
worms, 30 s after the desert is built; `390x844 3` emulates an iPhone with its user agent):

| | before (live 8fe2548) | after |
| --- | --- | --- |
| 390 x 844 at 3x (1170 x 2532 pixels) | 51-54 fps, 1 frame in 20 over 33 ms | 108 fps, p95 12.9 ms (3D drawn at 0.55) |
| 1600 x 900 | 49-54 fps, 1 in 20 over 33 ms | 107 fps, p95 12.9 ms |
| 1920 x 1080 | 53 fps | 110 fps, p95 12.5 ms |

What it was (found by turning parts off in the browser, `?perf=1&off=...`, and natively with `tests/perf.gd`):
- **Stutter: the sand's dents.** `ground.dent_cell` 0.15 made every furrow press and every square leaving the patch
  round the head a loop over many thousand squares in GDScript; at the worm's 38-64 m/s that was a 25-35 ms frame
  every few frames in the browser. Now 0.5 m squares (`PerfTuning.DENT_CELL`; the furrows are metres wide, the lost
  detail was people's boot prints, a pixel from the camera). p95 27.6 -> 14.6 ms.
- **The far plane at 4.3 km**: everything in the whole arena was drawn (fogged). Now the haze's end + 100 m.
- **Script in wasm** (2-3 times slower than native): prey ~3 ms and people ~2 ms a frame, mostly each group asking
  how far every worm's body was; now a worm whose head is further than its own length is skipped
  (`_nearest_worm`). The AI worms are about half of what is left natively (`--off=worms`); laying their bones less
  often did not show in the numbers (kept: every 2nd frame past 300 m, 3rd past 700 m, none past the haze).
- **The 3D at the phone's full 3x density**: on the RTX the pixel count made no difference, on a phone's GPU it is
  most of the cost. Now drawn at no more than 0.9 million pixels on phones and iPads (0.55 of an iPhone's screen,
  stretched; the 2D is untouched) and 2.1 million in a desktop browser (1920 x 1080 whole), as Waddle Waltz and
  October Valley do (`PerfTuning.fit_3d`).
- **Shadows**: off, the browser drew 21 calls instead of 40 and half the triangles, with no change in frame rate
  on the RTX. Kept on (turning them off is a visible change: ask the user first). On phones the sun's shadow map is
  one map to 300 m instead of two splits to 420 m. Not done: softening the plate rims' saw-toothed shadow (the
  game agent's finding).
- `Sand.quality` was already 1 on the web and phones, and GameCommon's `auto_quality` steps it to 0 if frames stay
  under 38 a second for 5 s: left as it is. Worm sense's screen read no longer asks for mipmaps.
- All in `scripts/perf_tuning.gd` (one line in `main.gd` adds it), plus `_nearest_worm` in people.gd and prey.gd.
  Nothing new on screen: `?perf=1` on the page's address prints a line to the console every 5 s.
- **Not measured: a real phone.** The phone numbers are the desktop GPU drawing a phone's pixel count; an iPhone's
  GPU and Safari's WebGL are slower. Owed: the frame rate on the user's iPhone (`?perf=1` shows in Safari's console
  only through a Mac; otherwise by feel).
