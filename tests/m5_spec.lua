-- m5_spec.lua: Milestone 5. Category rules, the section layout, collapsed
-- empty slots, Alt + right-click overrides and custom categories.
-- Run with: python tests/run.py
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

local ns = M.loadToc(ROOT, "NyteBags")
M.fire("ADDON_LOADED", "NyteBags")
M.fire("PLAYER_LOGIN")
local Cat, w, IB = ns.Categories, ns.window, ns.ItemButton
local slots = ns.bags.slots
check(ns.db.profile.categoryMode == false, "flat grid by default")

-- Rules
check(Cat.Of(slots["1:1"]) == "Equipment", "weapon -> Equipment")
check(Cat.Of(slots["2:4"]) == "Equipment", "armor -> Equipment (even before its details load)")
check(Cat.Of(slots["0:2"]) == "Trade Goods", "cloth -> Trade Goods")
check(Cat.Of(slots["5:1"]) == "Trade Goods", "leather in the reagent bag -> Trade Goods")
check(Cat.Of(slots["0:5"]) == "Junk", "grey with a sell price -> Junk")
check(Cat.Of(slots["0:16"]) == "Quest", "quest item -> Quest")
check(Cat.Of(slots["0:1"]) == "Misc", "hearthstone -> Misc")
check(Cat.Of(nil) == "Empty", "empty slot -> Empty")
ns.SetKeyring(true)
check(Cat.Of(ns.bags.slots["-1:1"]) == "Keys", "keyring slot -> Keys")
ns.SetKeyring(false)

