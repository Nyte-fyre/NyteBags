-- m3_spec.lua: Milestone 3. Search, sort, footer (free slots, gold,
-- currencies) and the bag strip, against the mock client.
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
local w, IB, Search = ns.window, ns.ItemButton, ns.Search
ToggleAllBags()
check(w:IsShown(), "window open")

local function lit(key) return w:Matches(key, IB.buttons[key].nyteBag) end

-- Parser
local t = Search.Parse("Cloth  ilvl>=50 lvl<3")
check(#t == 3 and t[1].kind == "text" and t[1].text == "cloth", "text term lowercased")
check(t[2].kind == "ilvl" and t[2].op == ">=" and t[2].n == 50, "ilvl>= term")
check(t[3].kind == "ilvl" and t[3].op == "<" and t[3].n == 3, "lvl< shorthand")
check(#Search.Parse("   ") == 0, "blank search has no terms")

-- Name
w:SetSearch("linen")
check(lit("0:2") and not lit("0:1") and not lit("1:1"), "name search")
check(not lit("0:3"), "empty slots dim while searching")
-- Type and subtype
w:SetSearch("trade")
check(lit("0:2") and lit("5:1") and not lit("1:1"), "type search (Trade Goods)")
w:SetSearch("leather")
check(lit("5:1") and not lit("0:2"), "subtype search (Leather)")
-- Equip slot name
w:SetSearch("main hand")
check(lit("1:1") and not lit("0:2"), "equip slot search, two words both match")
-- Item level: gear only
w:SetSearch("ilvl>50")
check(lit("1:1") and not lit("0:2") and not lit("0:1"), "ilvl>50: Thunderfury only")
w:SetSearch("ilvl<=80 weapon")
check(lit("1:1") and not lit("2:4"), "ilvl combined with type")
-- Uncached item: matches by link name until details load
w:SetSearch("gauntlets")
check(lit("2:4"), "uncached item found by its link name")
w:SetSearch("armor")
check(not lit("2:4"), "uncached item has no type yet")
M.uncached[5179] = nil
M.fire("GET_ITEM_INFO_RECEIVED", 5179, true)
check(lit("2:4"), "type match once the item loads")
-- Clear
w:SetSearch("")
check(lit("0:1") and lit("0:3"), "clearing the search lights everything")

-- Dimming is applied to the buttons
w:SetSearch("linen")
local dimmed = 0
for key in pairs(w.shownKeys) do
  local b = IB.buttons[key]
  local a = b.alpha
  if a ~= nil and a < 1 then dimmed = dimmed + 1 end
end
check(dimmed == 57, "57 of 58 buttons dimmed (" .. dimmed .. ")")
w:SetSearch("")

-- Closing clears the search
w.searchBox.text = "linen"
w:SetSearch("linen")
w:Hide()
check(w.searchText == "" and #w.terms == 0, "closing clears the search")
ToggleAllBags()

-- Bag strip
local strip = w.stripButtons
check(#strip == 7, "strip: 6 bag slots + keyring (" .. #strip .. ")") -- bag 3 has no bag equipped in the mock
check(strip[1].nyteBag == 0, "backpack first")
local byBag = {}
for _, b in ipairs(strip) do if b.shown then byBag[b.isKeyring and "key" or b.nyteBag] = b end end
check(byBag[0] and byBag[1] and byBag[2] and byBag[4] and byBag[5] and byBag.key, "a button per bag and the keyring")
check(byBag[3] and byBag[3].isEmptySlot and not byBag[0].isEmptySlot, "empty bag slot shown (to drop a bag in)")
byBag[3].scripts.OnClick(byBag[3])
check(w.filterBag == nil, "clicking an empty slot doesn't filter")
byBag[1].scripts.OnClick(byBag[1])
check(w.filterBag == 1 and lit("1:1") and not lit("0:2"), "click: only that bag lit")
byBag[1].scripts.OnClick(byBag[1])
check(w.filterBag == nil and lit("0:2"), "click again: all bags")
byBag[2].scripts.OnEnter(byBag[2])
check(w.hoverBag == 2 and lit("2:4") and not lit("0:1"), "hover highlights that bag")
byBag[2].scripts.OnLeave(byBag[2])
check(w.hoverBag == nil and lit("0:1"), "leave clears the highlight")
-- filter + search combine
byBag[0].scripts.OnClick(byBag[0])
w:SetSearch("leather")
check(not lit("5:1"), "search inside a filtered bag only")
w:SetSearch("")
byBag[0].scripts.OnClick(byBag[0])
-- keyring button
byBag.key.scripts.OnClick(byBag.key)
check(ns.keyringOpen and IB.buttons["-1:1"] and IB.buttons["-1:1"].shown, "strip keyring button shows the keyring")
check(w.footer.text == "51/58 free", "keyring not counted as free space: " .. tostring(w.footer.text))
local key2
for _, b in ipairs(w.stripButtons) do if b.isKeyring and b.shown then key2 = b end end
key2.scripts.OnClick(key2)
check(not ns.keyringOpen and not IB.buttons["-1:1"].shown, "second click hides it")
ns.db.profile.showBagStrip = false
w:ApplySettings()
check(not w.strip.shown, "strip can be turned off")
ns.db.profile.showBagStrip = true
w:ApplySettings()
check(w.strip.shown, "and back on")

-- Footer: gold and currencies
check(w.money.text:find("12", 1, true) and w.money.text:find("UI-GoldIcon", 1, true)
  and w.money.text:find("34", 1, true) and w.money.text:find("56", 1, true), "gold shown: " .. tostring(w.money.text))
check(ns.Window.FormatMoney(5) == "5|TInterface\\MoneyFrame\\UI-CopperIcon:12:12:2:0|t", "copper only")
local g1 = ns.Window.FormatMoney(10000)
check(g1:sub(1, 3) == "1|T" and g1:find("0|TInterface\\MoneyFrame\\UI-SilverIcon", 1, true), "1g 0s 0c: " .. g1)
check(w.currencies.text:find("1500", 1, true) and w.currencies.text:find("1455894", 1, true), "tracked currency shown")
M.money = 99
M.fire("PLAYER_MONEY")
check(w.money.text:find("^99"), "gold updates on PLAYER_MONEY")

-- Sort
check(w.sortButton.shown ~= false, "sort button shown (client has native sort)")
w.sortButton.scripts.OnClick(w.sortButton)
check(M.sorted == 1, "sort calls C_Container.SortBags")
M.fire("PLAYER_REGEN_DISABLED")
check(w.sortButton.disabled == true, "sort disabled in combat")
M.printed = {}
check(ns.Sort.Run("bags") == false and M.sorted == 1, "no sort in combat")
check(M.printed[1] and M.printed[1]:find("combat", 1, true), "says why")
-- search and filter still work in combat
w:SetSearch("linen")
check(lit("0:2") and not lit("0:1"), "search works in combat")
w:SetSearch("")
M.fire("PLAYER_REGEN_ENABLED")
check(w.sortButton.disabled == false, "sort enabled after combat")

-- Swapping a bag redraws the strip
M.sizes[3] = 8
M.fire("BAG_CONTAINER_UPDATE")
local has3 = false
for _, b in ipairs(w.stripButtons) do if b.shown and b.nyteBag == 3 and not b.isKeyring then has3 = true end end
check(has3, "new bag gets a strip button")

M.fire("PLAYER_LOGOUT")
check(M.findUnsaveable(NyteBagsDB or {}) == nil, "settings DB saveable")
check(#M.errors == 0, "no errors reached the error handler: " .. table.concat(M.errors, "; "))
check(#ns.session.errors == 0, "session caught no errors: " .. table.concat(ns.session.errors, "; "))

out(string.format("m3_spec: %d checks, %d failed\n", checks, failures))
return failures
