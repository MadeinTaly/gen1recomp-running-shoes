-- Running inside the Dramatic Shape voxel mod's 1ST and 3RD cameras.
--
-- Those replace the grid step with a continuous walk of FreeMove.WALK or BIKE
-- pixels a frame, so movement.speed is never asked. Sixteen frames a cell is one
-- pixel a frame: multiplying that speed is the same boost. The two constants are
-- changed for the length of one FreeMove.tick and put back whatever happens.

-- The voxel mod renamed itself from DRAMATIC_SHAPE; the engine's mod.find does
-- not follow its manifest's previous_ids, so both names are asked.
local FREE_CAMERA_MODS = { "Gen2Recomped-DramaticShapes", "DRAMATIC_SHAPE" }
local CELL = 16

return function(mod, state, movement, wrap)
  local topSpeed = CELL / movement.MIN_FRAMES

  -- Re-checked every tick as a pair: either mod can be reloaded on its own.
  local wrappedModule, wrapper

  local function freeMoveModule()
    if type(mod.find) ~= "function" then return nil end
    local handle
    for _, id in ipairs(FREE_CAMERA_MODS) do
      handle = mod.find(id)
      if handle then break end
    end
    local lib = handle and handle.exports and handle.exports.lib
    if type(lib) ~= "table" or type(lib.require) ~= "function" then return nil end
    local ok, FreeMove = pcall(lib.require, "FreeMove")
    if not (ok and type(FreeMove) == "table" and type(FreeMove.tick) == "function"
            and tonumber(FreeMove.WALK) and tonumber(FreeMove.BIKE)) then
      return nil
    end
    return FreeMove, handle
  end

  local function boosted(speed, factor)
    return math.max(speed, math.min(speed * factor, topSpeed))
  end

  -- Newer FreeMove sprints by itself when the engine answers runFrames; a
  -- boost on top would multiply that sprint a second time.
  local function sprintsAlready(FreeMove, walk)
    if type(FreeMove.runSpeed) ~= "function" then return false end
    local ok, speed = pcall(FreeMove.runSpeed, walk)
    return ok and type(speed) == "number"
  end

  local function applyBoost(FreeMove, player, walk)
    local game = state.live
    local onBike = game and game.save and game.save.onBike
    local factor = movement.boost(game and game.input, onBike, player and player.surfing)
    state.running = factor > 1
    state.surfing = player and player.surfing and true or false
    state.freeFrames = nil
    if not state.running or sprintsAlready(FreeMove, walk) then return end
    factor = 1 / (1 / factor + (1 - 1 / factor) * movement.rampLeft())
    FreeMove.WALK = boosted(FreeMove.WALK, factor)
    FreeMove.BIKE = boosted(FreeMove.BIKE, factor)
    state.freeFrames = math.floor(CELL / (onBike and FreeMove.BIKE or FreeMove.WALK) + 0.5)
  end

  local function makeTick(FreeMove)
    return function(inner)
      return function(walk)
        local player = walk and walk.player
        local px, py = player and player.px, player and player.py
        if player then state.anchor = player end

        local walkSpeed, bikeSpeed = FreeMove.WALK, FreeMove.BIKE
        applyBoost(FreeMove, player, walk)
        local ok, err = pcall(inner, walk)
        FreeMove.WALK, FreeMove.BIKE = walkSpeed, bikeSpeed

        -- `player.moving` stays false in there; covering ground is the test.
        state.freeMoving = player ~= nil and (player.px ~= px or player.py ~= py)
        if not ok then error(err, 0) end
      end
    end
  end

  -- Called every tick: mod.find answers nil until the other mod has loaded, and
  -- the player can enable it mid-session.
  return function()
    if wrappedModule and wrappedModule.tick == wrapper then return end
    local FreeMove, handle = freeMoveModule()
    if not FreeMove then return end
    wrapper = wrap(FreeMove, "tick", "runningShoesTick", makeTick(FreeMove))
    wrappedModule = FreeMove
    mod.log:info("free-roam camera found (%s %s); the shoes work inside it too",
      tostring(handle.id), tostring(handle.version))
  end
end
