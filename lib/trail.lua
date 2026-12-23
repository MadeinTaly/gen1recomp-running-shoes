-- What a run leaves behind, as data in world pixels: particles for dust, flames,
-- bolts and splashes, and the path itself for the rainbow. Drawing lives elsewhere.

local DIRECTIONS = { up = { 0, -1 }, down = { 0, 1 }, left = { -1, 0 }, right = { 1, 0 } }

local PARTICLES_MAX = 128
local PARTICLES_PER_TICK = 2       -- side by side, on Gen 1 and 2
local GEN3_MARKS_PER_CELL = 4      -- whole sprites, so they are shed less often

-- Length is measured in cells of ground: a step is 8 frames at x2 and 4 at x4, so
-- a fixed lifetime would draw twice the trail at half the speed. LIFE_MIN has to
-- stay under the 14 ticks x4 needs.
local TRAIL_CELLS = 3.5
local LIFE_MIN, LIFE_MAX = 10, 96

local RIBBON_MAX = 600             -- points, one a tick: a cap on frame cost
local RIBBON_TAPER = 96            -- points over which the far end narrows
local RIBBON_RETRACT = 3           -- fewest points dropped per tick once you stop
local RIBBON_ABSORB_TICKS = 60     -- a band of any length is home in about this long
local JUMP = 16                    -- pixels in one tick no step covers: a warp
-- Nobody is moving on the tick between two steps, and that is not stopping.
local RIBBON_GRACE = 3

-- Cosmetic dice of its own: love.math.random also rolls encounters and battles.
-- The multiplier is small so every product stays exact in a double.
local seed = 12345
local function random()
  seed = (seed * 75 + 74) % 65537
  return seed / 65537
end

local function truncate(list, length)
  for i = #list, length + 1, -1 do list[i] = nil end
end

return function(state, once)
  local gen3 = state.generation == 3
  -- The 16x16 sprite is drawn at (px, py - 4); Gen 3's stands 16x32 on its cell.
  local BODY_Y = gen3 and 0 or 4
  local FEET_Y = gen3 and 13 or 8

  local particles, ribbon = {}, {}
  local trail = { particles = particles, ribbon = ribbon }
  local shedTicks = 0
  local lastLaidAt = -100
  local lastX, lastY
  local ribbonHeld = false         -- the band is whole this tick, do not retract

  function trail.isEmpty()
    return #particles == 0 and #ribbon == 0
  end

  function trail.clear()
    truncate(particles, 0)
    truncate(ribbon, 0)
  end

  -- Ticks the current run takes to cross one cell.
  function trail.cellFrames()
    return state.freeFrames or state.stepFrames or 8
  end

  -- Width of ribbon point i, 0..1 in eight steps. The head is always full width:
  -- a short run tapers over all of itself.
  function trail.ribbonTaper(i)
    local over = math.min(RIBBON_TAPER, math.max(1, #ribbon))
    return math.max(0.125, math.ceil(math.min(1, i / over) * 8) / 8)
  end

  local function layRibbon(player)
    if not (player.px and player.py) then return end
    local direction = DIRECTIONS[player.facing] or DIRECTIONS.down
    ribbon[#ribbon + 1] = {
      x = player.px + 8, y = player.py + BODY_Y,
      dx = direction[1], dy = direction[2],
    }
    while #ribbon > RIBBON_MAX do table.remove(ribbon, 1) end
  end

  local function shedMark(kind, player)
    if #particles >= PARTICLES_MAX then return end
    if not (player.px and player.py) then return end
    local direction = DIRECTIONS[player.facing] or DIRECTIONS.down
    local acrossX, acrossY = -direction[2], direction[1]
    local foot = shedTicks % 2 == 0 and 1 or -1
    local spread = foot * (2 + random() * 3.5) + (random() * 2 - 1)
    -- Running sideways the scatter is vertical, where it reaches his knees.
    if direction[1] ~= 0 then spread = spread * 0.5 end
    local life = math.floor(TRAIL_CELLS * trail.cellFrames() + 0.5)
    life = math.max(LIFE_MIN, math.min(LIFE_MAX, life))
    -- A splash is thrown clear of the swimmer, one side and then the other.
    local reach, outward = 0.4, 0
    if kind == "water" then reach, outward = 1.2, foot * 0.12 end
    particles[#particles + 1] = {
      kind = kind,
      x = player.px + 8 + acrossX * spread * reach,
      y = player.py + FEET_Y + acrossY * spread * reach,
      vx = random() * 0.16 - 0.08 + acrossX * outward,
      vy = -(kind == "fire" and 0.22 or 0.10) + (random() * 0.10 - 0.05) + acrossY * outward,
      life = life, max = life,
      seed = math.floor(random() * 64),
    }
  end

  local function shed(kind, player)
    shedTicks = shedTicks + 1
    if kind == "rainbow" then
      layRibbon(player)
      lastLaidAt, ribbonHeld = state.ticks, true
    elseif not gen3 then
      for _ = 1, PARTICLES_PER_TICK do shedMark(kind, player) end
    elseif shedTicks % math.max(1, math.floor((state.stepFrames or 8) / GEN3_MARKS_PER_CELL)) == 0 then
      shedMark(kind, player)
    end
  end

  local function ageParticles()
    local kept = 0
    for _, p in ipairs(particles) do
      p.life = p.life - 1
      if p.life > 0 then
        p.x, p.y = p.x + p.vx, p.y + p.vy
        kept = kept + 1
        particles[kept] = p
      end
    end
    truncate(particles, kept)
  end

  -- The ribbon does not age: once the run stops it is drawn back in, oldest first.
  local function retractRibbon()
    local drop = math.max(RIBBON_RETRACT, math.ceil(#ribbon / RIBBON_ABSORB_TICKS))
    local kept = math.max(0, #ribbon - drop)
    for i = 1, kept do ribbon[i] = ribbon[i + drop] end
    truncate(ribbon, kept)
  end

  function trail.advance()
    ageParticles()
    if not ribbonHeld then retractRibbon() end
    ribbonHeld = false
  end

  -- One tick of the runner. `wantsRun` is read now and not at the step's start: a
  -- scripted walk never asks movement.speed and would inherit the last run's flag.
  function trail.follow(kind, wantsRun)
    local player = state.anchor
    if not player then return end
    local moving = player.moving or state.freeMoving

    -- Gen 3 raises no map event for a warp pad that lands on its own map.
    local x, y = player.px, player.py
    if x and y then
      if lastX and math.max(math.abs(x - lastX), math.abs(y - lastY)) > JUMP then trail.clear() end
      lastX, lastY = x, y
    end

    if state.running and moving then
      if kind == "off" then
        once("fxoff", "RUN FX: the RUN FX row is OFF")
      elseif wantsRun then
        shed(kind, player)
        once("spawn", "RUN FX: %s trail spawning", kind)
      else
        once("nob", "RUN FX: running step, but B says walk at tick time")
      end
    end

    -- However the run ended, the near end stays on the runner while the far one
    -- comes in.
    if #ribbon == 0 or ribbonHeld then return end
    if moving then layRibbon(player) end
    ribbonHeld = wantsRun and state.running and state.ticks - lastLaidAt <= RIBBON_GRACE
  end

  return trail
end
