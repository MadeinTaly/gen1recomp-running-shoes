-- The trail and the worn shoes on Gen 3: art at GBA resolution, one texel to one
-- pixel of the 240x160 frame, always from a whole-pixel position.

local CELL = 16
local MARK_FILE = { dust = "dust", fire = "flame", bolt = "bolt" }
local DUST_SEQUENCE = { 2, 1, 0, 3 }
local RAINBOW_HEIGHT = 24          -- texels; stretched by RAINBOW_TALL on screen
local RAINBOW_TALL = 1.5
local SPARKLE = 11
local SPARKLE_EVERY = 32           -- pixels of ground

local SHOE_FRAMES = 18             -- the player's own walking strip
local SHOE_MODELS = { sneaker = true, boot = true, winged = true, skate = true,
  sandal = true, clown = true, rocket = true }
local SHOE_TINTS = {
  red = { 1, 0.28, 0.25 }, orange = { 1, 0.58, 0.18 }, yellow = { 1, 0.9, 0.25 },
  green = { 0.35, 0.9, 0.4 }, blue = { 0.35, 0.55, 1 }, purple = { 0.72, 0.42, 1 },
  pink = { 1, 0.55, 0.8 }, white = { 1, 1, 1 }, black = { 0.42, 0.42, 0.48 },
}

return function(mod, state, options, trail, drawMark, once)
  local images, quads = {}, {}

  local function loadImage(name)
    local ok, image = pcall(function() return mod.assets:image("assets/gen3/" .. name .. ".png") end)
    if not ok then
      once("art" .. name, "RUN FX: cannot load %s: %s", name, tostring(image))
      return false
    end
    image:setFilter("nearest", "nearest")
    if name == "rainbow" then image:setWrap("repeat", "clamp") end
    return image
  end

  local function imageFor(name)
    if images[name] == nil then images[name] = loadImage(name) end
    return images[name] or nil
  end

  local function quadFor(image, x, y, w, h)
    local key = tostring(image) .. ":" .. x .. "," .. y .. "," .. w .. "," .. h
    quads[key] = quads[key] or love.graphics.newQuad(x, y, w, h, image:getDimensions())
    return quads[key]
  end

  -- Frame `index` of a 2x2 sheet.
  local function sheetQuad(image, index, size)
    return quadFor(image, index % 2 * size, math.floor(index / 2) * size, size, size)
  end

  local function drawRainbow(image, camX, camY)
    local length = math.ceil(CELL / trail.cellFrames()) + 1
    for i, point in ipairs(trail.ribbon) do
      local sideways = point.dx ~= 0
      local along = math.floor(sideways and point.x or point.y)
      local quad = quadFor(image, along % 16, 0, length, RAINBOW_HEIGHT)
      local tall = RAINBOW_TALL * trail.ribbonTaper(i)
      local half = RAINBOW_HEIGHT / 2 * tall
      -- a square wave, one step every eight pixels of ground
      local wave = math.floor(along / 8) % 2 == 0 and -1 or 1
      love.graphics.setColor(1, 1, 1, math.min(i, 8) / 8)
      if sideways then
        love.graphics.draw(image, quad, math.floor(point.x - length / 2 - camX),
          math.floor(point.y - half + wave - camY), 0, 1, tall)
      else
        love.graphics.draw(image, quad, math.floor(point.x + half + wave - camX),
          math.floor(point.y - length / 2 - camY), math.pi / 2, 1, tall)
      end
    end
  end

  local function drawSparkles(image, camX, camY)
    local step = CELL / trail.cellFrames()
    love.graphics.setColor(1, 1, 1, 1)
    for i, point in ipairs(trail.ribbon) do
      local sideways = point.dx ~= 0
      local along = sideways and point.x or point.y
      if along % SPARKLE_EVERY < step and trail.ribbonTaper(i) == 1 then
        local seed = math.floor(along / SPARKLE_EVERY) * 7
        local across = (seed % 3 - 1) * 10
        local x = (sideways and point.x or point.x + across) - 5
        local y = (sideways and point.y + across or point.y) - 5
        local frame = (math.floor(state.ticks / 6) + seed) % 4
        love.graphics.draw(image, sheetQuad(image, frame, SPARKLE),
          math.floor(x - camX), math.floor(y - camY))
      end
    end
  end

  -- Dust plays through once; flames and bolts flicker, then die on the last frame.
  local function markFrame(mark)
    local age = 1 - mark.life / mark.max
    if mark.kind == "dust" then
      return DUST_SEQUENCE[math.min(4, math.floor(age * 4) + 1)]
    end
    if age > 0.75 then return 3 end
    return (math.floor((mark.max - mark.life) / 3) + mark.seed) % 3
  end

  local function drawMarks(camX, camY)
    love.graphics.setColor(1, 1, 1, 1)
    for _, mark in ipairs(trail.particles) do
      local file = MARK_FILE[mark.kind]
      local image = file and imageFor(file)
      if not file then
        -- the splash has no sheet: its pixels are in marks.lua
        drawMark(mark, camX, camY, 1)
        love.graphics.setColor(1, 1, 1, 1)
      elseif image then
        love.graphics.draw(image, sheetQuad(image, markFrame(mark), CELL),
          math.floor(mark.x - CELL / 2 - camX), math.floor(mark.y - CELL / 2 - camY))
      end
    end
  end

  local sprites = {}

  function sprites.drawTrail(camX, camY)
    local rainbow = #trail.ribbon > 0 and imageFor("rainbow")
    if rainbow then
      drawRainbow(rainbow, camX, camY)
      local sparkle = imageFor("sparkle")
      if sparkle then drawSparkles(sparkle, camX, camY) end
    end
    drawMarks(camX, camY)
  end

  -- Surfing and cycling are other graphics ids, so those sheets get no shoes.
  local function wearer(OwSprites, graphicsId)
    local avatars = OwSprites.avatars()
    if graphicsId == OwSprites.avatarGraphicsId("NORMAL", false, avatars) then return "male" end
    if graphicsId == OwSprites.avatarGraphicsId("NORMAL", true, avatars) then return "female" end
    return nil
  end

  -- Each sheet holds the shoes for every frame of the player's strip, so this takes
  -- the arguments of the OwSprites.draw call that just drew the player.
  function sprites.drawShoes(OwSprites, graphicsId, px, py, camX, camY, facing, walkPhase, stepFlip, opts)
    local model = options.choice("shoe_model", "off")
    if not (options.hasShoes and SHOE_MODELS[model]) then return end
    local who = wearer(OwSprites, graphicsId)
    if not who then return end
    local sprite = OwSprites.getDraw(graphicsId)
    local image = sprite and imageFor("shoes_" .. who .. "_" .. model)
    if not (image and sprite.frameCount == SHOE_FRAMES) then return end
    local frame, flip = OwSprites.pose(sprite, facing, walkPhase, stepFlip, opts)
    if frame >= SHOE_FRAMES then return end

    local tint = SHOE_TINTS[options.choice("shoe_color", "red")] or SHOE_TINTS.white
    love.graphics.setColor(tint[1], tint[2], tint[3], opts and opts.alpha or 1)
    local x = px - camX + (16 - sprite.width) / 2
    local y = py - camY + 16 - sprite.height + (sprite.drawOffY or 0)
    local quad = quadFor(image, 0, frame * 32, 16, 32)
    if flip then
      love.graphics.draw(image, quad, x + sprite.width, y, 0, -1, 1)
    else
      love.graphics.draw(image, quad, x, y)
    end
    love.graphics.setColor(1, 1, 1, 1)
  end

  return sprites
end
