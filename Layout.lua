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
