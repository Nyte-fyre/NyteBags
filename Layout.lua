-- Layout.lua: where each slot goes. Layout only decides positions; it
-- never changes which bag/slot a button stands for. Milestone 5 adds the
-- category layout next to this flat one.
local _, NB = ...
local Layout = {}
NB.Layout = Layout

-- Flat grid in model order (bag by bag, slot by slot).
--   keys: the "bag:slot" keys to place, in order
--   opts: { columns, size, spacing }
-- Returns { [key] = { x, y } } (offsets from the content's top-left, y
-- negative), plus the content width and height.
function Layout.Flat(keys, opts)
  local cols = math.max(1, math.floor(opts.columns or 12))
  local size, gap = opts.size or 37, opts.spacing or 4
  local step = size + gap
  local pos = {}
  local n = #keys
  for i, key in ipairs(keys) do
    local col = (i - 1) % cols
    local row = math.floor((i - 1) / cols)
    pos[key] = { col * step, -row * step }
  end
  local usedCols = math.min(cols, math.max(n, 1))
  local rows = math.max(1, math.ceil(n / cols))
  return pos, usedCols * step - gap, rows * step - gap
end

Layout.HEADER_H = 16

-- Category sections, each a header line and its own grid rows.
--   sections: from NB.Categories.Sections
-- Returns pos (as Flat), headers { { name, y, count } }, width, height.
function Layout.Sections(sections, opts)
  local cols = math.max(1, math.floor(opts.columns or 12))
  local size, gap = opts.size or 37, opts.spacing or 4
  local step = size + gap
  local pos, headers = {}, {}
  local y = 0
  for si, s in ipairs(sections) do
    if si > 1 then y = y + gap + 2 end
    headers[#headers + 1] = { name = s.name, y = -y, count = #s.keys }
    y = y + Layout.HEADER_H
    for i, key in ipairs(s.keys) do
      local col = (i - 1) % cols
      local row = math.floor((i - 1) / cols)
      pos[key] = { col * step, -(y + row * step) }
    end
    y = y + math.ceil(#s.keys / cols) * step - gap
  end
  -- full column width, so the window doesn't change width as sections fill
  return pos, headers, cols * step - gap, math.max(y, 1)
end