-- Switch to categories
ToggleAllBags()
local flatCount = 0
for _ in pairs(w.shownKeys) do flatCount = flatCount + 1 end
check(flatCount == 58, "flat: every slot shown")
w.viewButton.scripts.OnClick(w.viewButton)
check(ns.db.profile.categoryMode == true, "View switches to categories")
local shown = 0
for _ in pairs(w.shownKeys) do shown = shown + 1 end
check(shown == 9, "7 items + one empty normal slot + one empty reagent slot (" .. shown .. ")")
local headerNames = {}
for _, h in ipairs(w.headers) do if h.shown then headerNames[#headerNames + 1] = h.text:match("^(.-)  ") end end
check(table.concat(headerNames, ",") == "Equipment,Trade Goods,Quest,Misc,Junk,Empty",
  "sections in order: " .. table.concat(headerNames, ","))
local emptyHeader
for _, h in ipairs(w.headers) do if h.shown and h.text:find("^Empty") then emptyHeader = h.text end end
check(emptyHeader and emptyHeader:find("51", 1, true), "Empty header counts all free slots: " .. tostring(emptyHeader))
local rep = IB.buttons["0:3"]
check(rep.shown and rep.nyteEmptyCount and rep.nyteEmptyCount.text == 40, "first empty slot stands for 40 normal slots")
local repReagent = IB.buttons["5:2"]
check(repReagent.shown and repReagent.nyteEmptyCount.text == 11, "reagent bag has its own empty slot (11)")
check(not IB.buttons["0:4"].shown, "other empty slots hidden")
check(w.content.w == 12 * 41 - 4, "full column width")
-- positions: Equipment header at the top, its two items on the first row under it
local p1 = IB.buttons["1:1"].points[1]
check(p1[5] == -16, "first item under the first header: " .. tostring(p1[5]))

-- Buttons keep their bag and slot in category view
check(IB.buttons["2:4"]:GetBagID() == 2 and IB.buttons["2:4"]:GetID() == 4, "button still bag 2 slot 4")

-- Looting into an empty slot moves sections: relayout
M.setSlot(0, 3, { 19019, 1 })
M.fire("BAG_UPDATE", 0) M.fire("BAG_UPDATE_DELAYED")
check(IB.buttons["0:3"].nyteEmptyCount.shown == false, "filled slot loses the empty count")
check(IB.buttons["0:4"].shown and IB.buttons["0:4"].nyteEmptyCount.text == 39, "next empty slot takes over (39)")
local eq = 0
for key in pairs(w.shownKeys) do if Cat.Of(ns.bags.slots[key]) == "Equipment" then eq = eq + 1 end end
check(eq == 3, "new item shown under Equipment")
-- A stack count change stays in place (no relayout)
local refreshes = 0
local origRefresh = w.Refresh
w.Refresh = function(...) refreshes = refreshes + 1 return origRefresh(...) end
M.setSlot(0, 2, { 2589, 5 })
M.fire("BAG_UPDATE", 0) M.fire("BAG_UPDATE_DELAYED")
check(refreshes == 0 and IB.buttons["0:2"].Count.text == 5, "same section: redraw in place")
w.Refresh = origRefresh

-- Alt + right-click: override
M.alt = false
IB.buttons["0:1"].hooks.OnClick[1](IB.buttons["0:1"], "RightButton")
local menu = _G.NyteBagsCategoryMenu
check(menu == nil or not menu.shown, "plain right-click: no menu")
M.alt = true
IB.buttons["0:1"].hooks.OnClick[1](IB.buttons["0:1"], "RightButton")
menu = _G.NyteBagsCategoryMenu
check(menu and menu.shown and menu.itemID == 6948, "Alt + right-click opens the menu for the hearthstone")
check(menu.title.text == "Hearthstone", "menu titled with the item")
local labels = {}
for _, r in ipairs(menu.rows) do if r.shown then labels[#labels + 1] = r.nyteText.text end end
check(table.concat(labels, ",") == "Automatic,Equipment,Consumables,Trade Goods,Quest,Misc,Junk",
  "menu choices: " .. table.concat(labels, ","))
check(menu.rows[1].nyteSelected == true, "Automatic selected")
local consumables
for _, r in ipairs(menu.rows) do if r.categoryName == "Consumables" then consumables = r end end
consumables.scripts.OnClick(consumables)
check(not menu.shown, "menu closes after picking")
check(ns.db.profile.categoryOverrides[6948] == "Consumables", "override saved per item")
check(Cat.Of(slots["0:1"]) == "Consumables", "hearthstone now Consumables")
headerNames = {}
for _, h in ipairs(w.headers) do if h.shown then headerNames[#headerNames + 1] = h.text:match("^(.-)  ") end end
check(headerNames[1] == "Equipment" and headerNames[2] == "Consumables", "Consumables section appears")
-- Alt + left-click doesn't open it
M.alt = true
IB.buttons["0:1"].hooks.OnClick[1](IB.buttons["0:1"], "LeftButton")
check(not menu.shown, "Alt + left-click: no menu")

-- Custom category
IB.buttons["0:2"].hooks.OnClick[1](IB.buttons["0:2"], "RightButton")
menu.edit.text = "Profession"
menu.edit.scripts.OnEnterPressed(menu.edit)
check(ns.db.profile.customCategories[1] == "Profession", "custom category created")
check(Cat.Of(ns.bags.slots["0:2"]) == "Profession", "item moved into it")
headerNames = {}
for _, h in ipairs(w.headers) do if h.shown then headerNames[#headerNames + 1] = h.text:match("^(.-)  ") end end
check(table.concat(headerNames, ","):find("Quest,Profession,Junk", 1, true), "custom section after Quest (Misc is empty now): " .. table.concat(headerNames, ","))
IB.buttons["5:1"].hooks.OnClick[1](IB.buttons["5:1"], "RightButton")
labels = {}
for _, r in ipairs(menu.rows) do if r.shown then labels[#labels + 1] = r.nyteText.text end end
check(labels[#labels] == "Profession", "custom category offered for other items")
menu:Hide()
-- Back to automatic
IB.buttons["0:1"].hooks.OnClick[1](IB.buttons["0:1"], "RightButton")
menu.rows[1].scripts.OnClick(menu.rows[1])
check(ns.db.profile.categoryOverrides[6948] == nil and Cat.Of(slots["0:1"]) == "Misc", "Automatic clears the override")
-- Removing a custom category sends its items back
check(Cat.RemoveCustom("Profession") and Cat.Of(ns.bags.slots["0:2"]) == "Trade Goods", "removed category: items back to automatic")
check(ns.db.profile.categoryOverrides[2589] == nil, "its overrides dropped")
M.alt = false

-- Search and bag filter still work in category view
w:SetSearch("thunder")
check(w:Matches("1:1", 1) and not w:Matches("0:2", 0), "search in category view")
w:SetSearch("")

-- Collapsing off: every empty slot shown
ns.db.profile.collapseEmpty = false
w:ApplySettings()
shown = 0
for _ in pairs(w.shownKeys) do shown = shown + 1 end
check(shown == 58 and IB.buttons["0:4"].nyteEmptyCount.shown == false, "collapse off: all 58 slots")
ns.db.profile.collapseEmpty = true

-- Bank uses the same view
M.openBank()
local bw = ns.bankWindow
headerNames = {}
for _, h in ipairs(bw.headers) do if h.shown then headerNames[#headerNames + 1] = h.text:match("^(.-)  ") end end
check(table.concat(headerNames, ",") == "Trade Goods,Empty", "bank in categories: " .. table.concat(headerNames, ","))
M.closeBank()

-- Back to one grid
w:Show()
w.viewButton.scripts.OnClick(w.viewButton)
shown = 0
for _ in pairs(w.shownKeys) do shown = shown + 1 end
local anyHeader = false
for _, h in ipairs(w.headers) do if h.shown then anyHeader = true end end
check(shown == 58 and not anyHeader, "View back to one grid, headers gone")
check(not IB.buttons["0:4"].nyteEmptyCount.shown, "no empty counts in the grid")

-- Chat commands for your own categories
Cat.AddCustom("Herbs Stuff")
Cat.SetOverride(2318, "Herbs Stuff")
M.printed = {}
SlashCmdList.NYTEBAGS("categories")
check(M.printed[1]:find("Herbs Stuff", 1, true), "categories lists them")
SlashCmdList.NYTEBAGS("removecategory herbs stuff")
check(#ns.db.profile.customCategories == 0 and ns.db.profile.categoryOverrides[2318] == nil, "removecategory (any case)")
check(M.printed[#M.printed]:find("removed the category Herbs Stuff", 1, true), "says what it removed")
SlashCmdList.NYTEBAGS("removecategory Nope")
check(M.printed[#M.printed]:find("no category of yours", 1, true), "unknown name explained")

-- Closing the bags closes the menu
M.alt = true
IB.buttons["0:1"].hooks.OnClick[1](IB.buttons["0:1"], "RightButton")
w:Hide()
check(not menu.shown, "menu closes with the bags")

M.fire("PLAYER_LOGOUT")
check(M.findUnsaveable(NyteBagsDB) == nil, "settings DB saveable: " .. tostring((M.findUnsaveable(NyteBagsDB))))
check(#M.errors == 0, "no errors reached the error handler: " .. table.concat(M.errors, "; "))
check(#ns.session.errors == 0, "session caught no errors: " .. table.concat(ns.session.errors, "; "))

out(string.format("m5_spec: %d checks, %d failed\n", checks, failures))
return failures
