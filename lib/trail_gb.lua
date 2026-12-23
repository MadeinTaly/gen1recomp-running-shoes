-- The trail on Gen 1 and Gold, by Game Boy rules: flat colour, whole pixels, no
-- fades. Positions are world pixels, `scale` is screen pixels per world pixel.

local RAINBOW_BAND = {
  { 1.00, 0.22, 0.22 }, { 1.00, 0.60, 0.12 }, { 1.00, 0.92, 0.16 },
  { 0.24, 0.78, 0.28 }, { 0.20, 0.50, 0.98 }, { 0.62, 0.30, 0.92 },
}

local STRIPE = 3   -- pixels per colour: 18 across, the height of the sprite

return function(trail, marks)
  local function drawRibbon(camX, camY, scale)
    local length = 16 / trail.cellFrames() + 2
    local function put(x, y, w, h)
      love.graphics.rectangle("fill",
        math.floor(x - camX) * scale, math.floor(y - camY) * scale,
        math.max(1, math.ceil(w)) * scale, math.max(1, math.ceil(h)) * scale)
    end
    for i, point in ipairs(trail.ribbon) do
      local stripe = math.max(1, math.ceil(STRIPE * trail.ribbonTaper(i)))
      for band, colour in ipairs(RAINBOW_BAND) do
        local across = (band - 1 - #RAINBOW_BAND / 2) * stripe
        love.graphics.setColor(colour[1], colour[2], colour[3], 1)
        if point.dx ~= 0 then
          put(point.x - length / 2, point.y + across, length, stripe)
        else
          put(point.x + across, point.y - length / 2, stripe, length)
        end
      end
    end
  end

  local function drawMark(mark, camX, camY, scale)
    local body, rim = marks.shades(mark)
    local frame = marks.frame(mark)
    local left = math.floor(mark.x - frame.width / 2) - math.floor(camX)
    -- a bolt stands on its point, the others are centred on it
    local top = mark.kind == "bolt" and mark.y - frame.height + 1 or mark.y - frame.height / 2
    top = math.floor(top) - math.floor(camY)
    local current
    for _, run in ipairs(frame.runs) do
      local shade = run.ink == 1 and rim or body
      if shade ~= current then
        love.graphics.setColor(shade[1], shade[2], shade[3], 1)
        current = shade
      end
      love.graphics.rectangle("fill", (left + run.x) * scale, (top + run.y) * scale, run.w * scale, scale)
    end
  end

  local function drawTrail(camX, camY, scale)
    drawRibbon(camX, camY, scale)
    for _, mark in ipairs(trail.particles) do
      local blinkedOff = mark.kind == "bolt" and mark.life % 2 == 0
      if not blinkedOff then drawMark(mark, camX, camY, scale) end
    end
  end

  return drawTrail, drawMark
end
