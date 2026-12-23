-- Running Shoes: hold B and a step takes fewer frames.
--
-- This file loads lib/ and wires it to the engine. movement.speed is the engine's
-- own hook for a step's duration; everything else follows from knowing that a step
-- was a running one.

local function generationOf(mod)
  if mod.generation ~= nil then return mod.generation end
  local ok, generation = pcall(function() return require("src.core.GameVersion").generation() end)
  return ok and generation or 1
end

return function(mod)
  -- `require` does not resolve a mod's own files in game. A bad file must stop the
  -- load: a mod that half loads looks installed and does nothing.
  local function lib(name)
    local path = "lib/" .. name .. ".lua"
    local source = mod:read(path)
    if not source then error("running_shoes: " .. path .. " is missing; reinstall the mod", 0) end
    local chunk, err = load(source, "@" .. mod.path .. "/" .. path)
    if not chunk then error("running_shoes: " .. path .. " did not compile: " .. tostring(err), 0) end
    return chunk()
  end

  -- Every reason an effect is absent is logged, once: most of this runs per frame.
  local told = {}
  local function once(key, fmt, ...)
    if told[key] then return end
    told[key] = true
    mod.log:info(fmt, ...)
  end

  local state = {
    generation = generationOf(mod),
    live = nil,            -- the running Game, from the last input.step
    anchor = nil,          -- the player object, from the last step
    running = false,       -- was the step that last started a running one?
    surfing = false,       -- and was it on water?
    stepFrames = nil,      -- what that step was cut down to
    walkPose = false,      -- Gen 3: was its own run turned into a walk?
    freeMoving = false,    -- the same two facts under a free-roam camera
    freeFrames = nil,
    pendingTrail = nil,    -- the trail the next wild battle starts with
    ticks = 0,
    hudCalls = 0,          -- frames drawn
  }

  local wrap = lib("wrap")
  local options = lib("options")(mod, state.generation)
  local movement = lib("movement")(state, options, lib("indoors")(state))
  local grass = lib("grass")(mod, state)
  local trail = lib("trail")(state, once)
  local drawTrailGb, drawMark = lib("trail_gb")(trail, lib("marks"))
  local gen1Trail = lib("gen1_trail")(mod, state, trail, drawTrailGb, wrap, once)
  local gen3Sprites = lib("gen3_sprites")(mod, state, options, trail, drawMark, once)
  local attachWorldPass = lib("world_pass")(state, trail, drawTrailGb, gen1Trail, gen3Sprites, wrap, once)
  local attachFreeCamera = lib("free_camera")(mod, state, movement, wrap)
  local trailStatus = lib("trail_status")(mod, state)
  local news = lib("news")(mod, state, once)

  -- The seam the headless suite reads the trail through.
  mod.exports.drawTrail = drawTrailGb

  local lastCell                 -- where a cut deferred by TRAIL STATUS still has to land
  local worldPassAttached = false
  local dropNext = false         -- SAFE GRASS on HALF: every other battle goes

  -- ------- events

  -- A script can queue a move on the tick the running step ended, before the idle
  -- check sees it.
  mod.events:on("script.started", function()
    movement.restore()
    -- Scripted steps never ask movement.speed: they would burn grass as a run.
    -- Under AUTO RUN no button is up to stop the trail either.
    state.running = false
    trail.clear()
  end)

  mod.events:on("map.exited", function()
    trail.clear()
    lastCell, state.pendingTrail = nil, nil
  end)

  if state.generation == 3 then
    mod.events:on("battle.turn_started", trailStatus.tell)
  end

  mod.events:on("battle.started", function(event)
    trail.clear()
    trailStatus.battleStarted(event)
  end)

  -- Fires before the encounter check of the same step, so a cell cut here can no
  -- longer start a battle. With TRAIL STATUS on the meeting is the point: the cell
  -- is cut when it is left instead.
  mod.events:on("world.stepped", function(event)
    if type(event) ~= "table" or not state.live then return end
    movement.stepped()
    state.pendingTrail = nil
    if state.running and options.enabled("burn") then
      local cell = event
      if options.enabled("trail_status") then cell = lastCell end
      if cell then grass.cut(state.live, cell.x, cell.y) end
    end
    lastCell = { x = event.x, y = event.y }
  end)

  mod.events:on("map.entered", function()
    grass.forgetSavedCuts()
  end)

  -- A rolled battle can still be dropped by REPEL, and a fished or scripted one met
  -- without a step would take its status. Gold starts the battle inside the roll's
  -- own tick, Gen 1 has its wipe on the stack by the next one.
  local function forgetDroppedBattle(game)
    if not state.pendingTrail then return end
    if state.generation == 2 or (state.generation == 1 and game and game.stack
        and game.overworld and game.stack:top() == game.overworld) then
      state.pendingTrail = nil
    end
  end

  -- ------- hooks

  local function attachRunPose()
    if state.generation ~= 3 then return end
    local ok, Player = pcall(require, "src.core.game3.player")
    if not (ok and Player.ordinaryStepFrames and Player.canDash) then return end
    wrap(Player, "ordinaryStepFrames", "runningShoesWrap", function(inner)
      return function(...)
        local frames, running = inner(...)
        return frames, movement.runPose(Player, running)
      end
    end)
  end

  -- Gold is on foot from the start of the step that leaves the water.
  local function onWater(game)
    local world = state.generation == 2 and game and game.world
    return state.surfing and not (world and world.playerState == "normal")
  end

  -- Every logic tick, so the trail runs on the clock of the step it belongs to.
  mod.hooks:wrap("input.step", function(next, game, dt)
    news.takeInput(game)
    local out = next(game, dt)
    state.live = game
    forgetDroppedBattle(game)

    local player = state.anchor
    if state.running and player and (player.moving or state.freeMoving) then
      news.openOnFirstRun()
    end
    if not worldPassAttached and (state.generation ~= 3 or game.phase == "field") then
      worldPassAttached = true
      attachWorldPass()
      attachRunPose()
    end
    movement.restoreWhenIdle()
    movement.noticeStop()
    attachFreeCamera()

    trail.advance()
    state.ticks = state.ticks + 1
    if state.ticks > 600 and state.hudCalls == 0 then
      once("nohud", "RUN FX cannot draw: this engine build never calls the "
        .. "render.hud hook. Update Gen1Recomp; the speed rows are unaffected.")
    end
    trail.follow(options.trailKind(onWater(game)), movement.wantsRun(game and game.input))
    -- The free camera says it again every tick it walks; a menu or a battle does not.
    state.freeMoving = false
    return out
  end)

  mod.hooks:wrap("movement.speed", movement.stepFrames)

  -- Gen 3 calls grass and cave floors alike "land"; only the cell can tell.
  -- Gold says "grass" for every land roll, caves included, and also for the
  -- Bug-Catching Contest, Sweet Scent and scripted rolls (World:rollEncounter's
  -- kind): only a "wild" roll on a tall-grass cell is the step SAFE GRASS means.
  local function isGrassRoll(context)
    if type(context) ~= "table" then return false end
    if state.generation == 2 then
      if context.terrain ~= "grass" or context.kind ~= "wild" then return false end
      local world = state.live and state.live.world
      local player, map = world and world.player, world and world.map
      if not (player and map and map.isGrassCell) then return false end
      local ok, inGrass = pcall(map.isGrassCell, map, player.cellX, player.cellY)
      return ok and inGrass == true
    end
    if state.generation ~= 3 or context.terrain ~= "land" then return context.terrain == "grass" end
    local at = context.opts or {}
    local ok, inGrass = pcall(function()
      return require("src.core.game3.collision").isGrass(at.x, at.y)
    end)
    return ok and inGrass
  end

  -- The vanilla dice are thrown even when the answer is discarded, so the random
  -- stream stays where the engine expects it.
  mod.hooks:wrap("encounter.roll", function(next, encounters, context)
    local rolled = next(encounters, context)
    if not (state.running and isGrassRoll(context)) then return rolled end
    local safe = options.choice("safe")
    if safe == true then return nil end
    -- Counted rather than rolled: half is exact, and no game dice are spent.
    if rolled and safe == "half" then
      dropNext = not dropNext
      if dropNext then return nil end
    end
    if rolled and options.enabled("trail_status") then
      local kind = options.trailKind()
      if kind ~= "off" then state.pendingTrail = kind end
    end
    return rolled
  end)

  mod.hooks:wrap("render.hud", function(next, game, viewport)
    local out = next(game, viewport)
    if state.generation == 1 then gen1Trail.drawOverFrame(game, viewport) end
    news.draw(viewport)
    -- Last: the world pass of this same frame stamped its work with this number.
    state.hudCalls = state.hudCalls + 1
    return out
  end)
end
