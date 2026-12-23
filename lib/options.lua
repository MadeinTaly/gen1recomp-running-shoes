-- The option rows, and typed reads of them.

local FX_KINDS = { dust = true, fire = true, bolt = true, rainbow = true }

-- Values are divisors of the step duration, so x2 is the bicycle's own 8 frames.
local ROWS = {
  { key = "speed", label = "RUN SPEED", type = "choice", default = "2",
    choices = {
      { "x1.5", "1.5" },
      { "x2", "2" },
      { "x3", "3" },
      { "x4", "4" },
    } },
  { key = "auto_run", label = "AUTO RUN", type = "toggle", default = false },
  { key = "ramp", label = "RAMP UP", type = "toggle", default = false },
  { key = "walk_indoors", label = "WALK INDOORS", type = "toggle", default = false },
  -- The bicycle is already 8 frames; at x4 it crosses two tiles per walk pose.
  { key = "bike", label = "BOOST BIKE", type = "toggle", default = false },
  { key = "surf", label = "BOOST SURF", type = "toggle", default = false },
  { key = "fx", label = "RUN FX", type = "choice", default = "dust",
    choices = {
      { "OFF", "off" },
      { "DUST", "dust" },
      { "FLAMES", "fire" },
      { "BOLTS", "bolt" },
      { "RAINBOW", "rainbow" },
    } },
  -- Only BOOST SURF makes a run of surfing, so without it the row does nothing.
  { key = "water", label = "WATER TRAIL", type = "toggle", default = true,
    visible_if = { key = "surf", equals = true } },
  -- These change the game rather than the picture, so they ship off.
  { key = "burn", label = "BURN GRASS", type = "toggle", default = false },
  -- Was a toggle: OFF and ON keep its booleans, so a stored choice still reads.
  { key = "safe", label = "SAFE GRASS", type = "choice", default = false,
    choices = { { "OFF", false }, { "HALF", "half" }, { "ON", true } } },
  { key = "trail_status", label = "TRAIL STATUS", type = "toggle", default = false },
}

local SHOE_ROWS = {
  { key = "shoe_model", label = "SHOE MODEL", type = "choice", default = "off",
    choices = {
      { "OFF", "off" }, { "SNEAKERS", "sneaker" }, { "BOOTS", "boot" },
      { "WINGED", "winged" }, { "SKATES", "skate" }, { "SANDALS", "sandal" },
      { "CLOWN", "clown" }, { "ROCKET", "rocket" },
    } },
  { key = "shoe_color", label = "SHOE COLOUR", type = "choice", default = "red",
    choices = {
      { "RED", "red" }, { "ORANGE", "orange" }, { "YELLOW", "yellow" },
      { "GREEN", "green" }, { "BLUE", "blue" }, { "PURPLE", "purple" },
      { "PINK", "pink" }, { "WHITE", "white" }, { "BLACK", "black" },
    } },
}

-- The sheets are drawn on Emerald's Brendan; other carts' sprites have other
-- feet, and a row there would be a switch that does nothing.
local CARTS_WITHOUT_SHOES = { firered = true, leafgreen = true, ruby = true, sapphire = true }

local function cartHasShoes(generation)
  if generation ~= 3 then return false end
  local ok, cart = pcall(function() return require("src.core.GameVersion").get() end)
  return not (ok and CARTS_WITHOUT_SHOES[cart])
end

return function(mod, generation)
  local options = { hasShoes = cartHasShoes(generation) }

  if options.hasShoes then
    for _, row in ipairs(SHOE_ROWS) do ROWS[#ROWS + 1] = row end
  end
  mod.options:define(ROWS)

  local function read(key)
    local ok, value = pcall(function() return mod.options:get(key) end)
    return ok and value or nil
  end

  function options.enabled(key)
    return read(key) and true or false
  end

  function options.choice(key, fallback)
    return read(key) or fallback
  end

  function options.speedFactor()
    return tonumber(read("speed")) or 1
  end

  function options.trailKind(surfing)
    local kind = read("fx")
    if not FX_KINDS[kind] then return "off" end
    return surfing and options.enabled("water") and "water" or kind
  end

  return options
end
