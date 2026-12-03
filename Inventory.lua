-- Inventory.lua: the item model. One model per window (bags, bank). It keeps
-- every slot of its bags in a flat list keyed "bag:slot", rescans only the
-- bags marked dirty, and tells listeners exactly which slots changed, so the
-- window can update those buttons instead of rebuilding the grid.
--
--   local m = NB.Inventory.New("bags", NB.API.PlayerBags)
--   m:OnChange(function(model, changedKeys, layoutChanged) ... end)
--   m:MarkDirty(bag) ... m:Flush()      -- on BAG_UPDATE / BAG_UPDATE_DELAYED
--   m:ScanAll()                         -- first fill, bank open
--   for _, key in ipairs(m.order) do local rec = m.slots[key] ... end
--
-- A slot record is API.ReadSlot's plain table (nil for an empty slot).
local _, NB = ...
local API = NB.API
local Inv = {}
NB.Inventory = Inv

local Model = {}
Model.__index = Model

-- Fields compared to decide whether a slot's button needs an update.
local DIFF_FIELDS = { "itemID", "link", "count", "locked", "quality", "icon", "bound", "filtered", "noValue", "lootable" }

function Inv.Key(bag, slot)
  return bag .. ":" .. slot
end

-- Item details are cached per link (they never change for a given link).
local detailCache, pendingItems = {}, {}

-- API.ItemDetails with a cache; when the client hasn't loaded the item yet it
-- asks for it and returns nil (GET_ITEM_INFO_RECEIVED -> Inv.ItemLoaded).
function Inv.Details(rec)
  if not rec then return nil end
  local id = rec.link or rec.itemID
  if id == nil then return nil end
  local d = detailCache[id]
  if d then return d end
  d = API.ItemDetails(id)
  if d then
    detailCache[id] = d
    return d
  end
  if rec.itemID then
    pendingItems[rec.itemID] = true
    API.RequestItem(rec.itemID)
  end
  return nil
end

function Inv.IsPending(itemID)
  return pendingItems[itemID] == true
end

local models = {}

