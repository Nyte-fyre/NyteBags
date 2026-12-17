-- API.lua: client compat layer for bags and bank. The rest of NyteBags calls
-- only these functions, never C_Container / C_Item / the old globals directly,
-- so a client difference is fixed in one place.
--
-- WoW: Forever reports interface 16001 but runs the retail engine (earlier
-- probes: C_Container only, no global GetContainerItemInfo, C_Item instead of
-- GetItemInfo, a reagent bag, tabbed bank). Nothing here branches on the
-- interface number: every choice comes from what actually exists.
--
--   API.has[feature]     yes/no flags, filled by API.Detect()
--   API.PlayerBags()     bag IDs of the combined bag window, in display order
--   API.BankBags()       bag IDs of the bank window
--   API.ReadSlot(b, s)   one slot as a plain table (or nil when empty)
--   API.info             the full detection report (saved by Core's probe log)
local _, NB = ...
local API = {}
NB.API = API

local _G = _G
local issecretvalue = _G.issecretvalue

---------------------------------------------------------------------------
-- Value helpers. A secret value may be passed on but never compared,
-- tested for truth, used in math or saved.
---------------------------------------------------------------------------
function API.IsSecret(v)
  return issecretvalue ~= nil and issecretvalue(v) == true
end

-- v when it is a plain value, else nil.
function API.Plain(v)
  if v == nil or API.IsSecret(v) then return nil end
  return v
end

-- "C_Container.GetContainerNumSlots" -> the value at that path, or nil.
function API.Resolve(path)
  local v = _G
  for part in string.gmatch(path, "[^%.]+") do
    if type(v) ~= "table" then return nil end
    v = v[part]
  end
  return v
end

local function fn(path)
  local f = API.Resolve(path)
  if type(f) == "function" then return f end
  return nil
end

-- Calls fn safely; returns its first result, or nil on error.
local function try(f, ...)
  if not f then return nil end
  local ok, v = pcall(f, ...)
  if ok then return v end
  return nil
end

---------------------------------------------------------------------------
-- Bound functions (resolved once at file load; all of these are plain
-- globals that exist before login).
---------------------------------------------------------------------------
local GetNumSlots = fn("C_Container.GetContainerNumSlots") or fn("GetContainerNumSlots")
local GetItemInfoTable = fn("C_Container.GetContainerItemInfo")
local GetItemInfoLegacy = (not GetItemInfoTable) and fn("GetContainerItemInfo") or nil
local GetQuestInfoTable = fn("C_Container.GetContainerItemQuestInfo")
local GetQuestInfoLegacy = (not GetQuestInfoTable) and fn("GetContainerItemQuestInfo") or nil
local GetCooldownFn = fn("C_Container.GetContainerItemCooldown") or fn("GetContainerItemCooldown")
local GetItemInfoFn = fn("C_Item.GetItemInfo") or fn("GetItemInfo")
local GetItemInfoInstantFn = fn("C_Item.GetItemInfoInstant") or fn("GetItemInfoInstant")
local GetDetailedIlvlFn = fn("C_Item.GetDetailedItemLevelInfo") or fn("GetDetailedItemLevelInfo")
local GetCurrentIlvlFn = fn("C_Item.GetCurrentItemLevel")
local RequestItemFn = fn("C_Item.RequestLoadItemDataByID")
local IsNewItemFn = fn("C_NewItems.IsNewItem")
local GetBagNameFn = fn("C_Container.GetBagName") or fn("GetBagName")
local GetFreeSlotsFn = fn("C_Container.GetContainerNumFreeSlots") or fn("GetContainerNumFreeSlots")
local ItemLocation = _G.ItemLocation

---------------------------------------------------------------------------
-- Bag IDs
---------------------------------------------------------------------------
local BagIndex = _G.Enum and _G.Enum.BagIndex

-- Enum.BagIndex[name] when present, else the old global constant, else nil.
local function bagConst(enumName, globalName)
  if BagIndex and type(BagIndex[enumName]) == "number" then return BagIndex[enumName] end
  local g = globalName and _G[globalName]
  if type(g) == "number" then return g end
  return nil
end

API.BACKPACK = bagConst("Backpack", "BACKPACK_CONTAINER") or 0
API.REAGENT_BAG = bagConst("ReagentBag", nil)
API.KEYRING = bagConst("Keyring", "KEYRING_CONTAINER")
API.LEGACY_BANK = (not (BagIndex and BagIndex.CharacterBankTab_1)) and bagConst("Bank", "BANK_CONTAINER") or nil

local NUM_BAGS = tonumber(_G.NUM_BAG_SLOTS) or tonumber(_G.NUM_BAG_FRAMES) or 4
local NUM_REAGENT_BAGS = tonumber(_G.NUM_REAGENTBAG_SLOTS) or (API.REAGENT_BAG and 1 or 0)

-- Normal bags: backpack plus the four equipped bags, then the reagent bag.
local playerBags = {}
for i = 0, NUM_BAGS do playerBags[#playerBags + 1] = API.BACKPACK + i end
if API.REAGENT_BAG then
  playerBags[#playerBags + 1] = API.REAGENT_BAG
elseif NUM_REAGENT_BAGS > 0 then
  for i = 1, NUM_REAGENT_BAGS do playerBags[#playerBags + 1] = API.BACKPACK + NUM_BAGS + i end
end

-- Bank: retail-style character bank tabs when the enum names them, else the
-- classic bank container plus its bank bags. Account ("warband") tabs are
-- listed separately and are out of scope for v1.
local bankBags, accountBags = {}, {}
if BagIndex and BagIndex.CharacterBankTab_1 then
  for i = 1, 20 do
    local id = BagIndex["CharacterBankTab_" .. i]
    if type(id) ~= "number" then break end
    bankBags[#bankBags + 1] = id
  end
  for i = 1, 20 do
    local id = BagIndex["AccountBankTab_" .. i]
    if type(id) ~= "number" then break end
    accountBags[#accountBags + 1] = id
  end
else
  if API.LEGACY_BANK then bankBags[#bankBags + 1] = API.LEGACY_BANK end
  local numBankBags = tonumber(_G.NUM_BANKBAGSLOTS) or 0
  for i = 1, numBankBags do bankBags[#bankBags + 1] = NUM_BAGS + NUM_REAGENT_BAGS + i end
end

-- Copies, so callers can't change the lists.
local function copy(t) local c = {} for i, v in ipairs(t) do c[i] = v end return c end
function API.PlayerBags() return copy(playerBags) end
function API.BankBags() return copy(bankBags) end
function API.AccountBankBags() return copy(accountBags) end

function API.IsReagentBag(bag) return API.REAGENT_BAG ~= nil and bag == API.REAGENT_BAG end
function API.IsKeyring(bag) return API.KEYRING ~= nil and bag == API.KEYRING end

---------------------------------------------------------------------------
-- Container reads
---------------------------------------------------------------------------
-- Number of slots in a bag (0 when the bag is missing, closed or unreadable).
function API.NumSlots(bag)
  local n = API.Plain(try(GetNumSlots, bag))
  if type(n) ~= "number" or n < 0 then return 0 end
  return n
end

function API.NumFreeSlots(bag)
  local n = API.Plain(try(GetFreeSlotsFn, bag))
  if type(n) ~= "number" then return nil end
  return n
end

function API.BagName(bag)
  return API.Plain(try(GetBagNameFn, bag))
end

-- Field names of C_Container.GetContainerItemInfo, also used for the legacy
-- multi-return so both clients give the same table.
local function readLegacy(bag, slot)
  local ok, icon, count, locked, quality, readable, lootable, link, filtered, noValue, itemID, bound =
    pcall(GetItemInfoLegacy, bag, slot)
  if not ok or icon == nil then return nil end
  return {
    iconFileID = icon, stackCount = count, isLocked = locked, quality = quality, isReadable = readable,
    hasLoot = lootable, hyperlink = link, isFiltered = filtered, hasNoValue = noValue, itemID = itemID,
    isBound = bound,
  }
end

local SLOT_FIELDS = {
  -- our name, client field
  { "icon", "iconFileID" }, { "count", "stackCount" }, { "locked", "isLocked" }, { "quality", "quality" },
  { "readable", "isReadable" }, { "lootable", "hasLoot" }, { "link", "hyperlink" }, { "filtered", "isFiltered" },
  { "noValue", "hasNoValue" }, { "itemID", "itemID" }, { "bound", "isBound" },
}
API.SLOT_FIELDS = SLOT_FIELDS

-- One slot as a plain table, or nil when it's empty. Secret fields are left
-- out and counted in .secrets, so nothing secret is ever stored.
--   { bag, slot, itemID, link, icon, count, quality, locked, bound,
--     noValue, readable, lootable, filtered, secrets }
function API.ReadSlot(bag, slot)
  local raw
  if GetItemInfoTable then
    local ok, v = pcall(GetItemInfoTable, bag, slot)
    if ok and type(v) == "table" then raw = v end
  elseif GetItemInfoLegacy then
    raw = readLegacy(bag, slot)
  end
  if not raw then return nil end
  local rec = { bag = bag, slot = slot, secrets = 0 }
  for _, f in ipairs(SLOT_FIELDS) do
    local v = raw[f[2]]
    if API.IsSecret(v) then
      rec.secrets = rec.secrets + 1
    else
      rec[f[1]] = v
    end
  end
  if rec.itemID == nil and type(rec.link) == "string" then
    rec.itemID = tonumber(rec.link:match("item:(%d+)"))
  end
  if rec.itemID == nil and rec.link == nil then return nil end
  rec.count = tonumber(rec.count) or 1
  return rec
end

-- { isQuestItem, questID, isActive } (all may be nil).
function API.QuestInfo(bag, slot)
  if GetQuestInfoTable then
    local ok, v = pcall(GetQuestInfoTable, bag, slot)
    if ok and type(v) == "table" then
      return { isQuestItem = API.Plain(v.isQuestItem), questID = API.Plain(v.questID), isActive = API.Plain(v.isActive) }
    end
  elseif GetQuestInfoLegacy then
    local ok, isQuest, questID, isActive = pcall(GetQuestInfoLegacy, bag, slot)
    if ok then return { isQuestItem = API.Plain(isQuest), questID = API.Plain(questID), isActive = API.Plain(isActive) } end
  end
  return nil
end

-- start, duration, enable (raw: may be secret; pass straight to a Cooldown).
function API.ItemCooldown(bag, slot)
  if not GetCooldownFn then return nil end
  local ok, start, duration, enable = pcall(GetCooldownFn, bag, slot)
  if not ok then return nil end
  return start, duration, enable
end

function API.IsNewItem(bag, slot)
  return API.Plain(try(IsNewItemFn, bag, slot)) == true
end

local RemoveNewItemFn = fn("C_NewItems.RemoveNewItem")
function API.RemoveNewItem(bag, slot)
  if RemoveNewItemFn then pcall(RemoveNewItemFn, bag, slot) end
end

---------------------------------------------------------------------------
-- Item data (may be uncached right after login; API.RequestItem asks the
-- client to load it and Core refreshes on GET_ITEM_INFO_RECEIVED).
---------------------------------------------------------------------------
-- Plain table of the parts NyteBags uses, or nil when not cached yet.
--   { name, quality, itemLevel, reqLevel, type, subType, maxStack, equipLoc,
--     sellPrice, classID, subclassID, bindType, isReagent }
function API.ItemDetails(linkOrID)
  if not GetItemInfoFn or linkOrID == nil then return nil end
  local ok, name, _, quality, ilvl, reqLevel, itype, subType, maxStack, equipLoc, _, sellPrice, classID,
    subclassID, bindType, _, _, isReagent = pcall(GetItemInfoFn, linkOrID)
  if not ok or name == nil then return nil end
  return {
    name = API.Plain(name), quality = API.Plain(quality), itemLevel = API.Plain(ilvl), reqLevel = API.Plain(reqLevel),
    type = API.Plain(itype), subType = API.Plain(subType), maxStack = API.Plain(maxStack),
    equipLoc = API.Plain(equipLoc), sellPrice = API.Plain(sellPrice), classID = API.Plain(classID),
    subclassID = API.Plain(subclassID), bindType = API.Plain(bindType), isReagent = API.Plain(isReagent),
  }
end

-- Instant (always cached) type info: classID, subclassID, equipLoc.
function API.ItemClass(linkOrID)
  if not GetItemInfoInstantFn or linkOrID == nil then return nil end
  local ok, _, _, _, equipLoc, _, classID, subclassID = pcall(GetItemInfoInstantFn, linkOrID)
  if not ok then return nil end
  return API.Plain(classID), API.Plain(subclassID), API.Plain(equipLoc)
end

-- Item level of the item actually in this slot (upgrades, scaling), falling
-- back to the link's detailed level, then the base level.
function API.ItemLevel(bag, slot, link)
  if GetCurrentIlvlFn and ItemLocation and ItemLocation.CreateFromBagAndSlot then
    local ok, loc = pcall(ItemLocation.CreateFromBagAndSlot, ItemLocation, bag, slot)
    if ok and loc then
      local lvl = API.Plain(try(GetCurrentIlvlFn, loc))
      if type(lvl) == "number" and lvl > 0 then return lvl, "current" end
    end
  end
  if link and GetDetailedIlvlFn then
    local lvl = API.Plain(try(GetDetailedIlvlFn, link))
    if type(lvl) == "number" and lvl > 0 then return lvl, "detailed" end
  end
  local d = link and API.ItemDetails(link)
  if d and type(d.itemLevel) == "number" and d.itemLevel > 0 then return d.itemLevel, "base" end
  return nil
end

-- Can this character wear the item (a weapon or armor link)?
--   nil      yes, or not known yet
--   "level"  not yet: the level is too low (or the armor type is learned later)
--   "no"     wrong armor or weapon type, class, skill...
-- Read from the game's own tooltip data, so it follows the client's rules.
local LATER = { WARRIOR = 4, PALADIN = 4, HUNTER = 3, SHAMAN = 3 } -- plate / mail from level 40
local LATER_LEVEL = 40
local wearCache = {}

function API.ClearWearCache() wearCache = {} end

-- field: the line's own true/false; without one, red text means not met.
local function unmet(field, color)
  field = API.Plain(field)
  if field ~= nil then return field == false end
  if type(color) ~= "table" then return false end
  local r, g = API.Plain(color.r), API.Plain(color.g)
  return type(r) == "number" and type(g) == "number" and r > 0.9 and g < 0.2
end

local function readWear(link)
  local get, types = fn("C_TooltipInfo.GetHyperlink"), Enum and Enum.TooltipDataLineType
  local req = Enum and Enum.TooltipDataUsageRequirementType
  if not (get and types and types.EquipSlot) then return nil, false end
  local data = get(link)
  if type(data) ~= "table" or type(data.lines) ~= "table" then return nil, false end
  local state, seen
  for _, line in ipairs(data.lines) do
    local t = API.Plain(line.type)
    if t == types.EquipSlot then
      seen = true
      if unmet(line.isValidInvSlot, line.leftColor) then return "no", true end
      if unmet(line.isValidItemType, line.rightColor) then
        local classID, subclassID = API.ItemClass(link)
        local level = API.PlayerLevel()
        if classID == 4 and level and level < LATER_LEVEL and LATER[API.PlayerClass() or ""] == subclassID then
          state = "level"
        else
          return "no", true
        end
      end
    elseif t ~= nil and t == types.UsageRequirement and req and unmet(line.usable, line.leftColor) then
      local r = API.Plain(line.requirementType)
      if r == req.Level then
        state = "level"
      elseif r ~= nil and (r == req.RaceClass or r == req.Faction or r == req.Skill or r == req.Reputation
        or r == req.PvPRank or r == req.Specialization) then
        return "no", true
      end
    end
  end
  return state, seen == true
end

function API.WearState(link)
  if type(link) ~= "string" then return nil end
  local c = wearCache[link]
  if c ~= nil then return c or nil end
  local ok, state, complete = pcall(readWear, link)
  if not ok then return nil end
  -- an item the client hasn't loaded yet has no slot line: ask again later
  if complete then wearCache[link] = state or false end
  return state
end

-- For the session log: "[Item name] no / level / ok" for gear seen so far.
function API.WearReport()
  local t = {}
  for link, state in pairs(wearCache) do t[#t + 1] = (link:match("%[.-%]") or "?") .. " " .. (state or "ok") end
  table.sort(t)
  return t
end

function API.PlayerLevel() return API.Plain(try(fn("UnitLevel"), "player")) end

-- "PALADIN"
function API.PlayerClass()
  local f = fn("UnitClass")
  if not f then return nil end
  local ok, _, class = pcall(f, "player")
  return ok and API.Plain(class) or nil
end

-- { [itemID] = count } of the gear being worn.
function API.WornItems()
  local get, t = fn("GetInventoryItemID"), {}
  for slot = 1, 19 do
    local id = API.Plain(try(get, "player", slot))
    if type(id) == "number" then t[id] = (t[id] or 0) + 1 end
  end
  return t
end

-- The quests being done now: { { id, title, text, items, repeatable }, ... }.
--   text   everything the log says about the quest, and the item it lets you use
--   items  objective lines that ask for an item ("0/8 Crag Coyote Fang")
-- Second result: false when the log couldn't be read in full.
function API.QuestLog()
  local num, info = fn("C_QuestLog.GetNumQuestLogEntries"), fn("C_QuestLog.GetInfo")
  if not (num and info) then return {}, false end
  local ok, entries, total = pcall(num)
  entries, total = API.Plain(entries), API.Plain(total)
  if not ok or type(entries) ~= "number" or type(total) ~= "number" then return {}, false end
  local list = {}
  for i = 1, entries do
    local q = try(info, i)
    local id = type(q) == "table" and not API.Plain(q.isHeader) and API.Plain(q.questID)
    if type(id) == "number" and id > 0 then
      local parts, items = { API.Plain(q.title) or "" }, {}
      for _, o in ipairs(try(fn("C_QuestLog.GetQuestObjectives"), id) or {}) do
        local text = API.Plain(o.text)
        if type(text) == "string" then
          parts[#parts + 1] = text
          if API.Plain(o.type) == "item" then items[#items + 1] = text end
        end
      end
      local getText = fn("GetQuestLogQuestText")
      if getText then
        local okT, description, objectives = pcall(getText, i)
        if okT then
          parts[#parts + 1] = API.Plain(description) or ""
          parts[#parts + 1] = API.Plain(objectives) or ""
        end
      end
      parts[#parts + 1] = API.Plain(try(fn("GetQuestLogSpecialItemInfo"), i)) or ""
      list[#list + 1] = { id = id, title = parts[1], text = table.concat(parts, "\n"), items = items,
        repeatable = API.Plain(try(fn("C_QuestLog.IsRepeatableQuest"), id)) == true }
    end
  end
  return list, #list >= total
end

-- Turned in (and not picked up again).
function API.QuestFinished(id)
  return API.Plain(try(fn("C_QuestLog.IsOnQuest"), id)) == false
    and API.Plain(try(fn("C_QuestLog.IsQuestFlaggedCompleted"), id)) == true
end

-- Calls f(tooltip, itemID) whenever the main or a chat-link tooltip shows an item.
function API.OnItemTooltip(f)
  local add, types = fn("TooltipDataProcessor.AddTooltipPostCall"), Enum and Enum.TooltipDataType
  if not (add and types and types.Item) then return false end
  add(types.Item, function(tooltip, data)
    if tooltip ~= _G.GameTooltip and tooltip ~= _G.ItemRefTooltip then return end
    local id = type(data) == "table" and API.Plain(data.id) or nil
    if type(id) == "number" then f(tooltip, id) end
  end)
  return true
end

function API.RequestItem(itemID)
  if RequestItemFn and type(itemID) == "number" then pcall(RequestItemFn, itemID) end
end

function API.Money()
  return API.Plain(try(fn("GetMoney"))) or 0
end

---------------------------------------------------------------------------
-- Sorting (the client's own sort; Forever has C_Container.SortBags and
-- SortBankBags, so no custom sort is needed there)
---------------------------------------------------------------------------
local SortBagsFn = fn("C_Container.SortBags") or fn("SortBags")
local SortBankFn = fn("C_Container.SortBankBags") or fn("SortBankBags")

function API.CanSortBags() return SortBagsFn ~= nil end
function API.CanSortBank() return SortBankFn ~= nil end

-- true when the sort was started.
function API.SortBags()
  if not SortBagsFn then return false end
  return (pcall(SortBagsFn))
end

function API.SortBank()
  if not SortBankFn then return false end
  return (pcall(SortBankFn))
end

-- Ends the bank interaction (the server then sends BANKFRAME_CLOSED).
local CloseBankFn = fn("C_Bank.CloseBankFrame") or fn("CloseBankFrame")
function API.CloseBank()
  if CloseBankFn then pcall(CloseBankFn) end
end

-- Reagents into the character bank, the same call as the default bank's
-- "Deposit All Reagents" button. Returns true, or false + reason.
local AutoDepositFn = fn("C_Bank.AutoDepositItemsIntoBank")
local SupportsDepositFn = fn("C_Bank.DoesBankTypeSupportAutoDeposit")
local function characterBankType()
  local t = Enum and Enum.BankType and Enum.BankType.Character
  return type(t) == "number" and t or 0
end

-- Has this bank bag slot been bought? (Only known at a banker.)
function API.OwnsBankSlot(bag)
  local n = API.Plain(try(fn("C_Bank.FetchNumPurchasedBankTabs"), characterBankType()))
  if type(n) ~= "number" then return false end
  for i, id in ipairs(bankBags) do
    if id == bag then return i <= n end
  end
  return false
end

-- The next bank bag slot for sale: cost in copper, can it be afforded.
-- nil when every slot is owned.
function API.BankSlotOffer()
  if API.Plain(try(fn("C_Bank.HasMaxBankTabs"), characterBankType())) == true then return nil end
  local d = try(fn("C_Bank.FetchNextPurchasableBankTabData"), characterBankType())
  if type(d) ~= "table" then return nil end
  local cost = API.Plain(d.tabCost)
  if type(cost) ~= "number" then return nil end
  return cost, API.Plain(d.canAfford) == true
end

-- A button that buys the next bank slot. Buying is restricted to Blizzard's
-- code, so this is Blizzard's own template for addons: its click opens the
-- game's confirmation with the price. Never set its OnClick.
function API.CreateBuyBankSlotButton(parent)
  local ok, b = pcall(_G.CreateFrame, "Button", nil, parent, "BankPanelPurchaseButtonScriptTemplate")
  if not ok or not b then return nil end
  b:SetAttribute("overrideBankType", characterBankType())
  return b
end

function API.CanDepositReagents()
  if not AutoDepositFn then return false end
  if not SupportsDepositFn then return true end
  local ok, yes = pcall(SupportsDepositFn, characterBankType())
  if not ok then return true end -- can't tell: let the click try
  return API.Plain(yes) ~= false
end

function API.DepositReagents()
  if not AutoDepositFn then return false, "no C_Bank.AutoDepositItemsIntoBank" end
  local ok, err = pcall(AutoDepositFn, characterBankType())
  if not ok then return false, tostring(err) end
  return true
end

---------------------------------------------------------------------------
-- Footer: tracked currencies (the ones the player picked to show on the
-- backpack). Each { name, quantity, icon }.
---------------------------------------------------------------------------
local BackpackCurrencyFn = fn("C_CurrencyInfo.GetBackpackCurrencyInfo")

function API.BackpackCurrencies()
  local list = {}
  if not BackpackCurrencyFn then return list end
  for i = 1, (tonumber(_G.MAX_WATCHED_TOKENS) or 3) do
    local ok, info = pcall(BackpackCurrencyFn, i)
    if not ok or type(info) ~= "table" then break end
    local qty, icon = API.Plain(info.quantity), API.Plain(info.iconFileID)
    if qty == nil and icon == nil then break end
    list[#list + 1] = { name = API.Plain(info.name), quantity = qty, icon = icon }
  end
  return list
end

---------------------------------------------------------------------------
-- Bag strip icons
---------------------------------------------------------------------------
local ContainerToInvFn = fn("C_Container.ContainerIDToInventoryID") or fn("ContainerIDToInventoryID")
local InvTextureFn = fn("GetInventoryItemTexture")
API.ICON_BACKPACK = "Interface\\Buttons\\Button-Backpack-Up"
API.ICON_KEYRING = "Interface\\Icons\\INV_Misc_Key_03"
API.ICON_EMPTY_BAG = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Bag"

API.ICON_BANK = "Interface\\Icons\\INV_Box_02"
-- The bank's own slots: the first bank container (tab 6 on Forever, which
-- holds the 48 main slots; 7-10 are the bank bags).
API.BANK_MAIN = bankBags[1]

-- Icon of the bag equipped in a bag slot (nil when the slot is empty).
function API.BagIcon(bag)
  if bag == API.BACKPACK then return API.ICON_BACKPACK end
  if API.BANK_MAIN ~= nil and bag == API.BANK_MAIN then return API.ICON_BANK end
  if API.IsKeyring(bag) then return API.ICON_KEYRING end
  local inv = API.Plain(try(ContainerToInvFn, bag))
  if type(inv) ~= "number" then return nil end
  return API.Plain(try(InvTextureFn, "player", inv))
end

---------------------------------------------------------------------------
-- Equipping and removing bags from the bag strip (the same calls as the
-- default bag bar). The game itself refuses a bag that isn't empty.
---------------------------------------------------------------------------
local PickupBagFn = fn("PickupBagFromSlot") or fn("C_Container.PickupBagFromSlot")
local PutItemInBagFn = fn("PutItemInBag") or fn("C_Container.PutItemInBag")
local CursorHasItemFn = fn("CursorHasItem")

-- Inventory slot of a removable bag (not the backpack, bank main or keyring).
function API.BagInvSlot(bag)
  if bag == API.BACKPACK or API.IsKeyring(bag) then return nil end
  if API.BANK_MAIN ~= nil and bag == API.BANK_MAIN then return nil end
  local inv = API.Plain(try(ContainerToInvFn, bag))
  return type(inv) == "number" and inv > 0 and inv or nil
end

-- A bank bag as the default bank addresses it: an item in the container
-- "Characterbanktab", slot 2 and up (slot 1 is the main bank).
local PickupItemFn = fn("C_Container.PickupContainerItem")
local function bankBagItem(bag)
  local holder = BagIndex and BagIndex.Characterbanktab
  if type(holder) ~= "number" or not PickupItemFn then return nil end
  for i = 2, #bankBags do
    if bankBags[i] == bag then return holder, i end
  end
end

function API.CanMoveBag(bag)
  return bankBagItem(bag) ~= nil or API.BagInvSlot(bag) ~= nil
end

function API.PickupBag(bag)
  local holder, slot = bankBagItem(bag)
  if holder then return (pcall(PickupItemFn, holder, slot)) end
  local inv = API.BagInvSlot(bag)
  if not (inv and PickupBagFn) then return false end
  return (pcall(PickupBagFn, inv))
end

function API.PutInBagSlot(bag)
  -- with a bag on the cursor the same call equips or swaps it
  local holder, slot = bankBagItem(bag)
  if holder then return (pcall(PickupItemFn, holder, slot)) end
  local inv = API.BagInvSlot(bag)
  if not (inv and PutItemInBagFn) then return false end
  return (pcall(PutItemInBagFn, inv))
end

function API.CursorHasItem()
  return CursorHasItemFn and API.Plain(try(CursorHasItemFn)) == true or false
end

---------------------------------------------------------------------------
-- Detection report
---------------------------------------------------------------------------
-- Every function the later milestones might use (true/false in info.functions).
API.FUNCTIONS = {
  -- container
  "C_Container.GetContainerNumSlots", "C_Container.GetContainerNumFreeSlots", "C_Container.GetContainerItemInfo",
  "C_Container.GetContainerItemLink", "C_Container.GetContainerItemID", "C_Container.GetContainerItemQuestInfo",
  "C_Container.GetContainerItemCooldown", "C_Container.GetBagName", "C_Container.UseContainerItem",
  "C_Container.PickupContainerItem", "C_Container.SplitContainerItem", "C_Container.SortBags",
  "C_Container.SortBankBags", "C_Container.SortReagentBankBags", "C_Container.SortAccountBankBags",
  "C_Container.SetSortBagsRightToLeft", "C_Container.GetSortBagsRightToLeft",
  "C_Container.SetInsertItemsLeftToRight", "C_Container.GetBagSlotFlag", "C_Container.SetBagSlotFlag",
  "C_Container.ContainerIDToInventoryID", "C_Container.IsContainerFiltered", "C_Container.GetContainerFreeSlots",
  "C_Container.ShowContainerSellCursor", "C_Container.IsBattlePayItem", "C_Container.GetItemCooldown",
  "C_Container.SetItemSearch", "C_Container.GetBackpackAutosortDisabled",
  -- legacy container globals
  "GetContainerNumSlots", "GetContainerItemInfo", "GetContainerItemLink", "SortBags", "SortBankBags",
  "UseContainerItem", "PickupContainerItem",
  -- items
  "C_Item.GetItemInfo", "GetItemInfo", "C_Item.GetItemInfoInstant", "C_Item.GetDetailedItemLevelInfo",
  "C_Item.GetCurrentItemLevel", "C_Item.GetItemQualityByID", "C_Item.RequestLoadItemDataByID",
  "C_Item.IsItemDataCachedByID", "C_Item.DoesItemExist", "C_Item.IsBound", "C_Item.GetItemLink",
  "C_Item.GetItemQuality", "C_Item.IsLocked", "C_NewItems.IsNewItem", "C_NewItems.RemoveNewItem",
  "C_NewItems.ClearAll", "C_Item.GetItemClassInfo", "GetItemClassInfo", "GetItemSubClassInfo",
  "C_Item.GetItemSubClassInfo",
  -- bank
  "C_Bank.CanViewBank", "C_Bank.FetchPurchasedBankTabData", "C_Bank.FetchNumPurchasedBankTabs",
  "C_Bank.CanPurchaseBankTab", "C_Bank.FetchNextPurchasableBankTabData", "C_Bank.HasMaxBankTabs", "C_Bank.AutoDepositItemsIntoBank",
  "C_Bank.CloseBankFrame", "CloseBankFrame", "GetNumBankSlots", "C_Bank.FetchBankLockedReason",
  "C_PlayerInteractionManager.IsInteractingWithNpcOfType",
  -- money, currency
  "GetMoney", "C_CurrencyInfo.GetBackpackCurrencyInfo", "GetBackpackCurrencyInfo",
  "C_CurrencyInfo.GetCurrencyInfo", "GetCoinTextureString", "C_CurrencyInfo.GetCoinTextureString",
  -- merchant / junk
  "C_MerchantFrame.SellAllJunkItems", "C_MerchantFrame.GetNumJunkItems", "MerchantFrame_SellAllJunk",
  "C_MerchantFrame.IsSellAllJunkEnabled",
  -- Blizzard bag open/close functions (hooked in Milestone 2)
  "ToggleAllBags", "OpenAllBags", "CloseAllBags", "ToggleBackpack", "OpenBackpack", "CloseBackpack",
  "ToggleBag", "OpenBag", "CloseBag", "IsBagOpen", "ContainerFrame_GenerateFrame", "UpdateContainerFrameAnchors",
  "OpenAllBagsMatchingContext", "ContainerFrame_UpdateAll",
  -- misc
  "C_EventUtils.IsEventValid", "C_XMLUtil.GetTemplateInfo", "SetItemButtonTexture", "SetItemButtonCount",
  "SetItemButtonQuality", "SetItemButtonDesaturated", "SetItemButtonTextureVertexColor", "IsShiftKeyDown",
  "C_TooltipInfo.GetBagItem", "C_TooltipInfo.GetHyperlink", "TooltipDataProcessor.AddTooltipPostCall",
  "GetInventoryItemID", "C_QuestLog.GetInfo", "C_QuestLog.GetQuestObjectives", "C_QuestLog.IsOnQuest",
  "C_QuestLog.IsQuestFlaggedCompleted", "GetQuestLogQuestText", "GetQuestLogSpecialItemInfo", "CursorHasItem", "ClearCursor", "PickupBagFromSlot", "PutItemInBag",
  "C_Container.PickupBagFromSlot", "C_Container.PutItemInBag",
}

-- Blizzard frames worth knowing about (exists / protected).
API.FRAMES = {
  "ContainerFrameCombinedBags", "ContainerFrame1", "ContainerFrame2", "ContainerFrame6", "ContainerFrame13",
  "ContainerFrameContainer", "ContainerFrameSettingsManager", "BankFrame", "BankPanel", "AccountBankPanel",
  "BankSlotsFrame", "ReagentBankFrame", "BankFrameItem1", "MainMenuBarBackpackButton", "CharacterBag0Slot",
  "CharacterReagentBag0Slot", "BagsBar", "BagBarExpandToggle", "KeyRingButton", "MerchantFrame",
  "MailFrame", "BackpackTokenFrame", "BagItemSearchBox", "BagItemAutoSortButton", "BankItemSearchBox",
  "ContainerFrame1Item1",
}

-- Templates (looked up, never created: Milestone 2 decides which to use).
API.TEMPLATES = {
  "ContainerFrameItemButtonTemplate", "ItemButtonTemplate", "BankItemButtonGenericTemplate",
  "BankItemButtonBagTemplate", "BankPanelItemButtonTemplate", "ReagentBankItemButtonGenericTemplate",
  "ContainerFrameItemButtonMixin", "SecureActionButtonTemplate", "BackdropTemplate", "SearchBoxTemplate",
  "BagSearchBoxTemplate", "SmallMoneyFrameTemplate", "CooldownFrameTemplate",
}

-- Events the handoff lists plus their retail/classic alternatives.
API.EVENTS = {
  "BAG_UPDATE", "BAG_UPDATE_DELAYED", "BAG_UPDATE_COOLDOWN", "BAG_NEW_ITEMS_UPDATED", "BAG_CONTAINER_UPDATE",
  "BAG_SLOT_FLAGS_UPDATED", "BAG_OPEN", "BAG_CLOSED", "ITEM_LOCK_CHANGED", "ITEM_LOCKED", "ITEM_UNLOCKED",
  "PLAYERBANKSLOTS_CHANGED", "PLAYERBANKBAGSLOTS_CHANGED", "PLAYERREAGENTBANKSLOTS_CHANGED",
  "PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED", "BANK_TABS_CHANGED", "BANK_TAB_SETTINGS_UPDATED",
  "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "BANK_BAG_SLOT_FLAGS_UPDATED",
  "PLAYER_INTERACTION_MANAGER_FRAME_SHOW", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE",
  "MERCHANT_SHOW", "MERCHANT_CLOSED", "MAIL_SHOW", "MAIL_CLOSED", "INVENTORY_SEARCH_UPDATE",
  "PLAYER_MONEY", "CURRENCY_DISPLAY_UPDATE", "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_LOG_UPDATE",
  "GET_ITEM_INFO_RECEIVED", "ITEM_DATA_LOAD_RESULT", "UNIT_INVENTORY_CHANGED", "PLAYER_EQUIPMENT_CHANGED",
  "AUCTION_HOUSE_SHOW", "TRADE_SHOW", "TRADE_CLOSED", "USE_COMBINED_BAGS_CHANGED",
  "QUEST_TURNED_IN", "PLAYER_LEVEL_UP", "SKILL_LINES_CHANGED", "PLAYER_LOGOUT",
  "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN", "UI_ERROR_MESSAGE",
}

-- Namespaces whose full function list is saved (to spot anything unexpected).
API.NAMESPACES = { "C_Container", "C_Bank", "C_NewItems", "C_Item", "C_MerchantFrame" }

local function isEventValid(scratch, event)
  local check = fn("C_EventUtils.IsEventValid")
  if check then
    local ok, v = pcall(check, event)
    if ok then return v == true end
  end
  local ok = pcall(scratch.RegisterEvent, scratch, event)
  if ok then pcall(scratch.UnregisterEvent, scratch, event) end
  return ok
end

-- Runs once (out of combat). Returns the report and fills API.has.
function API.Detect()
  local info = { errors = {}, functions = {}, frames = {}, templates = {}, events = {}, namespaces = {}, constants = {} }
  local function guard(label, f)
    local ok, err = pcall(f)
    if not ok then info.errors[#info.errors + 1] = label .. ": " .. string.sub(tostring(err), 1, 160) end
  end

  guard("client", function()
    local version, build, date, interface = _G.GetBuildInfo()
    info.client = { version = version, build = build, date = date, interface = interface,
      projectId = _G.WOW_PROJECT_ID }
  end)

  for _, path in ipairs(API.FUNCTIONS) do info.functions[path] = fn(path) ~= nil end

  guard("frames", function()
    for _, name in ipairs(API.FRAMES) do
      local f = _G[name]
      if type(f) == "table" then
        local protected = f.IsProtected and select(1, f:IsProtected()) or false
        local kind = f.GetObjectType and f:GetObjectType() or "?"
        info.frames[name] = kind .. (protected and " protected" or "")
      else
        info.frames[name] = false
      end
    end
  end)

  guard("templates", function()
    local getInfo = fn("C_XMLUtil.GetTemplateInfo")
    for _, name in ipairs(API.TEMPLATES) do
      if getInfo then
        local ok, t = pcall(getInfo, name)
        info.templates[name] = (ok and type(t) == "table") and (t.type or "yes") or false
      else
        info.templates[name] = (type(_G[name]) == "table") and "mixin" or "unknown"
      end
    end
  end)

  guard("events", function()
    local scratch = _G.CreateFrame("Frame")
    for _, ev in ipairs(API.EVENTS) do info.events[ev] = isEventValid(scratch, ev) end
  end)

  guard("namespaces", function()
    for _, ns in ipairs(API.NAMESPACES) do
      local t = _G[ns]
      if type(t) == "table" then
        local names = {}
        for k, v in pairs(t) do if type(v) == "function" then names[#names + 1] = k end end
        table.sort(names)
        info.namespaces[ns] = table.concat(names, " ")
      else
        info.namespaces[ns] = false
      end
    end
  end)

  guard("constants", function()
    local c = info.constants
    for _, name in ipairs({ "NUM_BAG_SLOTS", "NUM_BAG_FRAMES", "NUM_REAGENTBAG_SLOTS", "NUM_REAGENTBAG_FRAMES",
      "NUM_BANKBAGSLOTS", "NUM_BANKGENERIC_SLOTS", "BACKPACK_CONTAINER", "BANK_CONTAINER", "KEYRING_CONTAINER",
      "REAGENTBANK_CONTAINER", "NUM_CONTAINER_FRAMES", "MAX_CONTAINER_ITEMS", "NUM_TOTAL_EQUIPPED_BAG_SLOTS" }) do
      local v = _G[name]
      c[name] = (type(v) == "number" or type(v) == "string") and v or false
    end
    if BagIndex then
      local bi = {}
      for k, v in pairs(BagIndex) do if type(v) == "number" then bi[k] = v end end
      c["Enum.BagIndex"] = bi
    else
      c["Enum.BagIndex"] = false
    end
    local pit = _G.Enum and _G.Enum.PlayerInteractionType
    c["Enum.PlayerInteractionType.Banker"] = pit and pit.Banker or false
    c["Enum.PlayerInteractionType.Merchant"] = pit and pit.Merchant or false
    c["Enum.PlayerInteractionType.MailInfo"] = pit and pit.MailInfo or false
    local cvar = fn("C_CVar.GetCVar") or fn("GetCVar")
    c.cvar_combinedBags = cvar and try(cvar, "combinedBags") or false
    c.cvar_sortBagsRightToLeft = cvar and try(cvar, "sortBagsRightToLeft") or false
    c.cvar_insertItemsLeftToRight = cvar and try(cvar, "insertItemsLeftToRight") or false
  end)

  info.bags = { player = copy(playerBags), bank = copy(bankBags), account = copy(accountBags),
    keyring = API.KEYRING or false, reagent = API.REAGENT_BAG or false, legacyBank = API.LEGACY_BANK or false }

  local f, ev, has = info.functions, info.events, {}
  has.containerTable = f["C_Container.GetContainerItemInfo"] == true
  has.containerLegacy = f["GetContainerItemInfo"] == true
  has.reagentBag = API.REAGENT_BAG ~= nil
  has.keyring = API.KEYRING ~= nil
  has.bankTabs = #accountBags > 0 or (BagIndex ~= nil and BagIndex.CharacterBankTab_1 ~= nil)
  has.accountBank = #accountBags > 0
  has.sortBags = f["C_Container.SortBags"] or f["SortBags"] or false
  has.sortBank = f["C_Container.SortBankBags"] or f["SortBankBags"] or false
  has.currentItemLevel = f["C_Item.GetCurrentItemLevel"] and ItemLocation ~= nil or false
  has.questInfo = f["C_Container.GetContainerItemQuestInfo"] or false
  has.newItems = f["C_NewItems.IsNewItem"] or false
  has.backpackCurrency = f["C_CurrencyInfo.GetBackpackCurrencyInfo"] or f["GetBackpackCurrencyInfo"] or false
  has.sellJunkApi = f["C_MerchantFrame.SellAllJunkItems"] or false
  has.itemButtonTemplate = info.templates.ContainerFrameItemButtonTemplate or false
  has.combinedBagsFrame = info.frames.ContainerFrameCombinedBags ~= false
  has.bankFrameEvents = ev.BANKFRAME_OPENED == true
  has.interactionEvents = ev.PLAYER_INTERACTION_MANAGER_FRAME_SHOW == true
  has.searchEvent = ev.INVENTORY_SEARCH_UPDATE == true
  info.has = has
  API.has = has
  API.info = info
  return info
end

API.has = {}
