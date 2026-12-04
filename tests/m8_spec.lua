-- m8_spec.lua: dragging the windows, and depositing reagents at the bank.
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

-- the client's deposit call (present on Forever)
local deposits, failDeposit = {}, false
C_Bank.AutoDepositItemsIntoBank = function(bankType)
  if failDeposit then error("blocked") end
  deposits[#deposits + 1] = bankType
end
C_Bank.DoesBankTypeSupportAutoDeposit = function() return true end
Enum.BankType = { Character = 0, Guild = 1, Account = 2 }
-- equipping / removing bags (the default bag bar's calls)
local picked, put, cursorItem = {}, {}, false
_G.PickupBagFromSlot = function(inv) picked[#picked + 1] = inv end
_G.PutItemInBag = function(inv) put[#put + 1] = inv end
_G.CursorHasItem = function() return cursorItem end

local ns = M.loadToc(ROOT, "NyteBags")
M.fire("ADDON_LOADED", "NyteBags")
M.fire("PLAYER_LOGIN")
local w, bw, NC = ns.window, ns.bankWindow, ns.NC
local p = function() return ns.db.profile end

---------------------------------------------------------------------------
-- Dragging
---------------------------------------------------------------------------
ToggleAllBags()
local f = w.frame
check(f.scripts.OnDragStart and f.scripts.OnDragStop, "bag window has drag scripts")
check(bw.frame.scripts.OnDragStart and bw.frame.scripts.OnDragStop, "bank window has drag scripts")
check(p().lockWindows == false, "windows unlocked by default")

local moved, stopped = 0, 0
f.StartMoving = function() moved = moved + 1 end
f.StopMovingOrSizing = function() stopped = stopped + 1 end
f.cx, f.cy = 400, 300 -- where the drag left it
f.scripts.OnDragStart(f)
check(moved == 1 and w.dragging, "drag starts moving")
f.scripts.OnDragStop(f)
check(stopped == 1 and not w.dragging, "drop stops moving")
local pt = f.points[#f.points]
local saved = p().nyteMovers and p().nyteMovers["bags:main"]
if w.anchoredMover then
  -- NyteCore build 8+: saved by the TOPLEFT through SaveMoverFromFrame
  local tlx, tly = math.floor(400 - f.w / 2 - 960 + 0.5), math.floor(300 + f.h / 2 - 540 + 0.5)
  check(saved and saved.point == "TOPLEFT" and saved.x == tlx and saved.y == tly,
    "drop saved by the TOPLEFT through NyteCore")
  check(pt[1] == "TOPLEFT", "placed by its TOPLEFT")
end
-- older NyteCore: saved by the center
w.anchoredMover, f.points = false, {}
f.scripts.OnDragStart(f)
f.scripts.OnDragStop(f)
pt = f.points[#f.points]
check(pt[1] == "CENTER" and pt[4] == 400 - 960 and pt[5] == 300 - 540, "old NyteCore: re-anchored CENTER where it was dropped")
saved = p().nyteMovers["bags:main"]
check(saved and saved.x == -560 and saved.y == -240, "old NyteCore: drop saved in the mover's spot")
w.anchoredMover = (NC.BUILD or 0) >= 8
moved, stopped = 1, 1

-- a stray stop without a start does nothing
local before = #f.points
f.scripts.OnDragStop(f)
check(stopped == 1 and #f.points == before, "stop without start ignored")

-- Lock windows
p().lockWindows = true
f.scripts.OnDragStart(f)
check(moved == 1 and not w.dragging, "locked: no dragging")
p().lockWindows = false

-- bank window saves under its own id
local bf = bw.frame
bf.StartMoving = function() end
bf.StopMovingOrSizing = function() end
bf.cx, bf.cy = 300, 700
bf.scripts.OnDragStart(bf)
bf.scripts.OnDragStop(bf)
saved = p().nyteMovers["bags:bank"]
check(saved and (saved.x == -660 or saved.point == "TOPLEFT"), "bank window saved as bags:bank")
check(p().nyteMovers["bags:main"].x == -560, "bag window's spot untouched")

-- the settings page has the lock option
SlashCmdList.NYTEBAGS("config")
local function find(label)
  for _, fr in ipairs(M.frames) do
    local t = (fr.text and fr.text.text) or (fr.label and fr.label.text)
    if t == label then return fr end
  end
end
local lock = find("Lock windows (no dragging)")
check(lock ~= nil, "Lock windows check on the Bags tab")
if lock then
  lock.scripts.OnClick(lock)
  check(p().lockWindows == true, "check locks")
  lock.scripts.OnClick(lock)
  check(p().lockWindows == false, "and unlocks")
end

---------------------------------------------------------------------------
-- Deposit reagents
---------------------------------------------------------------------------
local dep = bw.depositButton
check(dep and dep.shown, "Reagents button shown when the client supports it")
local function anchoredTo(frame, target)
  for _, a in ipairs(frame.points or {}) do if a[2] == target then return a end end
end
check(anchoredTo(dep, bw.defaultButton) and anchoredTo(bw.searchHolder, dep), "title bar: ... Default, Reagents, search")

-- away from the bank the button does nothing
dep.scripts.OnClick(dep)
check(#deposits == 0, "no deposit with the bank closed")

M.openBank()
M.runTimers()
check(#deposits == 0, "auto-deposit off by default")
dep.scripts.OnClick(dep)
check(#deposits == 1 and deposits[1] == 0, "button deposits into the character bank")
local log = ns.session.deposits
check(log and log[1].how == "button" and log[1].ok == true, "deposit logged")
M.runTimers()
check(type(log[1].usedAfter) == "number", "slots used after the deposit logged")
M.closeBank()

-- auto-deposit when the bank opens
local autoCheck = find("Deposit reagents when the bank opens")
check(autoCheck ~= nil, "auto-deposit check on the Bags tab")
if autoCheck then autoCheck.scripts.OnClick(autoCheck) end
check(p().autoDepositReagents == true, "auto-deposit on")
M.openBank()
M.runTimers()
check(#deposits == 2 and ns.session.deposits[2].how == "auto", "deposited once when the bank opened")
M.closeBank()

-- the bank closing before the delay: no deposit
M.openBank()
M.closeBank()
M.runTimers()
check(#deposits == 2, "closed before the delay: nothing deposited")

-- a failing call is reported, not thrown
failDeposit = true
M.openBank()
M.runTimers()
local last = ns.session.deposits[#ns.session.deposits]
check(#deposits == 2 and last.ok == false and last.err:find("blocked", 1, true), "a failing call is logged, not thrown")
M.closeBank()

---------------------------------------------------------------------------
-- Bag strip: drag a bag off, drop or click a bag onto a slot
---------------------------------------------------------------------------
w:Hide()
ToggleAllBags()
local byBag = {}
for _, b in ipairs(w.stripButtons) do if b.shown then byBag[b.isKeyring and "key" or b.nyteBag] = b end end
byBag[2].scripts.OnDragStart(byBag[2])
check(picked[1] == 32, "dragging bag 2 picks it up (inventory slot 32)")
byBag[0].scripts.OnDragStart(byBag[0])
byBag.key.scripts.OnDragStart(byBag.key)
check(#picked == 1, "the backpack and keyring can't be picked up")
byBag[3].scripts.OnReceiveDrag(byBag[3])
check(put[1] == 33, "dropping a bag on the empty slot equips it")
cursorItem = true
byBag[1].scripts.OnClick(byBag[1])
check(put[2] == 31 and w.filterBag == nil, "clicking a slot with a bag on the cursor puts it in (no filter)")
cursorItem = false
byBag[1].scripts.OnClick(byBag[1])
check(w.filterBag == 1 and #put == 2, "a normal click still filters")
byBag[1].scripts.OnClick(byBag[1])

---------------------------------------------------------------------------
-- Auto-open (bank, mailbox, vendor) never closes bags that are already open
---------------------------------------------------------------------------
M.closeBank()
CloseAllBags() w:Hide()
local hides = 0
w.frame:HookScript("OnHide", function() hides = hides + 1 end)
ToggleBackpack()               -- B: both open
w:Hide()                       -- x: only the Nyte window closes
ToggleBackpack()               -- B: Nyte opens, Blizzard's hidden bags close
M.runTimers()
check(w:IsShown() and not ns.Mirror.BlizzardOpen(), "out of step: Nyte open, Blizzard's bags closed")
hides = 0
M.openBank()
M.runTimers()
check(w:IsShown() and hides == 0, "opening the bank leaves open bags open")
M.closeBank()
M.runTimers()
w:Hide() CloseAllBags()
ToggleBackpack() w:Hide() ToggleBackpack()
M.runTimers()
check(w:IsShown() and not ns.Mirror.BlizzardOpen(), "out of step again")
ToggleBackpack()
M.runTimers()
check(not w:IsShown(), "B still closes them")
CloseAllBags() ToggleAllBags() w:Hide() ToggleAllBags()
M.runTimers()
ToggleAllBags()
M.runTimers()
check(not w:IsShown(), "so does ToggleAllBags")
CloseAllBags()
M.openBank() M.runTimers()
check(w:IsShown(), "bank opens closed bags")
M.closeBank() M.runTimers()
check(not w:IsShown(), "and closes them again")

-- bankType trace (who wrote BankPanel.bankType, secure or not)
local tr = ns.session.bankTypeTrace
local sawWrite = false
for _, e in ipairs(tr or {}) do if e:find("SetBankType:", 1, true) then sawWrite = true end end
check(sawWrite, "bank opens log BankPanel.bankType writes: " .. table.concat(tr or {}, " / "))

-- The game blocking an action and blaming Nyte Bags is logged
M.fire("ADDON_ACTION_BLOCKED", "SomeOtherAddon", "CastSpell()")
check(ns.session.blocked == nil, "other addons' blocks ignored")
M.fire("ADDON_ACTION_BLOCKED", "NyteBags", "UseContainerItem()")
local bl = ns.session.blocked and ns.session.blocked[1]
check(bl and bl.func == "UseContainerItem()" and bl.bankType and bl.globals.OpenAllBags, "block logged with what was secure")

M.fire("PLAYER_LOGOUT")
check(M.findUnsaveable(NyteBagsDB) == nil, "settings DB saveable: " .. tostring((M.findUnsaveable(NyteBagsDB))))
check(M.findUnsaveable(NyteBagsProbeDB) == nil, "probe DB saveable: " .. tostring((M.findUnsaveable(NyteBagsProbeDB))))
check(#M.errors == 0, "no errors reached the error handler: " .. table.concat(M.errors, "; "))
check(#ns.session.errors == 0, "session caught no errors: " .. table.concat(ns.session.errors, "; "))

out(string.format("m8_spec: %d checks, %d failed\n", checks, failures))
return failures
