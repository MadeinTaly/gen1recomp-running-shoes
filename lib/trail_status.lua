-- TRAIL STATUS: a wild Pokemon met at a run starts the battle hit by the trail.
-- Each generation goes through its own battle's calls, so immunities hold.

return function(mod, state)
  -- Gen 3 raises battle.started before the battle is on screen, where a message
  -- sits on a black frame: the effect lands then and is told at turn one.
  local untold

  local function hitGen3(kind, event)
    local Battle = require("src.core.game3.battle")
    local adapter, battle = Battle._adapter, event.battle or Battle.getState()
    local foe = battle and battle.enemy
    if not (adapter and foe) then return end
    if kind == "dust" then
      adapter:setWeather("SAND", 5)
      untold = "Your dust whipped up a sandstorm!"
    elseif kind == "fire" then
      if adapter:applyStatus(foe, "BRN") then untold = "Your flames burned the wild foe!" end
    elseif kind == "bolt" then
      if adapter:applyStatus(foe, "PAR") then untold = "Your sparks paralyzed the wild foe!" end
    elseif kind == "rainbow" then
      if adapter:applyConfusion(foe) then untold = "Your rainbow confused the wild foe!" end
    end
  end

  local function hitGen2(kind, event)
    local battle = event.battle and event.battle.battle or event.battle
    local foe = battle and battle.enemy
    if not (foe and battle.applyStatus) then return end
    if kind == "dust" then battle:changeStage(foe, "accuracy", -1)
    elseif kind == "fire" then battle:applyStatus(foe, "burn")
    elseif kind == "bolt" then battle:applyStatus(foe, "paralyze")
    elseif kind == "rainbow" then battle:applyConfusion(foe) end
  end

  local function hitGen1(kind, event)
    local battle = event.battle
    local foe = battle and battle.enemy
    if not (foe and foe.mon) then return end
    local function say(text) if battle.sayNext then battle:sayNext(text) end end
    if kind == "dust" then
      foe.stages = foe.stages or {}
      foe.stages.accuracy = math.max(-6, (foe.stages.accuracy or 0) - 1)
      say("Your dust got in\nthe foe's eyes!")
    elseif kind == "rainbow" then
      if foe.confusedTurns then return end
      foe.confusedTurns = battle.rng and battle.rng(2, 5) or 3
      say("Your rainbow\nconfused the foe!")
    elseif not foe.mon.status then
      local messages = require("src.battle.StatusRegistry").inflict(battle, foe,
        kind == "fire" and "BRN" or "PAR", {})
      for _, text in ipairs(messages or {}) do say(text) end
    end
  end

  local hit = ({ hitGen1, hitGen2, hitGen3 })[state.generation] or hitGen1

  local trailStatus = {}

  function trailStatus.battleStarted(event)
    local kind = state.pendingTrail
    state.pendingTrail = nil
    untold = nil   -- a battle left before its first turn never told its own
    if not (kind and type(event) == "table" and event.kind == "wild") then return end
    local ok, err = pcall(hit, kind, event)
    if not ok then mod.log:warn("TRAIL STATUS: %s", tostring(err)) end
  end

  function trailStatus.tell()
    if not untold then return end
    local text = untold
    untold = nil
    pcall(function() require("src.core.game3.battle")._adapter:say(text) end)
  end

  return trailStatus
end
