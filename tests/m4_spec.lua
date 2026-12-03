-- m4_spec.lua: Milestone 4. The bank window, opening and closing with the
-- bank, and keeping Blizzard's bank frame out of sight without touching
-- its Lua state. Run with: python tests/run.py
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
local bw, w, IB = ns.bankWindow, ns.window, ns.ItemButton
check(bw and bw.frame:GetName() == "NyteBagsBankFrame", "bank window created")
check(not bw:IsShown(), "closed away from the bank")
local special = {}
for _, n in ipairs(UISpecialFrames) do special[n] = true end
check(special.NyteBagsBankFrame, "Escape closes the bank window")

-- Open the bank
M.isBagOpenCalls = 0
M.openBank()
check(M.isBagOpenCalls == 0, "NyteBags never calls Blizzard's IsBagOpen (taints its bag-frame list)")
check(bw:IsShown(), "bank window opens with the bank")
check(w:IsShown() and IsBagOpen(0), "bags open too (Blizzard's OpenAllBags(BankFrame))")
check(BankFrame:IsShown(), "Blizzard's bank stays open behind the scenes")
check(BankFrame.alpha == 0, "but invisible")
local pt = BankFrame.points[#BankFrame.points]
check(pt and pt[4] == -5000, "and off screen")
check(ns.bank.available and #ns.bank.order == 196, "bank scanned (two 98-slot tabs)")
check(bw.title.text == "Bank", "titled Bank")

-- Bank buttons: same template, bank bag IDs
local b = IB.buttons["6:1"]
check(b and b.template == "ContainerFrameItemButtonTemplate", "bank slots use the Blizzard item button")
check(b:GetBagID() == 6 and b:GetID() == 1 and b.parent:GetID() == 6, "bank slot knows its tab and slot")
check(b.Count.text == 200, "bank stack count")
check(b.parent ~= IB.buttons["0:1"].parent, "bank slots live in the bank window")
local inBank = 0
for _ in pairs(bw.shownKeys) do inBank = inBank + 1 end
check(inBank == 196, "196 bank slots shown")
for key in pairs(bw.shownKeys) do
  if not key:match("^[67]:") then check(false, "non-bank slot in bank window: " .. key) end
end

-- Strip: bank tabs with slots, main bank icon, no keyring
local tabs, icons = {}, {}
for _, s in ipairs(bw.stripButtons) do
  if s.shown then
    tabs[#tabs + 1] = s.isKeyring and "key" or s.nyteBag
    icons[s.nyteBag] = s.icon.texture
  end
end
check(table.concat(tabs, ",") == "6,7", "bank strip: tabs 6 and 7 (" .. table.concat(tabs, ",") .. ")")
check(icons[6] == ns.API.ICON_BANK, "main bank gets the bank icon")

-- Footer: slots only
check(bw.footer.text == "194/196 free", "bank footer: " .. tostring(bw.footer.text))
check(bw.money.text == "", "no gold in the bank footer")

-- Search works the same
bw:SetSearch("leather")
check(bw:Matches("7:3", 7) and not bw:Matches("6:1", 6), "bank search")
bw:SetSearch("")

-- Sort: the bank's own sort
bw.sortButton.scripts.OnClick(bw.sortButton)
check(M.bankSorted == 1 and M.sorted == 0, "bank sort calls SortBankBags, not SortBags")

-- Blizzard re-anchoring its panels: we put the bank back off screen
UpdateUIPanelPositions(BankFrame)
pt = BankFrame.points[#BankFrame.points]
check(pt[4] == -5000, "re-hidden after UpdateUIPanelPositions")

-- Default button: Blizzard's bank on demand
bw.defaultButton.scripts.OnClick(bw.defaultButton)
pt = BankFrame.points[#BankFrame.points]
check(BankFrame.alpha == 1 and pt[4] == 16, "Default shows Blizzard's bank")
UpdateUIPanelPositions(BankFrame)
check(BankFrame.alpha == 1 and BankFrame.points[#BankFrame.points][4] == 16, "and it stays visible")
bw.defaultButton.scripts.OnClick(bw.defaultButton)
check(BankFrame.alpha == 0 and BankFrame.points[#BankFrame.points][4] == -5000, "second click hides it again")

-- Changes in the bank redraw only that slot
local updates = 0
local orig = IB.Update
IB.Update = function(...) updates = updates + 1 return orig(...) end
M.setSlot(6, 5, { 2589, 3 })
M.fire("BAG_UPDATE", 6) M.fire("BAG_UPDATE_DELAYED")
check(updates == 1 and IB.buttons["6:5"].icon.shown, "deposit redraws one bank slot")
-- main-bank lock reported as bag -2
M.contents["6:5"][3] = true
M.fire("ITEM_LOCK_CHANGED", -2, 5)
M.runTimers()
check(IB.buttons["6:5"].icon.desaturated == true, "main-bank lock shown")
IB.Update = orig

-- Probe record of the Blizzard bank state (taken a frame after opening)
M.runTimers()
local bc = ns.session.bankCheck
check(bc and bc.activeBankType == 0 and bc.blizzardShown == true, "bank check logged: " ..
  tostring(bc and bc.activeBankType))

-- Closing with our x: ends the interaction, then the server closes the rest
local before = M.bankCloses
bw.closeButton.scripts.OnClick(bw.closeButton)
check(not bw:IsShown() and M.bankCloses == before + 1, "x ends the bank interaction")
M.closeBank()
check(not w:IsShown() and not IsBagOpen(0), "bags close with the bank")
check(not ns.bank.available, "bank marked closed")

-- Walking away: server closes, we don't call CloseBankFrame ourselves
M.openBank()
check(bw:IsShown() and w:IsShown(), "reopened")
before = M.bankCloses
M.fire("BANKFRAME_CLOSED")
check(not bw:IsShown() and M.bankCloses == before, "server close hides the window without closing again")
BankFrame:Hide()
M.atBank = false
check(not w:IsShown(), "bags closed by Blizzard's OnHide")

-- Bags opened by the player before visiting the bank stay open afterwards
ToggleAllBags()
M.openBank()
M.closeBank()
check(w:IsShown() and not bw:IsShown(), "bank closes, bags stay open")
w:Hide()

-- Interaction event alone (type 67, as in game) opens and closes it too
M.atBank = true
M.fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 67)
check(bw:IsShown() and ns.bank.available, "CharacterBanker interaction opens the bank window")
M.fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 67)
M.atBank = false
check(not bw:IsShown() and not ns.bank.available, "and closes it")
M.fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 5)
check(not bw:IsShown(), "a merchant doesn't open the bank")
w:Hide()

-- Bank window settings follow the profile
ns.db.profile.bankLayout.columns = 10
ns.bankWindow:ApplySettings()
M.openBank()
check(IB.buttons["6:11"].points[1][5] == -41, "bank uses its own column setting")
M.closeBank()

M.fire("PLAYER_LOGOUT")
check(M.findUnsaveable(NyteBagsProbeDB) == nil, "probe DB saveable: " .. tostring((M.findUnsaveable(NyteBagsProbeDB))))
check(#M.errors == 0, "no errors reached the error handler: " .. table.concat(M.errors, "; "))
check(#ns.session.errors == 0, "session caught no errors: " .. table.concat(ns.session.errors, "; "))

out(string.format("m4_spec: %d checks, %d failed\n", checks, failures))
return failures
