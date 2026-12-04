-- m9_spec.lua: item counts per character in tooltips, and the outline on gear
-- this character can't wear. Run with: python tests/run.py
local ROOT = (arg and arg[0] or ""):match("^(.*)/tests/[^/]*$") or "."
local M = dofile(ROOT .. "/tests/mock.lua")
local failures, checks = 0, 0
local out = io.write
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failures = failures + 1
    out("FAIL: " .. msg .. "\n")
  end
end

-- tooltip data as the client gives it
Enum.TooltipDataLineType = { EquipSlot = 21, UsageRequirement = 43 }
Enum.TooltipDataUsageRequirementType = { RaceClass = 0, Faction = 1, Skill = 2, Reputation = 4, Level = 5, PvPRank = 8,
  Specialization = 13, NotAlreadyKnown = 14 }
Enum.TooltipDataType = { Item = 0 }
local level, lines = 30, {}
_G.UnitLevel = function() return level end
_G.C_TooltipInfo = { GetHyperlink = function(l)
  local id = tonumber(l:match("item:(%d+)"))
  return { lines = lines[id] or { { type = 22 } } }
end }
local post
_G.TooltipDataProcessor = { AddTooltipPostCall = function(_, f)
  local before = post
  post = function(...) if before then before(...) end f(...) end
end }
_G.GetInventoryItemID = function(_, slot) if slot == 16 then return 19019 end end

M.uncached = {}
M.itemDB[100] = { "Plate Chest", 2, 40, 4, 4, 1, "INVTYPE_CHEST" }
M.itemDB[101] = { "Cloth Hat", 2, 40, 4, 1, 1, "INVTYPE_HEAD" }
M.itemDB[102] = { "Wand", 2, 40, 2, 19, 1, "INVTYPE_RANGED" }
M.itemDB[103] = { "Mage Robe", 4, 40, 4, 1, 1, "INVTYPE_ROBE" }
M.itemDB[104] = { "Broken Boots", 2, 40, 4, 1, 1, "INVTYPE_FEET" }
local ok = { type = 21, isValidInvSlot = true, isValidItemType = true }
lines[100] = { { type = 21, isValidInvSlot = true, isValidItemType = false } }
lines[101] = { ok, { type = 43, requirementType = 5, usable = false } }
lines[102] = { { type = 21, rightColor = { r = 1, g = 0.125, b = 0.125 } } } -- color only
lines[103] = { ok, { type = 43, requirementType = 5, usable = false }, { type = 43, requirementType = 0, usable = false } }
lines[104] = { ok, { type = 0, leftColor = { r = 1, g = 0.125, b = 0.125 } } } -- red durability
lines[19019] = { ok, { type = 43, requirementType = 5, usable = true } }
for i = 0, 4 do M.contents["4:" .. (i + 1)] = { 100 + i, 1 } end

_G.NyteBagsDB = { profiles = {}, chars = {}, global = { characters = {
  ["Alt - Forever"] = { name = "Alt", class = "MAGE", bags = { [2589] = 5 }, bank = { [2589] = 7 }, worn = {} },
  ["Far - Elsewhere"] = { name = "Far", class = "MAGE", bags = { [2589] = 900 }, bank = {}, worn = {} },
} } }
local ns = M.loadToc(ROOT, "NyteBags")
M.fire("ADDON_LOADED", "NyteBags")
M.fire("PLAYER_LOGIN")
local w, IB = ns.window, ns.ItemButton
ToggleAllBags()

---------------------------------------------------------------------------
-- Gear outlines
---------------------------------------------------------------------------
local function wear(key)
  local b = IB.buttons[key]
  check((b.nyteWear ~= nil) == (b.nyteOverlay.wear.shown == true), key .. ": outline shown only with a state")
  return b.nyteWear
