-- m6_spec.lua: Milestone 6. Item overlays (item level, quest, junk, new
-- item) and selling junk at a vendor. Run with: python tests/run.py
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
local w, IB = ns.window, ns.ItemButton
M.setSlot(4, 1, { 7000, 1 })
M.fire("BAG_UPDATE", 4) M.fire("BAG_UPDATE_DELAYED")
ToggleAllBags()
local function o(key) return IB.buttons[key].nyteOverlay end
local function border(key) return IB.buttons[key].nyteStyle.edges[1].color end

-- Item level: gear only, colored by quality
check(o("1:1").ilvl.shown and o("1:1").ilvl.text == 80, "Thunderfury shows 80")
local c = o("1:1").ilvl.color
check(c and c[1] == 1 and c[2] == 0.5, "legendary-colored item level")
check(o("2:4").ilvl.shown and o("2:4").ilvl.text == 18, "gauntlets show 18 (even before details load)")
check(not o("0:2").ilvl.shown, "no item level on cloth")
check(not o("0:1").ilvl.shown, "no item level on the hearthstone")
check(not o("0:3").ilvl.shown, "nothing on empty slots")

-- Quest: gold border on quest items, "!" only for items that start a quest
local gold = ns.NC.style.colors.gold
local qb = border("0:16")
check(qb[1] == gold[1] and qb[2] == gold[2], "quest item: gold border")
check(not o("0:16").quest.shown, "active quest item: no !")
check(o("4:1").quest.shown, "item that starts a quest: !")
check(border("4:1")[1] == gold[1], "and a gold border")

-- Junk: coin and dimmer icon
check(o("0:5").junk.shown and IB.buttons["0:5"].icon.alpha == IB.JUNK_ALPHA, "junk: coin + dim icon")
check(not o("0:2").junk.shown and IB.buttons["0:2"].icon.alpha == 1, "normal item: no coin, full icon")

-- New item: tinted until hovered
check(o("0:2").new.shown, "new item tinted")
check(not o("0:1").new.shown, "old item not tinted")
local b2 = IB.buttons["0:2"]
for _, h in ipairs(b2.hooks.OnEnter) do h(b2) end
check(not o("0:2").new.shown and M.newItems["0:2"] == nil, "hover clears it (and the game's flag)")
-- New loot: tinted; closing the bags clears it
M.newItems["0:3"] = true
M.setSlot(0, 3, { 2318, 1 })
M.fire("BAG_UPDATE", 0) M.fire("BAG_UPDATE_DELAYED")
check(o("0:3").new.shown, "looted item tinted")
w:Hide()
check(not o("0:3").new.shown and M.newItems["0:3"] == nil, "closing the bags clears new items")
ToggleAllBags()
-- BAG_NEW_ITEMS_UPDATED redraws
M.newItems["1:1"] = true
M.fire("BAG_NEW_ITEMS_UPDATED")
check(o("1:1").new.shown, "new-items event redraws markers")
for _, h in ipairs(IB.buttons["1:1"].hooks.OnEnter) do h(IB.buttons["1:1"]) end

-- Settings turn each overlay off
local p = ns.db.profile
p.showItemLevel, p.showQuest, p.markJunk, p.showNew = false, false, false, false
M.newItems["0:2"] = true
w:ApplySettings()
check(not o("1:1").ilvl.shown and not o("4:1").quest.shown and not o("0:5").junk.shown and not o("0:2").new.shown,
  "all overlays can be turned off")
check(IB.buttons["0:5"].icon.alpha == 1, "junk icon not dimmed when off")
local q1 = border("0:16")
check(q1[1] ~= gold[1] or q1[2] ~= gold[2], "no gold quest border when off")
p.showItemLevel, p.showQuest, p.markJunk, p.showNew = true, true, true, true
w:ApplySettings()

-- Sell junk: button only at a vendor with junk
check(not w.sellButton.shown, "no sell button away from a vendor")
M.fire("MERCHANT_SHOW")
M.runTimers()
check(w.sellButton.shown and w.sellButton.nyteText.text == "Sell junk (1)", "Sell junk (1) at a vendor: " ..
  tostring(w.sellButton.nyteText.text))
