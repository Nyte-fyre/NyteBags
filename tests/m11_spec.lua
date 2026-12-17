-- m11_spec.lua: empty bank bag slots and the "+" that buys the next one.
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

Enum.BankType = { Character = 0, Guild = 1, Account = 2 }
local owned, max, bought = 3, 4, 0
C_Bank.FetchNumPurchasedBankTabs = function() return owned end
C_Bank.HasMaxBankTabs = function() return owned >= max end
C_Bank.FetchNextPurchasableBankTabData = function()
  if owned < max then return { tabCost = 12345, canAfford = false } end
end
C_Bank.PurchaseBankTab = function() bought = bought + 1 end
local moved, cursorItem = {}, false
C_Container.PickupContainerItem = function(bag, slot) moved[#moved + 1] = bag .. ":" .. slot end
_G.PickupBagFromSlot = function() error("bank bags don't use this") end
_G.PutItemInBag = function() error("bank bags don't use this") end
_G.CursorHasItem = function() return cursorItem end

local ns = M.loadToc(ROOT, "NyteBags")
M.fire("ADDON_LOADED", "NyteBags")
M.fire("PLAYER_LOGIN")
local bw = ns.bankWindow
local function strip()
  local t, by = {}, {}
  for _, s in ipairs(bw.stripButtons) do
    if s.shown then t[#t + 1] = s.nyteBag .. (s.isEmptySlot and "e" or "") by[s.nyteBag] = s end
  end
  return table.concat(t, ","), by
end

M.openBank() M.runTimers()
local text, by = strip()
check(text == "6,7,8e", "main bank, the bag, and the bought empty slot: " .. text)
local buy = bw.buyButton
check(buy and buy.shown and buy.template == "BankPanelPurchaseButtonScriptTemplate", "+ shown, on Blizzard's own template")
check(buy and buy.scripts.OnClick == nil, "its click is left to Blizzard")
check(buy and buy.points[#buy.points][4] == 3 * 23, "right after the last slot")

local lines = {}
_G.GameTooltip = { SetOwner = function() end, Show = function() end, Hide = function() end,
  SetText = function(_, t) lines[#lines + 1] = t end, AddLine = function(_, t) lines[#lines + 1] = t end }
for _, h in ipairs(buy.hooks.OnEnter) do h(buy) end
check(table.concat(lines, "|"):find("Cost: 1", 1, true) and #lines == 3, "tooltip: price, and can't afford")

-- bags go in, out and swap the way the default bank does it
by[8].scripts.OnReceiveDrag(by[8])
check(moved[1] == "-2:3", "dropping a bag on the empty slot: " .. tostring(moved[1]))
cursorItem = true
by[8].scripts.OnClick(by[8])
check(moved[2] == "-2:3", "clicking it with a bag on the cursor")
cursorItem = false
by[7].scripts.OnDragStart(by[7])
check(moved[3] == "-2:2", "dragging a bank bag off")

-- a bag arrives in the slot
M.sizes[8] = 12
M.fire("PLAYERBANKSLOTS_CHANGED") M.runTimers()
check(strip() == "6,7,8", "equipped bag fills the slot: " .. strip())
M.sizes[8] = 0
M.fire("BAG_CONTAINER_UPDATE")
check(strip() == "6,7,8e", "removed: empty again")

-- buying the last slot
owned, max = 2, 3
M.fire("BANK_TABS_CHANGED", 0)
check(strip() == "6,7" and buy.shown, "unbought slots aren't shown, only the +: " .. strip())
owned = 3
M.fire("BANK_TABS_CHANGED", 0)
check(strip() == "6,7,8e", "the new slot shows as soon as it's bought: " .. strip())
check(not buy.shown, "+ gone when every slot is owned")
check(bought == 0, "Nyte Bags never buys by itself")

-- away from the banker
max = 4
M.closeBank() M.runTimers()
ns.Bank.Toggle()
check(strip() == "6,7", "remembered bank: no empty slots: " .. strip())
check(not buy.shown, "and no +")

-- cooldown events: one redraw per frame, none while the windows are closed
do
  local n, real = 0, ns.window.UpdateCooldowns
  ns.window.UpdateCooldowns = function(...) n = n + 1 return real(...) end
  ns.window:Show() ns.bankWindow:Hide() M.runTimers() n = 0
  for _ = 1, 5 do M.fire("BAG_UPDATE_COOLDOWN") end
  M.runTimers()
  check(n == 1, "5 cooldown events in a frame: one redraw (" .. n .. ")")
  M.fire("BAG_UPDATE_COOLDOWN") M.runTimers()
  check(n == 2, "the next frame's event redraws again (" .. n .. ")")
  ns.window:Hide() M.runTimers() n = 0
  M.fire("BAG_UPDATE_COOLDOWN") M.runTimers()
  check(n == 0, "nothing while closed")
  ns.window:Show()
  check(n == 1, "opening shows cooldowns that started while closed (" .. n .. ")")
  ns.window.UpdateCooldowns = nil
end

-- item buttons made in combat get item use blocked: they are made at login,
-- and any that had to be made in combat are replaced when it ends
do
  local IB = ns.ItemButton
  local function tally()
    local n, wrong, bad = 0, 0, 0
    for _, b in pairs(IB.buttons) do
      n = n + 1
      if b:GetBagID() ~= b.nyteBag or b:GetID() ~= b.nyteSlot then wrong = wrong + 1 end
      if b.nyteCombat then bad = bad + 1 end
    end
    return n, wrong, bad
  end
  local n, wrong, bad = tally()
  check(n > 0 and wrong == 0 and bad == 0, "clean buttons with the right bag and slot")
  ns.window:Show()
  local key = ns.bags.order[1]
  IB.buttons[key]:Hide()
  IB.buttons[key] = nil -- as if it had never been made
  M.inCombat = true
  ns.window:Refresh()
  local made = IB.buttons[key]
  check(made.nyteCombat and IB.combatMade == 1 and rawget(made, "bagID") == nil, "made in combat: flagged, no stored bagID")
  check(made:GetBagID() == made.nyteBag, "made in combat: still knows its bag")
  ns.window:Prepare(true)
  check(IB.buttons[key] == made, "nothing replaced during combat")
  M.inCombat = false
  M.fire("PLAYER_REGEN_ENABLED")
  local new = IB.buttons[key]
  check(new ~= made and not new.nyteCombat and IB.combatMade == 0, "replaced when combat ends")
  check(not made:IsShown() and new:IsShown(), "new button shown, old one hidden")
  n, wrong, bad = tally()
  check(wrong == 0 and bad == 0, "all clean again")
  ns.window:Hide()
end

-- the log shows which items were right-clicked and what the game answered
do
  ns.window:Show()
  local b = ns.ItemButton.buttons["0:2"]
  for _, h in ipairs(b.hooks.OnClick) do h(b, "LeftButton") h(b, "RightButton") end
  M.fire("UI_ERROR_MESSAGE", 1, "Not ready yet")
  M.fire("ADDON_ACTION_FORBIDDEN", "OtherAddon", "UseContainerItem()")
  local u = ns.session.uses
  check(u and #u == 3, "one click, one answer, one block logged (" .. (u and #u or 0) .. ")")
  check(u and u[1]:find("click 0:2", 1, true) and u[2]:find("Not ready yet", 1, true) and u[3]:find("OtherAddon", 1, true), "click, answer and blamed addon")
  check(ns.session.blocked == nil, "another addon's block isn't reported as ours")
  ns.window:Hide()
end

-- the chat prefix follows NyteCore's color theme
ns.Print("one")
check(M.printed[#M.printed] == "|cff8a7dffNyte Bags|r: one", "default theme: purple prefix")
if NyteCore.SetTheme then
  NyteCore:SetTheme("orange")
  NyteCore.ApplySavedTheme() -- what the reload does
  ns.Print("two")
  local line = M.printed[#M.printed]
  check(line == "|c" .. NyteCore:Hex("accent") .. "Nyte Bags|r: two" and not line:find("8a7dff", 1, true),
    "orange theme: prefix follows: " .. line)
  NyteCore:SetTheme("purple")
  NyteCore.ApplySavedTheme()
end

check(#M.errors == 0 and #ns.session.errors == 0, "no errors: " .. table.concat(M.errors, "; ") .. table.concat(ns.session.errors, "; "))
out(string.format("m11_spec: %d checks, %d failed\n", checks, failures))
return failures
