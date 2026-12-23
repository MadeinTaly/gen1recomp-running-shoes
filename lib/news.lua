-- WHAT'S NEW: opens on the first run, once per NEWS_VERSION per save.

-- Bump when a page changes, not on every release.
local NEWS_VERSION = "1.12.0"

-- It opens under a player who is holding B, the key that closes it.
local DEAF_TICKS = 30

local NEWS_WIDE = {
  { title = "AUTO RUN", lines = {
    "You always run, and holding B walks.",
    "",
    "Off by default. To turn it on:",
    "START, MODS, Running Shoes, OPTIONS.",
    "Everything on the next pages is",
    "there too.",
  } },
  { title = "RAMP UP", lines = {
    "A run gathers speed over its first",
    "steps. Stop, and it starts over.",
    "",
    "Off by default. Turn it on in the",
    "mod's OPTIONS.",
  } },
  { title = "SAFE GRASS: HALF", lines = {
    "SAFE GRASS has a new choice. On HALF,",
    "running through tall grass meets",
    "every other wild Pokemon.",
    "",
    "SAFE GRASS is off until you set it",
    "in the mod's OPTIONS.",
  } },
  { title = "WATER TRAIL", lines = {
    "With BOOST SURF on, a run on the",
    "water throws up splashes.",
    "",
    "On by default, but BOOST SURF is off:",
    "turn that on in the mod's OPTIONS.",
  } },
  { title = "WALK INDOORS", lines = {
    "You walk inside buildings, whatever",
    "B or AUTO RUN says. Caves and forests",
    "still run. Ruby and Sapphire already",
    "forbid running in buildings.",
    "",
    "Off by default. Turn it on in the",
    "mod's OPTIONS.",
  } },
}

local NEWS_SMALL = {
  { title = "AUTO RUN", lines = {
    "You always run.", "Hold B to walk.", "",
    "Off by default.", "To turn it on:", "START, MODS,", "Running Shoes,", "OPTIONS.",
    "The other options", "are there too.",
  } },
  { title = "RAMP UP", lines = {
    "A run gathers", "speed over its", "first steps. Stop", "and it starts", "over.", "",
    "Off by default.", "Turn it on in the", "mod's OPTIONS.",
  } },
  { title = "SAFE GRASS: HALF", lines = {
    "A new choice: a", "run in tall grass", "meets every other", "wild Pokemon.", "",
    "SAFE GRASS is off", "until you set it", "in the mod's", "OPTIONS.",
  } },
  { title = "WATER TRAIL", lines = {
    "With BOOST SURF", "on, a run on the", "water throws up", "splashes.", "",
    "On by default, but", "BOOST SURF is off:", "turn that on in", "the mod's OPTIONS.",
  } },
  { title = "WALK INDOORS", lines = {
    "You walk inside", "buildings, even", "under AUTO RUN.", "Caves and forests", "still run.", "",
    "Off by default.", "Turn it on in the", "mod's OPTIONS.",
  } },
}

local BUTTONS = { "a", "b", "start", "select", "up", "down", "left", "right" }

return function(mod, state, once)
  local gen3 = state.generation == 3
  local pages = gen3 and NEWS_WIDE or NEWS_SMALL
  local width, height = gen3 and 240 or 160, gen3 and 160 or 144
  local page, canvas
  local deafTicks = 0
  local checked = false

  local news = {}

  local function seen()
    local ok, version = pcall(function() return mod.save:get("newsSeen") end)
    return ok and version == NEWS_VERSION
  end

  local function close()
    page = nil
    pcall(function() mod.save:set("newsSeen", NEWS_VERSION) end)
  end

  local function press(button)
    if not page then return end
    if button == "b" then close()
    elseif button == "a" or button == "right" then
      if page >= #pages then close() else page = page + 1 end
    elseif button == "left" and page > 1 then page = page - 1 end
  end

  function news.openOnFirstRun()
    if checked then return end
    checked = true
    if not seen() then page, deafTicks = 1, DEAF_TICKS end
  end

  -- While it is open the player stands still: every key stops here, and one held
  -- since before has to be pressed again.
  function news.takeInput(game)
    local input = game and game.input
    if not (page and input) then return end
    deafTicks = deafTicks - 1
    local queue = input.pressQueue or {}
    if deafTicks <= 0 then
      for _, button in ipairs(queue) do press(button) end
    end
    for i = #queue, 1, -1 do queue[i] = nil end
    for _, button in ipairs(BUTTONS) do
      if input.state then input.state[button] = false end
      if input.pressed then input.pressed[button] = nil end
    end
  end

  local function paintGen3(content)
    local Window = require("src.ui.game3.window")
    Window.stdFrame(Window.template(2, 2, 26, 16))
    Window.printPx(("WHAT'S NEW %s  %d/%d"):format(NEWS_VERSION, page, #pages), 24, 20, { small = true })
    Window.printPx(content.title, 24, 34)
    for i, line in ipairs(content.lines) do
      Window.printPx(line, 24, 36 + i * 12, { small = true })
    end
    Window.printPx(page < #pages and "A: NEXT   B: CLOSE" or "A / B: CLOSE", 24, 130, { small = true })
  end

  local function paintGameBoy(content)
    local Font = require("src.render.Font")
    love.graphics.rectangle("fill", 0, 0, width, height)
    love.graphics.setColor(0, 0, 0, 1)
    love.graphics.rectangle("line", 2.5, 2.5, width - 5, height - 5)
    Font.draw(content.title, 8, 8)
    for i, line in ipairs(content.lines) do Font.draw(line, 8, 12 + i * 10) end
    Font.draw(page < #pages and "A:NEXT  B:CLOSE" or "A/B:CLOSE", 8, height - 14)
  end

  local function paintCanvas()
    if not canvas then
      canvas = love.graphics.newCanvas(width, height, { dpiscale = 1 })
      canvas:setFilter("nearest", "nearest")
    end
    love.graphics.push("all")
    love.graphics.setCanvas(canvas)
    love.graphics.origin()
    love.graphics.setScissor()
    love.graphics.setShader()
    love.graphics.clear(0, 0, 0, 0)
    love.graphics.setColor(1, 1, 1, 1)
    if gen3 then paintGen3(pages[page]) else paintGameBoy(pages[page]) end
    love.graphics.pop()
  end

  local function placeCanvas(viewport)
    local w, h = tonumber(viewport.width) or width, tonumber(viewport.height) or height
    local scale = viewport.gameWidth and viewport.gameWidth / width
      or math.max(1, math.floor(math.min(w / width, h / height)))
    local x = viewport.gameX or math.floor((w - width * scale) / 2)
    local y = viewport.gameY or math.floor((h - height * scale) / 2)
    love.graphics.push("all")
    love.graphics.setShader()
    love.graphics.setScissor()
    love.graphics.setBlendMode("alpha")
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(canvas, x, y, 0, scale, scale)
    love.graphics.pop()
  end

  function news.draw(viewport)
    if not page or type(viewport) ~= "table" then return end
    local ok, err = pcall(function()
      paintCanvas()
      placeCanvas(viewport)
    end)
    if not ok then
      once("newserr", "WHAT'S NEW: %s", tostring(err))
      close()
    end
  end

  return news
end
