-- Standalone: luajit mods/running_shoes/tests/running_shoes_test.lua
--
-- Drives the movement.speed hook the way Player:step does and asserts the
-- stated effect: B shortens a step by the chosen multiplier, nothing else
-- does, the bicycle and surfing are opt-in, and an earlier handler's
-- opinion survives.
package.path = "./?.lua;./?/init.lua;" .. package.path

local T = require("tests.modkit")
local Runtime = require("src.mods.Runtime")
local Data = require("src.core.Data")
Data:load()

local DIR = os.getenv("RUNNING_SHOES_DIR") or "mods/running_shoes"
local run = T.sdk.loadMod(DIR, { data = Data })
T.eq(#run.errors, 0, "loads clean (" .. tostring(run.errors[1]) .. ")")

T.check(Runtime.wantsHook("movement.speed"), "the movement.speed hook is claimed")

-- Before any Gen 3 load: after one, require answers this file with the Gen 3 facade.
local Overworld = require("src.world.OverworldController")

-- The engine's own numbers (src/world/Player.lua): a walking step is 16
-- frames and the bicycle is 8. Lower is faster.
local WALK, BIKE = 16, 8

local function ctx(opts)
  opts = opts or {}
  return {
    onBike = opts.onBike or false,
    surfing = opts.surfing or false,
    input = { isDown = function(_, btn) return opts.b and btn == "b" end },
    save = {},
    player = opts.player,
  }
end

local function identity(f) return f end
local function speed(frames, c)
  return Runtime.call("movement.speed", identity, frames, c)
end

-- ------- the default: x2, walking only

T.eq(speed(WALK, ctx{}), WALK, "not holding B leaves a step exactly as it was")
T.eq(speed(WALK, ctx{ b = true }), BIKE,
  "holding B at the default x2 lands on the bicycle's own 8 frames")

-- the bicycle and surfing are opt-in, so B alone must not touch them
T.eq(speed(BIKE, ctx{ b = true, onBike = true }), BIKE,
  "the bicycle is untouched while BOOST BIKE is off")
T.eq(speed(WALK, ctx{ b = true, surfing = true }), WALK,
  "surfing is untouched while BOOST SURF is off")

-- ------- every rung of the ladder

local loader = run.loader
-- One options table for the whole suite, written key by key: the rows are
-- independent of each other and a wholesale replace would silently reset
-- whichever one the previous section had turned on.
local OPTS = {}
loader.modOptions.running_shoes = OPTS
local function setOpt(key, value) OPTS[key] = value end
local function setSpeed(value) setOpt("speed", value) end

for _, case in ipairs({
  { "1.5", 11 },   -- 16 / 1.5 = 10.67, rounded
  { "2", 8 },
  { "3", 5 },      -- 16 / 3 = 5.33
  { "4", 4 },
}) do
  setSpeed(case[1])
  T.eq(speed(WALK, ctx{ b = true }), case[2],
    ("x%s turns a 16-frame step into %d"):format(case[1], case[2]))
end

-- ------- the floor
--
-- Steps are whole frames. A step already near the floor must not be driven
-- below it however hard the multiplier pushes.

setSpeed("4")
local floored = speed(6, ctx{ b = true })
T.check(floored >= 4, "a short step is not driven under the 4-frame floor")
T.check(floored <= 6, "and is still no slower than it started")

-- ------- another mod keeps its say
--
-- The wrap calls next() first and multiplies what comes back, so a handler
-- that slowed the player down is respected rather than overwritten.

setSpeed("2")   -- the floor test above left it at x4
local slowed = Runtime.call("movement.speed", function(f) return f * 2 end,
  WALK, ctx{ b = true })
T.eq(slowed, 16, "a doubling handler runs first: 16 -> 32 -> halved back to 16")

-- and one that already made it faster than our own answer is left alone
local quick = Runtime.call("movement.speed", function() return 3 end,
  WALK, ctx{ b = true })
T.eq(quick, 3, "a handler that is already faster than the floor is not slowed")


-- ------- auto-update wiring (engine >= the ModUpdate/ModIndex release)
--
-- The manifest's `github` field is what the launcher's updater and the
-- "Find mods" tab read. And ModUpdate.pickZipAsset prefers an asset named
-- exactly "<id>-<version>.zip" -- so the release file name is part of the
-- contract, not decoration. This asserts the pair actually match.

local Manifest = require("src.mods.Manifest")
local ModUpdate = require("src.mods.ModUpdate")

local fh = assert(io.open(DIR .. "/manifest.json", "rb"))
local body = fh:read("*a"); fh:close()
local declared = body:match('"github"%s*:%s*"([^"]+)"')
T.check(declared ~= nil, "the manifest declares a github repo for updates")
T.check(Manifest.parseGithub(declared) ~= nil,
  "and it parses as owner/repo (" .. tostring(declared) .. ")")

local id = body:match('"id"%s*:%s*"([^"]+)"')
local version = body:match('"version"%s*:%s*"([^"]+)"')
local wanted = id .. "-" .. version .. ".zip"
local picked = ModUpdate.pickZipAsset({
  { name = "Source code (zip)", browser_download_url = "x" },
  { name = wanted, browser_download_url = "y" },
}, id, version)
T.eq(picked and picked.name, wanted,
  "the release asset must be named " .. wanted)

-- ------- a scripted walk must NOT inherit the running step
--
-- The bug this covers: the guide who escorts you somewhere walks at the
-- NPC's fixed 16 frames, but the player's scripted steps reuse whatever
-- `stepFramesCur` the last MANUAL step left on the player -- and
-- OverworldState:updateScriptMoves sets `moving` directly, so the hook is
-- never asked. Run into a cutscene and the player crosses two tiles for
-- the guide's one.
--
-- These drive a real Player rather than a stand-in, so the assertion is
-- against the engine's own arithmetic and would notice if it changed.

-- The restore itself needs nothing but a table carrying `moving` and
-- `stepFramesCur`, which is all the mod touches -- so these run everywhere,
-- including CI's 3-species fixture.

local function walker() return { moving = false, stepFramesCur = nil } end
local function tick() Runtime.call("input.step", function() end, {}, 1 / 60) end

do
  local p = walker()
  T.eq(speed(WALK, ctx{ b = true, player = p }), BIKE,
    "the running step itself is still sped up")
  p.stepFramesCur = BIKE          -- what Player:tryMove stores
  tick()
  T.eq(p.stepFramesCur, WALK, "standing still puts the engine's own duration back")
end

-- the cutscene's own signal: script.started closes the one-frame race where
-- a script queues a move on the tick the running step ended
do
  local p = walker()
  speed(WALK, ctx{ b = true, player = p })
  p.stepFramesCur = BIKE
  Runtime.emit("script.started", { ctx = {} })
  T.eq(p.stepFramesCur, WALK, "a starting script restores it immediately")
end

-- a step still IN PROGRESS must keep its speed: restoring mid-stride would
-- change the duration under a move already part-way across a tile
do
  local p = walker()
  speed(WALK, ctx{ b = true, player = p })
  p.stepFramesCur, p.moving = BIKE, true
  tick()
  T.eq(p.stepFramesCur, BIKE, "a step already under way keeps the speed it started with")
end

-- and we only ever undo OUR number: if anything else has set the duration
-- since, that decision belongs to whoever made it
do
  local p = walker()
  speed(WALK, ctx{ b = true, player = p })
  p.stepFramesCur = 3       -- somebody else's idea, not ours
  tick()
  T.eq(p.stepFramesCur, 3, "another mod's duration is left alone")
end

-- the bicycle restores to the BICYCLE's number, not to walking: vanilla
-- would have left 8 there, and that is what the scripted step should use
do
  local p = walker()
  local sped = speed(BIKE, ctx{ b = true, onBike = true, player = p })
  if sped < BIKE then       -- only meaningful while BOOST BIKE is on
    p.stepFramesCur = sped
    tick()
    T.eq(p.stepFramesCur, BIKE, "on the bicycle it goes back to 8, not 16")
  else
    T.check(true, "BOOST BIKE is off by default, so there is nothing to restore")
  end
end

-- ------- and the same thing against the engine's real arithmetic
--
-- The assertions above take it on trust that `stepFramesCur` is what a
-- scripted step is timed by. These prove it, by counting a real Player
-- across a real tile -- so if the engine ever changes how a step is timed,
-- this notices instead of quietly passing.
--
-- Gated: building a Player needs the player sprites, which the 3-species
-- fixture CI runs on does not carry. The gate reports which way it went
-- rather than skipping silently.

if not _G.love then _G.love = require("tests.love_stub") end
local Player = require("src.world.Player")
local Collision = require("src.world.Collision")

local probe = select(2, pcall(function() return Player.new(Data, 5, 5, "down") end))
local REAL = type(probe) == "table" and probe.update ~= nil
T.check(true, REAL and "full dataset: the real-Player checks ARE running"
                    or "fixture dataset: no player sprites, real-Player checks skipped")

if REAL then
  -- exactly what updateScriptMoves does: no tryMove, so no hook
  local function scriptStep(p, dir)
    p.facing = dir
    p.targetX, p.targetY = Collision.target(p.cellX, p.cellY, dir)
    p.moving, p.progress = true, 0
  end
  local function ticksToCross(p)
    local n = 0
    while p.moving and n < 200 do p:update(); n = n + 1 end
    return n
  end

  local p = Player.new(Data, 5, 5, "down")
  scriptStep(p, "down")
  T.eq(ticksToCross(p), WALK, "a scripted step is 16 frames with nothing in the way")

  -- the bug, end to end: run, stand still, then let a script move you
  speed(WALK, ctx{ b = true, player = p })
  p.stepFramesCur = BIKE
  p.moving = false
  tick()
  scriptStep(p, "down")
  T.eq(ticksToCross(p), WALK,
    "so the escort's scripted step runs at the NPC's speed, not the player's")
end

-- ------- 1.2.0: the grass
--
-- `encounter.roll` is asked on every step onto tall grass and nil
-- suppresses the battle.  These drive it the way OverworldState does and
-- assert the three answers the mod can give, plus the two things it must
-- never do: touch a non-grass roll, and skip the vanilla draw.

T.check(Runtime.wantsHook("encounter.roll"), "the encounter.roll hook is claimed")
T.check(Runtime.wantsHook("render.hud"), "the render.hud hook is claimed")

-- mod.world resolves the live overworld by scanning the state stack for
-- the isOverworld marker, so a stub with one such state is the whole of
-- what the mod reads: a map id, a cell, and the options table the overlay
-- checks before it draws.
local STUB = {
  data = Data,
  save = { flags = {}, options = { zoom = 0, tilt = 0 } },
  input = { isDown = function(_, btn) return btn == "b" end },
}
local WORLD = { isOverworld = true, map = { id = "ROUTE_1" },
                player = { cellX = 3, cellY = 4, facing = "down" } }
STUB.stack = { states = { WORLD } }
loader.game = STUB

local rolls = 0
local function vanillaRoll()
  rolls = rolls + 1
  return { species = "PIKACHU", level = 3 }
end
local function grass()
  return { mapId = "ROUTE_1", terrain = "grass", rng = function() return 0 end }
end
local function roll(c)
  return Runtime.call("encounter.roll", vanillaRoll, {}, c or grass())
end

local function walkOnto(cx, cy)
  WORLD.player.cellX, WORLD.player.cellY = cx, cy
  speed(WALK, ctx{ b = false })       -- a plain step: not running
end
local function runOnto(cx, cy)
  WORLD.player.cellX, WORLD.player.cellY = cx, cy
  speed(WALK, ctx{ b = true })        -- holding B: the shoes are in play
end

-- with both rows off the hook is a pass-through, whatever the player did
setOpt("burn", false); setOpt("safe", false)
runOnto(3, 4)
T.check(roll() ~= nil, "with BURN and SAFE off a running step still meets Pokemon")
T.eq(Runtime.call("encounter.roll", vanillaRoll, {},
                  { mapId = "ROUTE_1", terrain = "water" }) ~= nil, true,
  "water is never touched")

-- SAFE GRASS: running through is quiet, walking through is not
setOpt("safe", true)
runOnto(3, 5)
T.eq(roll(), nil, "SAFE GRASS: a running step meets nothing")
walkOnto(3, 6)
T.check(roll() ~= nil, "SAFE GRASS: walking is left exactly as it was")

-- and the vanilla dice are still thrown on the suppressed step, so the
-- stream every other roll draws from stays where vanilla left it
local before = rolls
runOnto(3, 7)
roll()
T.eq(rolls, before + 1, "a suppressed step still draws the vanilla roll")

-- HALF: one battle in two, running only, and no dice of its own
setOpt("safe", "half")
do
  local met, thrown = 0, rolls
  for i = 1, 20 do
    runOnto(3, i)
    if roll() then met = met + 1 end
  end
  T.eq(met, 10, "SAFE GRASS on HALF: a run meets half the Pokemon")
  T.eq(rolls, thrown + 20, "with every vanilla roll still drawn")
  runOnto(3, 1)
  local empty = Runtime.call("encounter.roll", function() return nil end, {}, grass())
  T.eq(empty, nil, "a step that rolled nothing stays empty")
  met = 0
  for i = 1, 10 do walkOnto(3, i); if roll() then met = met + 1 end end
  T.eq(met, 10, "and walking still meets them all")
end

-- the row was a toggle: what it stored still names a choice
do
  local row
  for _, r in ipairs(loader.optionSchemas.running_shoes) do if r.key == "safe" then row = r end end
  local manager = setmetatable({ game = { mods = loader } }, { __index = require("src.mods.ManagerState") })
  local function shown(stored)
    setOpt("safe", stored)
    return manager:buildOptionRows({ id = "running_shoes" }, { row })[1].value()
  end
  T.eq(shown(true), "ON", "a save with the old ON shows ON")
  T.eq(shown(false), "OFF", "the old OFF shows OFF")
  T.eq(shown(nil), "OFF", "and the default is OFF")
end

setOpt("safe", false)

-- ------- BURN GRASS: the cut, against a REAL Map
--
-- The previous version of this section asserted that the mod had written a
-- key into its own save table, which is a test of bookkeeping and not of
-- anything the player can see.  The grass was never cut, and the test was
-- green the whole time.
--
-- So these drive src/world/Map itself.  The map, the tileset and the block
-- table are built here, but every question asked of them -- blockAt,
-- tileAt, cellTile, isGrassCell, setBlock -- is the engine's own code, and
-- isGrassCell is the exact predicate OverworldState:onStepComplete gates
-- the wild-encounter roll on.  If the tile is not grass to Map, there is no
-- encounter to suppress and nothing left to take on trust.

local Map = require("src.world.Map")
local OverworldState = require("src.world.OverworldController")

local GRASS, GROUND = 0x52, 0x00

local function blockOf(tile)
  local out = {}
  for i = 1, 16 do out[i] = tile end
  return out
end

-- block 0 is grass in all four of its cells, which is what makes the
-- one-clod claim testable: cut one cell and three must still be grass.
-- Block 2 is ALSO grass and is deliberately absent from the swap table
-- below -- the real tileset is full of grass blocks CUT was never meant
-- to be used on, and matching swaps by block id is what left holes in the
-- player's path.
local TILESET = {
  id = "OVERWORLD",
  blocks = { blockOf(GRASS), blockOf(GROUND), blockOf(GRASS) },
  walkable = { GRASS, GROUND },
  grassTile = GRASS,
  doorTiles = {}, warpTiles = {},
}

local rebuilds = 0

local function freshMap(blockId)
  local def = { id = "ROUTE_1", width = 4, height = 4, tileset = "OVERWORLD",
                borderBlock = 0, blocks = {}, warps = {}, signs = {} }
  for i = 1, def.width * def.height do def.blocks[i] = blockId or 0 end
  local map = Map.new(def, TILESET)
  map.renderer = { rebuild = function() rebuilds = rebuilds + 1 end }
  return map
end

-- a stand-in overworld that borrows the engine's OWN replaceBlock and
-- startDustAnim rather than reimplementing them, so what is under test is
-- the mod plus the engine, not the mod plus a second opinion
local function overworldOn(map)
  return { isOverworld = true, map = map,
           player = { cellX = 0, cellY = 0, facing = "down" },
           replaceBlock = OverworldState.replaceBlock,
           -- Gen 1 only, and genuinely so: OverworldState.startDustAnim has
           -- no Gen 2 backing (src/world/gen2/World.lua has no such method),
           -- which is exactly why the Gen 2 cut below never calls it. This
           -- fixture is never reached from the Gen 2 sub-test at the bottom
           -- of this file, but guard it anyway rather than assume a helper
           -- that has already moved once cannot move again.
           startDustAnim = OverworldState and OverworldState.startDustAnim }
end

local MAP = freshMap()
local OW = overworldOn(MAP)
STUB.stack.states = { OW }
STUB.overworld = OW
-- the swap table the engine's own tryCut reads: before -> the fully cut
-- block.  The mod takes ONE cell's quadrant out of it rather than the
-- whole block, which is the difference between a cut and a clearing.
STUB.data = { field = { cutTreeSwaps = { { before = 0, after = 1 } } } }

-- `live` reaches the mod through the tick hook, the way it does in play
local function tick(game) Runtime.call("input.step", function() end, game or STUB, 1 / 60) end
local runner = { px = 0, py = 0, facing = "down", moving = false }

local function stepOnto(cx, cy, holdingB)
  runner.px, runner.py = cx * 16, cy * 16
  speed(WALK, ctx{ b = holdingB, player = runner })
  tick()
  Runtime.emit("world.stepped", { mapId = "ROUTE_1", x = cx, y = cy,
                                  tile = MAP:cellTile(cx, cy) })
end

T.check(MAP:isGrassCell(2, 3), "the fixture map starts as tall grass")

-- with the row off nothing is touched, however hard you run
setOpt("burn", false)
stepOnto(2, 3, true)
T.check(MAP:isGrassCell(2, 3), "BURN GRASS off: running over grass leaves it standing")

setOpt("burn", true)

-- walking is not running, and only running cuts
stepOnto(2, 3, false)
T.check(MAP:isGrassCell(2, 3), "walking over grass leaves it standing")

-- the cut itself
local before = rebuilds
stepOnto(2, 3, true)
T.check(not MAP:isGrassCell(2, 3), "running over grass CUTS it: the cell is no longer grass")
T.eq(MAP:cellTile(2, 3), GROUND, "and the tile under it is the tileset's own cut tile")
T.eq(rebuilds, before + 1, "the map renderer was rebuilt exactly once for the cut")

-- one clod, not four.  cell (2,3) lives in block (1,1) together with
-- (3,3), (2,2) and (3,2); those three are the whole point of the quadrant
-- arithmetic and must be untouched.
T.check(MAP:isGrassCell(3, 3), "the cell beside it is still grass")
T.check(MAP:isGrassCell(2, 2), "the cell above it is still grass")
T.check(MAP:isGrassCell(3, 2), "the cell diagonal to it is still grass")

-- a SECOND cut in the same block has to read the block back as it now
-- stands, or it would start again from the uncut original and undo the
-- first cut
stepOnto(3, 3, true)
T.check(not MAP:isGrassCell(3, 3), "a second cut in the same block also cuts")
T.check(not MAP:isGrassCell(2, 3), "and the first cut is still cut")
T.check(MAP:isGrassCell(2, 2), "while the two cells nobody ran over stay grass")

-- the engine reads isGrassCell to decide whether to roll at all, so a cut
-- cell is not "suppressed" -- there is nothing there to suppress
T.check(not MAP:isGrassCell(2, 3),
  "a cut cell answers no to the predicate the encounter check gates on")

-- ------- IT GROWS BACK, BECAUSE CUT'S GRASS GROWS BACK
--
-- This used to be written into mod.save and re-applied on every entry, so
-- one lap of a route stripped it for the life of that save. The engine's
-- own CUT does not work that way -- it swaps a block in the RUNNING map and
-- writes nothing down, which is why the same bush can be cut twice in one
-- playthrough -- and this is imitating CUT.
T.check(loader.modSave.running_shoes == nil
        or loader.modSave.running_shoes.burnt == nil,
  "nothing about the cut is written into the save")

MAP = freshMap()
OW = overworldOn(MAP)
STUB.stack.states = { OW }
STUB.overworld = OW
tick()
Runtime.emit("map.entered", { mapId = "ROUTE_1" })
T.check(MAP:isGrassCell(2, 3), "walking back in, the grass has grown back")
T.check(MAP:isGrassCell(3, 3), "all of it, not just the first cell")
T.check(MAP:isGrassCell(2, 2), "and what was never cut is grass as it always was")

-- and a save carrying the old table has it thrown away, or an old save
-- would still be flattened by a version that no longer believes in that
loader.modSave.running_shoes = loader.modSave.running_shoes or {}
loader.modSave.running_shoes.burnt = { ROUTE_1 = { ["2,3"] = true } }
Runtime.emit("map.entered", { mapId = "ROUTE_1" })
T.check(loader.modSave.running_shoes.burnt == nil,
  "and what an older version wrote down is cleared out")

-- ------- the cut has to FOLLOW the player, with no holes in it
--
-- Two ways the trail used to break, both fixed by taking one tile id out
-- of the swap table instead of matching whole blocks against it.

-- 1. a grass block the swap table has never heard of still cuts
MAP = freshMap(2)                        -- block 2: grass, and not in the swaps
OW = overworldOn(MAP)
STUB.stack.states = { OW }
STUB.overworld = OW
setOpt("burn", true)
T.check(MAP:isGrassCell(1, 1), "the unlisted grass block starts as grass")
stepOnto(1, 1, true)
T.check(not MAP:isGrassCell(1, 1),
  "a grass block absent from the swap table is cut all the same")
T.eq(MAP:cellTile(1, 1), GROUND, "and it is cut to the same ground tile")

-- 2. every cell of a run is cut, so the path is unbroken
MAP = freshMap(2)
OW = overworldOn(MAP)
STUB.stack.states = { OW }
STUB.overworld = OW
runner.facing = "right"
for cx = 0, 5 do stepOnto(cx, 2, true) end
local holes = 0
for cx = 0, 5 do
  if MAP:isGrassCell(cx, 2) then holes = holes + 1 end
end
T.eq(holes, 0, "running six cells cuts all six: the path has no holes in it")
-- and only that row: the run was one cell wide
T.check(MAP:isGrassCell(0, 3) and MAP:isGrassCell(5, 3),
  "the row beside the path is untouched")
T.check(MAP:isGrassCell(0, 1) and MAP:isGrassCell(5, 1),
  "and so is the row above it")
runner.facing = "down"

setOpt("burn", false)
setOpt("fx", "off")
STUB.stack.states = { WORLD }
STUB.overworld = nil
STUB.data = Data

-- ------- 1.2.0: the trail
--
-- Screen-space, drawn through render.hud over the finished frame.  The
-- stub's love.graphics.rectangle is swapped for a counter, which is the
-- only observable a headless run has: these assert WHETHER it draws and
-- on what condition, never what it looks like.

local VIEWPORT = { width = 640, height = 576, gameX = 0, gameY = 0,
                   gameWidth = 640, gameHeight = 576, scale = 4,
                   dpiX = 1, dpiY = 1 }

local drawn, minX, maxX = 0, nil, nil
local marks = {}                    -- every rect this frame, as { x, w }
local headW, tailW = nil, nil       -- how WIDE the trail is at each end
local realRect = love.graphics.rectangle
love.graphics.rectangle = function(_, x, y, w, h)
  drawn = drawn + 1
  if type(x) == "number" then
    if not minX or x < minX then minX = x end
    if not maxX or x > maxX then maxX = x end
    marks[#marks + 1] = { x = x, y = y, w = w, h = h }
  end
end

-- The width of the trail at each end, and why it is a MAX over a window
-- rather than the width of the single extreme rectangle it used to be.
--
-- A particle is drawn as rows now (see the shape tables in lib/marks.lua), and a
-- row is placed at `centre - width/2` -- so within one particle the
-- NARROWEST row has the largest x and the widest has the smallest. Reading
-- the rectangle at max x therefore reads the tip of the head particle
-- against the waist of the tail one, which says nothing about the taper.
-- Half a cell of screen pixels is comfortably one particle wide, so the
-- widest row inside that window at each end is the honest answer.
local function ends()
  if #marks == 0 then return nil, nil end
  local window = 16 * VIEWPORT.scale / 2
  local head, tail = 0, 0
  for _, m in ipairs(marks) do
    if m.x >= maxX - window and m.w > head then head = m.w end
    if m.x <= minX + window and m.w > tail then tail = m.w end
  end
  return head, tail
end

local function hud()
  drawn, minX, maxX, headW, tailW = 0, nil, nil, nil, nil
  for i = #marks, 1, -1 do marks[i] = nil end
  run.loader.exports.running_shoes.drawTrail(0, 0, VIEWPORT.scale)
  headW, tailW = ends()
  return drawn
end

-- How far the trail reaches, in CELLS of ground.  VIEWPORT is scale 4 at
-- dpi 1, so one world pixel is 4 screen pixels and a cell is 64 of them.
local function trailCells()
  if not (minX and maxX) then return 0 end
  return (maxX - minX) / (16 * VIEWPORT.scale)
end

-- the anchor the overlay measures from is the player object the
-- movement.speed hook is handed, so it needs the pixel fields a real
-- Player carries
local runner = { px = 48, py = 64, facing = "down", moving = true,
                 stepFramesCur = nil }
-- A running player MOVES, and the fixture has to as well. The trail is shed
-- BEHIND him and anything that lands inside his own 16x16 sprite box is
-- suppressed rather than drawn over his face (see BEHIND and onSprite in
-- main.lua), so a runner pinned to one pixel would shed every mark into that
-- box and the overlay would correctly draw nothing at all. One world pixel a
-- tick along the facing is what Player:update does.
local STEP1 = { up = { 0, -1 }, down = { 0, 1 }, left = { -1, 0 }, right = { 1, 0 } }
local function runTicks(n)
  for _ = 1, n do
    Runtime.call("input.step", function() end, STUB, 1 / 60)
    if runner.moving then
      local d = STEP1[runner.facing] or STEP1.down
      runner.px, runner.py = runner.px + d[1], runner.py + d[2]
    end
  end
end

setOpt("fx", "off")
speed(WALK, ctx{ b = true, player = runner })
runTicks(8)
T.eq(hud(), 0, "RUN FX off draws nothing at all")

setOpt("fx", "dust")
speed(WALK, ctx{ b = true, player = runner })
runTicks(8)
T.check(hud() > 0, "RUN FX dust puts a trail on screen while running")

-- ------- the rainbow really draws
--
-- Being in the menu is not enough: the rainbow has no row in the age ramps, and
-- validating the option against them once made it read as "off".
-- The trail is emptied first, or the dust above would draw and pass the check.
setOpt("fx", "off")
speed(WALK, ctx{ b = true, player = runner })
runTicks(80)
T.eq(hud(), 0, "the previous trail is gone before the check")

setOpt("fx", "rainbow")
speed(WALK, ctx{ b = true, player = runner })
runTicks(8)
T.check(hud() > 0, "RUN FX rainbow mette una scia sullo schermo")
setOpt("fx", "dust")

-- standing still sheds no dust: the particles already out live their few
-- frames and the trail empties itself
runner.moving = false
runTicks(40)
T.eq(hud(), 0, "standing still, the trail expires and stops drawing")

-- ------- AUTO RUN: B swaps meaning everywhere at once
do
  local realInput = STUB.input
  local bHeld = false
  STUB.input = { isDown = function(_, btn) return bHeld and btn == "b" end }
  local function step(b)
    bHeld, runner.moving = b, true
    return speed(WALK, ctx{ b = b, player = runner })
  end
  setSpeed("2")
  setOpt("safe", true)

  T.eq(step(false), WALK, "AUTO RUN off: no B is a walk")
  setOpt("auto_run", true)
  T.eq(step(true), WALK, "AUTO RUN: holding B walks")
  runTicks(8)
  T.eq(hud(), 0, "AUTO RUN: and that walk leaves no trail")
  T.check(roll() ~= nil, "AUTO RUN: and SAFE GRASS does not cover it")

  T.eq(step(false), BIKE, "AUTO RUN: without B the step is a run")
  runTicks(8)
  T.check(hud() > 0, "AUTO RUN: with its trail")
  T.eq(roll(), nil, "AUTO RUN: and SAFE GRASS covers it")
  T.eq(speed(BIKE, ctx{ onBike = true }), BIKE, "AUTO RUN: BOOST BIKE off still means off")

  step(false)
  Runtime.emit("script.started", { ctx = {} })
  runTicks(8)
  T.eq(hud(), 0, "AUTO RUN: a scripted walk after a run sheds no trail")

  setOpt("auto_run", false); setOpt("safe", false)
  runner.moving = false
  STUB.input = realInput
end

-- a scripted walk is not a run.  B is re-read every tick precisely so the
-- flag left by the last manual step cannot trail the player through a
-- cutscene, so with B released there is nothing to draw.
local released = { data = Data, save = STUB.save, stack = STUB.stack,
                   input = { isDown = function() return false end } }
runner.moving = true
speed(WALK, ctx{ b = true, player = runner })
for _ = 1, 8 do Runtime.call("input.step", function() end, released, 1 / 60) end
T.eq(hud(), 0, "with B released the trail stops, whatever the last step was")

-- every kind draws, and none of them throws
for _, kind in ipairs({ "dust", "fire", "bolt" }) do
  setOpt("fx", kind)
  runner.moving = true
  speed(WALK, ctx{ b = true, player = runner })
  runTicks(12)
  T.check(hud() > 0, "RUN FX " .. kind .. " draws")
end

-- All four directions and all three kinds. The bolt earns its place here:
-- it is a jagged line drawn UPWARD from its spawn point, so it reaches
-- eleven pixels above its own centre where a puff reaches four, and a guard
-- written around the centre alone lets exactly that case through.
for _, kind in ipairs({ "dust", "fire", "bolt", "rainbow" }) do
  for _, dir in ipairs({ "right", "left", "down", "up" }) do
    setOpt("fx", kind)
    Runtime.emit("map.exited", {})
    runner.facing, runner.moving = dir, true
    runner.px, runner.py = 0, 0
    speed(WALK, ctx{ b = true, player = runner })
    runTicks(10)
    T.check(hud() > 0, ("RUN FX %s running %s puts a trail on screen"):format(kind, dir))
  end
end
runner.facing = "down"

-- ------- how far back the trail actually reaches
--
-- The asked-for shape: at least three cells of ground behind the player,
-- fading out rather than stopping.  A trail is made of particles left in
-- world space that the player runs away from, so its length is speed times
-- lifetime -- which means the lifetime has to be derived from the step
-- duration, or the same mod draws a trail twice as long at half the speed.
--
-- These run the player across the map a world pixel at a time, the way
-- Player:update does, and then measure the spread of what reaches
-- love.graphics.  It is the one assertion here that is about how the thing
-- LOOKS, and it is measured rather than eyeballed.

local function runAcross(ticks)
  Runtime.emit("map.exited", {})            -- start from an empty trail
  runner.facing, runner.moving = "right", true
  runner.px, runner.py = 0, 0
  -- One manual step, which is what tells the mod how long a step is; the
  -- trail's lifetime is read off the answer.  That answer is also how fast
  -- the player then travels -- a 16-pixel cell in `sped` ticks -- so the
  -- walk it was derived from is not what moves him.
  local sped = speed(WALK, ctx{ b = true, player = runner })
  for _ = 1, ticks do
    runner.px = runner.px + 16 / sped
    Runtime.call("input.step", function() end, STUB, 1 / 60)
  end
  return sped
end

-- A ribbon retains the route while running, then retracts completely.
setOpt("fx", "rainbow")
runAcross(30)
hud()
local shortRibbon = trailCells()
runAcross(80)
hud()
T.check(trailCells() > shortRibbon + 3, "rainbow retains a growing route beyond the particle lifetime")
runner.moving = false
runTicks(40)
T.eq(hud(), 0, "rainbow retracts completely after the runner stops")
runner.moving = true
setOpt("fx", "fire")

-- x2: a 16-frame walk becomes an 8-frame step
setOpt("speed", "2")
T.eq(runAcross(40), BIKE, "the x2 run under test really is an 8-frame step")
hud()
local slow = trailCells()
T.check(slow >= 3,
  ("the trail reaches at least three cells back (got %.1f)"):format(slow))

-- x4 halves the step again, and the trail must still be about as long ON
-- THE GROUND.  This is the assertion a fixed frame count fails: the same
-- lifetime at twice the speed draws twice the trail.
setOpt("speed", "4")
T.eq(runAcross(40), 4, "the x4 run under test really is a 4-frame step")
hud()
local fast = trailCells()
T.check(fast >= 3,
  ("at x4 it still reaches three cells back (got %.1f)"):format(fast))
-- Tight on purpose.  A loose bound here passed happily while the lifetime
-- floor was set ABOVE the fastest rung's honest lifetime, which stretched
-- the trail to nearly six cells at x4 -- at exactly the speed the
-- cells-not-frames measure exists to hold steady.
T.check(math.abs(fast - slow) <= 1,
  ("and the two speeds leave the SAME trail, within a cell (%.1f vs %.1f)")
    :format(slow, fast))
setOpt("speed", "2")

-- ------- big at the heel, small at the tail
--
-- The shape a trail has to have: you should be able to tell which end the
-- player is at from a still frame.  The run above goes RIGHTWARDS, so the
-- freshest particles are at the largest x and the oldest at the smallest,
-- and the rectangles at those two ends are what say whether it tapers.
--
-- An earlier pass had smoke EXPAND as it thinned, which is what real smoke
-- does and which read as a smear rather than as a trail; this is the
-- assertion that keeps all three kinds pointing the same way.

-- Not the bolt: a jagged line is one pixel wide at every size, so row width says
-- nothing about it. Its size is checked by eye in game.
for _, kind in ipairs({ "dust", "fire" }) do
  setOpt("fx", kind)
  runAcross(40)
  hud()
  T.check(headW and tailW and headW > tailW,
    ("RUN FX %s tapers: %s wide at the heel, %s at the tail")
      :format(kind, tostring(headW), tostring(tailW)))
end
setOpt("fx", "fire")

-- an engine build with no render.hud call site draws nothing and says so
-- rather than leaving a working option that quietly does nothing
do
  local seen = {}
  local realInfo = require("src.core.Logger").info
  require("src.core.Logger").info = function(fmt, ...)
    seen[#seen + 1] = tostring(fmt)
    return realInfo(fmt, ...)
  end
  for _ = 1, 620 do
    Runtime.call("input.step", function() end, released, 1 / 60)
  end
  require("src.core.Logger").info = realInfo
  local said = false
  for _, line in ipairs(seen) do
    if line:find("render.hud", 1, true) then said = true end
  end
  -- render.hud HAS been called in this suite, so the warning must NOT fire
  T.check(not said, "with render.hud reached, no stale-engine warning is logged")
end

-- the trail belongs to the map it was shed on
runner.moving = true
speed(WALK, ctx{ b = true, player = runner })
runTicks(12)
Runtime.emit("map.exited", { mapId = "ROUTE_1" })
T.eq(hud(), 0, "leaving the map clears the trail")

-- The overlay no longer draws the cut at all, and that is worth asserting
-- rather than merely deleting: with the trail off and BURN GRASS on, over
-- a map with cut cells on it, nothing reaches the screen from this mod.
-- The cut is a block swap the engine draws, so it cannot depend on the one
-- surface that might not exist on an older build.
setOpt("fx", "off")
setOpt("burn", true)
runner.px, runner.py, runner.moving = 2 * 16, 3 * 16, false
speed(WALK, ctx{ b = false, player = runner })
T.eq(hud(), 0, "with the trail off, a map full of cuts draws nothing over the frame")
setOpt("burn", false)

-- ------- 1.7.0: running inside a camera that took the walk away
--
-- The Dramatic Shape voxel mod's 1ST and 3RD rungs replace the grid walk
-- with a continuous one (its lib/FreeMove.lua), and that walk never asks
-- `movement.speed` -- there is no step duration to ask about. Every row of
-- this mod went silent inside those cameras, which is issue #1.
--
-- What is under test here is the mod's side of the seam, so the other mod
-- is stood in for by the two facts this one actually reads: a `mod.find`
-- handle whose exports carry a `lib.require`, and a FreeMove table with the
-- two speed constants and a tick that reads them. Standing it in rather
-- than vendoring their file is the point -- if their numbers change, the
-- arithmetic asserted below is still the arithmetic this mod does.
do
  local FM = {
    WALK = 1.0,
    BIKE = 2.0,
    -- what the constants were WHILE the walk ran, which is the only moment
    -- they are allowed to be anything but their own values
    sawWalk = nil, sawBike = nil,
  }
  function FM.tick(state)
    FM.sawWalk, FM.sawBike = FM.WALK, FM.BIKE
    if FM.boom then error("boom", 0) end
    local p = state.player
    p.px = p.px + FM.WALK
  end
  local pristine = FM.tick

  local V = { require = function(name)
    if name == "FreeMove" then return FM end
    error("no such module: " .. tostring(name), 0)
  end }

  loader.mods.DRAMATIC_SHAPE = {
    manifest = { id = "DRAMATIC_SHAPE", version = "1.8.2" },
    enabled = true, failed = false,
  }
  loader.exports.DRAMATIC_SHAPE = { lib = V }

  -- B is held or not held on demand for this section, instead of the
  -- always-down stub the rest of the file walks around with
  local realInput = STUB.input
  local bHeld, onBike = false, false
  STUB.input = { isDown = function(_, btn) return bHeld and btn == "b" end }

  tick()   -- the attach happens on a logic tick, not at load
  T.neq(FM.tick, pristine, "the free-roam walk is wrapped once the other mod is found")

  local free = { px = 0, py = 0, facing = "down", moving = false, surfing = false }
  local function freeTick()
    STUB.save.onBike = onBike
    tick()
    FM.sawWalk, FM.sawBike = nil, nil
    FM.tick({ player = free })
  end

  setSpeed("2")

  -- walking: the other mod's own numbers, untouched
  bHeld = false
  freeTick()
  T.eq(FM.sawWalk, 1.0, "not running: the free walk keeps its own speed")

  -- running: 16 frames a cell divided by two IS two pixels a frame
  bHeld = true
  freeTick()
  T.eq(FM.sawWalk, 2.0, "holding B doubles the free walk at x2")
  T.eq(FM.WALK, 1.0, "and the constant is put straight back afterwards")
  T.eq(FM.BIKE, 2.0, "the bike constant too")

  -- the floor is the same floor: MIN_FRAMES (4) frames a cell is 4 px a frame
  setSpeed("4")
  freeTick()
  T.eq(FM.sawWalk, 4.0, "x4 lands exactly on the floor the grid arm keeps")

  -- BOOST BIKE is opt-in here as well, and the bike is clamped by the same
  -- floor rather than running away to eight pixels a frame
  onBike = true
  setOpt("bike", false)
  freeTick()
  T.eq(FM.sawWalk, 1.0, "on the bike with BOOST BIKE off, nothing is sped up")
  T.eq(FM.sawBike, 2.0, "and the bike's own speed is left alone")
  setOpt("bike", true)
  freeTick()
  T.eq(FM.sawBike, 4.0, "with BOOST BIKE on the bike is boosted, and clamped to the floor")
  setOpt("bike", false)
  onBike = false

  -- BOOST SURF likewise, off the player the free walk is moving
  free.surfing = true
  setOpt("surf", false)
  freeTick()
  T.eq(FM.sawWalk, 1.0, "surfing with BOOST SURF off is not sped up")
  setOpt("surf", true)
  freeTick()
  T.eq(FM.sawWalk, 4.0, "and is sped up once the row is on")
  setOpt("surf", false)
  free.surfing = false

  -- ------- and the rest of the mod comes back with it
  --
  -- The speed was never the whole outage: CUT GRASS, SAFE GRASS and the
  -- trail all read `running`, which only `movement.speed` used to set. The
  -- free walk fires OverworldState:onStepComplete per cell crossed, so the
  -- encounter roll below is the same call the engine makes there.
  setSpeed("2")
  setOpt("safe", true)
  WORLD.player.cellX, WORLD.player.cellY = 3, 4

  bHeld = false
  freeTick()
  T.check(roll() ~= nil, "SAFE GRASS: walking the free camera still meets Pokemon")

  bHeld = true
  freeTick()
  T.eq(roll(), nil, "SAFE GRASS: running the free camera meets nothing")

  -- and a manual grid step puts the free-camera readings back, so stepping
  -- off the rung cannot leave the mod thinking it is still in one
  speed(WALK, ctx{ b = false, player = runner })
  T.check(roll() ~= nil, "a grid step clears what the free camera left behind")
  setOpt("safe", false)

  -- ------- the wrap must not eat somebody else's crash
  --
  -- The constants have to be restored on the way out of a throw as much as
  -- on the way out of a return, and the throw itself belongs to whoever
  -- raised it: swallowing another mod's error here would hide their bug
  -- behind ours.
  bHeld = true
  FM.boom = true
  STUB.save.onBike = false
  tick()
  T.raises(function() FM.tick({ player = free }) end, "boom",
    "a throw out of the free walk is passed straight on, not swallowed")
  T.eq(FM.sawWalk, 2.0, "the throwing walk did run at the boosted speed")
  T.eq(FM.WALK, 1.0, "a throw out of the free walk still restores the walk constant")
  T.eq(FM.BIKE, 2.0, "and the bike one")
  FM.boom = false
  bHeld = false

  -- ------- and the other mod reloading must not strand the wrap
  --
  -- Reloading only the voxel mod hands out a fresh tick with our wrapper
  -- nowhere in it. A "have we attached?" flag would say yes and sit there,
  -- so the pair (their table, our wrapper) is what gets re-checked instead.
  -- Its bookkeeping fields are deliberately left behind here: the unwind
  -- must decline to fire, because the tick on the table is no longer ours
  -- and putting our old inner back would throw the new one away.
  local reloaded = false
  FM.tick = function(state)
    reloaded = true
    FM.sawWalk, FM.sawBike = FM.WALK, FM.BIKE
    state.player.px = state.player.px + FM.WALK
  end
  bHeld = true
  freeTick()
  T.check(reloaded, "a fresh tick from the other mod is the one that runs")
  T.eq(FM.sawWalk, 2.0, "and it is wrapped again, rather than left behind a done flag")
  T.eq(FM.WALK, 1.0, "with the constant restored as before")

  -- a FreeMove that sprints by itself (runSpeed answers) must not be boosted again
  FM.runSpeed = function() return 2.0 end
  freeTick()
  T.eq(FM.sawWalk, 1.0, "a FreeMove that already sprints is not boosted a second time")
  FM.runSpeed = function() return nil end
  freeTick()
  T.eq(FM.sawWalk, 2.0, "and is boosted when its own sprint declines")
  FM.runSpeed = nil
  bHeld = false

  loader.mods.DRAMATIC_SHAPE = nil
  loader.exports.DRAMATIC_SHAPE = nil
  FM.tick = pristine   -- the old mod is gone, its wrap with it

  -- the voxel mod's current id: it renamed itself and keeps DRAMATIC_SHAPE
  -- only in previous_ids, which mod.find does not follow
  local FM2 = { WALK = 1.0, BIKE = 2.0 }
  function FM2.tick(state) FM2.sawWalk = FM2.WALK end
  local pristine2 = FM2.tick
  local NEW_ID = "Gen2Recomped-DramaticShapes"
  loader.mods[NEW_ID] = { manifest = { id = NEW_ID, version = "0.7.71" },
                          enabled = true, failed = false }
  loader.exports[NEW_ID] = { lib = { require = function(name)
    if name == "FreeMove" then return FM2 end
    error("no such module: " .. tostring(name), 0)
  end } }
  bHeld = true
  tick()
  T.neq(FM2.tick, pristine2, "the voxel mod is found under its current id too")
  FM2.tick({ player = free })
  T.eq(FM2.sawWalk, 2.0, "and its free walk is boosted")
  bHeld = false
  loader.mods[NEW_ID] = nil
  loader.exports[NEW_ID] = nil

  STUB.input = realInput
  STUB.save.onBike = nil
  setSpeed("2")
end

love.graphics.rectangle = realRect
loader.game = nil

run.release()

-- ------- runs on Gen 2 as well
--
-- The manifest claims gen1+gen2, and a claim the loader does not honour is
-- worse than no claim: on a Gold boot the mod would be listed and inert.
-- The harness takes the generation directly and runs the real loader, so
-- this is the gate itself answering. A skip is deliberately not an error,
-- which is why the state is asserted and not merely the error count.
--
-- The dataset is built with methods-only inheritance: T.fixtures.fresh()
-- otherwise reaches the already-loaded Data singleton through __index and
-- the second load re-registers namespaces the fixture does not carry.
do
  local D = T.fixtures.fresh()
  setmetatable(D, { __index = function(_, k)
    local v = Data[k]
    if type(v) == "function" then return v end
    return nil
  end })
  local gen2Run = T.sdk.loadMod(DIR, { data = D, generation = 2 })
  T.eq(gen2Run.mod and gen2Run.mod.state, "loaded",
    "runs on gen 2 (" .. tostring(gen2Run.mod and gen2Run.mod.skipReason) .. ")")
  T.eq(#gen2Run.errors, 0, "and loads on gen 2 with no boot errors")
  gen2Run.release()
end

-- ------- 1.6.0: BURN GRASS and RUN FX, actually running on Gold
--
-- Both used to switch themselves off the moment `save.generation == 2`.
-- Driving them clean-loaded and asserting "no error" (above) cannot catch
-- that -- it never asks either row to DO anything. These do, against real
-- Gen 2 engine modules: `src/world/gen2/Map`, the real `World.changeBlock` /
-- `World.replaceBlock` a stand-in world borrows exactly the way the Gen 1
-- section above borrows `OverworldState.replaceBlock`, and `FieldMoves
-- .CUT_BLOCKS`, the table Gold's own CUT reads.
do
  local D = T.fixtures.fresh()
  setmetatable(D, { __index = function(_, k)
    local v = Data[k]
    if type(v) == "function" then return v end
    return nil
  end })
  local run2 = T.sdk.loadMod(DIR, { data = D, generation = 2 })
  T.eq(run2.mod and run2.mod.state, "loaded", "the Gen 2 fixture loads clean")
  local loader2 = run2.loader

  local Map2 = require("src.world.gen2.Map")
  local FieldMoves2 = require("src.world.gen2.FieldMoves")
  local World2 = require("src.world.gen2.World")

  -- A tileset CUT_BLOCKS has never heard of on any real cart, built here
  -- rather than borrowed off TILESET_KANTO so the fixture does not depend on
  -- the ROM's own tile numbering. The row shape is CUT_BLOCKS' own
  -- (src/world/gen2/FieldMoves.lua:262): { after block, animation }, 1 for
  -- the grass swirl -- block 1 (all GRASS_TILE) cuts to block 2 (all
  -- GROUND_TILE). Block 0 is a dummy never placed on the map: Map:cellCollision
  -- (src/world/gen2/Map.lua:58) treats block id 0 as the cart's own "nothing
  -- here" sentinel and answers COLL_WALL for it outright, same as a real
  -- boot's border filler, so the fixture has to start its real blocks at 1
  -- the way every extracted tileset does. Block 3 is ALSO grass and,
  -- like the Gen 1 fixture's block 2 above, deliberately absent from the
  -- table, so the "any grass row's collision answers for an unlisted block"
  -- fallback in `gen2AfterIdFor` stays honest rather than untested.
  local GRASS_TILE, GROUND_TILE = 5, 1
  local COLL_TALL_GRASS, COLL_LAND = 0x18, 0x00
  local function blockOf(tile)
    local out = {}
    for i = 1, 16 do out[i] = tile end
    return out
  end
  local TILESET_ID = "TEST_TILESET_G2"
  local TILESET2 = {
    id = TILESET_ID,
    blocks = { blockOf(GROUND_TILE), blockOf(GRASS_TILE), blockOf(GROUND_TILE),
               blockOf(GRASS_TILE) },
    collision = {
      { COLL_LAND, COLL_LAND, COLL_LAND, COLL_LAND },                     -- id 0, unused
      { COLL_TALL_GRASS, COLL_TALL_GRASS, COLL_TALL_GRASS, COLL_TALL_GRASS }, -- id 1
      { COLL_LAND, COLL_LAND, COLL_LAND, COLL_LAND },                     -- id 2
      { COLL_TALL_GRASS, COLL_TALL_GRASS, COLL_TALL_GRASS, COLL_TALL_GRASS }, -- id 3
    },
  }
  FieldMoves2.CUT_BLOCKS[TILESET_ID] = { [1] = { 2, 1 } }

  local function freshMap2(blockId)
    local def = { id = "TEST_ROUTE", width = 4, height = 4, tileset = TILESET_ID,
                  borderBlock = 0, blocks = {}, warps = {}, connections = {} }
    for i = 1, def.width * def.height do def.blocks[i] = blockId or 1 end
    return Map2.new(def, TILESET2)
  end

  -- Borrows the engine's own changeBlock / replaceBlock / refreshMapImages
  -- rather than reimplementing them, so what is under test is the mod plus
  -- the engine and not the mod plus a second opinion -- same principle as
  -- the Gen 1 overworldOn() stand-in above.
  local function worldOn(map)
    return { map = map, blockEdits = {},
             changeBlock = World2.changeBlock, replaceBlock = World2.replaceBlock,
             refreshMapImages = World2.refreshMapImages }
  end

  local MAP2 = freshMap2()
  local WORLD2 = worldOn(MAP2)
  local STUB2 = { data = D, save = { generation = 2, options = { zoom = 0, tilt = 0 } },
                  input = { isDown = function(_, btn) return btn == "b" end },
                  world = WORLD2, stack = { states = {} } }
  loader2.game = STUB2

  local OPTS2 = {}
  loader2.modOptions.running_shoes = OPTS2
  local function setOpt2(key, value) OPTS2[key] = value end

  local function speed2(frames, c) return Runtime.call("movement.speed", identity, frames, c) end
  local function ctx2(opts)
    opts = opts or {}
    return { onBike = false, surfing = false,
             input = { isDown = function(_, btn) return opts.b and btn == "b" end },
             save = STUB2.save, player = opts.player }
  end
  local function tick2(game) Runtime.call("input.step", function() end, game or STUB2, 1 / 60) end

  local runner2 = { px = 0, py = 0, facing = "down", moving = false }
  local function stepOnto2(cx, cy, holdingB)
    runner2.px, runner2.py = cx * 16, cy * 16
    speed2(16, ctx2{ b = holdingB, player = runner2 })
    tick2()
    Runtime.emit("world.stepped", { mapId = "TEST_ROUTE", x = cx, y = cy })
  end

  T.check(MAP2:isGrassCell(2, 3), "the Gen 2 fixture map starts as tall grass")

  setOpt2("burn", false)
  stepOnto2(2, 3, true)
  T.check(MAP2:isGrassCell(2, 3), "BURN GRASS off: running over Gen 2 grass leaves it standing")

  setOpt2("burn", true)
  stepOnto2(2, 3, false)
  T.check(MAP2:isGrassCell(2, 3), "walking over Gen 2 grass leaves it standing")

  stepOnto2(2, 3, true)
  T.check(not MAP2:isGrassCell(2, 3),
    "running over Gen 2 grass CUTS it: the cell is no longer grass")
  T.check(MAP2:isGrassCell(3, 3), "the Gen 2 cell beside it is still grass")
  T.check(MAP2:isGrassCell(2, 2), "the Gen 2 cell above it is still grass")
  T.check(MAP2:isGrassCell(3, 2), "the Gen 2 cell diagonal to it is still grass")

  -- the block itself changed, not merely the predicate: blockAt no longer
  -- names the block the fixture map started every cell on
  T.check(MAP2:blockAt(1, 1) ~= 1,
    "the Gen 2 block under the cut cell is a new, synthesized id")

  T.check(loader2.modSave.running_shoes == nil
          or loader2.modSave.running_shoes.burnt == nil,
    "the Gen 2 cut is not written into the save either")

  -- an unlisted grass block (block 3, absent from CUT_BLOCKS) still cuts,
  -- the same "no holes down the path" guarantee the Gen 1 suite pins above
  MAP2 = freshMap2(3)
  WORLD2 = worldOn(MAP2)
  STUB2.world = WORLD2
  T.check(MAP2:isGrassCell(1, 1), "the unlisted Gen 2 grass block starts as grass")
  stepOnto2(1, 1, true)
  T.check(not MAP2:isGrassCell(1, 1),
    "a Gen 2 grass block absent from CUT_BLOCKS is cut all the same")

  -- and it grows back here too, the same as the Gen 1 arm
  MAP2 = freshMap2()
  WORLD2 = worldOn(MAP2)
  STUB2.world = WORLD2
  tick2()
  Runtime.emit("map.entered", { mapId = "TEST_ROUTE" })
  T.check(MAP2:isGrassCell(2, 3),
    "walking back into the Gen 2 map, the grass has grown back")

  setOpt2("burn", false)

  -- SAFE GRASS on Gold: every land roll says terrain "grass", caves and the
  -- Bug-Catching Contest included, so only a "wild" roll on a grass cell counts.
  do
    local rolled = 0
    local function vanilla2() rolled = rolled + 1; return { species = "PIKACHU", level = 3 } end
    local function roll2(kind, environment)
      return Runtime.call("encounter.roll", vanilla2, {},
        { mapId = "TEST_ROUTE", terrain = "grass", kind = kind, environment = environment })
    end
    local function runOn2(map, cx, cy)
      WORLD2 = worldOn(map)
      WORLD2.player = { cellX = cx, cellY = cy }
      STUB2.world = WORLD2
      speed2(16, ctx2{ b = true, player = runner2 })
      tick2()
    end
    setOpt2("safe", true)
    runOn2(freshMap2(), 1, 1)
    T.eq(roll2("wild"), nil, "Gen 2 SAFE GRASS: a running step on tall grass meets nothing")
    T.check(roll2("contest") ~= nil, "Gen 2 SAFE GRASS leaves the Bug-Catching Contest alone")
    T.check(roll2("sweet_scent") ~= nil, "Gen 2 SAFE GRASS leaves Sweet Scent alone")
    runOn2(freshMap2(2), 1, 1)
    T.check(roll2("wild", "CAVE") ~= nil,
      "Gen 2 SAFE GRASS: a running step on a cave floor still meets Pokemon")
    T.eq(rolled, 4, "the vanilla roll is still drawn on every step")
    setOpt2("safe", "half")
    runOn2(freshMap2(), 1, 1)
    local met = 0
    for _ = 1, 10 do if roll2("wild") then met = met + 1 end end
    T.eq(met, 5, "Gen 2 SAFE GRASS on HALF meets half")
    setOpt2("safe", false)
  end

  loader2.game = nil
  FieldMoves2.CUT_BLOCKS[TILESET_ID] = nil
  run2.release()
end

-- ------- the rainbow
--
-- The other effects are a ramp read by AGE; here the colour belongs to the mark,
-- so consecutive marks walk the spectrum along the path.
do
  setOpt("fx", "rainbow")
  local seen = {}
  MAP = freshMap()
  OW = overworldOn(MAP)
  STUB.stack.states = { OW }
  STUB.overworld = OW
  for _ = 1, 12 do
    stepOnto(2, 3, true)
    tick()
  end
  setOpt("fx", "dust")

  -- RAINBOW has to be among the choices, or no player can reach it
  local schema = loader.optionSchemas and loader.optionSchemas.running_shoes
  T.check(schema ~= nil, "the option schema is there")
  if schema then
    local fx
    for _, row in ipairs(schema) do if row.key == "fx" then fx = row end end
    T.check(fx ~= nil, "it has the RUN FX row")
    local has = false
    for _, c in ipairs((fx and fx.choices) or {}) do
      if c[2] == "rainbow" then has = true end
    end
    T.check(has, "with RAINBOW among the choices")
  end


end

-- ------- Gen 3
--
-- The ladder is a multiple of WALKING in every generation, and a Gen 3 running
-- step arrives already halved: dividing that again would crush every rung onto
-- the floor. The hop guard matters as much: Gen 3 routes ledge jumps through this
-- same hook, and a jump in half its frames lands wrong.
do
  run.release()
  local D3 = T.fixtures.fresh()
  setmetatable(D3, { __index = function(_, k)
    local v = Data[k]; if type(v) == "function" then return v end; return nil
  end })
  local run3 = T.sdk.loadMod(DIR, { data = D3, generation = 3 })
  T.eq(run3.mod and run3.mod.state, "loaded", "runs on gen 3: " .. tostring(run3.mod and run3.mod.skipReason))
  T.eq(#run3.errors, 0, "and loads without boot errors")
  local rows = run3.loader.optionSchemas.running_shoes
  local keys = {}
  for _, row in ipairs(rows) do keys[row.key] = row end
  T.check(keys.shoe_model and keys.shoe_color, "Gen 3 has the SHOE MODEL and SHOE COLOUR rows")
  T.eq(keys.shoe_model.default, "off", "the shoes are off by default")
  T.eq(keys.auto_run and keys.auto_run.default, false, "AUTO RUN is off by default")
  T.eq(keys.trail_status and keys.trail_status.default, false, "TRAIL STATUS is off by default")

  local opts3 = {}
  run3.loader.modOptions.running_shoes = opts3
  local input3 = { isDown = function(_, b) return b == "b" end }
  local function step3(frames, c)
    c.input = input3
    c.player = c.player or { cellX = 1, cellY = 1, facing = "down", px = 16, py = 16 }
    return Runtime.call("movement.speed", function(f) return f end, frames, c)
  end
  opts3.speed = "2"
  T.eq(step3(8, { running = true }), 8, "x2 on Gen 3 is the game's own run")
  T.eq(step3(16, { running = false }), 8, "also before the shoes are obtained")
  opts3.auto_run = true
  T.eq(step3(8, { running = true }), 16, "AUTO RUN on Gen 3: B undoes the game's own run")
  opts3.auto_run = false
  opts3.speed = "1.5"
  T.eq(step3(8, { running = true }), 8, "x1.5 never slows the game's own run")
  opts3.speed = "3"
  T.eq(step3(8, { running = true }), 5, "x3 is 5 frames")
  opts3.speed = "4"
  T.eq(step3(8, { running = true }), 4, "x4 is 4 frames")
  T.eq(step3(32, { player = { jumping = true, facing = "down", px = 0, py = 0 } }), 32,
    "a jump is not sped up")
  T.eq(step3(16, { underwater = true }), 16, "no running underwater")
  T.eq(step3(8, { player = { runningDisallowed = function() return true end, cellX = 1, cellY = 1,
    facing = "down", px = 0, py = 0 }, running = false }), 8,
    "where the game forbids running the step is unchanged")

  -- every model named by the option has a sheet on disk, for both players
  for _, choice in ipairs(keys.shoe_model.choices) do
    if choice[2] ~= "off" then
      local f = io.open(DIR .. "/assets/gen3/shoes_male_" .. choice[2] .. ".png", "rb")
      T.check(f ~= nil, "shoe sheet for " .. choice[2])
      if f then f:close() end
    end
  end
  run3.release()
end

-- ------- WALK INDOORS: a building is walked through, trail and all
do
  local bHeld = false
  local input = { isDown = function(_, b) return bHeld and b == "b" end }
  -- `places` = { { what it is, is it a building, how to be there } }
  local function check(name, generation, game, places)
    local D = T.fixtures.fresh()
    setmetatable(D, { __index = function(_, k)
      local v = Data[k]; if type(v) == "function" then return v end; return nil
    end })
    local loaded = T.sdk.loadMod(DIR, { data = D, generation = generation })
    local default
    for _, row in ipairs(loaded.loader.optionSchemas.running_shoes) do
      if row.key == "walk_indoors" then default = row.default end
    end
    T.eq(default, false, name .. ": WALK INDOORS is offered, and off by default")
    game.save, game.input = {}, input
    local rectangle = love.graphics.rectangle
    local function run(options, b)
      bHeld = b
      loaded.loader.modOptions.running_shoes = options
      Runtime.emit("map.exited", {})
      local player = { px = 0, py = 0, facing = "right", cellX = 1, cellY = 1, moving = true }
      Runtime.call("input.step", function() end, game, 1 / 60)
      -- what a Gen 3 cart hands over while B is held, running shoes on
      local native = generation == 3 and b
      local frames = Runtime.call("movement.speed", identity, native and 8 or WALK,
        { input = input, player = player, running = native })
      for _ = 1, 20 do
        player.px = player.px + 2
        Runtime.call("input.step", function() end, game, 1 / 60)
      end
      local fills = 0
      love.graphics.rectangle = function() fills = fills + 1 end
      loaded.loader.exports.running_shoes.drawTrail(0, 0, 1)
      love.graphics.rectangle = rectangle
      return frames, fills > 0
    end
    for _, place in ipairs(places) do
      local where, building, enter = name .. ", " .. place[1], place[2], place[3]
      enter()
      for _, auto in ipairs({ false, true }) do
        local mode = where .. (auto and " with AUTO RUN" or "")
        local function shoes(value) return { fx = "rainbow", auto_run = auto, walk_indoors = value } end
        for _, off in ipairs({ "default", false }) do
          local value = off
          if off == "default" then value = nil end
          local frames, trail = run(shoes(value), not auto)
          T.eq(frames, BIKE, mode .. ", " .. tostring(off) .. ": runs")
          T.check(trail, mode .. ", " .. tostring(off) .. ": with a trail")
        end
        local frames, trail = run(shoes(true), not auto)
        T.eq(frames, building and WALK or BIKE, mode .. ", on: " .. (building and "walks" or "still runs"))
        T.eq(trail, not building, mode .. ", on: the trail agrees")
        if building then
          T.eq((run(shoes(true), auto)), WALK, mode .. ", on: whatever B says")
        end
      end
    end
    loaded.release()
  end

  Overworld._setGameForTest({ data = { field = { bikeRiding = { maps = { "ROUTE_23" },
    tilesets = { "OVERWORLD", "FOREST", "UNDERGROUND", "SHIP_PORT", "CAVERN" } } } } })
  local red = { overworld = { bikeAllowed = Overworld.bikeAllowed }, stack = STUB.stack }
  local function redMap(id, tileset, outdoor)
    return function() red.overworld.map = { id = id, def = { tileset = tileset, outdoor = outdoor } } end
  end
  check("Gen 1", 1, red, {
    { "a town", false, redMap("PALLET_TOWN", "OVERWORLD") },
    { "a house", true, redMap("REDS_HOUSE_1F", "REDS_HOUSE_1") },
    { "a cave", false, redMap("MT_MOON_1F", "CAVERN") },
    { "Route 23", false, redMap("ROUTE_23", "PLATEAU") },
    { "an authored garden", false, redMap("GARDEN", "GARDEN", true) },
  })
  Overworld._setGameForTest(nil)

  local gold = { world = {} }
  local function goldMap(environment)
    return function() gold.world.map = { def = { environment = environment } } end
  end
  check("Gold", 2, gold, {
    { "a route", false, goldMap("ROUTE") }, { "a town", false, goldMap("TOWN") },
    { "a cave", false, goldMap("CAVE") }, { "a house", true, goldMap("INDOOR") },
    { "a gate", true, goldMap("GATE") }, { "a tower", true, goldMap("DUNGEON") },
  })

  local GameVersion = require("src.core.GameVersion")
  local Map3 = require("src.core.game3.map")
  local realGet, realDef = GameVersion.get, Map3._def
  local function map3(mapType) return function() Map3._def = { mapType = mapType } end end
  for _, cart in ipairs({ "ruby", "sapphire", "emerald", "firered", "leafgreen" }) do
    GameVersion.get = function() return cart end
    check(cart, 3, { phase = "field" }, {
      { "a town", false, map3(1) }, { "a route", false, map3(3) }, { "a cave", false, map3(4) },
      { "a building", true, map3(8) },
    })
  end
  GameVersion.get, Map3._def = realGet, realDef
end

-- ------- what a run must not leave behind for later
do
  local function load(generation, opts)
    local D = T.fixtures.fresh()
    setmetatable(D, { __index = function(_, k)
      local v = Data[k]; if type(v) == "function" then return v end; return nil
    end })
    local loaded = T.sdk.loadMod(DIR, { data = D, generation = generation })
    loaded.loader.modOptions.running_shoes = opts
    return loaded
  end
  local input = { isDown = function(_, b) return b == "b" end }
  local function step(game) Runtime.call("input.step", function() end, game, 1 / 60) end
  local function run(player) speed(WALK, ctx{ b = true, player = player }) end
  local function wildRoll(kind)
    return Runtime.call("encounter.roll", function() return { species = "PIKACHU", level = 3 } end, {},
      { terrain = "grass", kind = kind })
  end

  -- REPEL drops the rolled battle; the next one is fished up without a step
  local one = load(1, { fx = "dust", trail_status = true })
  local overworld, wipe = {}, {}
  local top = overworld
  local game = { save = {}, input = input, overworld = overworld, stack = { top = function() return top end } }
  local player = { px = 0, py = 0, facing = "down" }
  local function meet()
    local battle = { enemy = { mon = {} } }
    Runtime.emit("battle.started", { battle = battle, kind = "wild" })
    return battle.enemy.stages and battle.enemy.stages.accuracy
  end
  step(game); run(player); wildRoll()
  top = wipe; step(game)
  T.eq(meet(), -1, "the battle met at a run is hit, through the wipe before it")
  top = overworld
  run(player); wildRoll(); step(game)
  T.eq(meet(), nil, "a roll REPEL dropped leaves nothing for the next battle")
  one.release()

  local two = load(2, { fx = "fire", trail_status = true })
  local map = { isGrassCell = function() return true end }
  local gold = { save = {}, input = input, world = { map = map, player = { cellX = 1, cellY = 1 } } }
  local function meet2()
    local got
    local battle = { enemy = {}, applyStatus = function(_, _, status) got = status end }
    Runtime.emit("battle.started", { battle = battle, kind = "wild" })
    return got
  end
  step(gold); run(player); wildRoll("wild")
  T.eq(meet2(), "burn", "Gold: the battle met at a run is burned")
  run(player); wildRoll("wild"); step(gold)
  T.eq(meet2(), nil, "Gold: a dropped roll leaves nothing for the next battle")
  two.release()

  -- a cutscene walking the player after a run
  local burn = load(1, { fx = "dust", burn = true })
  local asked = 0
  local field = { save = {}, input = input, overworld = { map = { def = { tileset = "OVERWORLD" }, tileset = {},
    cellTile = function() asked = asked + 1; return 0 end } } }
  step(field); run(player)
  Runtime.emit("world.stepped", { x = 1, y = 1 })
  T.eq(asked, 1, "a running step tries to cut its cell")
  Runtime.emit("script.started", { ctx = {} })
  Runtime.emit("world.stepped", { x = 1, y = 2 })
  T.eq(asked, 1, "a scripted step after a run does not burn grass")
  burn.release()

  -- a Gen 3 battle fled before turn one keeps its line to itself
  local three = load(3, { fx = "fire", trail_status = true })
  local Battle3 = require("src.core.game3.battle")
  local Collision3 = require("src.core.game3.collision")
  local adapter, isGrass = Battle3._adapter, Collision3.isGrass
  local said = {}
  Battle3._adapter = { applyStatus = function() return true end,
    say = function(_, text) said[#said + 1] = text end }
  Collision3.isGrass = function() return true end
  run(player)
  Runtime.call("encounter.roll", function() return { species = "PIKACHU", level = 3 } end, {},
    { terrain = "land", opts = { x = 1, y = 1 } })
  Runtime.emit("battle.started", { battle = { enemy = {} }, kind = "wild" })
  Runtime.emit("battle.started", { battle = { enemy = {} }, kind = "trainer" })
  Runtime.emit("battle.turn_started", {})
  T.eq(#said, 0, "a trainer battle does not tell the last wild one's burn")
  three.loader.modOptions.running_shoes = { safe = "half" }
  local met = 0
  for _ = 1, 10 do
    if Runtime.call("encounter.roll", function() return { species = "PIKACHU", level = 3 } end, {},
      { terrain = "land", opts = { x = 1, y = 1 } }) then met = met + 1 end
  end
  T.eq(met, 5, "Gen 3 SAFE GRASS on HALF meets half")
  Battle3._adapter, Collision3.isGrass = adapter, isGrass
  three.release()

  -- a warp pad on the same map raises no map event
  local pad = load(1, { fx = "rainbow" })
  local fills, rectangle = 0, love.graphics.rectangle
  local runner = { px = 0, py = 0, facing = "right", moving = true }
  local function count()
    fills = 0
    love.graphics.rectangle = function() fills = fills + 1 end
    pad.loader.exports.running_shoes.drawTrail(0, 0, 1)
    love.graphics.rectangle = rectangle
    return fills
  end
  run(runner)
  for _ = 1, 40 do runner.px = runner.px + 2; step(field) end
  local long = count()
  runner.px = runner.px + 320
  runner.moving = false
  step(field)
  T.check(long > 0, "the run left a rainbow")
  T.eq(count(), 0, "and a warp on the same map does not keep it")
  pad.release()
end

-- ------- RAMP UP: the first steps close in on the chosen speed, a stop starts over
do
  local input = { isDown = function(_, b) return b == "b" end }
  for generation = 1, 3 do
    local D = T.fixtures.fresh()
    setmetatable(D, { __index = function(_, k)
      local v = Data[k]; if type(v) == "function" then return v end; return nil
    end })
    local loaded = T.sdk.loadMod(DIR, { data = D, generation = generation })
    local opts = { speed = "4", fx = "off" }
    loaded.loader.modOptions.running_shoes = opts
    local game = { save = {}, input = input }
    local player = { px = 0, py = 0, cellX = 0, cellY = 0, facing = "right" }
    -- Gen 3 hands over its own run, already halved
    local frames = generation == 3 and 8 or WALK
    local function tickWhile(moving, n)
      player.moving = moving
      for _ = 1, n do Runtime.call("input.step", function() end, game, 1 / 60) end
    end
    local function runSteps(n)
      local got = {}
      for i = 1, n do
        got[i] = Runtime.call("movement.speed", identity, frames,
          { input = input, player = player, running = generation == 3 })
        tickWhile(true, got[i])
        Runtime.emit("world.stepped", { x = i, y = 0 })
        tickWhile(false, 1)     -- the engine's own tick between two steps
      end
      return table.concat(got, " ")
    end
    tickWhile(false, 1)
    local where = "gen " .. generation .. ": "
    T.eq(runSteps(3), "4 4 4", where .. "RAMP UP is off by default")
    tickWhile(false, 10)
    opts.ramp = true
    T.eq(runSteps(6), "13 10 7 4 4 4", where .. "RAMP UP gathers speed to x4")
    tickWhile(false, 10)
    T.eq(runSteps(2), "13 10", where .. "and starts over after a stop")
    tickWhile(false, 10)
    opts.speed = "2"
    T.eq(runSteps(5), "14 12 10 8 8", where .. "and stops at the speed chosen")
    loaded.release()
  end
end

-- ------- WATER TRAIL: a boosted surf throws splashes, whatever RUN FX is
do
  local input = { isDown = function(_, b) return b == "b" end }
  local setColor, rectangle, sprite = love.graphics.setColor, love.graphics.rectangle, love.graphics.draw
  local OwSprites = require("src.core.game3.ow_sprites")
  local owDraw, owPlayer = OwSprites.draw, OwSprites.playerGraphicsId
  for generation = 1, 3 do
    OwSprites.draw = function() return false end
    OwSprites.playerGraphicsId = function() return 7 end
    local D = T.fixtures.fresh()
    setmetatable(D, { __index = function(_, k)
      local v = Data[k]; if type(v) == "function" then return v end; return nil
    end })
    local loaded = T.sdk.loadMod(DIR, { data = D, generation = generation })
    local opts = { speed = "2", fx = "fire", surf = true }
    loaded.loader.modOptions.running_shoes = opts
    local game = { save = {}, input = input, phase = "field" }
    -- blue and red pixels of what 24 ticks of this step leave behind
    local function trailOf(surfing)
      Runtime.emit("map.exited", {})
      local player = { px = 40, py = 40, facing = "right", moving = true }
      Runtime.call("movement.speed", identity, WALK, { input = input, player = player, surfing = surfing })
      for _ = 1, 24 do
        player.px = player.px + 2
        Runtime.call("input.step", function() end, game, 1 / 60)
      end
      Runtime.call("render.hud", function() end, game, {})   -- the trail draws once a frame
      local blue, red, sheets, r, b = 0, 0, 0, 0, 0
      love.graphics.setColor = function(cr, _, cb) r, b = cr, cb end
      love.graphics.rectangle = function()
        if b > r then blue = blue + 1 elseif r > b then red = red + 1 end
      end
      love.graphics.draw = function() sheets = sheets + 1 end
      if generation == 3 then OwSprites.draw(7, 0, 0, 0, 0)
      else loaded.loader.exports.running_shoes.drawTrail(0, 0, 1) end
      love.graphics.setColor, love.graphics.rectangle, love.graphics.draw = setColor, rectangle, sprite
      return blue, red + sheets
    end
    local where = "gen " .. generation .. ": "
    local blue, fire = trailOf(true)
    T.check(blue > 0, where .. "a boosted surf leaves splashes")
    T.eq(fire, 0, where .. "and no flames on the water")
    blue, fire = trailOf(false)
    T.eq(blue, 0, where .. "a run on land has no splashes")
    T.check(fire > 0, where .. "only its own trail")
    opts.water = false
    blue = trailOf(true)
    T.eq(blue, 0, where .. "WATER TRAIL off: RUN FX as before")
    opts.water, opts.fx = nil, "off"
    blue = trailOf(true)
    T.eq(blue, 0, where .. "RUN FX off: nothing at all")
    opts.fx, opts.surf = "fire", false
    blue, fire = trailOf(true)
    T.eq(blue + fire, 0, where .. "without BOOST SURF surfing leaves nothing")
    loaded.release()
  end
  OwSprites.draw, OwSprites.playerGraphicsId = owDraw, owPlayer
  OwSprites.runningShoesWrap, OwSprites.runningShoesInner = nil, nil
end

-- ------- the rows together, where nobody asked for a run
do
  local bHeld = false
  local input = { isDown = function(_, b) return bHeld and b == "b" end }
  local function load(generation, opts)
    local D = T.fixtures.fresh()
    setmetatable(D, { __index = function(_, k)
      local v = Data[k]; if type(v) == "function" then return v end; return nil
    end })
    local loaded = T.sdk.loadMod(DIR, { data = D, generation = generation })
    loaded.loader.modOptions.running_shoes = opts
    return loaded
  end
  local function ticks(game, player, n, dx)
    for _ = 1, n do
      player.px = player.px + (dx or 0)
      Runtime.call("input.step", function() end, game, 1 / 60)
    end
  end
  local function ask(player, frames, more)
    local step = { input = input, player = player }
    for k, v in pairs(more or {}) do step[k] = v end
    return Runtime.call("movement.speed", identity, frames or WALK, step)
  end
  -- fills by colour: water is blue, flames are red
  local function drawn(loaded)
    local setColor, rectangle = love.graphics.setColor, love.graphics.rectangle
    local blue, red, r, b = 0, 0, 0, 0
    love.graphics.setColor = function(cr, _, cb) r, b = cr, cb end
    love.graphics.rectangle = function()
      if b > r then blue = blue + 1 elseif r > b then red = red + 1 end
    end
    loaded.loader.exports.running_shoes.drawTrail(0, 0, 1)
    love.graphics.setColor, love.graphics.rectangle = setColor, rectangle
    return blue, red
  end

  -- Gen 1 asks for the frames of a scripted step too, and the escort walks at 16
  local one = load(1, { fx = "fire", auto_run = true, speed = "2" })
  local player = { px = 0, py = 0, facing = "right", moving = true }
  local field = { scriptMoves = {} }
  local game = { save = {}, input = input, overworld = field }
  ticks(game, player, 1)
  T.eq(ask(player), BIKE, "AUTO RUN: a step of one's own runs")
  field.scriptMoves[1] = { entity = {} }
  T.eq(ask(player), BIKE, "also while somebody else is being moved")
  field.scriptMoves[1] = { entity = player }
  T.eq(ask(player), WALK, "AUTO RUN: a scripted step keeps the escort's pace")
  ticks(game, player, 8, 1)
  local _, red = drawn(one)
  T.eq(red, 0, "and sheds no trail")
  player.ledgeHop = true
  T.eq(ask(player), BIKE, "a ledge hop keeps the pace its arc was timed to")
  one.release()

  -- a warp steps the player out of a door without asking
  for generation = 1, 3 do
    local loaded = load(generation, { fx = "fire", auto_run = true, speed = "2" })
    local runner = { px = 0, py = 0, facing = "right", moving = true }
    local world = { save = {}, input = input }
    ticks(world, runner, 1)
    ask(runner)
    ticks(world, runner, 8, 2)
    runner.moving = false
    ticks(world, runner, 30)
    runner.moving = true
    ticks(world, runner, 8, 1)
    local blue, fire = drawn(loaded)
    T.eq(blue + fire, 0, "gen " .. generation .. ": AUTO RUN: a door's own step out is not a run")
    loaded.release()
  end

  -- the free camera stops walking under a menu, and no button is up to say so
  local cam = load(1, { fx = "fire", auto_run = true, speed = "2" })
  local FM = { WALK = 1, BIKE = 2 }
  function FM.tick(walk) walk.player.px = walk.player.px + FM.WALK end
  cam.loader.mods.DRAMATIC_SHAPE = {
    manifest = { id = "DRAMATIC_SHAPE", version = "1.8.2" }, enabled = true, failed = false }
  cam.loader.exports.DRAMATIC_SHAPE = { lib = { require = function() return FM end } }
  local free, world = { px = 0, py = 0, facing = "right" }, { save = {}, input = input }
  for _ = 1, 20 do ticks(world, free, 1); FM.tick({ player = free }) end
  local _, before = drawn(cam)
  T.check(before > 0, "AUTO RUN leaves its trail in a free camera")
  ticks(world, free, 60)
  local _, after = drawn(cam)
  T.eq(after, 0, "and none piles up while a menu is open")
  cam.release()

  -- Gold is on foot from the start of the step ashore
  local two = load(2, { fx = "fire", auto_run = true, surf = true, speed = "2" })
  local swimmer = { px = 0, py = 0, facing = "right", moving = true }
  local gold = { save = {}, input = input, world = { playerState = "surf" } }
  ticks(gold, swimmer, 1)
  ask(swimmer, WALK, { surfing = true })
  ticks(gold, swimmer, 8, 2)
  T.check(drawn(two) > 0, "Gold: a boosted surf splashes")
  Runtime.emit("map.exited", {})
  ask(swimmer, WALK, { surfing = true })
  gold.world.playerState = "normal"
  ticks(gold, swimmer, 8, 2)
  local splash, flames = drawn(two)
  T.eq(splash, 0, "Gold: the step ashore does not splash the beach")
  T.check(flames > 0, "it leaves the trail of a run instead")
  two.release()

  -- RAMP UP starts from the vehicle's own pace, never below it
  local ramp = load(1, { fx = "off", auto_run = true, ramp = true, bike = true, surf = true, speed = "4" })
  for _, ride in ipairs({ { "bike", BIKE, { onBike = true }, "7 6 5 4 4" },
                          { "surf", WALK, { surfing = true }, "13 10 7 4 4" } }) do
    local rider, got = { px = 0, py = 0, facing = "right" }, {}
    for i = 1, 5 do
      got[i] = ask(rider, ride[2], ride[3])
      rider.moving = true
      ticks(world, rider, got[i])
      Runtime.emit("world.stepped", { x = i, y = 0 })
      rider.moving = false
      ticks(world, rider, 1)
    end
    T.eq(table.concat(got, " "), ride[4], "RAMP UP at x4, " .. ride[1])
    ticks(world, rider, 10)
  end
  ramp.release()

  -- the engine's own Gen 3 step: its pose is picked off B, before the frames
  local Player3 = require("src.core.game3.player")
  local Map3 = require("src.core.game3.map")
  local realStep, realDash, realForbidden = Player3.ordinaryStepFrames, Player3.canDash, Player3.runningDisallowed
  local realDef = Map3._def
  local shoes = true
  Player3.canDash = function() return shoes end
  Player3.runningDisallowed = function() return false end
  local opts = { fx = "off", speed = "2" }
  local three = load(3, opts)
  local cart = { save = {}, input = input, phase = "field" }
  Runtime.call("input.step", function() end, cart, 1 / 60)
  local function step3(b, what, frames, running)
    bHeld = b
    local got, pose = Player3.ordinaryStepFrames(b and shoes, cart, "right", input)
    T.eq(got, frames, "Gen 3, " .. what .. ": frames")
    T.eq(pose, running, "Gen 3, " .. what .. ": running pose")
  end
  step3(true, "B held", 8, true)
  step3(false, "no B", 16, false)
  opts.auto_run = true
  step3(true, "AUTO RUN with B", 16, false)
  step3(false, "AUTO RUN without B", 8, true)
  opts.surf, Player3.surfing = true, true
  step3(false, "AUTO RUN on the water", 4, false)
  Player3.surfing = false
  shoes = false
  step3(false, "AUTO RUN before the shoes", 8, false)
  shoes = true
  opts.walk_indoors, Map3._def = true, { mapType = 8 }
  step3(false, "WALK INDOORS under AUTO RUN", 16, false)
  opts.auto_run = false
  step3(true, "WALK INDOORS with B", 16, false)
  three.release()
  Player3.ordinaryStepFrames, Player3.canDash, Player3.runningDisallowed = realStep, realDash, realForbidden
  Player3.runningShoesWrap, Player3.runningShoesInner = nil, nil
  Map3._def = realDef
end

-- ------- a sprite draw that throws gives love.graphics.draw back
--
-- The Gen 1 trail listens to love.graphics.draw while one sprite is drawn. The
-- engine runs a render pipeline's callbacks under pcall and plays on
-- (src/render/Pipelines.lua), so a throw in there must not leave the listener on.
do
  local SpriteRenderer = require("src.render.SpriteRenderer")
  local engineDraw, graphicsDraw = SpriteRenderer.draw, love.graphics.draw
  local newShader = love.graphics.newShader
  love.graphics.newShader = function() return {} end   -- the stub has none
  SpriteRenderer.draw = function() error("bad sheet", 0) end
  local D = T.fixtures.fresh()
  setmetatable(D, { __index = function(_, k)
    local v = Data[k]; if type(v) == "function" then return v end; return nil
  end })
  local run1 = T.sdk.loadMod(DIR, { data = D })
  local player = { px = 0, py = 0, facing = "down", moving = true }
  local game = { save = {}, input = { isDown = function(_, btn) return btn == "b" end } }
  Runtime.call("movement.speed", identity, WALK, ctx{ b = true, player = player })
  for _ = 1, 4 do Runtime.call("input.step", function() end, game, 1 / 60) end

  love.graphics.setCanvas(love.graphics.newCanvas(160, 144))
  T.raises(function() SpriteRenderer.draw({}, 0, 0, 0, 0) end, "bad sheet",
    "the sprite's own error is passed on")
  T.check(love.graphics.draw == graphicsDraw, "and love.graphics.draw is the real one again")

  love.graphics.setCanvas()
  love.graphics.draw, love.graphics.newShader = graphicsDraw, newShader
  SpriteRenderer.draw = engineDraw
  SpriteRenderer.runningShoesWrap, SpriteRenderer.runningShoesInner = nil, nil
  run1.release()
end

-- ------- WHAT'S NEW: once for whoever updates, and every line inside the frame
do
  local Font, Window = require("src.render.Font"), require("src.ui.game3.window")
  local draw, printPx, stdFrame = Font.draw, Window.printPx, Window.stdFrame
  -- Gen 3's glyph widths come out of the ROM: 38 letters is the widest line kept
  local LIMITS = { { 18, 11 }, { 18, 11 }, { 38, 7 } }
  for generation = 1, 3 do
    local where = "gen " .. generation .. ": WHAT'S NEW "
    local printed
    Font.draw = function(text) printed[#printed + 1] = text end
    Window.printPx, Window.stdFrame = Font.draw, function() end
    local function load()
      local D = T.fixtures.fresh()
      setmetatable(D, { __index = function(_, k)
        local v = Data[k]; if type(v) == "function" then return v end; return nil
      end })
      return T.sdk.loadMod(DIR, { data = D, generation = generation })
    end
    local loaded = load()
    local offered = {}
    for _, row in ipairs(loaded.loader.optionSchemas.running_shoes) do offered[row.label] = true end
    local saved = { newsSeen = "1.11.0" }
    loaded.loader.modSave.running_shoes = saved
    local input = { isDown = function(_, b) return b == "b" end, pressQueue = {}, state = {}, pressed = {} }
    local game = { save = {}, input = input, phase = "field" }
    local player = { px = 0, py = 0, facing = "down", moving = true }
    local function frame(button)
      input.pressQueue[1] = button
      Runtime.call("input.step", function() end, game, 1 / 60)
      printed = {}
      Runtime.call("render.hud", function() end, game, { width = 240, height = 160 })
      return printed
    end
    T.eq(#frame(), 0, where .. "waits for a run")
    Runtime.call("movement.speed", identity, WALK, { input = input, player = player })
    frame()
    for _ = 1, 40 do frame() end
    local titles = {}
    for page = 1, 5 do
      local text = frame(page > 1 and "a" or nil)
      -- Gen 3 prints its header first; both end on the buttons
      local first = generation == 3 and 2 or 1
      local title = text[first] or "nothing"
      titles[page] = title
      T.check(offered[title:match("^[^:]+")], where .. title .. " names a row this game has")
      T.check(#text - first - 1 <= LIMITS[generation][2], where .. title .. " fits in height")
      for i = first, #text do
        T.check(#text[i] <= LIMITS[generation][1], where .. "fits in width: " .. text[i])
      end
    end
    T.eq(table.concat(titles, ", "), "AUTO RUN, RAMP UP, SAFE GRASS: HALF, WATER TRAIL, WALK INDOORS",
      where .. "opens after an update from 1.11, a page per feature")
    T.eq(#frame("a"), 0, where .. "closes on the last page")
    loaded.release()

    loaded = load()
    loaded.loader.modSave.running_shoes = saved
    Runtime.call("movement.speed", identity, WALK, { input = input, player = player })
    frame()
    T.eq(#frame(), 0, where .. "does not open again on that save")
    loaded.release()
  end
  Font.draw, Window.printPx, Window.stdFrame = draw, printPx, stdFrame
end

-- ------- the files under lib/
--
-- main.lua reads them through mod:read, because a mod's own files do not resolve
-- through require in game. A bad one has to fail the load, not leave the mod listed
-- and doing nothing.
do
  local FsIo = require("tests.fs_io")
  local real = FsIo.new(".")
  local libFiles = {}
  for _, name in ipairs(real.getDirectoryItems(DIR .. "/lib")) do
    if name:match("%.lua$") then libFiles[#libFiles + 1] = name end
  end
  T.check(#libFiles > 0, "the mod has lib files")

  -- one mod under mods/, with `override` answering for its files first
  local function loadWith(override)
    local function map(path) return (path:gsub("^mods/running_shoes", function() return DIR end)) end
    local reads = {}
    local fs = setmetatable({}, { __index = real })
    function fs.read(path)
      local file = path:match("^mods/running_shoes/(.+)$")
      if file then
        reads[file] = true
        local body = override(file)
        if body ~= nil then return body or nil end
      end
      return real.read(map(path))
    end
    function fs.load(path) return real.load(map(path)) end
    function fs.getInfo(path) return real.getInfo(map(path)) end
    function fs.getDirectoryItems(path)
      if path == "mods" then return { "running_shoes" } end
      return real.getDirectoryItems(map(path))
    end
    local D = T.fixtures.fresh()
    setmetatable(D, { __index = function(_, k)
      local v = Data[k]; if type(v) == "function" then return v end; return nil
    end })
    local loaded = T.sdk.loadMods({}, { data = D, fs = fs })
    local mod = loaded.loader.mods.running_shoes
    loaded.release()
    return mod, loaded.errors, reads
  end

  local mod, errors, reads = loadWith(function() return nil end)
  T.eq(mod and mod.state, "loaded", "the mod loads through the loader")
  T.eq(#errors, 0, "with no errors")
  for _, name in ipairs(libFiles) do
    T.check(reads["lib/" .. name], "main.lua loads lib/" .. name)
  end

  local missing, missingErrors = loadWith(function(file)
    if file == "lib/trail.lua" then return false end
  end)
  T.neq(missing and missing.state, "loaded", "a missing lib file fails the load")
  T.check(tostring(missingErrors[1]):find("lib/trail.lua is missing", 1, true), "and the error names it")

  local broken, brokenErrors = loadWith(function(file)
    if file == "lib/trail.lua" then return "return function( end" end
  end)
  T.neq(broken and broken.state, "loaded", "a lib file that does not compile fails the load")
  T.check(tostring(brokenErrors[1]):find("lib/trail.lua did not compile", 1, true), "and the error names it")

  local sources = { "main.lua" }
  for _, name in ipairs(libFiles) do sources[#sources + 1] = "lib/" .. name end
  for _, file in ipairs(sources) do
    local foreign
    for name in real.read(DIR .. "/" .. file):gmatch("require%s*%(?%s*[\"']([^\"']+)[\"']") do
      if not name:match("^src%.") then foreign = name end
    end
    T.eq(foreign, nil, file .. " requires engine modules only")
  end
end

T.finish("running_shoes")
