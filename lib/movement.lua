-- How long a running step takes, and giving the number back afterwards.

local WALK_FRAMES = 16   -- the engine's walking step; only a fallback here
-- Steps are whole frames: below four the walk cycle is a strobe.
local MIN_FRAMES = 4
local RAMP_STEPS = 3     -- eased steps before a run is at full speed
local STOP_TICKS = 3     -- standing on the tick between two steps is not a stop

return function(state, options, indoors)
  local movement = { MIN_FRAMES = MIN_FRAMES }

  -- The step that was sped up, and what the engine would have used instead.
  local tracked, vanillaFrames
  local stepsRun, stillTicks = 0, STOP_TICKS

  local function walksHere()
    return options.enabled("walk_indoors") and indoors()
  end

  -- The one place that reads B: AUTO RUN swaps what holding it means.
  function movement.wantsRun(input)
    if not (input and input.isDown) or walksHere() then return false end
    local holdingB = input:isDown("b") and true or false
    return holdingB ~= options.enabled("auto_run")
  end

  -- The multiplier for a player moving this way, 1 when the shoes are not in play.
  function movement.boost(input, onBike, surfing)
    if not movement.wantsRun(input) then return 1 end
    if onBike and not options.enabled("bike") then return 1 end
    if surfing and not options.enabled("surf") then return 1 end
    return options.speedFactor()
  end

  -- A scripted step never asks movement.speed and reuses `stepFramesCur` from the
  -- last manual one, so a running step would make the player outpace an escort.
  -- Only our own number is undone: anything set since belongs to someone else.
  function movement.restore()
    local player = tracked
    tracked = nil
    if player and player.stepFramesCur == state.stepFrames then
      player.stepFramesCur = vanillaFrames
    end
  end

  -- Gen 3 picks the running pose off B before asking for the frames: `running` is
  -- its answer for the step just asked about.
  function movement.runPose(player, running)
    local walked = state.walkPose
    state.walkPose = false
    if walked then return false end
    if state.running and not state.surfing and options.enabled("auto_run") then
      return player.canDash()   -- before the shoes are given there is no such pose
    end
    return running
  end

  function movement.restoreWhenIdle()
    if tracked and not tracked.moving then movement.restore() end
  end

  -- RAMP UP: how much of the gap between walking and full speed is still to close,
  -- 0 once the run is under way.
  function movement.rampLeft()
    if not options.enabled("ramp") then return 0 end
    return math.max(0, RAMP_STEPS - stepsRun) / (RAMP_STEPS + 1)
  end

  function movement.stepped()
    if state.running then stepsRun = stepsRun + 1 end
  end

  function movement.noticeStop()
    local player = state.anchor
    local running = state.running and player and (player.moving or state.freeMoving)
    stillTicks = running and 0 or stillTicks + 1
    if stillTicks ~= STOP_TICKS then return end
    stepsRun = 0
    -- A door's own step out never asks movement.speed: it would inherit the run.
    state.running = false
  end

  -- Gen 1 asks for the player's scripted steps too, and an escort walks at 16. A
  -- ledge hop is one as well, but its arc is already timed to the run.
  local function isScripted(player)
    local field = state.generation == 1 and state.live and state.live.overworld
    if not (field and player) or player.ledgeHop then return false end
    for _, move in ipairs(field.scriptMoves or {}) do
      if move.entity == player then return true end
    end
    return false
  end

  -- Gen 3 routes jumps through this hook too, and a ledge hop in half its frames
  -- lands wrong. The cart also has places where nobody runs.
  local function cartForbidsRunning(player, step)
    if state.generation ~= 3 or not player then return false end
    if player.jumping or player.surfHopping or player.dismounting or step.underwater then return true end
    return player.runningDisallowed and player.runningDisallowed(player.cellX, player.cellY)
  end

  -- next() comes first, so a mod that slows the player down keeps its say.
  function movement.stepFrames(next, frames, step)
    local base = tonumber(next(frames, step)) or WALK_FRAMES
    if type(step) ~= "table" then return base end

    -- A manual step also proves the grid has the walk back from a free camera.
    state.running = false
    state.surfing = step.surfing and true or false
    state.freeMoving, state.freeFrames = false, nil
    if step.player then state.anchor = step.player end
    if isScripted(step.player) or cartForbidsRunning(step.player, step) then return base end

    -- RUN SPEED is a multiple of WALKING; a Gen 3 running step arrives halved.
    local walking = base
    if state.generation == 3 and step.running and not step.onBike and not step.surfing then
      walking = base * 2
    end

    local factor = movement.boost(step.input, step.onBike, step.surfing)
    if factor <= 1 then
      -- Gen 3 runs on B by itself: under AUTO RUN B means walk, and WALK INDOORS
      -- walks whatever is held.
      if not (options.enabled("auto_run") or walksHere()) then return base end
      state.walkPose = walking ~= base
      return walking
    end
    state.running = true

    -- Never slower than what another mod already made it.
    local sped = math.min(base, math.max(MIN_FRAMES, math.floor(walking / factor + 0.5)))
    sped = math.floor(sped + (walking - sped) * movement.rampLeft() + 0.5)
    if sped == base then
      state.stepFrames = base
      return base
    end

    tracked, vanillaFrames = step.player, base
    state.stepFrames = sped
    return sped
  end

  return movement
end
