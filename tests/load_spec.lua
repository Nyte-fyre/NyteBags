-- load_spec.lua: loads NyteCore (embedded) and NyteBags against the mock
-- client: login, bag model, diff updates, item loading, bank open/close,
-- /nytebags dump and the session log. Run with: python tests/run.py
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
local function printedContains(s)
  for _, line in ipairs(M.printed) do if line:find(s, 1, true) then return true end end
  return false
end
local function contains(list, key) for _, v in ipairs(list) do if v == key then return true end end return false end

-- Load: nothing runs before login
local ns = M.loadToc(ROOT, "NyteBags")
check(ns.API and ns.Inventory and ns.bags and ns.bank, "modules exist after load")
check(_G.NyteCore == nil, "NyteCore doesn't exist before login")
check(SlashCmdList.NYTEBAGS == nil, "no slash command before login")
M.fire("BAG_UPDATE", 0) -- ignored before login
check(ns.bags.scans == 0, "events do nothing before NyteCore")

-- Bag IDs from Enum.BagIndex
local API = ns.API
check(table.concat(API.PlayerBags(), ",") == "0,1,2,3,4,5", "player bags 0-4 plus reagent bag")
check(table.concat(API.BankBags(), ",") == "6,7,8", "character bank tabs")
check(table.concat(API.AccountBankBags(), ",") == "12,13", "account tabs listed separately")
check(API.KEYRING == -1 and API.LEGACY_BANK == nil, "keyring from the enum, no legacy bank")

M.fire("ADDON_LOADED", "NyteBags")
M.fire("PLAYER_LOGIN")
check(ns.NC == _G.NyteCore, "NyteBags got NyteCore")
check(ns.db and ns.db.addon == "NyteBags", "db created")
check(type(SlashCmdList.NYTEBAGS) == "function", "/nytebags registered")

