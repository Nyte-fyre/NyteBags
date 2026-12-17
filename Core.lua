-- Core.lua: start-up, events, the session log and the /nytebags command.
-- NyteCore is embedded (Libs\NyteCore) and only exists after PLAYER_LOGIN,
-- so the event frame below does nothing until NyteCoreReady has run.
--
-- Session log (NyteBagsProbeDB, read on disk with tests/read_probe.py):
--   * the API.Detect report (functions, frames, templates, events, bag IDs)
--   * every bag/bank event: count in and out of combat, first argument kinds
--   * every call of Blizzard's bag open/close functions (what B, the bag bar,
--     vendors, the mailbox and the bank actually call; Milestone 2 hooks them)
--   * a dump of the bags at login and on /nytebags dump, and of the bank
--     each time it opens
--   * scan timings and errors
-- Only plain values are stored, never a secret.
local addonName, NB = ...
local API, Inv = NB.API, NB.Inventory

NB.NAME = "Nyte Bags"
NB.MIN_NYTECORE_API = 1
do
  local getMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or _G.GetAddOnMetadata
  local ok, v = pcall(getMeta or function() end, addonName, "Version")
  NB.VERSION = (ok and type(v) == "string" and v) or "dev"
end

-- Profile settings (the settings tab arrives in Milestone 7; NyteCore's
-- Profiles tab already switches, copies and exports them).
local DEFAULTS = {
  columns = 12,
  itemSize = 37,
  spacing = 4,
  scale = 1,
  alpha = 1,
  bankLayout = {},          -- the bank's own columns, itemSize, spacing, scale, alpha
  qualityBorders = true,
  showBagStrip = true,
  categoryMode = false,     -- false: one grid; true: category sections
  collapseEmpty = true,     -- categories: one empty slot per bag kind, with the count
  categoryOverrides = {},   -- [itemID] = category name (Alt + right-click)
  customCategories = {},    -- the player's own category names
  showItemLevel = true,     -- item level on weapons and armor
  showQuest = true,         -- quest items: gold border, "!" if it starts a quest
  markJunk = true,          -- grey items: coin icon, dimmer
  showNew = true,           -- newly looted items tinted until hovered
  showUnusable = true,      -- gear outline: red = can't wear, yellow = level too low
  markLeftovers = true,     -- quest items whose quest is finished: "x", or "?" when not sure
  showCounts = true,        -- item tooltips: how many each character has
  autoSellJunk = false,     -- sell grey items when a vendor opens
  autoDepositReagents = false, -- deposit reagents when the bank opens
  lockWindows = false,      -- true: windows can't be dragged (the Move windows mode still works)
}

-- One grid <-> category sections, for both windows.
function NB.SetCategoryMode(on)
  if not NB.db then return end
  NB.db.profile.categoryMode = on and true or false
  if NB.Categories then NB.Categories.HideMenu() end
  for _, w in ipairs({ NB.window, NB.bankWindow }) do
    if w then w:ApplySettings() end
  end
end
NB.DEFAULTS = DEFAULTS

local GREEN, RED, GRAY, GOLD = "|cff9be070", "|cffff6060", "|cff888888", "|cffffd060"

-- The name in the theme's accent color; NyteCore applies the theme inside
-- NewDB, so lines printed before that use the default purple.
local function chat(msg)
  local nc = NB.db and NB.NC
  local name = nc and nc.Color and nc:Color("accent", "Nyte Bags") or "|cff8a7dffNyte Bags|r"
  print(name .. ": " .. msg)
end
NB.Print = chat

---------------------------------------------------------------------------
-- Session log
---------------------------------------------------------------------------
local MAX_SESSIONS, MAX_ERRORS, MAX_DUMPS, MAX_HOOK_LOG = 6, 50, 12, 120
local session

local function now() return (GetTime and GetTime()) or 0 end
local function inCombat() return InCombatLockdown and InCombatLockdown() and true or false end

function NB.ReportError(where, err)
  local msg = tostring(where) .. ": " .. string.sub(tostring(err), 1, 200)
  if session and #session.errors < MAX_ERRORS then session.errors[#session.errors + 1] = msg end
  if NB.NC and NB.NC.Error then pcall(NB.NC.Error, NB.NC, "NyteBags " .. tostring(where), err) end
end

local function kind(v)
  if v == nil then return "nil" end
  if API.IsSecret(v) then return "secret" end
  return type(v)
end

local function startSession()
  NyteBagsProbeDB = type(NyteBagsProbeDB) == "table" and NyteBagsProbeDB or {}
  local db = NyteBagsProbeDB
  db.sessions = type(db.sessions) == "table" and db.sessions or {}
  session = {
    started = (date and date("%Y-%m-%d %H:%M")) or "?",
    version = NB.VERSION,
    t0 = now(),
    events = {},
    hooks = {},
    hookLog = {},
    dumps = {},
    scans = {},
    errors = {},
  }
  table.insert(db.sessions, session)
  while #db.sessions > MAX_SESSIONS do table.remove(db.sessions, 1) end
  NB.session = session
end

