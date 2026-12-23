# gen1recomp-running-shoes

Hold **B** to walk faster.

Gen 3 handed you running shoes in the first five minutes. Gen 1 made you
walk to Cerulean, beat a gym, and buy a bicycle voucher off a man in a
skyscraper. This evens things up slightly.

![The four trails: rainbow, dust, flames and bolts](docs/preview.png)

## New in 1.12.0 -- run without holding B

A prerelease for now: not played in the game yet. The launcher's Update button
does not offer it; pick it under **MODS → Running Shoes → Versions**.

**AUTO RUN**, **RAMP UP** and **WALK INDOORS** are new and off by default.
**SAFE GRASS** can be set to **HALF**, and **WATER TRAIL** gives a boosted surf
its own splashes. Every one is described under [Use](#use).

## 1.11.0 -- Gen 3, and trails that bite

**Now on Gen 3**: Ruby, Sapphire, Emerald, FireRed and LeafGreen. RUN SPEED
counts from walking, so x2 is the game's own run and x3 and x4 go past it. B runs
even before the game has given you shoes.

**TRAIL STATUS** (off by default): a wild Pokemon you run into starts the battle
hit by your trail.

| RUN FX | What the wild Pokemon starts with |
| --- | --- |
| FLAMES | burned |
| BOLTS | paralyzed |
| RAINBOW | confused |
| DUST | a sandstorm on Gen 3; accuracy down one stage on Gen 1 and 2 |

**Every trail is a tail.** It comes out of you with no gap, runs under your
sprite and narrows like a meteor's. The rainbow is drawn back in when you stop;
on Gen 3 it is big, with a square wave.

**SHOE MODEL and SHOE COLOUR** (off by default; Emerald, playing as the boy):
sneakers, boots, winged shoes, skates, sandals, clown shoes and rocket shoes in
nine colours, on your own feet in every frame. Other players' sprites are not
done yet.

A WHAT'S NEW window opens on your first run after an update or an install, once
per save. A reads on, B closes.

## A run that leaves something behind

Extras, and **every one of them has an off switch**, on the mod's own
options page. Nothing here is permanent and nothing is forced on you.

**A trail off your heels while you run.** Pick **dust**, **flames** or
**lightning** — about three and a half cells long, narrowing towards the far
end — or a **rainbow** that traces the route. Set `RUN FX` to `OFF` and the
picture is exactly what it was before. The trail changes nothing in the world:
not a tile, not a flag, and not one roll of the dice that decide encounters.

**Grass you can cut by running through it.** `BURN GRASS` cuts the tall
grass you *run* across, one clod at a time — the size of your character,
following every cell of your path — using the same block swap the CUT move
uses. Cut grass has no Pokémon in it, because it genuinely is not tall
grass any more. **Off by default**, and walking never cuts anything.

**Grass you can run straight through.** `SAFE GRASS` means a run through
tall grass never starts a wild battle. Walking is left exactly as it was,
so the grass is still dangerous — you just have a way past it. **Off by
default.**

Leave all three alone and the mod is what it always was: a step gets
shorter when you hold B, and nothing else in the game moves.

## On Gold

Runs on Pokémon Gold as well as Red, Blue and Yellow, and as of 1.6.0 **every
row works there**.

**RUN SPEED**, **BOOST BIKE**, **BOOST SURF** and **SAFE GRASS** work exactly
as they do here — Gold's own `movement.speed` site carries the same keys, and
it rebuilds the step duration every step, so a scripted cutscene can never
inherit a running step the way it can on Gen 1.

**BURN GRASS** and **RUN FX** used to switch themselves off on Gold. Both now
run there too, off the engine's own Gen 2 material:

- Gold's own CUT does not touch a tile — it swaps the whole 32×32 block the
  facing tile sits in, out of `FieldMoves.CUT_BLOCKS`, a per-tileset table
  with no single "this tile is grass" constant to key off the way Red's
  OVERWORLD tileset allows. So the one-clod cut is built the same way there,
  off a diff of that table's before/after blocks instead of a tile id, and it
  also has to splice a new COLLISION entry alongside the new tile block,
  because Gold's walkability is a per-cell byte indexed by block id rather
  than a tile-id set.
- The trail is drawn in Gold's own world pass, just before the people, so it
  lies under every sprite.

## With the Dramatic Shape voxel mod

Its **1ST** and **3RD** cameras do not walk the grid — they replace the step
with a continuous, camera-relative walk — so until 1.7.0 every row of this
mod went quiet the moment you switched to one, and came back when you went
back overhead ([#1](../../issues/1)).

As of **1.7.0**, `RUN SPEED`, `BURN GRASS` and `SAFE GRASS` all work inside
those cameras, at the multiplier you picked and with the same floor and the
same opt-in for the bicycle and for surfing. Sixteen frames for a
sixteen-pixel cell is one pixel a frame, so shortening a step and quickening
a walk are the same arithmetic.

The voxel mod is an **optional** dependency: neither mod needs the other, and
enabling either one mid-session works.

`RUN FX` is the exception, and it is not new: on Gen 1 the trail is drawn over
the finished 2D frame, and a screen-space overlay cannot follow a 3D camera. It
stands down whenever a world-replacing render pipeline is active — which the
voxel pipeline is at every rung, overhead included — and says so in the log
once.

## Install

Download `running_shoes-<version>.zip` from [Releases](../../releases),
then **Launcher → MODS → Import mod .zip** (or in game,
**START → MODS → Import mod .zip**).

The launcher can also keep it up to date on its own: the manifest declares
this repo, so **MODS → the mod's row** offers a newer release when one is
published, and it can be installed from the launcher's **Find mods** tab
without touching a file at all.

## Use

Hold **B** while walking. That is the whole interface.

**START → MODS → Running Shoes → OPTIONS..**

| Row | Values | |
| --- | --- | --- |
| `RUN SPEED` | x1.5 / **x2** / x3 / x4 | how much shorter a step gets |
| `AUTO RUN` | **off** | swaps B: you always run, and holding B walks |
| `RAMP UP` | **off** | a run starts near walking pace and reaches `RUN SPEED` on its fourth step; stopping starts it over |
| `WALK INDOORS` | **off** | inside a building you walk, B or `AUTO RUN` or not, and leave no trail; caves and forests still run. Ruby and Sapphire already forbid running in buildings |
| `BOOST BIKE` | off | whether the bicycle gets it too |
| `BOOST SURF` | off | whether surfing does |
| `RUN FX` | off / **dust** / flames / bolts / rainbow | what a run leaves behind you |
| `WATER TRAIL` | **on** | with `BOOST SURF` on, a boosted surf throws splashes instead of the `RUN FX` trail |
| `BURN GRASS` | **off** | running across tall grass cuts it |
| `SAFE GRASS` | **off** / half / on | running through tall grass meets half the wild Pokémon, or none |
| `TRAIL STATUS` | **off** | a wild Pokémon met at a run starts the battle hit by your trail |
| `SHOE MODEL` | **off** / sneakers / boots / winged / skates / sandals / clown / rocket | the shoes on your feet; Emerald only, as the boy |
| `SHOE COLOUR` | **red** / orange / yellow / green / blue / purple / pink / white / black | their colour; Emerald only |

Every row above turns off. `RUN FX` on `OFF` restores the vanilla picture,
and the other two ship off already.

## The three extras

**`RUN FX`** leaves a trail while you hold B. Dust, flames and bolts reach
about **three and a half cells back**, narrowing the whole way.

All three go **big at the heel and taper to a point at the tail**, so you
can tell which end the player is at from a still frame, and all three show
on any ground — not just over tall grass.

| | |
| --- | --- |
| `DUST` | rolling, irregular puffs with warm highlights and cool shadows. |
| `FLAMES` | split tongues that lean and flicker around a bright core. |
| `BOLTS` | forked lightning that changes channels and shrinks into sparks. |
| `RAINBOW` | a six-stripe ribbon following the path and retracting from its oldest end when you stop; on Gen 3 it is taller, with a square wave and sparkles. |

`WATER TRAIL` replaces it on the water: with `BOOST SURF` on, splashes are
thrown up on both sides and fall back into rings, drawn from the same kind of
pixel masks on every generation. The row is hidden while `BOOST SURF` is off.

On Gen 1 and 2 the three particle effects each have three authored animation
frames in two flat shades, a rim and a body. Their masks preserve transparent
gaps, and each visible pixel is drawn once. The shades come off **one five-step
ramp per kind** and slide down it as the particle ages, so a flame starts bright
and ends an ember without any colour ever being interpolated. Gen 3 uses its own
sprites, at that console's resolution.

Every trail starts at your feet and lies **under the sprites**. Gen 2 and 3 draw
it in the world pass; Gen 1 recolours that whole picture afterwards, so there it
is painted over the finished frame with every sprite's silhouette left out.

On Gen 1 and 2 the rainbow's six three-pixel stripes form a band 18 pixels wide.
It keeps up to 600 path points while you run, then retracts from the far end
rather than fading everywhere at once.

The length is measured in **cells of ground, not frames**, because frames
are not a length: a step is 8 frames at x2 and 4 at x4, so a fixed lifetime
would draw a trail twice as long at half the speed. Particles are left in
world space and you run away from them, so the lifetime comes off the step
duration and the trail stays the same length on the ground at every setting.

Nothing underneath changes — no tile, no flag, and not one draw of the
random number generator that decides encounters and battles. The trail has
its own tiny generator for exactly that reason: a spark that moved the
game's dice would be a spark you could see in a battle log.

Two places the Gen 1 trail stands down rather than draw in the wrong spot:
**tilt mode**, and a mod's **render pipeline** that replaces the world pass. Both
move the camera in ways a screen-space overlay cannot follow.

**If you see nothing, the log will say why.** Every reason the trail stands down
is written to the log once, and ten seconds of play without the `render.hud` hook
ever being reached logs the one cause the mod cannot work around: an engine build
from before that hook existed. The speed rows and the cut still work there.

**`BURN GRASS`** *cuts* the tall grass you run across, exactly the way the
CUT move cuts it — walking never cuts anything.

This is not a mark drawn on top of the grass. The engine cuts tall grass by
**swapping a block**: `field.cutTreeSwaps` is a before/after table of block
ids out of the ROM, and `OverworldState:tryCut` writes the "after" id into
the map and rebuilds the renderer. The mod does the same thing, so the
grass is genuinely gone — gone from the picture, and gone from
`Map:isGrassCell`, which is the exact predicate the wild-encounter check
gates on. There is no suppression and no overlay: the tile simply is not
tall grass any more.

Two improvements on the engine's own Cut.

A block is 2×2 cells, so swapping it whole would take four tiles for one
footstep. Instead this rebuilds the block with the grass taken out of **one
cell's 2×2 tile quadrant** — a cut exactly one clod wide, the size of your
character, built only from tile ids the tileset already contains. No art is
invented and nothing ROM-derived is shipped.

And the swap table is read for *which tile the grass becomes*, not for
which blocks are allowed to be cut. That table only names the blocks CUT
was ever meant to be used on, so matching whole blocks against it left
holes wherever you ran across a grass block it had never heard of. Comparing
one before/after pair tile by tile gives the ground the grass was standing
on, and with that single tile id **every** cell you run over is cut, so the
path is unbroken.

Cuts last while the map is loaded, like the engine's own CUT. Leave and
return and the grass grows back; old saved cut records are cleared.

**`SAFE GRASS`** is the smaller version of the same idea with nothing
permanent about it: while you are running, tall grass never starts a wild
battle. Walk and it is as dangerous as it ever was. On `HALF` every other
battle is dropped instead of all of them.

`SAFE GRASS` throws the vanilla dice first and *discards* the answer, so a
suppressed step draws from the RNG exactly what a vanilla step would have
drawn. `BURN GRASS` instead removes the grass before the encounter check.

## The numbers, since you asked

A step in this engine is a frame count, and lower is faster. The engine
walks you at **16 frames** a tile and rides the bicycle at **8** — which is
where "the bicycle doubles walking speed" comes from, and it is exact.

So the ladder is arithmetic on that 16:

| Setting | Frames per tile | Tiles per second |
| --- | ---: | ---: |
| walking | 16 | 3.75 |
| x1.5 | 11 | 5.45 |
| **x2** | **8** | **7.5** |
| x3 | 5 | 12 |
| x4 | 4 | 15 |

Two things fall out of that table.

**At x2 your shoes are the bicycle.** Not "about as fast as" — the same
integer. You have spent nothing, gone nowhere, and matched a vehicle that
costs a gym badge and an errand for a man on the eleventh floor. The
bicycle's remaining advantage is that it does not require you to hold a
button. This is a fact about Gen 1's bicycle rather than a bug in these
shoes, and it is the most Gen 1 fact in this README.

**The ladder stops at x4 because integers run out.** One rung further is 3
frames, then 2, then 1 — and at 1 frame a tile passes in a sixtieth of a
second, which is 60 tiles a second, which is the length of Route 1 in about
half a second, which is not running. The walk cycle would be a strobe and
the camera would be a rumour. x4 is where it still reads as a person in a
hurry.

## What it does not do

**There is no running animation.** Gen 1 does not have one — there were no
sprint frames to draw, because nobody in 1996 had thought of it. Your legs
keep the walking cadence and simply spend less time on each tile. It reads
as a brisk walk, which is historically accurate and slightly funny. `RUN FX`
is a trail, not a sprint cycle: the sprite is still the sprite.

**Out of the box it changes nothing but the duration of a step.** A tile
still costs a tile. Collision, encounters, triggers, ledges, warps and the
step itself are untouched, so the world has no idea how fast you crossed
it. Grass does not become less dangerous because you hurried through it —
unless you go and switch `BURN GRASS` or `SAFE GRASS` on, which is a
deliberate two-button trip through the options page and says so on the row.

**It is still not an encounter-rate mod.** `SAFE GRASS` does not lower a
rate; it declines the battle outright while you are running (every other one
on `HALF`), and leaves
walking exactly as it was.

**It plays well with others.** The hook calls the next handler first and
multiplies whatever comes back, so a mod that slows you down in a swamp
keeps its say and you are simply a fast person in a swamp.

## How it works

The engine has a `movement.speed` hook, and its own comment in
`src/world/Player.lua` reads:

> the bicycle doubles walking speed (8 frames per step); `movement.speed`
> lets a mod multiply or replace that (**running shoes**, dash, etc.)

So this mod is the shape the engine was expecting, rather than something
prised in around the side. It reads one button and returns one number.

### The part where one number turned out not to be enough

The hook is asked on a **manual** step, and the answer is stored on the
player as `stepFramesCur`. A **scripted** step — the guide walking you to
the Poké Mart, Oak marching you to his lab — never asks:
`OverworldState:updateScriptMoves` sets the move directly. So it reused the
last manual step's duration.

Measured on a real `Player`:

| | frames per tile |
| --- | --- |
| scripted step, no run before it | 16 |
| scripted step after a running step | **8** |

The escort NPC has no such knob — `src/world/NPC.lua` keeps its own fixed
16 — so the player crossed two tiles for the guide's one and arrived ahead
of the dialogue. And it happened nearly every time, because the button that
advances the dialogue you are being escorted out of is B: the same button
that makes you run.

Since 1.1.0 the duration is handed back to the engine's own number as soon
as you stand still, and again when a script starts. A step already under
way keeps the speed it began with, the bicycle goes back to 8 rather than
16, and a duration set by another mod is never overwritten.

Newer engine builds do ask for a scripted step on Gen 1. The mod answers those
with the engine's own number, so an escort stays in step under `AUTO RUN` too.

### The files

`main.lua` loads `lib/` and wires it to the engine's hooks and events; each file
in there owns one topic.

| File | What it holds |
| --- | --- |
| `options.lua` | the option rows |
| `movement.lua` | how long a running step takes |
| `indoors.lua` | what counts as a building, for `WALK INDOORS` |
| `free_camera.lua` | the same under the Dramatic Shape cameras |
| `grass.lua` | `BURN GRASS`, one way per generation |
| `trail.lua` | the trail as data: particles and the rainbow's path |
| `marks.lua`, `trail_gb.lua` | its Game Boy art and drawing |
| `gen1_trail.lua`, `world_pass.lua` | getting it under the sprites |
| `gen3_sprites.lua` | the Gen 3 trail and the worn shoes |
| `trail_status.lua` | `TRAIL STATUS` |
| `news.lua` | the WHAT'S NEW window |
| `wrap.lua` | wrapping an engine function without stacking on reload |

## Ideas, and help building them

**Got an idea for something this should do?** Open an issue — there is a
template for it. You do not need to know any Lua, and you do not need to
have worked out how it would be built. Describe what you want and why.

**Want to build it yourself?** Open a pull request. Collaboration is welcome
on any part of this.

Anything you send that includes art has to be your own work — nothing
traced, edited or recoloured from a ROM, a fan game, a wiki or another mod.

## Requirements and legal

Lua source only: no ROM, no ROM-derived data, no game assets. You need
Gen1Recomp and your own legally obtained Pokémon Red or Blue ROM; neither
is provided here.

Not affiliated with, endorsed by, or connected to Nintendo, Game Freak, or
The Pokémon Company. Pokémon and all related names are trademarks of their
respective owners, used here only to describe what this software does.


## Licence

[MIT](LICENSE) — see the file for terms.
