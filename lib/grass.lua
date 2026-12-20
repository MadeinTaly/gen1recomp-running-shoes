-- BURN GRASS: cutting the one cell the player ran over.
--
-- The cut is the engine's own: a block swap in the running map. The cell stops
-- being grass, so no encounter is rolled there, and it grows back when the map is
-- rebuilt, as it does after CUT. But a block is 2x2 cells and CUT swaps all of it,
-- so Gen 1 and 2 get a synthesized block that differs in one cell's quadrant only.

local GRASS_TILE = 0x52           -- the OVERWORLD tall-grass tile tryCut tests
local GRASS_TILESET = "OVERWORLD"
local GRASS_SWIRL = 1             -- FieldMoves.CUT_BLOCKS animation byte; 0 is a tree

-- Tilesets are shared tables, so every cache is keyed by the table itself.
local function cacheFor(caches, tileset)
  caches[tileset] = caches[tileset] or {}
  return caches[tileset]
end

local function mostVoted(votes)
  local best, bestCount = nil, 0
  for tile, count in pairs(votes) do
    if count > bestCount then best, bestCount = tile, count end
  end
  return best
end

-- A copy of a 4x4-tile block with `swap` applied to the 2x2 quadrant at tile
-- offset qx,qy; nil when nothing in it changes.
local function cutQuadrant(tiles, qx, qy, swap)
  if type(tiles) ~= "table" then return nil end
  local out, changed = {}, false
  for i = 1, 16 do out[i] = tiles[i] end
  for row = qy, qy + 1 do
    for column = qx, qx + 1 do
      local i = row * 4 + column + 1
      local to = swap[out[i]]
      if to and to ~= out[i] then out[i], changed = to, true end
    end
  end
  return changed and out or nil
end

