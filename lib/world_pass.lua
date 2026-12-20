-- Drawing the trail before the sprites, so it lies under them.
--
-- No hook stands at that point of the world pass, so each generation gets one wrap
-- of the engine call that does. If its target changes, the trail goes missing and
-- nothing else does.

-- A nil rather than a throw: an engine build may not have the module.
local function engineModule(name)
  local ok, module = pcall(require, name)
  return ok and module or nil
end

return function(state, trail, drawTrailGb, gen1Trail, gen3Sprites, wrap, once)
  local drawnFrame = -1

  -- Once a frame, whoever asks first, with the draw state put back.
  local function drawUnderSprites(draw, camX, camY, scale)
    if trail.isEmpty() or drawnFrame == state.hudCalls then return end
    drawnFrame = state.hudCalls
    love.graphics.push("all")
    local ok, err = pcall(draw, camX, camY, scale)
    love.graphics.pop()
    if not ok then once("ribbonerr", "RUN FX: rainbow: %s", tostring(err)) end
    once("ribbondraw", "RUN FX: rainbow drawing under the sprites")
  end

  local function attachGen2(World)
    wrap(World, "drawPeople", "runningShoesWrap", function(inner)
      return function(self, scale, billboard)
        if not billboard and self.camera then
          drawUnderSprites(drawTrailGb, self.camera.x, self.camera.y, scale)
        end
        return inner(self, scale, billboard)
      end
    end)
  end

  local function attachGen3(OwSprites)
    wrap(OwSprites, "draw", "runningShoesWrap", function(inner)
      return function(graphicsId, px, py, camX, camY, ...)
        if not trail.isEmpty() and state.live and OwSprites.playerGraphicsId
           and graphicsId == OwSprites.playerGraphicsId(state.live) then
          drawUnderSprites(gen3Sprites.drawTrail, camX, camY)
        end
        local drew = inner(graphicsId, px, py, camX, camY, ...)
        if drew then
          -- Right after the feet, so grass and bridges cover both alike.
          local ok, err = pcall(gen3Sprites.drawShoes, OwSprites, graphicsId, px, py, camX, camY, ...)
          if not ok then
            love.graphics.setColor(1, 1, 1, 1)   -- or the shoe tint stays on the rest of the scene
            once("shoeerr", "SHOE MODEL: %s", tostring(err))
          end
        end
        return drew
      end
    end)
  end

  -- Called once the world is up, not at load.
  return function()
    if not (love and love.graphics) then return end
    if state.generation == 3 then
      local OwSprites = engineModule("src.core.game3.ow_sprites")
      if OwSprites and OwSprites.draw and OwSprites.pose and OwSprites.getDraw
         and OwSprites.avatars and OwSprites.avatarGraphicsId then
        return attachGen3(OwSprites)
      end
    elseif state.generation == 2 then
      local World = engineModule("src.world.gen2.World")
      if World and World.drawPeople then return attachGen2(World) end
    else
      local SpriteRenderer = engineModule("src.render.SpriteRenderer")
      if SpriteRenderer and SpriteRenderer.draw then return gen1Trail.attach(SpriteRenderer) end
    end
    once("noseam", "RUN FX: no world-pass seam on this engine build; no rainbow or shoes")
  end
end