local info = API.info
check(info and #info.errors == 0, "detection ran without errors: " .. table.concat(info and info.errors or {}, "; "))
check(API.has.containerTable and not API.has.containerLegacy, "C_Container detected, no legacy globals")
check(API.has.reagentBag and API.has.keyring and API.has.bankTabs and API.has.accountBank, "bag features detected")
check(API.has.sortBags and API.has.itemButtonTemplate == "ItemButton", "sort and template detected")
check(info.events.BAG_UPDATE_DELAYED == true and info.events.PLAYERREAGENTBANKSLOTS_CHANGED == false, "events checked")
check(info.constants["Enum.BagIndex"].ReagentBag == 5, "bag enum saved")
check(ns.Mirror.installed and M.hooks.ToggleAllBags and M.hooks.OpenAllBags and M.hooks.CloseBag, "Blizzard bag functions post-hooked")
for _, name in ipairs({ "ToggleAllBags", "OpenAllBags", "CloseAllBags", "ToggleBackpack", "OpenBackpack",
  "CloseBackpack", "ToggleBag", "OpenBag", "CloseBag", "IsBagOpen" }) do
  check(M.untouched(name), name .. " never replaced (a replaced one taints the bank and blocks item use)")
end
check(ContainerFrame1.parent == ns.Mirror.hiddenParent and ContainerFrameCombinedBags.parent == ns.Mirror.hiddenParent
  and not ns.Mirror.hiddenParent.shown, "Blizzard's bag frames parented to a hidden frame")
for _, c in ipairs(M.created) do
  check(c.template == nil or (c.template == "ContainerFrameItemButtonTemplate" and not c.combat),
    "login makes only item buttons, out of combat (" .. tostring(c.template) .. ")")
end

-- Model after login
local bags = ns.bags
check(#bags.order == 16 + 10 + 10 + 0 + 10 + 12, "every slot in display order (empty bag 3 has none)")
check(bags.order[1] == "0:1" and bags.order[17] == "1:1" and bags.order[#bags.order] == "5:12", "order is bag then slot")
local used, total = bags:Counts()
check(used == 7 and total == 58, "counts: " .. used .. "/" .. total)
check(bags.slots["0:2"].count == 20 and bags.slots["0:2"].link:find("Linen", 1, true), "slot record read")
check(bags.slots["-1:1"] == nil, "keyring isn't in the bag model")
check(M.requested and M.requested[5179], "uncached item requested")
local session = ns.session
check(session.dumps[1].label == "login" and #session.dumps[1].items == 7, "login dump logged")
check(contains(session.dumps[1].items, "2:4 id=5179 (loading) q2"), "uncached item logged as loading: "
  .. tostring(session.dumps[1].items[5]))
check(session.dumps[2].kind == "keyring" and #session.dumps[2].items == 1, "keyring dumped")
check(session.bankSlotsAtLogin == "6=0 7=0 8=0 12=0 13=0", "bank sizes away from the bank logged")

-- Diff updates: only the changed slot is reported
local seen = {}
bags:OnChange(function(_, keys, layout) seen[#seen + 1] = { keys = keys, layout = layout } end)
M.setSlot(0, 2, { 2589, 19 })
M.fire("BAG_UPDATE", 0)
check(#seen == 0, "BAG_UPDATE alone doesn't rescan")
M.fire("BAG_UPDATE_DELAYED")
check(#seen == 1 and #seen[1].keys == 1 and seen[1].keys[1] == "0:2" and not seen[1].layout, "one changed slot reported")
check(bags.slots["0:2"].count == 19, "count updated")
local before = M.calls.info
M.fire("BAG_UPDATE_DELAYED")
check(M.calls.info == before, "no dirty bags: no reads")

-- Moving a stack between bags
M.setSlot(0, 2, nil)
M.setSlot(4, 3, { 2589, 19 })
M.fire("BAG_UPDATE", 0) M.fire("BAG_UPDATE", 4) M.fire("BAG_UPDATE_DELAYED")
check(#seen == 2 and #seen[2].keys == 2, "move reports two slots")

-- Lock change flushes on the next frame without BAG_UPDATE_DELAYED
M.contents["0:1"][3] = true
M.fire("ITEM_LOCK_CHANGED", 0, 1)
M.runTimers()
check(bags.slots["0:1"].locked == true and #seen == 3, "lock change applied")

-- New bag equipped: layout change
M.sizes[3] = 8
M.fire("BAG_UPDATE", 3) M.fire("BAG_UPDATE_DELAYED")
check(#seen == 4 and seen[4].layout == true and #bags.order == 66, "bag 3 equipped: rescanned with new layout")

-- Item data arrives
M.uncached[5179] = nil
M.fire("GET_ITEM_INFO_RECEIVED", 5179, true)
check(seen[5] and seen[5].keys[1] == "2:4" and #seen[5].keys == 1, "loaded item refreshes its slot")

-- Bank
check(ns.bank.available == false and #ns.bank.order == 0, "bank closed at start")
M.atBank = true
M.fire("BANKFRAME_OPENED")
M.fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 8)
check(ns.bank.available and #ns.bank.order == 196, "bank scanned on open")
local bu = ns.bank:Counts()
check(bu == 2, "bank items: " .. bu)
check(session.dumps[#session.dumps].label == "bank opened (BANKFRAME_OPENED)", "bank dump logged once")
M.setSlot(6, 2, { 2318, 5 })
M.fire("BAG_UPDATE", 6) M.fire("BAG_UPDATE_DELAYED")
check(ns.bank.slots["6:2"] and ns.bank.slots["6:2"].count == 5, "bank tab update diffed")
check(bags.slots["6:2"] == nil, "bank update doesn't touch the bag model")
-- Forever reports main-bank locks as bag -2 (seen in game 2026-11-30)
M.contents["6:1"][3] = true
M.fire("ITEM_LOCK_CHANGED", -2, 1)
M.runTimers()
check(ns.bank.slots["6:1"].locked == true, "main-bank lock reported as bag -2 reaches the bank model")
M.contents["0:1"][3] = false
M.fire("ITEM_LOCK_CHANGED", -1, 1) -- keyring: ignored, no error
M.runTimers()
-- equipped gear (one argument, seen in game during a sort): no rescan at all
local readsBefore = M.calls.info
M.fire("ITEM_LOCK_CHANGED", 1)
M.fire("ITEM_LOCK_CHANGED", 7)
M.runTimers()
check(M.calls.info == readsBefore and not ns.bags:HasDirty() and not ns.bank:HasDirty(),
  "equipment-slot locks don't rescan bags or bank")
M.fire("BANKFRAME_CLOSED")
M.atBank = false
check(ns.bank.available == false and ns.bank.slots["6:1"], "bank closed, last contents kept")

-- /nytebags dump
M.printed = {}
SlashCmdList.NYTEBAGS("dump")
check(printedContains("[Thunderfury]") and printedContains("ilvl 80"), "dump prints links and item level")
check(printedContains("quest 123 active"), "dump marks quest items")
check(printedContains("junk"), "dump marks junk")
check(printedContains("bags: 7/66 slots used"), "dump prints bag totals")
check(printedContains("keyring (-1)"), "dump prints keyring")
check(printedContains("bank (last seen): 3/196"), "dump prints the last-seen bank")
M.printed = {}
SlashCmdList.NYTEBAGS("dump bank")
check(not printedContains("[Thunderfury]") and printedContains("bank (last seen)"), "dump bank only")
M.printed = {}
SlashCmdList.NYTEBAGS("api")
check(printedContains("bags 0,1,2,3,4,5") and printedContains("events not on this client"), "api report")
M.printed = {}
SlashCmdList.NYTEBAGS("log")
check(printedContains("Blizzard bag calls"), "log command")
ToggleAllBags()
local logged = false
for _, l in ipairs(session.hookLog) do if l:find("ToggleAllBags", 1, true) then logged = true end end
check(session.hooks.ToggleAllBags == 1 and logged, "bag call logged")
SlashCmdList.NYTEBAGS("bogus")
check(printedContains("/nytebags dump"), "help on unknown command")

-- Combat: updates still work (nothing secure involved)
M.fire("PLAYER_REGEN_DISABLED")
M.setSlot(0, 3, { 2318, 1 })
M.fire("BAG_UPDATE", 0) M.fire("BAG_UPDATE_DELAYED")
check(bags.slots["0:3"] ~= nil, "updates in combat")
M.fire("PLAYER_REGEN_ENABLED")
check(session.events.BAG_UPDATE.combat == 1, "combat events counted")

-- Saved variables hold only plain data
M.fire("PLAYER_LOGOUT")
check(M.findUnsaveable(NyteBagsProbeDB) == nil, "probe DB is saveable: " .. tostring((M.findUnsaveable(NyteBagsProbeDB))))
check(M.findUnsaveable(NyteBagsDB or {}) == nil, "settings DB is saveable")
check(#M.errors == 0, "no errors reached the error handler: " .. table.concat(M.errors, "; "))
check(#session.errors == 0, "session caught no errors: " .. table.concat(session.errors, "; "))

SlashCmdList.NYTEBAGS("reset")
check(#NyteBagsProbeDB.sessions == 1 and #ns.session.dumps == 0, "reset clears the log")

out(string.format("load_spec: %d checks, %d failed\n", checks, failures))
return failures
