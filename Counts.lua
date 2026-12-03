-- Counts.lua: how many of an item each of your characters has, shown in the
-- item's tooltip. Every character saves its own counts (bags, bank as last
-- seen, worn gear) in the account-wide settings file; characters on other
-- realms are left out, since items can't be traded with them.
--
--   db.global.characters["Name - realm"] =
--     { name, class, bags = { [itemID] = n }, bank = {...}, worn = {...} }
local _, NB = ...
local API = NB.API
local Counts = {}
NB.Counts = Counts

local stale = { bags = true, bank = true, worn = true }
local PLACES = { { "bags", "bags" }, { "bank", "bank" }, { "worn", "worn" } }

local function realmOf(key) return key:match(" %- (.*)$") or "" end

local function count(model)
  local t = {}
  for _, rec in pairs(model.slots) do
    if rec.itemID and not API.IsKeyring(rec.bag) then t[rec.itemID] = (t[rec.itemID] or 0) + (rec.count or 1) end
  end
  return t
end

-- This character's saved entry, brought up to date.
function Counts.Update()
  local all, key = NB.db.global.characters, NB.NC.CharKey()
  local me = all[key]
  if type(me) ~= "table" then
    me = { bags = {}, bank = {}, worn = {} }
    all[key] = me
    stale.bags, stale.bank, stale.worn = true, true, true
  end
  me.name = key:match("^(.*) %- ") or key
  me.class = API.PlayerClass() or me.class
  -- before the first scan the bags read as empty: keep what was saved
  if stale.bags and NB.bags.scans > 0 then me.bags, stale.bags = count(NB.bags), false end
  if stale.bank then me.bank, stale.bank = count(NB.bank), false end
  if stale.worn then me.worn, stale.worn = API.WornItems(), false end
  return me
end

-- { { name, class, total, text }, ... } for this realm (this character
-- first, then by name), and the grand total.
function Counts.For(itemID)
  local me = Counts.Update()
  local realm = realmOf(NB.NC.CharKey())
  local list, total = {}, 0
  for key, c in pairs(NB.db.global.characters) do
    if realmOf(key) == realm then
      local n, parts = 0, {}
      for _, p in ipairs(PLACES) do
        local v = c[p[1]] and c[p[1]][itemID] or 0
        if v > 0 then
          n = n + v
          parts[#parts + 1] = p[2] .. " " .. v
        end
      end
      if n > 0 then
        list[#list + 1] = { name = c.name, class = c.class, total = n, text = table.concat(parts, ", "), me = c == me }
        total = total + n
      end
    end
  end
  table.sort(list, function(a, b)
    if a.me ~= b.me then return a.me end
    return a.name < b.name
  end)
  return list, total
end

-- Forgets a character (deleted or renamed). Returns its name, or nil.
function Counts.Forget(name)
  local mine = NB.NC.CharKey()
  local found
  for key, c in pairs(NB.db.global.characters) do
    if key ~= mine and string.lower(c.name or "") == string.lower(name) then found = key end
  end
  if not found then return nil end
  local c = NB.db.global.characters[found]
  NB.db.global.characters[found] = nil
  return c.name
end

local function onTooltip(tooltip, itemID)
  if NB.db.profile.showCounts == false then return end
  local list, total = Counts.For(itemID)
  if #list == 0 then return end
  tooltip:AddLine(" ")
  for _, e in ipairs(list) do
    local c = e.class and _G.RAID_CLASS_COLORS and _G.RAID_CLASS_COLORS[e.class]
    tooltip:AddDoubleLine(e.name, e.total .. "  |cff999999(" .. e.text .. ")|r",
      c and c.r or 1, c and c.g or 1, c and c.b or 1, 1, 1, 1)
  end
  if #list > 1 then tooltip:AddDoubleLine("Total", tostring(total), 0.6, 0.6, 0.6, 1, 1, 1) end
end

function Counts.WornChanged() stale.worn = true end

function Counts.Setup()
  if type(NB.db.global.characters) ~= "table" then NB.db.global.characters = {} end
  NB.bags:OnChange(function() stale.bags = true end)
  NB.bank:OnChange(function() stale.bank = true end)
  API.OnItemTooltip(function(tooltip, itemID)
    local ok, err = pcall(onTooltip, tooltip, itemID)
    if not ok then NB.ReportError("item counts", err) end
  end)
end