local recentEvents = {} -- the last 15, for the blocked-action log
local function logEvent(event, ...)
  if not session then return end
  recentEvents[#recentEvents + 1] = string.format("t=%.1f %s", now() - session.t0, event)
  if #recentEvents > 15 then table.remove(recentEvents, 1) end
  local e = session.events[event]
  if not e then
    e = { ooc = 0, combat = 0, args = {} }
    session.events[event] = e
  end
  if inCombat() then e.combat = e.combat + 1 else e.ooc = e.ooc + 1 end
  if #e.args < 6 then
    local a1, a2 = ...
    local sig = kind(a1) .. "," .. kind(a2)
    if type(a1) == "number" or type(a1) == "string" then sig = sig .. " (" .. tostring(a1) .. ")" end
    local known = false
    for _, s in ipairs(e.args) do if s == sig then known = true break end end
    if not known then e.args[#e.args + 1] = sig end
  end
end

-- Logs a timing sample per model (count, max, total ms).
local function logScan(label, ms, changed)
  if not session then return end
  local s = session.scans[label]
  if not s then
    s = { n = 0, maxMs = 0, totalMs = 0, maxChanged = 0 }
    session.scans[label] = s
  end
  s.n = s.n + 1
  s.totalMs = s.totalMs + ms
  if ms > s.maxMs then s.maxMs = ms end
  if changed > s.maxChanged then s.maxChanged = changed end
end

---------------------------------------------------------------------------
-- Models
---------------------------------------------------------------------------
-- The keyring joins the bag window while it's open (keyring button on the
-- bag bar; Milestone 3 adds a toggle on the window's bag strip).
NB.keyringOpen = false
NB.bags = Inv.New("bags", function()
  local list = API.PlayerBags()
  if NB.keyringOpen and API.KEYRING then list[#list + 1] = API.KEYRING end
  return list
end)
NB.bank = Inv.New("bank", API.BankBags)
NB.bank.available = false

local function timed(label, f)
  local t = debugprofilestop and debugprofilestop() or 0
  local changed = f()
  local ms = (debugprofilestop and debugprofilestop() or 0) - t
  logScan(label, ms, changed and #changed or 0)
  return changed
end

local function scanBags()
  local changed = timed("bags:full", function() return (NB.bags:ScanAll()) end)
  if NB.window then NB.window:Prepare(true) end
  return changed
end

-- The main bank tab has slots only while the bank can be read. Without this
-- check a late update after it closes would wipe the remembered contents.
local function bankReadable()
  return API.BANK_MAIN == nil or API.NumSlots(API.BANK_MAIN) > 0
end

local function scanBank()
  if not bankReadable() then return {} end
  return timed("bank:full", function() return (NB.bank:ScanAll()) end)
end

local function flushAll()
  if NB.bags:HasDirty() then timed("bags:diff", function() return (NB.bags:Flush()) end) end
  if NB.bank.available and NB.bank:HasDirty() and bankReadable() then timed("bank:diff", function() return (NB.bank:Flush()) end) end
end

-- ITEM_LOCK_CHANGED and a few others arrive without BAG_UPDATE_DELAYED, so
-- they flush on the next frame instead (several in one frame flush once).
local flushQueued = false
local function queueFlush()
  if flushQueued then return end
  flushQueued = true
  C_Timer.After(0, function()
    flushQueued = false
    flushAll()
  end)
end

-- Forever reports locks on the main bank as bag -2 (Enum.BagIndex
-- "Characterbanktab"), not as its tab ID, so a bag neither model owns
-- rescans the whole bank while it's open (about 2 ms). The keyring (-1)
-- isn't in either window yet.
local function markDirty(bag)
  if type(bag) ~= "number" then return end
  if NB.bags:Owns(bag) then
    NB.bags:MarkDirty(bag)
  elseif NB.bank:Owns(bag) then
    NB.bank:MarkDirty(bag)
  elseif NB.bank.available and not API.IsKeyring(bag) then
    NB.bank:MarkAllDirty()
  end
end

---------------------------------------------------------------------------
-- Dumps (chat and session log)
---------------------------------------------------------------------------
local function bagLabel(bag)
  if API.IsKeyring(bag) then return "keyring" end
  if API.IsReagentBag(bag) then return "reagent bag" end
  if bag == API.BACKPACK then return "backpack" end
  return API.BagName(bag) or ("bag " .. bag)
end

-- One line per item: plain text for the log, link text for chat.
local function describe(rec, forChat)
  local d = Inv.Details(rec)
  local parts = { rec.bag .. ":" .. rec.slot }
  if forChat then
    parts[#parts + 1] = rec.link or ("item:" .. tostring(rec.itemID))
  else
    parts[#parts + 1] = "id=" .. tostring(rec.itemID)
    parts[#parts + 1] = d and d.name or "(loading)"
  end
  if (rec.count or 1) > 1 then parts[#parts + 1] = "x" .. rec.count end
  parts[#parts + 1] = "q" .. tostring(rec.quality)
  local ilvl, src = API.ItemLevel(rec.bag, rec.slot, rec.link)
  if d and (d.classID == 2 or d.classID == 4) and ilvl then
    parts[#parts + 1] = "ilvl " .. ilvl .. (forChat and "" or ("(" .. src .. ")"))
  end
  if d and not forChat then
    parts[#parts + 1] = "c" .. tostring(d.classID) .. "." .. tostring(d.subclassID)
    if d.sellPrice and d.sellPrice > 0 then parts[#parts + 1] = "sell " .. d.sellPrice end
  end
  local q = API.QuestInfo(rec.bag, rec.slot)
  if q and (q.isQuestItem or q.questID) then
    parts[#parts + 1] = "quest" .. (q.questID and (" " .. q.questID) or "") .. (q.isActive and " active" or "")
  end
  if rec.quality == 0 and not rec.noValue then parts[#parts + 1] = "junk" end
  if rec.locked then parts[#parts + 1] = "locked" end
  if rec.bound then parts[#parts + 1] = "bound" end
  if API.IsNewItem(rec.bag, rec.slot) then parts[#parts + 1] = "new" end
  if rec.secrets > 0 then parts[#parts + 1] = "secrets=" .. rec.secrets end
  return table.concat(parts, " ")
end

-- Writes a model into the session log (and to chat when toChat).
local function dumpModel(m, label, toChat)
  local entry = { label = label, kind = m.kind, t = math.floor(now() - (session and session.t0 or 0)),
    combat = inCombat(), available = m.available, bags = {}, items = {} }
  local pending = 0
  for _, bag in ipairs(m.bagList) do
    local used, total = m:Counts(bag)
    local free = API.NumFreeSlots(bag)
    entry.bags[#entry.bags + 1] = string.format("%d %s: %d slots, %d used, free api %s", bag, bagLabel(bag),
      total, used, tostring(free))
    if toChat and total > 0 then
      print(string.format("  %s%d %s|r: %d/%d used", GOLD, bag, bagLabel(bag), used, total))
    end
    for slot = 1, m.sizes[bag] or 0 do
      local rec = m.slots[Inv.Key(bag, slot)]
      if rec then
        entry.items[#entry.items + 1] = describe(rec, false)
        if not Inv.Details(rec) then pending = pending + 1 end
        if toChat then print("    " .. describe(rec, true)) end
      end
    end
  end
  entry.pending = pending
  local used, total = m:Counts()
  entry.used, entry.total = used, total
  if session then
    session.dumps[#session.dumps + 1] = entry
    while #session.dumps > MAX_DUMPS do table.remove(session.dumps, 1) end
  end
  return entry
end

-- The keyring isn't in either window's bag list; dumped on its own.
local function dumpKeyring(toChat)
  if not API.KEYRING then return end
  local n = API.NumSlots(API.KEYRING)
  local items = {}
  for slot = 1, n do
    local rec = API.ReadSlot(API.KEYRING, slot)
    if rec then
      items[#items + 1] = describe(rec, false)
      if toChat then print("    " .. describe(rec, true)) end
    end
  end
  if toChat then print(string.format("  %skeyring (%d)|r: %d slots, %d items", GOLD, API.KEYRING, n, #items)) end
  if session then
    session.dumps[#session.dumps + 1] = { label = "keyring", kind = "keyring", bag = API.KEYRING, total = n, items = items }
  end
end

function NB.Dump(which)
  which = which or "all"
  if which == "all" or which == "bags" then
    scanBags()
    local e = dumpModel(NB.bags, "dump", true)
    chat(string.format("bags: %d/%d slots used, %d items still loading%s.", e.used, e.total, e.pending,
      e.pending > 0 and " (dump again in a moment)" or ""))
  end
  if which == "all" or which == "keyring" then dumpKeyring(true) end
  if which == "all" or which == "bank" then
    if NB.bank.available then scanBank() end
    if #NB.bank.order == 0 then
      chat("bank: not seen yet this session. Open the bank, then /nytebags dump bank.")
    else
      local e = dumpModel(NB.bank, NB.bank.available and "dump" or "dump (bank closed: last seen)", true)
      chat(string.format("bank%s: %d/%d slots used.", NB.bank.available and "" or " (last seen)", e.used, e.total))
    end
  end
end

---------------------------------------------------------------------------
-- /nytebags api
---------------------------------------------------------------------------
local function yes(v) return v and (GREEN .. "yes|r") or (RED .. "no|r") end

function NB.PrintApi()
  local info = API.info
  if not info then chat("no report yet: it runs once you're out of combat.") return end
  local c, h = info.client or {}, API.has
  chat(string.format("v%s on build %s, interface %s, project %s", NB.VERSION, tostring(c.build),
    tostring(c.interface), tostring(c.projectId)))
  print(string.format("  bags %s | reagent bag %s | keyring %s (%s)", table.concat(info.bags.player, ","),
    tostring(info.bags.reagent), yes(h.keyring), tostring(info.bags.keyring)))
  print(string.format("  bank %s | account tabs %s | legacy bank %s", table.concat(info.bags.bank, ","),
    #info.bags.account > 0 and table.concat(info.bags.account, ",") or "none", tostring(info.bags.legacyBank)))
  print(string.format("  C_Container %s | legacy globals %s | sort bags %s | sort bank %s",
    yes(h.containerTable), yes(h.containerLegacy), yes(h.sortBags), yes(h.sortBank)))
  print(string.format("  slot ilvl %s | quest info %s | new items %s | currencies %s | sell-junk API %s",
    yes(h.currentItemLevel), yes(h.questInfo), yes(h.newItems), yes(h.backpackCurrency), yes(h.sellJunkApi)))
  print(string.format("  item button template %s | combined bags frame %s | bank events %s | interaction events %s | search event %s",
    tostring(h.itemButtonTemplate), yes(h.combinedBagsFrame), yes(h.bankFrameEvents), yes(h.interactionEvents),
    yes(h.searchEvent)))
  local missing = {}
  for _, ev in ipairs(API.EVENTS) do if not info.events[ev] then missing[#missing + 1] = ev end end
  if #missing > 0 then print("  events not on this client: " .. GRAY .. table.concat(missing, ", ") .. "|r") end
  if #info.errors > 0 then print("  " .. RED .. "detection errors: " .. table.concat(info.errors, "; ") .. "|r") end
end

---------------------------------------------------------------------------
-- Opening and closing. Blizzard's bag functions are NOT replaced: Blizzard
-- code calls them (BankFrame's OnShow calls OpenAllBags, then sets the
-- bank type that right-click deposits and item use read), so a replaced
-- function taints that and the game blocks using items at the bank (seen
-- in game in 0.8.2: a recipe right-clicked at the bank was blocked).
--
-- Instead Blizzard opens and closes its own bag frames as usual, out of
-- sight (they're parented to a hidden frame, a widget call only), and
-- hooksecurefunc post-hooks open and close the Nyte window to match. One
-- key press or event can call several of them (ToggleAllBags closes each
-- bag), so calls in the same frame (same GetTime) are read together:
--   a toggle flips the window from how it was before the first call
--   (unless it was only a step inside an open, see decideLater);
--   an open shows it if Blizzard's bags are open;
--   a close hides it if Blizzard's bags are now closed.
-- Nothing here ever calls Blizzard's bag functions.
---------------------------------------------------------------------------
local Mirror = { installed = false, frames = {} }
NB.Mirror = Mirror

local function logCall(name, a1)
  if not session then return end
  session.hooks[name] = (session.hooks[name] or 0) + 1
  if #session.hookLog < MAX_HOOK_LOG then
    session.hookLog[#session.hookLog + 1] = string.format("t=%d %s(%s)%s",
      math.floor(now() - session.t0), name, kind(a1) == "number" and tostring(a1) or kind(a1),
      inCombat() and " combat" or "")
  end
end

local function allowedToOpen()
  local check = _G.ContainerFrame_AllowedToOpenBags
  if type(check) == "function" then
    local ok, v = pcall(check)
    if ok and v == false then return false end
  end
  return true
end

local function isPlayerBag(id)
  if id == nil then return true end
  for _, bag in ipairs(API.PlayerBags()) do
    if bag == id then return true end
  end
  return false
end

local function shown() return NB.window ~= nil and NB.window:IsShown() end

local function setKeyring(on)
  if not API.KEYRING or NB.keyringOpen == on then return end
  NB.keyringOpen = on
  NB.bags:ScanAll()
  if NB.window then NB.window:UpdateStripStates() end
end
NB.SetKeyring = setKeyring

-- Are Blizzard's (hidden) bag frames open? Widget calls only: Blizzard's
-- IsBagOpen must NOT be called from here. It lazily builds a list of the
-- bag frames (an upvalue in ContainerFrame.lua) the first time it's needed
-- after the list was reset; built from our code, that list is tainted, and
-- every later secure bag open reads it -> BankFrame:OnShow writes
-- BankPanel.bankType tainted -> food, water and recipes are blocked after
-- a bank or mailbox visit (seen in game, 1.0.0 test).
local function blizzardOpen()
  local combined = _G.ContainerFrameCombinedBags
  if combined and combined:IsShown() then return true end
  for _, f in ipairs(Mirror.frames) do
    if f ~= combined and f:IsShown() then
      local id = f:GetID()
      if id ~= API.KEYRING and isPlayerBag(id) then return true end
    end
  end
  return false
end
Mirror.BlizzardOpen = blizzardOpen

local burst
local function begin()
  local t = GetTime and GetTime() or 0
  if not burst or burst.t ~= t then
    burst = { t = t, before = shown(), keyBefore = NB.keyringOpen and true or false }
  end
  return burst
end

local function apply(target)
  local w, blizz = NB.window, blizzardOpen()
  if target and not shown() and allowedToOpen() then
    w.quietSound = blizz -- Blizzard's bag frames played the sound
    w:Show()
    w.quietSound = nil
  elseif not target and shown() then
    w.quietSound = not blizz
    w:Hide()
    w.quietSound = nil
  end
end

-- The window was open and Blizzard's hidden bags just opened through a
-- toggle (they can be out of step: the x only closes the Nyte window).
-- Either the player pressed B to close, or the bank, mailbox or a vendor
-- opened the bags: OpenAllBags toggles the backpack inside. The outermost
-- call reports last, so decide once this frame's calls are all in.
local function decideLater(b)
  if b.waiting then return end
  b.waiting = true
  C_Timer.After(0, function() apply(b.last == "open") end)
end

local function resolve(b)
  local w = NB.window
  if not w then return end
  local target
  if b.keyToggle then
    -- keyring button: hide the keyring if it's showing, otherwise show it
    if b.before and b.keyBefore then
      setKeyring(false)
      target = true
    else
      setKeyring(true)
      target = true
    end
  elseif b.toggle then
    if b.before and blizzardOpen() then return decideLater(b) end
    target = not b.before
  elseif b.opened and blizzardOpen() then
    target = true
  elseif b.closed and not blizzardOpen() then
    target = false
  else
    return
  end
  apply(target)
end

-- what each Blizzard function means for the window
local KINDS = {
  ToggleAllBags = function(b) b.toggle = true end,
  ToggleBackpack = function(b) b.toggle = true end,
  OpenAllBags = function(b) b.opened = true end,
  OpenBackpack = function(b) b.opened = true end,
  CloseAllBags = function(b) b.closed = true end,
  CloseBackpack = function(b) b.closed = true end,
  ToggleBag = function(b, id)
    if API.IsKeyring(id) then b.keyToggle = true elseif isPlayerBag(id) then b.toggle = true end
  end,
  OpenBag = function(b, id)
    if API.IsKeyring(id) then
      setKeyring(true)
      b.opened = true
      b.keyOpened = true
    elseif isPlayerBag(id) then
      b.opened = true
    end
  end,
  CloseBag = function(b, id)
    if API.IsKeyring(id) then setKeyring(false) elseif isPlayerBag(id) then b.closed = true end
  end,
}
Mirror.NAMES = { "ToggleAllBags", "OpenAllBags", "CloseAllBags", "ToggleBackpack", "OpenBackpack",
  "CloseBackpack", "ToggleBag", "OpenBag", "CloseBag" }

local function onCall(name, a1)
  logCall(name, a1)
  -- diagnostics: bag opens while Blizzard's bank is showing (inside its OnShow)
  if (name == "OpenAllBags" or name == "OpenBackpack") and NB.Bank and _G.BankFrame and _G.BankFrame:IsShown() then
    NB.Bank.TraceBankType("after " .. name)
  end
  local b = begin()
  KINDS[name](b, a1)
  if name:find("^Open") then b.last = "open" elseif name:find("^Toggle") then b.last = "toggle" end
  -- an opened keyring shows the window even when the bags were closed
  if b.keyOpened and not b.toggle then
    if not shown() and allowedToOpen() and NB.window then NB.window:Show() end
    return
  end
  resolve(b)
end

-- Blizzard's bag frames: still opened and closed by Blizzard, never seen.
function Mirror.HideBlizzardFrames()
  local hidden = Mirror.hiddenParent
  if not hidden then
    hidden = CreateFrame("Frame", nil, UIParent)
    hidden:Hide()
    Mirror.hiddenParent = hidden
  end
  local list = {}
  if _G.ContainerFrameCombinedBags then list[#list + 1] = _G.ContainerFrameCombinedBags end
  local i = 1
  while _G["ContainerFrame" .. i] do
    list[#list + 1] = _G["ContainerFrame" .. i]
    i = i + 1
  end
  for _, f in ipairs(list) do
    if f.SetParent then pcall(f.SetParent, f, hidden) end
  end
  Mirror.frames = list
  return #list
end

function Mirror.Install()
  if Mirror.installed then return end
  Mirror.HideBlizzardFrames()
  for _, name in ipairs(Mirror.NAMES) do
    if type(_G[name]) == "function" then
      hooksecurefunc(name, function(a1) onCall(name, a1) end)
    end
  end
  Mirror.installed = true
end

-- First time the window shows: record whether the buttons' bag ID is
-- stored untainted (decides whether item use stays secure in combat).
local function checkButtons()
  if not session or session.buttonCheck then return end
  local b = NB.ItemButton.buttons[NB.bags.order[1] or ""]
  if not b then return end
  local secureFn = _G.issecurevariable
  local okSecure, isSecure = false, nil
  if secureFn then okSecure, isSecure = pcall(secureFn, b, "bagID") end
  local okGet, got = pcall(b.GetBagID or function() return nil end, b)
  session.buttonCheck = {
    template = b.GetBagID ~= nil and b.SetBagID ~= nil,
    bagIDField = type(rawget(b, "bagID")) == "number" and rawget(b, "bagID") or false,
    bagIDSecure = okSecure and isSecure == true or false,
    getBagID = okGet and type(got) == "number" and got or false,
    expected = b.nyteBag,
    slot = b:GetID(),
    buttons = NB.ItemButton.Count(),
    madeInCombat = NB.ItemButton.combatMade,
    openedInCombat = inCombat(),
    t = math.floor(now() - session.t0),
  }
end

-- Window closed (x, Escape, any path): forget who opened it, drop the keyring.
local function onBagsHidden()
  if NB.Categories then NB.Categories.HideMenu() end
  if NB.keyringOpen then setKeyring(false) end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local BANK_OPEN, BANK_CLOSE = "BANKFRAME_OPENED", "BANKFRAME_CLOSED"

local function bankOpened(how)
  if NB.bank.available then return end
  NB.bank.available = true
  scanBank()
  local e = dumpModel(NB.bank, "bank opened (" .. how .. ")", false)
  if e.total == 0 then
    chat("bank opened but no bank slots were readable (" .. how .. "). /nytebags dump bank to retry.")
  end
  if NB.Bank then NB.Bank.Opened() end
end

local function bankClosed()
  if not NB.bank.available then return end
  -- unavailable first, so hiding the window doesn't try to close the bank again
  NB.bank.available = false
  if NB.Bank then NB.Bank.Closed() end
end

local handlers = {}

-- The game blocked something and blamed Nyte Bags: record what was secure
-- at that moment (kept in the session log even if the taint log is wiped
-- by a reload). Reads only.
local function secureVar(tbl, key)
  local f = _G.issecurevariable
  if not f then return "n/a" end
  local ok, yes, by
  if tbl == nil then ok, yes, by = pcall(f, key) else ok, yes, by = pcall(f, tbl, key) end
  if not ok then return "error" end
  return yes and "secure" or ("tainted by " .. tostring(by))
end
-- What Blizzard's click code for a bag item reads on its way to using it.
local CLICK_GLOBALS = { "MerchantFrame", "BankFrame", "GuildBankFrame", "MailFrame", "AuctionFrame", "AuctionHouseFrame",
  "TradeFrame", "StackSplitFrame", "ItemButtonUtil", "ItemLocation", "BankUtil_IsAccountBankDepositRefundable",
  "ContainerFrameItemButton_OnClick", "MerchantFrame_ResetRefundItem", "AzeriteRespecFrame", "RuneforgeFrame",
  "ItemUpgradeFrame", "ObliterumForgeFrame", "ChallengesKeystoneFrame", "C_Container", "EventRegistry" }
local CLICK_FIELDS = { "bagID", "GetBagID", "OnClick", "OnModifiedClick", "containerFrame", "hasItem" }

-- The item under the mouse, the call stack, and everything not secure.
local function clickReport()
  local r, b = { tainted = {} }, NB.ItemButton.lastHover
  local function note(label, tbl, key)
    local v = secureVar(tbl, key)
    if v ~= "secure" then r.tainted[#r.tainted + 1] = label .. ": " .. v end
  end
  for _, name in ipairs(CLICK_GLOBALS) do note(name, nil, name) end
  if b then
    local m = NB.bags:Owns(b.nyteBag) and NB.bags or NB.bank
    local rec = m.slots[b.nyteKey]
    r.slot, r.item, r.itemID = b.nyteKey, rec and rec.link and rec.link:match("%[.-%]"), rec and rec.itemID
    r.madeInCombat = b.nyteCombat == true
    r.visible = b:IsVisible() and true or false
    r.covered = b.nyteCover and b.nyteCover:IsShown() and true or false
    for _, key in ipairs(CLICK_FIELDS) do note("button." .. key, b, key) end
  end
  local ok, stack = pcall(_G.debugstack or function() end, 3, 14, 4)
  if ok and type(stack) == "string" then r.stack = string.sub(stack, 1, 1500) end
  return r
end

-- Right-clicks on items and what the game answered (its red error text, or a
-- blocked action blamed on any addon), kept in the session log. Our hook runs
-- after Blizzard's click code, so an answer can come just before its click.
local function logUse(text)
  if not session then return end
  session.uses = session.uses or {}
  if #session.uses >= 60 then table.remove(session.uses, 1) end
  session.uses[#session.uses + 1] = string.format("t=%.1f %s%s", now() - session.t0, text, inCombat() and " (combat)" or "")
end
function NB.LogClick(b, mouseButton)
  if mouseButton ~= "RightButton" then return end
  local m = NB.bags:Owns(b.nyteBag) and NB.bags or NB.bank
  local rec = m.slots[b.nyteKey]
  if not rec then return end
  logUse("click " .. b.nyteKey .. " " .. tostring(rec.link and rec.link:match("%[.-%]") or rec.itemID) .. " x" .. tostring(rec.count))
end
handlers.UI_ERROR_MESSAGE = function(_, msg)
  if not (NB.window and NB.window:IsShown()) then return end
  if type(msg) ~= "string" or API.IsSecret(msg) then return end
  logUse("game says: " .. msg)
end

local function onBlocked(event, addon, func)
  logUse(event .. " " .. tostring(addon) .. " " .. tostring(func))
  if addon ~= addonName or not session then return end
  session.blocked = session.blocked or {}
  if #session.blocked >= 20 then return end
  local bankPanel = _G.BankFrame and _G.BankFrame.BankPanel
  local globals = {}
  for _, name in ipairs(Mirror.NAMES) do globals[name] = secureVar(nil, name) end
  local recent = {}
  for i = math.max(1, #session.hookLog - 11), #session.hookLog do recent[#recent + 1] = session.hookLog[i] end
  if NB.Bank and NB.Bank.TraceBankType then NB.Bank.TraceBankType("blocked " .. tostring(func)) end
  local okClick, click = pcall(clickReport)
  session.blocked[#session.blocked + 1] = {
    click = okClick and click or tostring(click), bagsShown = NB.window:IsShown() and true or false,
    recentEvents = { unpack(recentEvents) },
    t = math.floor(now() - session.t0), event = event, func = tostring(func), combat = inCombat(),
    atBank = NB.bank.available, merchant = _G.MerchantFrame and _G.MerchantFrame:IsShown() or false,
    bankType = bankPanel and secureVar(bankPanel, "bankType") or "no BankPanel",
    bankShown = _G.BankFrame and _G.BankFrame:IsShown() or false,
    globals = globals, recentCalls = recent,
  }
  chat(RED .. "the game blocked " .. tostring(func) .. "|r (saved in the Nyte Bags log; please report it).")
end
handlers.MAIL_SHOW = function() if NB.Bank then NB.Bank.TraceBankType("mail opened") end end
handlers.MAIL_CLOSED = function() if NB.Bank then NB.Bank.TraceBankType("mail closed") end end
handlers.ADDON_ACTION_BLOCKED = function(addon, func) onBlocked("ADDON_ACTION_BLOCKED", addon, func) end
handlers.ADDON_ACTION_FORBIDDEN = function(addon, func) onBlocked("ADDON_ACTION_FORBIDDEN", addon, func) end
handlers.BAG_UPDATE = function(bag) markDirty(bag) end
handlers.BAG_UPDATE_DELAYED = function() flushAll() end
-- (bag, slot) for a container item; (inventorySlot) with no second value
-- for equipped gear, which isn't in any bag (seen in game: one-argument
-- locks on slots 1-7 during a sort and while equipping).
handlers.ITEM_LOCK_CHANGED = function(bag, slot)
  if slot == nil then return end
  markDirty(bag)
  queueFlush()
end
handlers.BAG_NEW_ITEMS_UPDATED = function()
  if NB.window then NB.window:UpdateOverlays() end
end
-- Fires very often in combat (747 times in one logged session), so several
-- in one frame redraw the swipes once, on the next frame.
local cooldownsQueued = false
handlers.BAG_UPDATE_COOLDOWN = function()
  if cooldownsQueued then return end
  if not ((NB.window and NB.window:IsShown()) or (NB.bankWindow and NB.bankWindow:IsShown())) then return end
  cooldownsQueued = true
  C_Timer.After(0, function()
    cooldownsQueued = false
    if NB.window then NB.window:UpdateCooldowns() end
    if NB.bankWindow then NB.bankWindow:UpdateCooldowns() end
  end)
end
handlers.PLAYERBANKSLOTS_CHANGED = function()
  if NB.bank.available then NB.bank:MarkAllDirty() queueFlush() end
end
handlers.PLAYERBANKBAGSLOTS_CHANGED = function()
  if NB.bank.available then scanBank() end
end
-- A bank slot was bought: it's empty, so no size changed; redraw the strip.
local function redrawBank()
  if not (NB.bank.available and NB.bankWindow) then return end
  NB.bankWindow.dirty = true
  if NB.bankWindow:IsShown() then NB.bankWindow:Refresh() end
end
handlers.BANK_TABS_CHANGED = function()
  if NB.bank.available then scanBank() end
  redrawBank()
end
-- A bag was equipped, swapped or removed: rescan, and redraw the window
-- even if no size changed (the bag strip icon may have).
handlers.BAG_CONTAINER_UPDATE = function()
  scanBags()
  if NB.bank.available then scanBank() end
  redrawBank()
  if NB.window then
    NB.window.dirty = true
    if NB.window:IsShown() then NB.window:Refresh() end
  end
end
local function updateFooter()
  if NB.window and NB.window:IsShown() then NB.window:UpdateFooter() end
end
handlers.PLAYER_MONEY = function()
  if NB.Junk then NB.Junk.OnMoney() end
  updateFooter()
end
handlers.MERCHANT_SHOW = function() if NB.Junk then NB.Junk.MerchantShow() end end
handlers.MERCHANT_CLOSED = function() if NB.Junk then NB.Junk.MerchantClosed() end end
handlers.CURRENCY_DISPLAY_UPDATE = updateFooter
handlers.PLAYER_REGEN_DISABLED = function()
  if NB.window then NB.window:UpdateCombat() end
  if NB.bankWindow then NB.bankWindow:UpdateCombat() end
end
handlers.PLAYER_REGEN_ENABLED = function()
  handlers.PLAYER_REGEN_DISABLED()
  if NB.window then NB.window:Prepare(true) end
  if NB.bankWindow then NB.bankWindow:Prepare() end
end
handlers[BANK_OPEN] = function() bankOpened("BANKFRAME_OPENED") end
handlers[BANK_CLOSE] = function() bankClosed() end
-- Every banker interaction type. In game the banker arrived as 67
-- (CharacterBanker), not Banker (8); BANKFRAME_OPENED fired as well.
local function isBanker(kindId)
  local pit = Enum and Enum.PlayerInteractionType
  if not pit or kindId == nil then return false end
  return kindId == pit.Banker or kindId == pit.CharacterBanker or kindId == pit.AccountBanker
end
handlers.PLAYER_INTERACTION_MANAGER_FRAME_SHOW = function(kindId)
  if isBanker(kindId) then bankOpened("interaction") end
end
handlers.PLAYER_INTERACTION_MANAGER_FRAME_HIDE = function(kindId)
  if isBanker(kindId) then bankClosed() end
end
-- Leveling up or learning a skill changes what can be worn. A moment later
-- (skill-ups come in bursts), and only drawn when a window is open.
function NB.RedrawOverlays()
  for _, w in ipairs({ NB.window, NB.bankWindow }) do
    if w:IsShown() then w:UpdateOverlays() else w.dirty = true end
  end
end
local wearQueued = false
handlers.PLAYER_LEVEL_UP = function()
  if wearQueued then return end
  wearQueued = true
  C_Timer.After(0.5, function()
    wearQueued = false
    API.ClearWearCache()
    NB.RedrawOverlays()
  end)
end
handlers.SKILL_LINES_CHANGED = handlers.PLAYER_LEVEL_UP
for _, ev in ipairs({ "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN", "QUEST_LOG_UPDATE" }) do
  handlers[ev] = function() NB.Leftovers.Queue() end
end
handlers.PLAYER_EQUIPMENT_CHANGED = function() NB.Counts.WornChanged() end
handlers.PLAYER_LOGOUT = function()
  NB.Counts.Update()
  session.wear = API.WearReport()
end
handlers.GET_ITEM_INFO_RECEIVED = function(itemID, ok)
  if ok ~= false and type(itemID) == "number" then Inv.ItemLoaded(itemID) end
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, ...)
  if not NB.NC then return end
  logEvent(event, ...)
  local h = handlers[event]
  if h then
    local ok, err = pcall(h, ...)
    if not ok then NB.ReportError(event, err) end
  end
end)

-- Registers every event in API.EVENTS that this client knows (the rest are
-- logged as missing by API.Detect), so the session log shows what fires.
local function registerEvents()
  for _, ev in ipairs(API.EVENTS) do
    if API.info == nil or API.info.events[ev] then
      pcall(events.RegisterEvent, events, ev)
    end
  end
end

---------------------------------------------------------------------------
-- Slash command
---------------------------------------------------------------------------
local COMMANDS = {
  { "", "open or close the bags (same as B)" },
  { "dump", "list every item in your bags, keyring and bank (also saved to the session log)" },
  { "dump bags|bank|keyring", "just one of them" },
  { "config", "open the Bags settings (also in /nyte)" },
  { "categories", "list your own categories" },
  { "removecategory Name", "delete one of your categories (its items go back to automatic)" },
  { "leftovers", "list quest items you may not need any more" },
  { "forget Name", "stop counting a deleted or renamed character's items in tooltips" },
  { "api", "what this client's bag API supports" },
  { "log", "what this session has recorded so far" },
  { "errors", "list errors caught this session" },
  { "reset", "clear the saved session log" },
}

local function printHelp()
  chat("v" .. NB.VERSION .. " commands:")
  for _, c in ipairs(COMMANDS) do
    print("  /nytebags" .. (c[1] ~= "" and (" " .. c[1]) or "") .. "  " .. GRAY .. c[2] .. "|r")
  end
end

local function printLog()
  if not session then return end
  local evs = {}
  for ev, e in pairs(session.events) do evs[#evs + 1] = ev .. " " .. (e.ooc + e.combat) end
  table.sort(evs)
  chat(string.format("this session: %d events types, %d dumps, %d errors. Saved on /reload or logout.",
    #evs, #session.dumps, #session.errors))
  print("  events: " .. GRAY .. table.concat(evs, ", ") .. "|r")
  local hooks = {}
  for name, n in pairs(session.hooks) do hooks[#hooks + 1] = name .. " " .. n end
  table.sort(hooks)
  print("  Blizzard bag calls: " .. GRAY .. (#hooks > 0 and table.concat(hooks, ", ") or "none yet") .. "|r")
  for label, s in pairs(session.scans) do
    print(string.format("  scan %s: %d runs, max %.2f ms, avg %.2f ms", label, s.n, s.maxMs, s.totalMs / s.n))
  end
end

local function onSlash(msg)
  local cmd, rest = string.lower(msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
  if cmd == "" then
    if NB.window then NB.window:Toggle() end
  elseif cmd == "dump" then
    local which = rest ~= "" and rest or "all"
    if which ~= "all" and which ~= "bags" and which ~= "bank" and which ~= "keyring" then
      printHelp()
      return
    end
    NB.Dump(which)
  elseif cmd == "config" or cmd == "options" or cmd == "settings" then
    if NB.NC then NB.NC:OpenSettings("bags") end
  elseif cmd == "categories" then
    local list = NB.Categories.Customs()
    chat(#list == 0 and "no categories of your own yet (Alt + right-click an item to make one)."
      or ("your categories: " .. table.concat(list, ", ")))
  elseif cmd == "removecategory" then
    -- the name keeps its capitals: take it from the original text
    local name = (msg or ""):match("^%s*%S+%s+(.-)%s*$") or ""
    local match
    for _, n in ipairs(NB.Categories.Customs()) do
      if string.lower(n) == string.lower(name) then match = n end
    end
    if match and NB.Categories.RemoveCustom(match) then
      NB.Categories.Relayout()
      chat("removed the category " .. match .. ".")
    else
      chat("no category of yours called \"" .. name .. "\". /nytebags categories lists them.")
    end
  elseif cmd == "leftovers" then
    NB.Leftovers.List()
  elseif cmd == "forget" then
    local name = NB.Counts.Forget(rest)
    chat(name and ("forgot " .. name .. "'s items.") or ("no other character called \"" .. rest .. "\" is saved."))
  elseif cmd == "api" then
    NB.PrintApi()
  elseif cmd == "log" then
    printLog()
  elseif cmd == "errors" then
    local errs = session and session.errors or {}
    if #errs == 0 then chat("no errors this session.") return end
    chat(#errs .. " error(s):")
    for i, e in ipairs(errs) do print("  " .. i .. ". " .. e) end
  elseif cmd == "reset" then
    NyteBagsProbeDB = nil
    startSession()
    chat("session log cleared.")
  else
    printHelp()
  end
end

---------------------------------------------------------------------------
-- Start-up
---------------------------------------------------------------------------
local function start(NC)
  if (NC.version or 0) < NB.MIN_NYTECORE_API then
    print("|cffff6060Nyte Bags|r: needs NyteCore API " .. NB.MIN_NYTECORE_API
      .. " or newer (update any Nyte addon). Nyte Bags is off.")
    return
  end
  NB.NC = NC
  NB.db = NC:NewDB(addonName, DEFAULTS, { schema = 1 })
  -- the bank's contents, remembered per character
  if type(NB.db.char.bank) ~= "table" then NB.db.char.bank = {} end
  NB.bank:Persist(NB.db.char.bank)
  NB.Counts.Setup()
  NB.Leftovers.Setup()
  startSession()
  SLASH_NYTEBAGS1 = "/nytebags"
  SlashCmdList.NYTEBAGS = onSlash

  NB.window = NB.Window.New(NB.bags, { name = "NyteBagsFrame", title = "Bags", kind = "bags" })
  NB.window.onHide = onBagsHidden
  NB.window.onShow = function() pcall(checkButtons) end
  NB.window:RegisterMover("bags:main", { "BOTTOMRIGHT", -20, 20 }, "Bags")
  NB.Bank.Setup(NC)
  NB.Junk.Setup()
  NB.Options.Register(NC)
  if NB.db.RegisterCallback then
    -- profile switched / copied / reset: re-read db.profile (a new table on a switch)
    NB.db:RegisterCallback(function()
      NB.window:ApplySettings()
      NB.bankWindow:ApplySettings()
    end)
  end
  Mirror.Install()
  NC:AfterCombat(function()
    local ok, err = pcall(function()
      local info = API.Detect()
      NyteBagsProbeDB.info = info
      registerEvents()
      scanBags()
      dumpModel(NB.bags, "login", false)
      dumpKeyring(false)
      -- Is any bank data readable away from the bank? (decides whether the
      -- bank window can show contents when closed, or needs a saved copy)
      local sizes = {}
      for _, bag in ipairs(API.BankBags()) do sizes[#sizes + 1] = bag .. "=" .. API.NumSlots(bag) end
      for _, bag in ipairs(API.AccountBankBags()) do sizes[#sizes + 1] = bag .. "=" .. API.NumSlots(bag) end
      session.bankSlotsAtLogin = table.concat(sizes, " ")
    end)
    if not ok then NB.ReportError("start", err) end
  end, "NyteBags:start")
end

NyteCoreReady(start)