return function(mod, state)
  local swaps = {}   -- tileset -> { [grass tile] = ground tile }
  local blocks = {}  -- tileset -> "block:qx,qy" -> synthesized block id

  -- Swaps in, for one cell, the block `synthesize(blockId, qx, qy)` appends to the
  -- tileset. The LIVE block is read, or a second cut in it would undo the first.
  local function cutCell(map, cx, cy, synthesize)
    local bx, by = math.floor(cx / 2), math.floor(cy / 2)
    local qx, qy = (cx % 2) * 2, (cy % 2) * 2
    local blockId = map:blockAt(bx, by)
    local cache = cacheFor(blocks, map.tileset)
    local key = blockId .. ":" .. qx .. "," .. qy
    if not cache[key] then
      if not synthesize(blockId, qx, qy) then return false end
      cache[key] = #map.tileset.blocks - 1
    end
    return mod.world and mod.world:replaceBlock(bx, by, cache[key]) and true or false
  end

  -- ------- Gen 1

  -- The ground under tall grass, read off the engine's before/after swap table by
  -- tile: matching whole blocks would skip every grass block the table omits.
  local function groundFromSwapTable(data, tileset)
    local votes = {}
    for _, swap in ipairs(data and data.field and data.field.cutTreeSwaps or {}) do
      local before, after = tileset.blocks[swap.before + 1], tileset.blocks[swap.after + 1]
      if type(before) == "table" and type(after) == "table" then
        for i = 1, 16 do
          if before[i] == GRASS_TILE and after[i] ~= GRASS_TILE then
            votes[after[i]] = (votes[after[i]] or 0) + 1
          end
        end
      end
    end
    return mostVoted(votes)
  end

  -- With no swap table: the most common walkable tile, the first to get there.
  local function commonGround(tileset)
    local walkable, counts = {}, {}
    local best, bestCount = nil, 0
    for _, tile in ipairs(tileset.walkable or {}) do walkable[tile] = true end
    for _, block in ipairs(tileset.blocks or {}) do
      for i = 1, 16 do
        local tile = block[i]
        if walkable[tile] and tile ~= GRASS_TILE then
          counts[tile] = (counts[tile] or 0) + 1
          if counts[tile] > bestCount then best, bestCount = tile, counts[tile] end
        end
      end
    end
    return best
  end

  local function gen1Swap(data, tileset)
    if not swaps[tileset] then
      swaps[tileset] = { [GRASS_TILE] = groundFromSwapTable(data, tileset) or commonGround(tileset) }
    end
    return swaps[tileset]
  end

  local function cutGen1(game, cx, cy)
    local overworld = game.overworld
    local map = overworld and overworld.map
    if not (map and map.def and map.tileset) then return end
    if map.def.tileset ~= GRASS_TILESET then return end
    if map.cellTile and map:cellTile(cx, cy) ~= GRASS_TILE then return end

    local tileset = map.tileset
    local swap = gen1Swap(game.data, tileset)
    local cut = cutCell(map, cx, cy, function(blockId, qx, qy)
      local tiles = cutQuadrant(tileset.blocks[blockId + 1], qx, qy, swap)
      if tiles then tileset.blocks[#tileset.blocks + 1] = tiles end
      return tiles
    end)
    -- The puff CUT leaves. One already in flight owns a callback: never replace it.
    if cut and overworld.startDustAnim and not overworld.dustAnim then
      overworld:startDustAnim(cx, cy)
    end
  end

  -- ------- Gen 2
  --
  -- FieldMoves.CUT_BLOCKS names block ids, never a grass tile, so the tile swap is
  -- learned by diffing the before and after blocks of every grass row. And what a
  -- cell collides as is a byte per cell indexed by block id, so each synthesized
  -- block needs a collision quad at the same id or the cut cell becomes a wall.

  local function gen2Swap(rows, tileset)
    if swaps[tileset] then return swaps[tileset] end
    local votes = {}
    for beforeId, row in pairs(rows) do
      local before, after = tileset.blocks[beforeId + 1], tileset.blocks[row[1] + 1]
      if row[2] == GRASS_SWIRL and type(before) == "table" and type(after) == "table" then
        for i = 1, 16 do
          if before[i] ~= after[i] then
            votes[before[i]] = votes[before[i]] or {}
            votes[before[i]][after[i]] = (votes[before[i]][after[i]] or 0) + 1
          end
        end
      end
    end
    local swap = {}
    for tile, candidates in pairs(votes) do swap[tile] = mostVoted(candidates) end
    swaps[tileset] = swap
    return swap
  end

  -- The block whose collision a cut cell takes: this block's own row, or any grass
  -- row, since tall grass collides the same wherever it stands.
  local function cutBlockFor(rows, blockId)
    local own = rows[blockId]
    if own and own[2] == GRASS_SWIRL then return own[1] end
    for _, row in pairs(rows) do
      if row[2] == GRASS_SWIRL then return row[1] end
    end
    return nil
  end

  local function cutGen2(game, cx, cy)
    local map = game.world and game.world.map
    local tileset = map and map.tileset
    if not (map and map.def and tileset and tileset.blocks and tileset.collision) then return end
    if not (map.isGrassCell and map:isGrassCell(cx, cy)) then return end
    local rows = require("src.world.gen2.FieldMoves").CUT_BLOCKS[map.def.tileset]
    if not rows then return end

    local swap = gen2Swap(rows, tileset)
    cutCell(map, cx, cy, function(blockId, qx, qy)
      local afterId = cutBlockFor(rows, blockId)
      local tiles = afterId and cutQuadrant(tileset.blocks[blockId + 1], qx, qy, swap)
      if not tiles then return nil end
      local before, after = tileset.collision[blockId + 1], tileset.collision[afterId + 1]
      if not before then return nil end
      local quad = { before[1], before[2], before[3], before[4] }
      local cell = (qy / 2) * 2 + (qx / 2) + 1
      if after and after[cell] then quad[cell] = after[cell] end
      tileset.blocks[#tileset.blocks + 1] = tiles
      tileset.collision[#tileset.collision + 1] = quad
      return tiles
    end)
  end

  -- ------- Gen 3: a metatile is one cell, and the cart's CUT tables name the result

  local function cutGen3(_, cx, cy)
    if not require("src.core.game3.collision").isGrass(cx, cy) then return end
    local def = require("src.core.game3.map").currentDef()
    local layout = def and def.midLayout
    if not layout then return end
    local FieldMoves = require("src.core.game3.field_moves")
    local metatile = layout:midAt(cx, cy)
    local to
    if FieldMoves.isRse() then
      to = FieldMoves.cutGrassMetatile(metatile)
    else
      to = FieldMoves.CUT_GRASS_METATILES[metatile]
    end
    if to then require("src.core.game3.field").setMetatile(cx, cy, to, false) end
  end

  local grass = {}

  function grass.cut(game, cx, cy)
    if state.generation == 3 then
      pcall(cutGen3, game, cx, cy)
    elseif state.generation == 2 then
      cutGen2(game, cx, cy)
    else
      cutGen1(game, cx, cy)
    end
  end

  -- Old versions kept cut cells in the save under "burnt".
  function grass.forgetSavedCuts()
    local ok, burnt = pcall(function() return mod.save:get("burnt") end)
    if ok and type(burnt) == "table" then
      pcall(function() mod.save:set("burnt", nil) end)
    end
  end

  return grass
end
