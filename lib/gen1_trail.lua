-- The trail on Gen 1, painted over the finished frame.
--
-- Gen 1 recolours its whole world canvas to four shades after the sprites are
-- down, so a band drawn under them would come out grey. It is drawn over the frame
-- in real colour instead, with every sprite's silhouette erased from it: each
-- sprite blit is also copied to a mask canvas.

local MASK_SHADER = [[
        vec4 effect(vec4 c, Image t, vec2 uv, vec2 s) {
          if (Texel(t, uv).a < 0.5) discard;
          return vec4(1.0);
        }]]
local ERASE_SHADER = [[
        vec4 effect(vec4 c, Image t, vec2 uv, vec2 s) {
          if (Texel(t, uv).a < 0.5) discard;
          return vec4(0.0);
        }]]

-- The overworld has to be on top, or the trail would drift over a menu.
local function overworldOnTop(game)
  local states = game and game.stack and game.stack.states
  if not states then return true end
  local top = states[#states]
  return top ~= nil and top.isOverworld and true or false
end

return function(mod, state, trail, drawTrail, wrap, once)
  local mask, band, maskShader, eraseShader
  local camera, maskedFrame

  -- Tilt and world pipelines move the camera in ways an overlay cannot follow.
  local function worldIsFlat(game)
    local opts = game and game.save and game.save.options
    if type(opts) ~= "table" then return true end
    if (tonumber(opts.tilt) or 0) > 0 then return false end
    if type(opts.pipelines) ~= "table" then return true end
    for id, level in pairs(opts.pipelines) do
      if (tonumber(level) or 0) > 0 then
        local pipeline = mod.content.render_pipelines:get(id)
        if pipeline and pipeline.drawWorld then return false end
      end
    end
    return true
  end

  -- The world is drawn at the survey zoom on top of the fit scale, within
  -- [1, 2 x fit] (src/render/Zoom.lua).
  local function worldScale(game, viewport)
    local fit = tonumber(viewport.scale) or 1
    local opts = game and game.save and game.save.options
    local scale = fit + (tonumber(opts and opts.zoom) or 0)
    return math.min(fit * 2, math.max(1, scale))
  end

  local function prepareCanvases(width, height)
    maskShader = maskShader or love.graphics.newShader(MASK_SHADER)
    eraseShader = eraseShader or love.graphics.newShader(ERASE_SHADER)
    if mask and mask:getWidth() == width and mask:getHeight() == height then return end
    mask = love.graphics.newCanvas(width, height, { dpiscale = 1 })
    band = love.graphics.newCanvas(width, height, { dpiscale = 1 })
    mask:setFilter("nearest", "nearest")
    band:setFilter("nearest", "nearest")
  end

  local function clearCanvas(canvas)
    love.graphics.setCanvas(canvas)
    love.graphics.origin()
    love.graphics.setScissor()
    love.graphics.clear(0, 0, 0, 0)
  end

  local function startMask(camX, camY)
    maskedFrame = state.hudCalls
    camera = { x = camX, y = camY }
    love.graphics.push("all")
    clearCanvas(mask)
    love.graphics.pop()
  end

  local function copyToMask(draw, blits)
    love.graphics.push("all")
    love.graphics.setCanvas(mask)
    love.graphics.setShader(maskShader)
    love.graphics.setBlendMode("replace", "premultiplied")
    love.graphics.setColor(1, 1, 1, 1)
    for _, blit in ipairs(blits) do draw(unpack(blit)) end
    love.graphics.pop()
  end

  local function makeSpriteDraw(inner)
    return function(self, px, py, camX, camY, ...)
      local wanted = not trail.isEmpty() and state.live and overworldOnTop(state.live) and camX
      local target = wanted and love.graphics.getCanvas()
      if not target then return inner(self, px, py, camX, camY, ...) end
      prepareCanvases(target:getDimensions())
      if maskedFrame ~= state.hudCalls then startMask(camX, camY) end

      -- Listens to love.graphics.draw for the length of this one call.
      local draw, blits = love.graphics.draw, {}
      love.graphics.draw = function(...)
        blits[#blits + 1] = { ... }
        return draw(...)
      end
      local ok, a, b, c = pcall(inner, self, px, py, camX, camY, ...)
      love.graphics.draw = draw
      if not ok then error(a, 0) end
      copyToMask(draw, blits)
      return a, b, c
    end
  end

  local function paintBand()
    love.graphics.push("all")
    clearCanvas(band)
    love.graphics.setBlendMode("alpha")
    drawTrail(camera.x, camera.y, 1)
    love.graphics.setBlendMode("replace", "premultiplied")
    love.graphics.setShader(eraseShader)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(mask, 0, 0)
    love.graphics.pop()
  end

  local gen1Trail = {}

  function gen1Trail.attach(SpriteRenderer)
    wrap(SpriteRenderer, "draw", "runningShoesWrap", makeSpriteDraw)
  end

  function gen1Trail.drawOverFrame(game, viewport)
    if not (love and love.graphics and love.graphics.rectangle) then return end
    if type(viewport) ~= "table" or not (viewport.width and viewport.height) then
      return once("viewport", "RUN FX: no viewport to draw into")
    end
    local player = state.anchor
    if not (player and player.px and player.py) then
      return once("anchor", "RUN FX: waiting for the first step to take an anchor")
    end
    if trail.isEmpty() then return end
    if not overworldOnTop(game) then
      return once("top", "RUN FX: the overworld is not the top state; standing down")
    end
    if not worldIsFlat(game) then
      return once("flat", "RUN FX: tilt or a world pipeline owns the camera; standing down")
    end
    if not (band and maskedFrame == state.hudCalls) then return end

    -- Camera:follow has no lerp and no clamp, so the player's cell always sits 16
    -- world pixels left of the window's centre and 8 above it.
    local scale = worldScale(game, viewport)
    local scaleX = scale / (tonumber(viewport.dpiX) or 1)
    local scaleY = scale / (tonumber(viewport.dpiY) or 1)
    local x = viewport.width / 2 + (camera.x - player.px - 16) * scaleX
    local y = viewport.height / 2 + (camera.y - player.py - 8) * scaleY

    love.graphics.push("all")
    -- The engine's palette shader may still be bound and would remap the colours.
    love.graphics.setShader()
    love.graphics.setScissor()
    love.graphics.setBlendMode("alpha")
    -- paintBand pushes too: a throw in there must not leave LÖVE's stack (and
    -- canvas) unbalanced for every frame after.
    local depth = love.graphics.getStackDepth and love.graphics.getStackDepth()
    local ok, err = pcall(function()
      paintBand()
      love.graphics.setColor(1, 1, 1, 1)
      love.graphics.draw(band, math.floor(x + 0.5), math.floor(y + 0.5), 0, scaleX, scaleY)
    end)
    if not ok and depth then
      while love.graphics.getStackDepth() > depth do love.graphics.pop() end
    end
    love.graphics.pop()
    if not ok then error(err, 0) end
  end

  return gen1Trail
end