local list, value = ns.Junk.Find()
check(#list == 1 and value == 15, "junk found: 3 pelts worth 15 copper (" .. value .. ")")
M.money = 1000
M.printed = {}
w.sellButton.scripts.OnClick(w.sellButton)
check(M.junkSells == 1, "sells with the client's SellAllJunkItems")
M.fire("BAG_UPDATE", 0) M.fire("BAG_UPDATE_DELAYED")
M.fire("PLAYER_MONEY")
check(M.printed[#M.printed] and M.printed[#M.printed]:find("sold 1 junk item for 15", 1, true), "reports the money: " ..
  tostring(M.printed[#M.printed]))
check(not w.sellButton.shown, "button gone when there's no junk left")
check(ns.session.junkSales[1].method == "SellAllJunkItems" and ns.session.junkSales[1].how == "button", "sale logged")
M.fire("MERCHANT_CLOSED")
check(not ns.Junk.merchantOpen, "vendor closed")
check(ns.Junk.Sell("button") == false, "no selling away from a vendor")

-- Auto-sell: off by default, sells on vendor open when on
M.setSlot(0, 5, { 4865, 2 })
M.fire("BAG_UPDATE", 0) M.fire("BAG_UPDATE_DELAYED")
M.fire("MERCHANT_SHOW")
M.runTimers()
check(M.junkSells == 1 and w.sellButton.shown, "auto-sell off by default: nothing sold")
M.fire("MERCHANT_CLOSED")
p.autoSellJunk = true
M.fire("MERCHANT_SHOW")
check(M.junkSells == 1, "auto-sell waits a moment for the vendor window")
M.runTimers()
check(M.junkSells == 2 and ns.session.junkSales[2].how == "auto", "auto-sell sells when the vendor opens")
M.fire("MERCHANT_CLOSED")

-- Never in combat
M.setSlot(0, 5, { 4865, 1 })
M.fire("BAG_UPDATE", 0) M.fire("BAG_UPDATE_DELAYED")
M.fire("PLAYER_REGEN_DISABLED")
M.fire("MERCHANT_SHOW")
M.runTimers()
check(M.junkSells == 2, "no auto-sell in combat")
M.printed = {}
check(ns.Junk.Sell("button") == false and M.printed[1]:find("combat", 1, true), "button refuses in combat")
M.fire("PLAYER_REGEN_ENABLED")
M.fire("MERCHANT_CLOSED")
p.autoSellJunk = false

-- The 0.6.0 bug: this client sent extra MERCHANT_CLOSED events while the
-- vendor was still open, which hid the button. Blizzard's MerchantFrame
-- decides now.
local mf = CreateFrame("Frame", "MerchantFrame", UIParent)
mf.shown = false
ns.Junk.Setup()
M.setSlot(0, 5, { 4865, 2 })
M.fire("BAG_UPDATE", 0) M.fire("BAG_UPDATE_DELAYED")
M.fire("MERCHANT_SHOW")
mf:Show()
M.runTimers()
check(w.sellButton.shown, "button shown with the vendor open")
M.fire("MERCHANT_CLOSED") -- stray close while the vendor is still up
check(w.sellButton.shown, "a stray MERCHANT_CLOSED doesn't hide it")
w.sellButton.scripts.OnClick(w.sellButton)
check(M.junkSells == 3, "and it still sells")
mf:Hide()
M.fire("MERCHANT_CLOSED")
check(not w.sellButton.shown, "hidden once the vendor window closes")
local trace = table.concat(ns.session.merchantTrace, " | ")
check(trace:find("MerchantFrame OnShow", 1, true) and trace:find("button shown (1 junk, 0 grey worth nothing)", 1, true),
  "vendor events and button decisions traced")

-- Fallback: no SellAllJunkItems -> one UseContainerItem per junk slot
-- (checked by loading a second copy of Junk.lua without the API)
local saved = C_MerchantFrame
C_MerchantFrame = nil
local src = assert(io.open(ROOT .. "/Junk.lua")):read("*a")
local fallbackNS = setmetatable({ API = ns.API, Inventory = ns.Inventory }, { __index = ns })
assert(loadstring(src, "@Junk.lua"))("NyteBags", fallbackNS)
C_MerchantFrame = saved
local J2 = fallbackNS.Junk
J2.merchantOpen = true
M.used = {}
check(J2.Sell("button") == true and M.used[1] == "0:5", "fallback sells with UseContainerItem")

M.fire("PLAYER_LOGOUT")
check(M.findUnsaveable(NyteBagsProbeDB) == nil, "probe DB saveable")
check(M.findUnsaveable(NyteBagsDB) == nil, "settings DB saveable")
check(#M.errors == 0, "no errors reached the error handler: " .. table.concat(M.errors, "; "))
check(#ns.session.errors == 0, "session caught no errors: " .. table.concat(ns.session.errors, "; "))

out(string.format("m6_spec: %d checks, %d failed\n", checks, failures))
return failures
