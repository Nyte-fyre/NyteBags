-- window_spec.lua: Milestone 2. The bag window, its item buttons and the
-- takeover of Blizzard's bag open/close functions, against the mock client.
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
local w, IB = ns.window, ns.ItemButton
check(w and w.frame:GetName() == "NyteBagsFrame", "bag window created")
check(not w:IsShown(), "window starts closed")
check(IB.Count() == 0, "no buttons until the window first opens")
local inSpecial = false
for _, n in ipairs(UISpecialFrames) do if n == "NyteBagsFrame" then inSpecial = true end end
check(inSpecial, "Escape closes the window")
check(ns.db.profile.columns == 12 and ns.db.profile.itemSize == 37, "default settings")

-- B opens it; Blizzard's own functions are never reached for our bags
M.blizz = {}
M.isBagOpenCalls = 0
ToggleAllBags()
check(w:IsShown(), "B opens the window")
check(M.isBagOpenCalls == 0, "B: Blizzard's IsBagOpen never called by NyteBags")
check(M.untouched("ToggleAllBags") and IsBagOpen(0) == true, "Blizzard's own (hidden) bags opened, untouched")
check(M.sounds[#M.sounds] ~= 862, "no second open sound (Blizzard's own bags play theirs)")
w:Hide()
check(M.sounds[#M.sounds] == 863, "x plays the close sound (Blizzard's bags didn't close)")
SlashCmdList.NYTEBAGS("")
check(w:IsShown() and M.sounds[#M.sounds] == 862, "/nytebags opens with the open sound")
SlashCmdList.NYTEBAGS("")
ToggleAllBags()
check(w:IsShown(), "B after /nytebags closed it opens it with one press")
local order = ns.bags.order
check(IB.Count() == #order and #order == 58, "one button per slot (" .. IB.Count() .. ")")

-- Buttons: Blizzard template, right bag/slot, parent holder carries the bag ID
local b = IB.buttons["2:4"]
check(b.template == "ContainerFrameItemButtonTemplate", "Blizzard item button template")
check(b:GetBagID() == 2 and b:GetID() == 4, "button knows its bag and slot")
check(rawget(b, "bagID") == nil and b.parent:GetID() == 2, "bag ID comes from the parent frame (never stored: taints in combat)")
check(b.parent:GetID() == 2, "parent holder's ID is the bag (template fallback)")
check(b.scripts.OnClick == nil, "no click handler of ours on item buttons")
local glowing = 0
for _, btn in pairs(IB.buttons) do
  if btn.BattlepayItemTexture.shown or btn.NewItemTexture.shown or btn.flash.shown then glowing = glowing + 1 end
end
check(glowing == 0, "template glow textures hidden on every button (" .. glowing .. " glowing)")
check(ns.session.buttonCheck and ns.session.buttonCheck.bagIDSecure == true, "button check logged")
-- 2:4 is the uncached green gloves: quality 2 border, icon shown
check(b.icon.shown and b.nyteStyle and b.nyteStyle.edges, "icon and border")
local edge = b.nyteStyle.edges[1].color
check(edge and edge[1] < 0.2 and edge[2] > 0.9, "green quality border")
local stack = IB.buttons["0:2"]
check(stack.Count.text == 20 and stack.Count.shown, "stack count shown")
check(IB.buttons["0:3"].icon.shown == false, "empty slot has no icon")
local junk = IB.buttons["0:5"].nyteStyle.edges[1].color
check(junk[1] < 0.5 and junk[1] == junk[2], "grey border for poor quality")

-- Grid: 12 columns, 37 + 4
local p1 = IB.buttons["0:1"].points[1]
local p13 = IB.buttons["0:13"].points[1]
check(p1[4] == 0 and p1[5] == 0 and p13[4] == 0 and p13[5] == -41, "row wraps after 12 columns")
check(w.content.w == 12 * 41 - 4, "content width " .. tostring(w.content.w))
check(w.footer.text == "51/58 free", "footer shows free/total: " .. tostring(w.footer.text))

-- Diff: a changed slot redraws only that button
local updates = 0
local origUpdate = IB.Update
IB.Update = function(...) updates = updates + 1 return origUpdate(...) end
M.setSlot(0, 2, { 2589, 7 })
M.fire("BAG_UPDATE", 0) M.fire("BAG_UPDATE_DELAYED")
check(updates == 1 and stack.Count.text == 7, "only the changed button redrawn (" .. updates .. ")")
M.contents["0:1"][3] = true
M.fire("ITEM_LOCK_CHANGED", 0, 1)
M.runTimers()
check(IB.buttons["0:1"].icon.desaturated == true, "locked item greyed out")
check(updates == 2, "lock redraws one button")

-- Layout change: a bag equipped relays out
M.sizes[3] = 8
M.fire("BAG_UPDATE", 3) M.fire("BAG_UPDATE_DELAYED")
check(IB.buttons["3:8"] and IB.buttons["3:8"].shown, "new bag's slots appear")
check(w.footer.text == "59/66 free", "footer counts the new bag")
IB.Update = origUpdate

-- Closing paths
ToggleAllBags() M.runTimers()
check(not w:IsShown(), "B closes")
ToggleBackpack() M.runTimers()
check(w:IsShown(), "backpack button opens")
ToggleBag(2) M.runTimers()
check(not w:IsShown(), "bag bar button closes")
CloseAllBags()
check(not w:IsShown() and not IsBagOpen(0), "CloseAllBags closes everything")

-- Vendor / bank / mail: OpenAllBags(frame) / CloseAllBags(frame)
local merchant = CreateFrame("Frame", "MerchantFrame", UIParent)
local mail = CreateFrame("Frame", "MailFrame", UIParent)
OpenAllBags(merchant)
check(w:IsShown(), "vendor opens bags")
check(CloseAllBags(mail) == false and w:IsShown(), "another frame can't close them")
check(CloseAllBags(merchant) == true and not w:IsShown(), "vendor closing closes them")
ToggleAllBags() M.runTimers()
OpenAllBags(merchant)
CloseAllBags(merchant)
check(w:IsShown(), "already open: closing the vendor leaves them open")
ToggleAllBags() M.runTimers()
check(not w:IsShown() and IsBagOpen(0) == false, "B closes the window and Blizzard's bags")
ToggleAllBags() M.runTimers()
check(w:IsShown() and IsBagOpen(0) == true and IsBagOpen(5) == true, "Blizzard's bags open behind the window")
w:Hide() -- our x: only the window closes
check(IsBagOpen(0) == true, "x closes only the window (no Blizzard bag code called)")
ToggleAllBags() M.runTimers()
check(w:IsShown(), "B after x opens the window with one press")
ToggleAllBags() M.runTimers()
check(not w:IsShown(), "and B closes it again")
M.allowedToOpen = false
ToggleAllBags() M.runTimers()
check(not w:IsShown(), "bags not allowed to open: the window stays closed")
M.allowedToOpen = true

-- Keyring: its button adds the keyring to the window
ToggleBag(-1) M.runTimers()
check(w:IsShown() and ns.keyringOpen and IB.buttons["-1:1"] and IB.buttons["-1:1"].shown, "keyring shown")
check(IsBagOpen(-1) == true, "keyring reported open")
ToggleBag(-1) M.runTimers()
check(w:IsShown() and not ns.keyringOpen and not IB.buttons["-1:1"].shown, "second click hides the keyring only")
w:Hide()

-- Bank tabs aren't ours
local was = w:IsShown()
ToggleBag(6) M.runTimers()
OpenBag(7)
check(w:IsShown() == was, "bank tab calls don't move the window")

-- Hidden window: changes wait, then apply on show
M.setSlot(0, 2, { 2589, 3 })
M.fire("BAG_UPDATE", 0) M.fire("BAG_UPDATE_DELAYED")
check(stack.Count.text == 7, "hidden: not redrawn yet")
check(w.dirty, "hidden: marked dirty")
ToggleAllBags() M.runTimers()
check(stack.Count.text == 3, "shown: change applied")
w:Hide()

-- Combat: opening, closing and updates all work
M.fire("PLAYER_REGEN_DISABLED")
ToggleAllBags() M.runTimers()
check(w:IsShown(), "opens in combat")
M.setSlot(0, 3, { 2318, 2 })
M.fire("BAG_UPDATE", 0) M.fire("BAG_UPDATE_DELAYED")
check(IB.buttons["0:3"].icon.shown and IB.buttons["0:3"].Count.text == 2, "updates in combat")
ToggleAllBags() M.runTimers()
check(not w:IsShown(), "closes in combat")
M.fire("PLAYER_REGEN_ENABLED")
for _, c in ipairs(M.created) do
  check(c.template == nil or c.template == "ContainerFrameItemButtonTemplate" or c.template == "BackdropTemplate",
    "only item button templates created (" .. tostring(c.template) .. ")")
end

-- Profile switch re-reads settings
ns.db.profile.columns = 8
ns.window:ApplySettings()
ToggleAllBags()
check(IB.buttons["0:9"].points[1][5] == -41, "8 columns after a settings change")
w:Hide()

-- /nytebags toggles
SlashCmdList.NYTEBAGS("")
check(w:IsShown(), "/nytebags opens")
SlashCmdList.NYTEBAGS("")
check(not w:IsShown(), "/nytebags closes")

M.fire("PLAYER_LOGOUT")
check(M.findUnsaveable(NyteBagsProbeDB) == nil, "probe DB saveable: " .. tostring((M.findUnsaveable(NyteBagsProbeDB))))
check(M.findUnsaveable(NyteBagsDB or {}) == nil, "settings DB saveable: " .. tostring((M.findUnsaveable(NyteBagsDB or {}))))
check(#M.errors == 0, "no errors reached the error handler: " .. table.concat(M.errors, "; "))
check(#ns.session.errors == 0, "session caught no errors: " .. table.concat(ns.session.errors, "; "))

out(string.format("window_spec: %d checks, %d failed\n", checks, failures))
return failures
