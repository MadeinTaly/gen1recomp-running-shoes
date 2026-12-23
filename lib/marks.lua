-- Dust, flames, bolts and splashes as Game Boy pixel art: shapes, shades and sizes.

-- Five discrete shades per kind, read by age: no interpolated gradients.
local RAMP = {
  dust = {
    { 1.00, 0.96, 0.85 }, { 0.85, 0.83, 0.73 }, { 0.62, 0.65, 0.60 },
    { 0.39, 0.45, 0.44 }, { 0.22, 0.28, 0.30 },
  },
  fire = {
    { 1.00, 0.98, 0.78 }, { 1.00, 0.80, 0.23 }, { 1.00, 0.43, 0.12 },
    { 0.82, 0.17, 0.14 }, { 0.38, 0.08, 0.16 },
  },
  bolt = {
    { 1.00, 1.00, 0.94 }, { 1.00, 0.94, 0.48 }, { 1.00, 0.72, 0.15 },
    { 0.70, 0.40, 0.09 }, { 0.31, 0.20, 0.16 },
  },
  water = {
    { 1.00, 1.00, 1.00 }, { 0.90, 0.98, 1.00 }, { 0.66, 0.88, 1.00 },
    { 0.42, 0.70, 0.96 }, { 0.26, 0.50, 0.84 },
  },
}

-- Original pixel art: 1 = rim, 2 = body, 3 = light, . = clear. Three phases each.
local ART = {
  dust = {
    { "..111...", ".13321..", "1333321.", "12332211", "12222221", ".122221.", "..1111..", "........" },
    { "...11...", ".11331..", "1333321.", "12332221", "12221221", ".122221.", "..1111..", "........" },
    { "..111...", ".133211.", "13332231", "12322221", ".122221.", "..1221..", "...11...", "........" },
  },
  fire = {
    { ".....1..", "....21..", ".1.121..", ".21221..", "1223221.", "12333221", ".2333321", "..12221." },
    { "..1.....", "..21..1.", "..22121.", ".122221.", ".2233221", "12333321", "1233321.", ".12221.." },
    { "....1...", ".1..21..", ".21.221.", ".222221.", "1223321.", "12333321", ".2333221", "..12221." },
  },
  bolt = {
    { "......1..", ".....21..", "....231..", "...231...", "..2331..1", "...231.21", "....2321.", "...2331..", "..2331...", "...231...", "....1...." },
    { "..1......", "..12.....", "...132...", "....132..", "1..1332..", "12..132..", ".12332...", "..1332...", "...1332..", "....132..", ".....1..." },
    { ".....1...", "....21...", "...231...", "..2331...", "...231..1", "....23221", "...2331..", "..2331...", "...231...", "....21...", "....1...." },
  },
  -- a crown of drops thrown up, then the ring it falls back into
  water = {
    { "...2....", ".2...2..", "...2...2", "2.12.1..", ".1221.21", ".122221.", "..1221..", "........" },
    { "..2...2.", "2...2...", ".2....2.", "...2...2", "1..22..1", "12....21", ".122221.", "........" },
    { ".2....2.", "........", "2..22..2", "........", ".12..21.", "1......1", "12....21", ".112211." },
  },
}

local ART_SIZES = 8
local FULL_SIZE = { dust = 6, fire = 7, bolt = 3, water = 8 }

-- One row of a mask, sampled to `width`, as runs of equal ink.
local function appendRuns(runs, row, y, width)
  local function inkAt(x)
    local at = math.floor(x * #row / width) + 1
    return row:sub(at, at)
  end
  local x = 0
  while x < width do
    local start, ink = x, inkAt(x)
    repeat x = x + 1 until x >= width or inkAt(x) ~= ink
    if ink ~= "." then
      runs[#runs + 1] = { x = start, y = y, w = x - start, ink = tonumber(ink) }
    end
  end
end

local function compile(rows, width, height)
  local runs = {}
  for y = 0, height - 1 do
    appendRuns(runs, rows[math.floor(y * #rows / height) + 1], y, width)
  end
  -- Sampling can miss a narrow tongue entirely; a tail mark must still show.
  if #runs == 0 then runs[1] = { x = 0, y = height - 1, w = 1, ink = 2 } end
  return { runs = runs, width = width, height = height }
end

-- Every size is compiled once at load, so drawing walks runs and not pixels.
local FRAMES = {}
for kind, phases in pairs(ART) do
  FRAMES[kind] = {}
  for size = 1, ART_SIZES do
    local width = kind == "bolt" and (size * 3 - 2) or size
    local height = kind == "bolt" and (size * 3 + 2) or size
    FRAMES[kind][size] = {}
    for phase, rows in ipairs(phases) do
      FRAMES[kind][size][phase] = compile(rows, width, height)
    end
  end
end

local marks = {}

-- The two inks of a mark at its age: body, rim.
function marks.shades(mark)
  local ramp = RAMP[mark.kind]
  local step = math.floor((1 - mark.life / mark.max) * 2.999)
  return ramp[step + 2], ramp[step + 3]
end

-- Big at the heel, a point at the tail.
function marks.frame(mark)
  local full = FULL_SIZE[mark.kind]
  local size = math.min(full, 1 + math.floor(mark.life / mark.max * full))
  if mark.kind == "fire" then size = math.min(ART_SIZES, size + 1) end
  local phase = 1 + (math.floor((mark.max - mark.life) / 3) + mark.seed) % 3
  return FRAMES[mark.kind][size][phase]
end

return marks