end
check(wear("4:1") == "level", "plate on a level 30 paladin: yellow (learned at 40)")
check(wear("4:2") == "level", "level requirement not met: yellow")
check(wear("4:3") == "no", "wrong weapon type (from the red text): red")
check(wear("4:4") == "no", "another class's item is red, even when the level is too low as well")
check(wear("4:5") == nil, "red durability text doesn't count")
check(wear("1:1") == nil, "wearable weapon: no outline")
check(wear("0:2") == nil, "cloth (not gear): no outline")
check(wear("0:3") == nil, "empty slot: no outline")
check(wear("2:4") == nil, "item without its slot line yet: no outline")

lines[5179] = { { type = 21, isValidInvSlot = false } }
w:UpdateOverlays()
check(wear("2:4") == "no", "and it's asked again once loaded")

level = 60
lines[101] = { ok, { type = 43, requirementType = 5, usable = true } }
M.fire("PLAYER_LEVEL_UP", 60)
M.fire("SKILL_LINES_CHANGED")
M.runTimers()
check(wear("4:2") == nil, "leveling up clears the yellow outline")
check(wear("4:1") == "no", "at 60 a wrong armor type is red")

ns.db.profile.showUnusable = false
w:ApplySettings()
check(wear("4:1") == nil, "setting off: no outlines")
ns.db.profile.showUnusable = true

---------------------------------------------------------------------------
-- Counts in tooltips
---------------------------------------------------------------------------
local rows
local function tip(id, frame)
  rows = {}
  frame = frame or GameTooltip
  post(frame, { id = id })
  return rows
end
_G.GameTooltip = { AddLine = function() end, AddDoubleLine = function(_, l, r) rows[#rows + 1] = l .. "=" .. r end }
check(type(post) == "function", "tooltip hook installed")
tip(2589)
check(#rows == 3, "this character, the alt and a total (other realms left out): " .. table.concat(rows, " / "))
check(rows[1]:find("^Nyte=20 ") and rows[1]:find("bags 20", 1, true), "this character first: " .. tostring(rows[1]))
check(rows[2]:find("^Alt=12 ") and rows[2]:find("bags 5, bank 7", 1, true), "alt's bags and bank")
check(rows[3] == "Total=32", "total")
tip(19019)
check(#rows == 1 and rows[1]:find("bags 1, worn 1", 1, true), "worn gear counted, no total for one character")
check(#tip(424242) == 0, "nothing for an item nobody has")
local other = { AddLine = function() end, AddDoubleLine = function() error("no") end }
check(#tip(2589, other) == 0, "comparison tooltips left alone")

-- changes are picked up; the bank counts once seen
M.setSlot(0, 2, { 2589, 15 })
M.fire("BAG_UPDATE", 0) M.fire("BAG_UPDATE_DELAYED")
M.openBank()
M.closeBank()
tip(2589)
check(rows[1]:find("^Nyte=215 ") and rows[1]:find("bags 15, bank 200", 1, true), "bags and remembered bank: " .. rows[1])

ns.db.profile.showCounts = false
check(#tip(2589) == 0, "setting off: no counts")
ns.db.profile.showCounts = true

SlashCmdList.NYTEBAGS("forget Alt")
check(NyteBagsDB.global.characters["Alt - Forever"] == nil, "/nytebags forget")
check(ns.Counts.Forget("Nyte") == nil, "can't forget yourself")

-- saved at logout without any tooltip having been shown
M.setSlot(0, 2, { 2589, 3 })
M.fire("BAG_UPDATE", 0) M.fire("BAG_UPDATE_DELAYED")
M.fire("PLAYER_LOGOUT")
local me = NyteBagsDB.global.characters[ns.NC.CharKey()]
check(me and me.bags[2589] == 3 and me.bank[2589] == 200 and me.worn[19019] == 1 and me.class == "PALADIN", "saved at logout")
check(M.findUnsaveable(NyteBagsDB) == nil, "settings saveable")
check(#M.errors == 0, "no errors: " .. table.concat(M.errors, "; "))
check(#ns.session.errors == 0, "session caught no errors: " .. table.concat(ns.session.errors, "; "))

out(string.format("m9_spec: %d checks, %d failed\n", checks, failures))
return failures