-- Called on GET_ITEM_INFO_RECEIVED: every model refreshes the slots that hold
-- this item (their details just became available).
function Inv.ItemLoaded(itemID)
  if not pendingItems[itemID] then return end
  pendingItems[itemID] = nil
  for _, m in ipairs(models) do
    local changed = {}
    for _, key in ipairs(m.order) do
      local rec = m.slots[key]
      if rec and rec.itemID == itemID then changed[#changed + 1] = key end
    end
    if #changed > 0 then m:Notify(changed, false) end
  end
end

function Inv.New(kind, bagsFn)
  local m = setmetatable({
    kind = kind,
    bagsFn = bagsFn,
    bagList = {},     -- bag IDs, display order
    sizes = {},       -- bag -> slot count
    slots = {},       -- "bag:slot" -> record (absent = empty slot)
    order = {},       -- every "bag:slot" key, display order (empty slots too)
    dirty = {},       -- bag -> true
    listeners = {},
    available = true, -- bank: false while the bank is closed (contents are the last seen)
    scans = 0,
  }, Model)
  models[#models + 1] = m
  return m
end

-- Remembers this model in `store` (a SavedVariables table): what was saved
-- last time is loaded, and from then on the saved tables ARE the model's, so
-- the client writes the current contents at logout.
function Model:Persist(store)
  if type(store.sizes) ~= "table" or type(store.slots) ~= "table" then store.sizes, store.slots = {}, {} end
  self.sizes, self.slots = store.sizes, store.slots
  for _, rec in pairs(self.slots) do rec.locked = nil end
  self.bagList = self.bagsFn()
  self:RebuildOrder()
end

function Model:OnChange(fn)
  self.listeners[#self.listeners + 1] = fn
end

function Model:Notify(changedKeys, layoutChanged)
  for _, fn in ipairs(self.listeners) do
    local ok, err = pcall(fn, self, changedKeys, layoutChanged)
    if not ok and NB.ReportError then NB.ReportError("inventory listener", err) end
  end
end

function Model:Owns(bag)
  return self.sizes[bag] ~= nil
end

local function differs(a, b)
  if (a == nil) ~= (b == nil) then return true end
  if a == nil then return false end
  for _, f in ipairs(DIFF_FIELDS) do
    if a[f] ~= b[f] then return true end
  end
  return false
end

-- Rescans one bag; appends changed keys. Returns true when its size changed.
function Model:ScanBag(bag, changed)
  local size = API.NumSlots(bag)
  local old = self.sizes[bag] or 0
  local resized = size ~= old
  for slot = 1, math.max(size, old) do
    local key = Inv.Key(bag, slot)
    local rec = (slot <= size) and API.ReadSlot(bag, slot) or nil
    if differs(self.slots[key], rec) or (resized and slot > size) then
      self.slots[key] = rec
      changed[#changed + 1] = key
    elseif rec and self.slots[key] then
      -- same item: keep the old table so listeners can hold on to it, but
      -- copy fields that aren't diffed (they can't change the button).
      self.slots[key].secrets = rec.secrets
    end
  end
  self.sizes[bag] = size
  return resized
end

function Model:RebuildOrder()
  local order = {}
  for _, bag in ipairs(self.bagList) do
    for slot = 1, self.sizes[bag] or 0 do order[#order + 1] = Inv.Key(bag, slot) end
  end
  self.order = order
end

-- Full scan of every bag (first fill, bank open, bag list change).
function Model:ScanAll()
  self.bagList = self.bagsFn()
  local changed, resized = {}, false
  local seen = {}
  for _, bag in ipairs(self.bagList) do
    seen[bag] = true
    if self:ScanBag(bag, changed) then resized = true end
  end
  -- bags that left the list (shouldn't happen, but keep the model clean)
  for bag in pairs(self.sizes) do
    if not seen[bag] then
      for slot = 1, self.sizes[bag] do
        local key = Inv.Key(bag, slot)
        if self.slots[key] then changed[#changed + 1] = key end
        self.slots[key] = nil
      end
      self.sizes[bag] = nil
      resized = true
    end
  end
  self.dirty = {}
  self.scans = self.scans + 1
  if resized or #self.order == 0 then self:RebuildOrder() end
  self:Notify(changed, resized)
  return changed, resized
end

function Model:MarkDirty(bag)
  if self.sizes[bag] ~= nil then self.dirty[bag] = true end
end

function Model:MarkAllDirty()
  for bag in pairs(self.sizes) do self.dirty[bag] = true end
end

function Model:HasDirty()
  return next(self.dirty) ~= nil
end

-- Rescans the dirty bags only. Returns changed keys, layoutChanged.
function Model:Flush()
  if not next(self.dirty) then return {}, false end
  local changed, resized = {}, false
  for _, bag in ipairs(self.bagList) do
    if self.dirty[bag] and self:ScanBag(bag, changed) then resized = true end
  end
  self.dirty = {}
  self.scans = self.scans + 1
  if resized then self:RebuildOrder() end
  if #changed > 0 or resized then self:Notify(changed, resized) end
  return changed, resized
end

-- used, total slots (optionally for one bag).
function Model:Counts(bag)
  local used, total = 0, 0
  for _, b in ipairs(self.bagList) do
    if bag == nil or b == bag then
      local size = self.sizes[b] or 0
      total = total + size
      for slot = 1, size do
        if self.slots[Inv.Key(b, slot)] then used = used + 1 end
      end
    end
  end
  return used, total
end

-- Non-empty records in display order.
function Model:Items()
  local list = {}
  for _, key in ipairs(self.order) do
    local rec = self.slots[key]
    if rec then list[#list + 1] = rec end
  end
  return list
end
