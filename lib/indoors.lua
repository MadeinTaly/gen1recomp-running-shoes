-- Is the player inside a building? Caves, forests and tunnels are not one.

return function(state)
  local function gen1(game)
    local field = game.overworld
    local map = field and field.map
    if not (map and map.def) then return false end
    -- Gen 1 has no indoor flag. Where the bicycle may not go is the game's own
    -- list of buildings, and `outdoor` is how an authored map says otherwise.
    return not require("src.world.Map").isOutdoor(map.def) and not field:bikeAllowed(map.id)
  end

  local GOLD_BUILDINGS = { INDOOR = true, ENVIRONMENT_5 = true, GATE = true, DUNGEON = true }
  local function gold(game)
    local map = game.world and game.world.map
    return GOLD_BUILDINGS[map and map.def and map.def.environment] == true
  end

  local function gen3()
    local def = require("src.core.game3.map").currentDef()
    return require("src.core.game3.dataset").isIndoorMapType(def and def.mapType)
  end

  local inside = ({ gen1, gold, gen3 })[state.generation]

  return function()
    if not (state.live and inside) then return false end
    local ok, answer = pcall(inside, state.live)
    return ok and answer == true
  end
end
