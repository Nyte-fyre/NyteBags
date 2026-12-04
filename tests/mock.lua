-- mock.lua: a minimal WoW: Forever client for the offline tests (copied from
-- Nyte Bars, plus the bag and bank API at the end). dofile() it
-- in a fresh Lua state; it returns a helper table. Secret values are
-- userdata proxies that error on math, comparison and concatenation, like
-- the client's. (Plain Lua can't make `if secret then` fail, so the tests
-- also check that no secret ever reaches SavedVariables.)
local M = { printed = {}, inCombat = false, loggedIn = false, timers = {}, now = 100 }

_G.print = function(s) M.printed[#M.printed + 1] = tostring(s) end
_G.InCombatLockdown = function() return M.inCombat end
_G.IsLoggedIn = function() return M.loggedIn end
_G.STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
_G.UISpecialFrames = {}
_G.tinsert = table.insert
_G.SlashCmdList = {}
_G.RAID_CLASS_COLORS = { PALADIN = { r = 0.96, g = 0.55, b = 0.73 } }
_G.UnitClass = function(u) if u == "player" then return "Paladin", "PALADIN" end end
_G.UnitLevel = function() return 60 end
_G.PixelUtil = { GetNearestPixelSize = function(size, scale) return size / scale end }
_G.GetUnitName = function() return "Nyte" end
_G.GetRealmName = function() return "Forever" end
_G.time = function() return 1000 end
_G.date = function(fmt) return os.date(fmt, 0) end
_G.GetTime = function() return M.now end
_G.debugprofilestop = function() return M.now * 1000 end
_G.GetBuildInfo = function() return "1.60.1", "71037", "Nov 1 2026", 16001 end
_G.WOW_PROJECT_ID = 18
_G.NUM_ACTIONBAR_PAGES = 6
_G.NUM_ACTIONBAR_BUTTONS = 12
_G.C_Timer = { After = function(sec, fn) M.timers[#M.timers + 1] = fn end }
_G.C_AddOns = {
  IsAddOnLoaded = function() return true, true end,
  GetAddOnMetadata = function(_, key) if key == "Version" then return "0.1.0" end end,
}
_G.C_CVar = { GetCVar = function(n) if n == "ActionButtonUseKeyDown" then return "1" end end }
_G.CreateColor = function(r, g, b, a) return { r = r, g = g, b = b, a = a } end
M.errors = {}
_G.geterrorhandler = function() return function(e) M.errors[#M.errors + 1] = tostring(e) end end

---------------------------------------------------------------------------
-- Secret values
---------------------------------------------------------------------------
local secretMeta
local secrets = setmetatable({}, { __mode = "k" })
function M.secret()
  local p = newproxy(true)
  local mt = getmetatable(p)
  local function boom() error("attempt to perform arithmetic on a secret value") end
  mt.__add, mt.__sub, mt.__mul, mt.__div, mt.__lt, mt.__le, mt.__concat, mt.__unm = boom, boom, boom, boom, boom, boom, boom, boom
  mt.__index = function() error("attempt to index a secret value") end
  mt.__tostring = function() return "<secret>" end
  secrets[p] = true
  return p
end
_G.issecretvalue = function(v) return secrets[v] == true end
_G.issecrettable = function() return false end

---------------------------------------------------------------------------
-- Action data. Slots 1-3 hold spells, 61 an item. In combat the cooldown,
-- usable and range values become secret (the expected Forever behaviour).
---------------------------------------------------------------------------
M.actions = { [1] = { "spell", 635 }, [2] = { "spell", 19750 }, [3] = { "macro", 1 }, [61] = { "item", 6948 } }
local function maybeSecret(v) if M.inCombat then return M.secret() end return v end
_G.HasAction = function(s) return M.actions[s] ~= nil end
_G.GetActionInfo = function(s) local a = M.actions[s] if a then return a[1], a[2] end end
_G.GetActionTexture = function(s) if M.actions[s] then return 135920 end end
_G.GetActionText = function() return nil end
_G.GetActionCount = function() return maybeSecret(0) end
_G.GetActionCharges = function() return maybeSecret(0), maybeSecret(0), 0, 0, 1 end
_G.GetActionCooldown = function() return maybeSecret(0), maybeSecret(0), 1, 1 end
_G.IsUsableAction = function() return maybeSecret(true), maybeSecret(false) end
_G.IsActionInRange = function() return maybeSecret(true) end
_G.ActionHasRange = function() return true end
_G.IsCurrentAction = function() return false end
_G.IsAutoRepeatAction = function() return false end
_G.IsAttackAction = function() return false end
_G.IsEquippedAction = function() return false end
_G.IsConsumableAction = function() return false end
_G.IsStackableAction = function() return false end
_G.GetActionBarPage = function() return 1 end
_G.GetBonusBarOffset = function() return 0 end
_G.HasOverrideActionBar = function() return false end
_G.HasVehicleActionBar = function() return false end
_G.IsPossessBarVisible = function() return false end
_G.GetNumShapeshiftForms = function() return 2 end
_G.GetShapeshiftForm = function() return 1 end
_G.GetShapeshiftFormInfo = function(i) return 135893, i == 1, true, 465 + i end
_G.GetShapeshiftFormCooldown = function() return 0, 0, 1 end
_G.PetHasActionBar = function() return false end
_G.IsStealthed = function() return false end
_G.IsMounted = function() return false end
_G.IsFlying = function() return false end
_G.C_ActionBar = {
  GetActionCooldown = function() return { startTime = maybeSecret(0), duration = maybeSecret(0), isEnabled = true, modRate = 1 } end,
  GetActionCooldownDuration = function() return { kind = "duration" } end,
  EnableActionRangeCheck = function() end,
  HasAction = _G.HasAction,
}
_G.C_Spell = {
  GetSpellCooldown = function() return { startTime = maybeSecret(0), duration = maybeSecret(0), isEnabled = true } end,
  IsSpellUsable = function() return maybeSecret(true), false end,
  GetSpellName = function(id) return "Spell " .. id end,
}
_G.C_Secrets = { ShouldAurasBeSecret = function() return true end }
_G.C_XMLUtil = { GetTemplateInfo = function(n)
  if n == "ActionBarButtonTemplate" or n == "SecureActionButtonTemplate" then return { type = "CheckButton" } end
end }
-- "[cond] y; n" -> "y" when cond is in M.conditions (unknown ones are false)
M.conditions = { nocombat = true }
_G.SecureCmdOptionParse = function(s)
  for clause in s:gmatch("[^;]+") do
    local cond, res = clause:match("^%s*%[(.-)%]%s*(.-)%s*$")
    if not cond then return (clause:gsub("^%s+", ""):gsub("%s+$", "")) end
    if M.conditions[cond] then return res end
  end
end
M.drivers = {}
_G.RegisterStateDriver = function(frame, state, cond)
  M.drivers[#M.drivers + 1] = { frame = frame, state = state, cond = cond }
  frame:SetAttribute("state-" .. state, SecureCmdOptionParse(cond))
end
_G.UnregisterStateDriver = function() end

---------------------------------------------------------------------------
-- Frames
---------------------------------------------------------------------------
local OBJECT = { Frame = true, Button = true, CheckButton = true, Cooldown = true, Texture = true, FontString = true,
  ItemButton = true, EditBox = true, Slider = true, StatusBar = true, ScrollFrame = true }
local function region(kind, name)
  local o = { kind = kind, name = name, points = {}, shown = true, scripts = {}, hooks = {}, attrs = {} }
  local mt = {}
  mt.__index = function(_, k)
    if type(k) ~= "string" or not k:match("^%u") then return nil end
    return function(self, ...)
      local a = { ... }
      if k == "SetPoint" then self.points[#self.points + 1] = a
      elseif k == "ClearAllPoints" then self.points = {}
      elseif k == "SetVertexColor" or k == "SetTextColor" then self.color = a
      elseif k == "SetHeight" then self.h = a[1]
      elseif k == "SetWidth" then self.w = a[1]
      elseif k == "SetSize" then self.w, self.h = a[1], a[2]
      elseif k == "Show" then
        if not self.shown then
          self.shown = true
          if self.scripts.OnShow then self.scripts.OnShow(self) end
          for _, h in ipairs(self.hooks.OnShow or {}) do h(self) end
        end
      elseif k == "Hide" then
        if self.shown then
          self.shown = false
          if self.scripts.OnHide then self.scripts.OnHide(self) end
          for _, h in ipairs(self.hooks.OnHide or {}) do h(self) end
        end
      elseif k == "SetDesaturated" then self.desaturated = a[1]
      elseif k == "SetAlpha" then self.alpha = a[1]
      elseif k == "SetTexture" then self.texture = a[1]
      elseif k == "SetID" then self.id = a[1]
      elseif k == "GetID" then return self.id or 0
      elseif k == "SetParent" then self.parent = a[1]
      elseif k == "SetShown" then self.shown = a[1] and true or false
      elseif k == "IsShown" or k == "IsVisible" then return self.shown
      elseif k == "SetText" then
        if a[1] ~= nil and secrets[a[1]] then self.secretText = true end
        self.text = not secrets[a[1]] and a[1] or nil
      elseif k == "GetText" then return self.text
      elseif k == "GetName" then return self.name
      elseif k == "GetObjectType" then return self.kind
      elseif k == "SetAttribute" then
        self.attrs[a[1]] = a[2]
        for _, h in ipairs(self.hooks.OnAttributeChanged or {}) do h(self, a[1], a[2]) end
      elseif k == "GetAttribute" then return self.attrs[a[1]]
      elseif k == "SetScript" then self.scripts[a[1]] = a[2]
      elseif k == "HookScript" then
        self.hooks[a[1]] = self.hooks[a[1]] or {}
        table.insert(self.hooks[a[1]], a[2])
      elseif k == "CreateTexture" or k == "CreateFontString" then
        local t = region(k == "CreateTexture" and "Texture" or "FontString") t.parent = self
        self.regions = self.regions or {} table.insert(self.regions, t) return t
      elseif k == "GetParent" then return self.parent
      elseif k == "GetEffectiveScale" then return 1
      elseif k == "IsProtected" then return self.protected, self.protected
      elseif k == "GetCenter" then return self.cx, self.cy
      elseif k == "GetLeft" then return self.left
      elseif k == "GetTop" then return self.top
      elseif k == "GetWidth" then return self.w
      elseif k == "GetHeight" then return self.h
      elseif k == "SetValue" then self.value = a[1]
      elseif k == "GetValue" then return self.value
      elseif k == "SetThumbTexture" then self.thumb = region("Texture")
      elseif k == "GetThumbTexture" then return self.thumb
      elseif k == "GetChildren" then return unpack(self.children or {})
      elseif k == "GetRegions" then return unpack(self.regions or {})
      elseif k == "IsEnabled" then return not self.disabled
      elseif k == "Disable" then self.disabled = true
      elseif k == "Enable" then self.disabled = false
      elseif k == "SetCooldown" then
        -- the client accepts secrets here
        self.cooldown = a
      elseif k == "SetCooldownFromDurationObject" then self.durationObject = a[1]
      elseif k == "SetVertexColorFromBoolean" or k == "SetAlphaFromBoolean" then self.fromBoolean = true
      elseif k == "RegisterEvent" then
        if type(a[1]) ~= "string" or a[1]:match("^NOT_AN_EVENT") then error("unknown event " .. tostring(a[1])) end
        self.events = self.events or {} self.events[a[1]] = true
      elseif k == "UnregisterEvent" then if self.events then self.events[a[1]] = nil end
      end
    end
  end
  return setmetatable(o, mt)
end

M.frames = {}
M.created = {}
_G.CreateFrame = function(kind, name, parent, template)
  if not OBJECT[kind] then error("bad frame type " .. tostring(kind)) end
  local f = region(kind, name)
  f.parent = parent
  f.template = template
  if template and template:find("^Secure") then f.protected = true end
  if template == "ContainerFrameItemButtonTemplate" then
    -- Blizzard's mixin: bag ID through an attribute, parent ID as fallback
    f.icon, f.Count, f.Cooldown = region("Texture"), region("FontString"), region("Cooldown")
    -- shown by default in the real template (blue store highlight)
    f.BattlepayItemTexture, f.NewItemTexture, f.flash = region("Texture"), region("Texture"), region("Texture")
    f.SetBagID = function(self, id) self:SetAttribute("bagid", id) self.bagID = id end
    f.GetBagID = function(self) return self.bagID or self.parent:GetID() end
    f.SetHasItem = function(self, v) self.hasItem = v and 1 or nil end
    f.SetReadable = function(self, v) self.readable = v end
    f.hidden = true
  end
  if parent then parent.children = parent.children or {} table.insert(parent.children, f) end
  if name then _G[name] = f end
  M.frames[#M.frames + 1] = f
  M.created[#M.created + 1] = { kind = kind, template = template, combat = M.inCombat }
  return f
end
_G.UIParent = CreateFrame("Frame", "UIParent")
_G.SOUNDKIT = { IG_BACKPACK_OPEN = 862, IG_BACKPACK_CLOSE = 863 }
M.sounds = {}
_G.PlaySound = function(id) M.sounds[#M.sounds + 1] = id end
_G.issecurevariable = function(t, k) return k == "bagID" end
UIParent.cx, UIParent.cy, UIParent.w, UIParent.h = 960, 540, 1920, 1080

-- Blizzard bars as named on the retail engine.
local function bar(name, prefix, n, firstSlot)
  local f = CreateFrame("Frame", name, UIParent)
  f.protected = true
  f.system = 1
  for i = 1, n do
    local b = CreateFrame("CheckButton", prefix .. i, f)
    b.protected = true
    if firstSlot then b.attrs.action = firstSlot + i - 1 end
    b.icon, b.cooldown, b.HotKey = {}, {}, {}
  end
end
bar("MainActionBar", "ActionButton", 12, nil)
bar("MultiBarBottomLeft", "MultiBarBottomLeftButton", 12, 61)
bar("MultiBarBottomRight", "MultiBarBottomRightButton", 12, 49)
bar("MultiBarRight", "MultiBarRightButton", 12, 25)
bar("MultiBarLeft", "MultiBarLeftButton", 12, 37)
bar("StanceBar", "StanceButton", 10, nil)
bar("PetActionBar", "PetActionButton", 10, nil)
bar("PossessActionBar", "PossessButton", 2, nil)
bar("OverrideActionBar", "OverrideActionBarButton", 6, nil)
CreateFrame("Frame", "EditModeManagerFrame", UIParent)
M.created = {}

function M.fire(event, ...)
  if event == "PLAYER_LOGIN" then M.loggedIn = true end
  if event == "PLAYER_REGEN_DISABLED" then M.inCombat = true end
  if event == "PLAYER_REGEN_ENABLED" then M.inCombat = false end
  for _, f in ipairs(M.frames) do
    if f.events and f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
  end
end

function M.runTimers()
  local t = M.timers
  M.timers = {}
  for _, fn in ipairs(t) do fn() end
end

-- Loads an addon's .toc in order (xml files are read for their Script lines).
function M.loadToc(root, addon, ns)
  ns = ns or {}
  local function loadFile(path)
    local src = assert(io.open(path)):read("*a")
    assert(loadstring(src, "@" .. path))(addon, ns)
  end
  local function loadXml(path)
    local dir = path:match("^(.*)/[^/]*$")
    local xml = assert(io.open(path)):read("*a")
    for file in xml:gmatch('<Script file="([^"]+)"') do loadFile(dir .. "/" .. file:gsub("\\", "/")) end
  end
  for line in io.lines(root .. "/" .. addon .. ".toc") do
    line = line:gsub("\r", "")
    if line ~= "" and not line:match("^#") then
      local path = root .. "/" .. line:gsub("\\", "/")
      if path:match("%.xml$") then loadXml(path) else loadFile(path) end
    end
  end
  return ns
end

-- Walks a table; returns the path of the first secret, function or userdata.
function M.findUnsaveable(t, path, seen)
  seen = seen or {}
  path = path or "root"
  if secrets[t] then return path end
  local ty = type(t)
  if ty == "function" or ty == "userdata" then return path .. " (" .. ty .. ")" end
  if ty ~= "table" then return nil end
  if seen[t] then return nil end
  seen[t] = true
  for k, v in pairs(t) do
    if type(k) ~= "string" and type(k) ~= "number" then return path .. " key " .. tostring(k) end
    local bad = M.findUnsaveable(v, path .. "." .. tostring(k), seen)
    if bad then return bad end
  end
end


---------------------------------------------------------------------------
-- Bags and bank (retail-style, as earlier probes saw on Forever)
---------------------------------------------------------------------------
_G.NUM_BAG_SLOTS = 4
_G.NUM_REAGENTBAG_SLOTS = 1
_G.Enum = {
  BagIndex = { Backpack = 0, Bag_1 = 1, Bag_2 = 2, Bag_3 = 3, Bag_4 = 4, ReagentBag = 5, Keyring = -1, Characterbanktab = -2,
    CharacterBankTab_1 = 6, CharacterBankTab_2 = 7, CharacterBankTab_3 = 8,
    AccountBankTab_1 = 12, AccountBankTab_2 = 13 },
  PlayerInteractionType = { Banker = 8, Merchant = 5, MailInfo = 17, CharacterBanker = 67, AccountBanker = 68 },
}
M.sizes = { [0] = 16, [1] = 10, [2] = 10, [3] = 0, [4] = 10, [5] = 12, [-1] = 8, [6] = 98, [7] = 98, [8] = 0 }
M.atBank = false
local BANK = { [6] = true, [7] = true, [8] = true, [12] = true, [13] = true }

-- items[id] = { name, quality, ilvl, classID, subclassID, sellPrice, equipLoc }
M.itemDB = {
  [6948] = { "Hearthstone", 1, 1, 15, 0, 0, "" },
  [2589] = { "Linen Cloth", 1, 5, 7, 5, 13, "" },
  [19019] = { "Thunderfury", 5, 80, 2, 7, 0, "INVTYPE_WEAPONMAINHAND" },
  [4865] = { "Ruined Pelt", 0, 1, 15, 0, 5, "" },
  [5179] = { "Moss-covered Gauntlets", 2, 18, 4, 2, 120, "INVTYPE_HAND" },
  [2318] = { "Light Leather", 1, 10, 7, 6, 15, "" },
  [5523] = { "Quest Thing", 1, 1, 12, 0, 0, "" },
  [7000] = { "Strange Letter", 1, 1, 15, 0, 0, "" },
}
M.uncached = { [5179] = true }  -- GetItemInfo returns nil until requested + event
local function link(id)
  local it = M.itemDB[id]
  return "|cffffffff|Hitem:" .. id .. "::::::::60:::::|h[" .. it[1] .. "]|h|r"
end
M.link = link
-- contents["bag:slot"] = { id, count, locked }
M.contents = {
  ["0:1"] = { 6948, 1 }, ["0:2"] = { 2589, 20 }, ["0:5"] = { 4865, 3 }, ["1:1"] = { 19019, 1 },
  ["2:4"] = { 5179, 1 }, ["5:1"] = { 2318, 12 }, ["0:16"] = { 5523, 1 }, ["-1:1"] = { 6948, 1 },
  ["6:1"] = { 2589, 200 }, ["7:3"] = { 2318, 40 },
}
local function readable(bag) return not BANK[bag] or M.atBank end
M.calls = {}
_G.C_Container = {
  GetContainerNumSlots = function(bag)
    if not readable(bag) then return 0 end
    return M.sizes[bag] or 0
  end,
  GetContainerNumFreeSlots = function(bag) return 0, 0 end,
  GetContainerItemInfo = function(bag, slot)
    M.calls.info = (M.calls.info or 0) + 1
    if not readable(bag) then return nil end
    local c = M.contents[bag .. ":" .. slot]
    if not c then return nil end
    local it = M.itemDB[c[1]]
    return { iconFileID = 1000 + c[1], stackCount = c[2], isLocked = c[3] or false, quality = it[2],
      isReadable = false, hasLoot = false, hyperlink = link(c[1]), isFiltered = false,
      hasNoValue = it[6] == 0, itemID = c[1], isBound = false }
  end,
  GetContainerItemQuestInfo = function(bag, slot)
    local c = M.contents[bag .. ":" .. slot]
    if c and c[1] == 5523 then return { isQuestItem = true, questID = 123, isActive = true } end
    if c and c[1] == 7000 then return { isQuestItem = false, questID = 456, isActive = false } end
    return { isQuestItem = false }
  end,
  GetContainerItemCooldown = function() return 0, 0, 1 end,
  GetBagName = function(bag) return "Bag " .. bag end,
  SortBags = function() end,
  SortBankBags = function() end,
}
_G.C_Item = {
  GetItemInfo = function(l)
    local id = type(l) == "number" and l or tonumber(tostring(l):match("item:(%d+)"))
    local it = id and M.itemDB[id]
    if not it or M.uncached[id] then return nil end
    local types = { [15] = "Miscellaneous", [7] = "Trade Goods", [2] = "Weapon", [4] = "Armor", [12] = "Quest" }
    local subs = { [2589] = "Cloth", [2318] = "Leather", [19019] = "One-Handed Swords", [5179] = "Leather" }
    return it[1], link(id), it[2], it[3], 1, types[it[4]] or "Misc", subs[id] or "Junk", 20, it[7], 1000 + id, it[6], it[4], it[5], 0, 0, nil, false
  end,
  GetItemInfoInstant = function(l)
    local id = type(l) == "number" and l or tonumber(tostring(l):match("item:(%d+)"))
    local it = id and M.itemDB[id]
    if not it then return nil end
    return id, "Type", "Sub", it[7], 1000 + id, it[4], it[5]
  end,
  GetDetailedItemLevelInfo = function(l)
    local id = tonumber(tostring(l):match("item:(%d+)"))
    return id and M.itemDB[id] and M.itemDB[id][3]
  end,
  RequestLoadItemDataByID = function(id) M.requested = M.requested or {} M.requested[id] = true end,
}
M.newItems = { ["0:2"] = true }
_G.C_NewItems = {
  IsNewItem = function(bag, slot) return M.newItems[bag .. ":" .. slot] == true end,
  RemoveNewItem = function(bag, slot) M.newItems[bag .. ":" .. slot] = nil end,
}
_G.C_EventUtils = { IsEventValid = function(ev)
  return ev ~= "PLAYERREAGENTBANKSLOTS_CHANGED" and ev ~= "ITEM_LOCKED" and ev ~= "ITEM_UNLOCKED"
end }
_G.GetMoney = function() return M.money or 123456 end
-- Vendor: SellAllJunkItems removes every grey item worth money and pays for it.
M.junkSells, M.used = 0, {}
_G.C_MerchantFrame = { SellAllJunkItems = function()
  M.junkSells = M.junkSells + 1
  for key, c in pairs(M.contents) do
    local it = M.itemDB[c[1]]
    if it[2] == 0 and it[6] > 0 then
      M.money = (M.money or 123456) + it[6] * c[2]
      M.contents[key] = nil
    end
  end
end }
M.alt = false
_G.IsAltKeyDown = function() return M.alt end
_G.INVTYPE_HAND = "Hands"
_G.INVTYPE_WEAPONMAINHAND = "Main Hand"
M.sorted = 0
_G.C_Container.SortBags = function() M.sorted = M.sorted + 1 end
_G.C_Container.UseContainerItem = function(bag, slot) M.used[#M.used + 1] = bag .. ":" .. slot end
_G.C_Container.ContainerIDToInventoryID = function(bag) if bag >= 1 and bag <= 5 then return 30 + bag end end
_G.GetInventoryItemTexture = function(unit, inv) if inv == 31 or inv == 32 then return 133633 end end
_G.C_CurrencyInfo = { GetBackpackCurrencyInfo = function(i)
  if i == 1 then return { name = "Honor", quantity = 1500, iconFileID = 1455894 } end
end }
M.hooks = {}
M.hookWrappers = {}
_G.hooksecurefunc = function(name, fn, hook)
  if type(name) == "table" then
    local tbl, key = name, fn
    local orig = tbl[key]
    tbl[key] = function(...) local r = { orig(...) } hook(...) return unpack(r) end
    return
  end
  local orig = _G[name]
  M.hooks[name] = true
  local wrapper = function(...) local r = { orig(...) } fn(...) return unpack(r) end
  M.hookWrappers[wrapper] = name
  _G[name] = wrapper
end
-- true when a Blizzard bag global is still Blizzard's (or only post-hooked)
function M.untouched(name)
  local g = _G[name]
  if g == M.blizzOriginals[name] then return true end
  return M.hookWrappers[g] == name
end
-- Blizzard's bag system, as on retail (individual bags): one frame per bag
-- (ContainerFrame1 = backpack ... ContainerFrame6 = reagent bag,
-- ContainerFrame7 = keyring), the frame that opened them all, and the
-- internal calls going through the globals (so post-hooks see them, as in
-- game). Every top-level call is one game frame: GetTime moves on.
M.blizz = {}
M.bagFrames = {}
local FRAME_OF = { [0] = 1, [1] = 2, [2] = 3, [3] = 4, [4] = 5, [5] = 6, [-1] = 7 }
for id, n in pairs(FRAME_OF) do
  local f = CreateFrame("Frame", "ContainerFrame" .. n, UIParent)
  f.shown = false
  f:SetID(id)
  M.bagFrames[id] = f
end
CreateFrame("Frame", "ContainerFrameCombinedBags", UIParent).shown = false
local opener
local depth = 0
local function blizzard(name, fn)
  _G[name] = function(...)
    if depth == 0 then M.now = M.now + 0.01 end
    M.blizz[#M.blizz + 1] = name .. "(" .. tostring((...)) .. ")"
    depth = depth + 1
    local r = { fn(...) }
    depth = depth - 1
    return unpack(r)
  end
end
local function bagSize(id)
  if id == -1 or id == 0 then return 1 end
  local n = C_Container.GetContainerNumSlots(id)
  return type(n) == "number" and n or 0
end
M.allowedToOpen = true
local function playerOpen()
  for id = 0, 5 do if M.bagFrames[id]:IsShown() then return true end end
  return false
end
-- a query: no new frame, not logged
-- Blizzard's internal check; the global counts calls (NyteBags must never
-- call it: in game it lazily builds a Blizzard list that then stays tainted)
local function isOpen(id) local f = M.bagFrames[id] return f ~= nil and f:IsShown() end
M.isBagOpenCalls = 0
_G.IsBagOpen = function(id) M.isBagOpenCalls = M.isBagOpenCalls + 1 return isOpen(id) end
blizzard("OpenBag", function(id)
  if not M.allowedToOpen then return end
  local f = M.bagFrames[id]
  if f and bagSize(id) > 0 then f:Show() end
end)
blizzard("CloseBag", function(id)
  local f = M.bagFrames[id]
  if f and f:IsShown() then f:Hide() return true end
  return false
end)
blizzard("OpenBackpack", function() if not M.bagFrames[0]:IsShown() then ToggleBackpack() end end)
blizzard("CloseBackpack", function() return CloseBag(0) end)
blizzard("ToggleBag", function(id)
  if not M.allowedToOpen then return end
  local f = M.bagFrames[id]
  if not f then return end
  if f:IsShown() then
    if id == 0 then CloseAllBags() else f:Hide() end
  else
    OpenBag(id)
  end
end)
blizzard("ToggleBackpack", function()
  if not M.allowedToOpen then return end
  if M.bagFrames[0]:IsShown() then CloseAllBags() else ToggleBag(0) end
end)
blizzard("OpenAllBags", function(frame)
  if not M.allowedToOpen then return end
  if playerOpen() then return end
  if frame and not opener then opener = frame:GetName() end
  OpenBackpack()
  for id = 1, 5 do OpenBag(id) end
end)
blizzard("CloseAllBags", function(frame)
  if frame and frame:GetName() ~= opener then return false end
  opener = nil
  local closed = CloseBackpack()
  for id = 1, 5 do closed = CloseBag(id) or closed end
  closed = CloseBag(-1) or closed
  return closed
end)
blizzard("ToggleAllBags", function()
  if not M.allowedToOpen then return end
  local any = false
  if isOpen(0) then any = true CloseBackpack() end
  if isOpen(-1) then any = true CloseBag(-1) end
  for id = 1, 5 do
    if isOpen(id) then any = true CloseBag(id) end
  end
  if not any then
    OpenBackpack()
    for id = 1, 5 do OpenBag(id) end
  end
end)
_G.ContainerFrame_AllowedToOpenBags = function() return M.allowedToOpen end
M.blizzOriginals = {}
for _, name in ipairs({ "ToggleAllBags", "OpenAllBags", "CloseAllBags", "ToggleBackpack", "OpenBackpack",
  "CloseBackpack", "ToggleBag", "OpenBag", "CloseBag", "IsBagOpen" }) do
  M.blizzOriginals[name] = _G[name]
end
-- Blizzard's BankFrame as on retail: OnShow opens the bags, OnHide closes
-- them and ends the interaction; it starts hidden.
local bankFrame = CreateFrame("Frame", "BankFrame", UIParent)
bankFrame.shown = false
bankFrame.scripts.OnShow = function(self) OpenAllBags(self) end
bankFrame.scripts.OnHide = function(self) CloseAllBags(self) C_Bank.CloseBankFrame() end
bankFrame.GetActiveBankType = function() return 0 end
-- the panel whose bankType item clicks read; OnShow picks the default tab
rawset(bankFrame, "BankPanel", { SetBankType = function(self, t) self.bankType = t end })
local bankOnShow = bankFrame.scripts.OnShow
bankFrame.scripts.OnShow = function(self) bankOnShow(self) self.BankPanel:SetBankType(0) end
M.bankCloses = 0
_G.C_Bank = { CloseBankFrame = function() M.bankCloses = M.bankCloses + 1 end }
M.bankSorted = 0
_G.C_Container.SortBankBags = function() M.bankSorted = M.bankSorted + 1 end
_G.UpdateUIPanelPositions = function(frame)
  -- Blizzard re-anchoring its panels
  bankFrame:ClearAllPoints()
  bankFrame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 16, -116)
end
-- The server opening / closing the bank: event + Blizzard showing its frame.
function M.openBank()
  M.atBank = true
  M.fire("BANKFRAME_OPENED")
  M.fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 8)
  bankFrame:Show()
end
function M.closeBank()
  M.fire("BANKFRAME_CLOSED")
  M.fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 8)
  bankFrame:Hide()
  M.atBank = false
end
_G.C_XMLUtil.GetTemplateInfo = function(n)
  if n == "ContainerFrameItemButtonTemplate" or n == "ItemButtonTemplate" then return { type = "ItemButton" } end
end
M.created = {}

-- Moves a stack (as a click would) and fires the events the client sends.
function M.setSlot(bag, slot, c)
  M.contents[bag .. ":" .. slot] = c
end

return M
