-- Categories.lua: which section an item goes in when the window shows
-- categories. Only the layout uses this; a button always stays on its own
-- bag and slot.
--
-- Rules, first match wins:
--   1. the player's choice for this item (Alt + right-click an item)
--   2. keyring slots                          -> Keys
--   3. grey items worth money                 -> Junk
--   4. quest items (item class or quest info) -> Quest
--   5. weapons and armor                      -> Equipment
--   6. consumables                            -> Consumables
--   7. trade goods, reagents, recipes         -> Trade Goods
--   8. everything else                        -> Misc
-- Empty slots get their own section at the end ("Empty").
--
-- Saved per profile: categoryOverrides[itemID] = name, customCategories = { names }.
local _, NB = ...
local API, Inv = NB.API, NB.Inventory
local Cat = {}
NB.Categories = Cat

Cat.BUILTIN = { "Equipment", "Consumables", "Trade Goods", "Quest", "Misc", "Keys", "Junk" }
Cat.EMPTY = "Empty"
-- Sections the player can pick for an item (Keys and Empty follow the slot).
Cat.PICKABLE = { "Equipment", "Consumables", "Trade Goods", "Quest", "Misc", "Junk" }

local CLASS = { CONSUMABLE = 0, WEAPON = 2, ARMOR = 4, REAGENT = 5, TRADEGOODS = 7, RECIPE = 9, QUEST = 12, KEY = 13 }

local function profile() return (NB.db and NB.db.profile) or {} end

local function overrides()
  local p = profile()
  if type(p.categoryOverrides) ~= "table" then p.categoryOverrides = {} end
  return p.categoryOverrides
end

local function customs()
  local p = profile()
  if type(p.customCategories) ~= "table" then p.customCategories = {} end
  return p.customCategories
end

function Cat.Customs() return customs() end

-- Item class from the instant API (always cached), else the full details.
local function classOf(rec)
  local classID = API.ItemClass(rec.link or rec.itemID)
  if classID == nil then
    local d = Inv.Details(rec)
    classID = d and d.classID
  end
  return classID
end

local function isKnown(name)
  for _, n in ipairs(Cat.BUILTIN) do if n == name then return true end end
  for _, n in ipairs(customs()) do if n == name then return true end end
  return false
end

-- Section name for a slot record (nil record = empty slot).
function Cat.Of(rec)
  if not rec then return Cat.EMPTY end
  local o = rec.itemID and overrides()[rec.itemID]
  if o and isKnown(o) then return o end
  if API.IsKeyring(rec.bag) then return "Keys" end
  if rec.quality == 0 and not rec.noValue then return "Junk" end
  local classID = classOf(rec)
  if classID == CLASS.QUEST then return "Quest" end
  local q = API.QuestInfo(rec.bag, rec.slot)
  if q and (q.isQuestItem or q.questID) then return "Quest" end
  if classID == CLASS.WEAPON or classID == CLASS.ARMOR then return "Equipment" end
  if classID == CLASS.CONSUMABLE then return "Consumables" end
  if classID == CLASS.TRADEGOODS or classID == CLASS.REAGENT or classID == CLASS.RECIPE then return "Trade Goods" end
  return "Misc"
end

-- Section order: built-ins with the player's own before Misc, empty last.
function Cat.Order()
  local order = { "Equipment", "Consumables", "Trade Goods", "Quest" }
  for _, n in ipairs(customs()) do order[#order + 1] = n end
  order[#order + 1] = "Misc"
  order[#order + 1] = "Keys"
  order[#order + 1] = "Junk"
  order[#order + 1] = Cat.EMPTY
  return order
end

-- Empty slots of one "kind" of bag can't take every item (the reagent bag
-- takes reagents only), so collapsed empty slots are kept per kind.
local function emptyKind(bag)
  if API.IsReagentBag(bag) then return "reagent" end
  if API.IsKeyring(bag) then return "keyring" end
  return "normal"
end

-- Groups a model's slots into sections.
--   collapseEmpty: show one empty slot per bag kind, with the free count
-- Returns { { name, keys = {...}, emptyCounts = { [key] = n } }, ... } in
-- display order, without sections that have nothing in them.
function Cat.Sections(model, collapseEmpty)
  local byName = {}
  local emptyFirst, emptyCount = {}, {}
  for _, key in ipairs(model.order) do
    local rec = model.slots[key]
    local name = Cat.Of(rec)
    if name == Cat.EMPTY and collapseEmpty then
      local bag = tonumber(key:match("^(-?%d+):"))
      local kind = emptyKind(bag)
      emptyCount[kind] = (emptyCount[kind] or 0) + 1
      if not emptyFirst[kind] then
        emptyFirst[kind] = key
        byName[name] = byName[name] or {}
        table.insert(byName[name], key)
      end
    else
      byName[name] = byName[name] or {}
      table.insert(byName[name], key)
    end
  end
  local sections = {}
  for _, name in ipairs(Cat.Order()) do
    local keys = byName[name]
    if keys and #keys > 0 then
      local s = { name = name, keys = keys }
      if name == Cat.EMPTY and collapseEmpty then
        s.emptyCounts = {}
        for kind, key in pairs(emptyFirst) do s.emptyCounts[key] = emptyCount[kind] end
      end
      sections[#sections + 1] = s
    end
  end
  return sections
end

-- The player's choice for an item (nil = automatic).
function Cat.GetOverride(itemID)
  return itemID and overrides()[itemID]
end

function Cat.SetOverride(itemID, name)
  if type(itemID) ~= "number" then return end
  if name ~= nil and not isKnown(name) then return end
  overrides()[itemID] = name
end

-- Adds a category of the player's own. Returns its name, or nil + reason.
function Cat.AddCustom(name)
  name = type(name) == "string" and name:gsub("^%s+", ""):gsub("%s+$", "") or ""
  if name == "" then return nil, "empty name" end
  if #name > 24 then name = name:sub(1, 24) end
  if name == Cat.EMPTY or isKnown(name) then return name end
  table.insert(customs(), name)
  return name
end

-- Removes a category of the player's own; its items go back to automatic.
function Cat.RemoveCustom(name)
  local list = customs()
  for i, n in ipairs(list) do
    if n == name then
      table.remove(list, i)
      local o = overrides()
      for id, v in pairs(o) do if v == name then o[id] = nil end end
      return true
    end
  end
  return false
end

---------------------------------------------------------------------------
-- Alt + right-click menu: pick a category for this item (every stack of
-- the same item follows). A hook on the item button runs it after
-- Blizzard's own click code, which does nothing for Alt + right-click.
---------------------------------------------------------------------------
local menu
local ROW_W, ROW_H = 150, 20

local function NC() return NB.NC end

local function relayout()
  for _, w in ipairs({ NB.window, NB.bankWindow }) do
    if w then
      w.dirty = true
      if w:IsShown() then w:Refresh() end
    end
  end
end
Cat.Relayout = relayout

local function pick(name)
  if menu and menu.itemID then
    Cat.SetOverride(menu.itemID, name)
    relayout()
  end
  if menu then menu:Hide() end
end

local function buildMenu()
  local nc = NC()
  local f = nc:CreatePanel(UIParent, "NyteBagsCategoryMenu")
  f:SetFrameStrata("DIALOG")
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:Hide()
  f.title = nc:CreateText(f, "", "small", "accent")
  f.title:SetPoint("TOPLEFT", 8, -7)
  f.title:SetWidth(ROW_W)
  f.rows = {}
  local edit = CreateFrame("EditBox", "NyteBagsCategoryMenuNew", f)
  edit:SetHeight(ROW_H)
  edit:SetAutoFocus(false)
  edit:SetTextInsets(6, 6, 0, 0)
  nc:StyleFrame(edit, { bg = "bgAlt" })
  nc:StyleFont(edit, "small")
  edit.hint = nc:CreateText(edit, "New category...", "small", "textDim")
  edit.hint:SetPoint("LEFT", 6, 0)
  edit:SetScript("OnEditFocusGained", function(e) e.hint:Hide() end)
  edit:SetScript("OnEditFocusLost", function(e) e.hint:SetShown((e:GetText() or "") == "") end)
  edit:SetScript("OnEscapePressed", function(e) e:ClearFocus() end)
  edit:SetScript("OnEnterPressed", function(e)
    local name = Cat.AddCustom(e:GetText())
    e:SetText("")
    e:ClearFocus()
    if name then pick(name) end
  end)
  f.edit = edit
  if UISpecialFrames then table.insert(UISpecialFrames, "NyteBagsCategoryMenu") end
  return f
end

local function row(i)
  local r = menu.rows[i]
  if not r then
    r = NC():CreateButton(menu, "", function(btn) pick(btn.categoryName) end, ROW_W)
    r:SetHeight(ROW_H)
    menu.rows[i] = r
  end
  return r
end

function Cat.ShowMenu(button)
  local key = button and button.nyteKey
  local w = (NB.bankWindow and NB.bankWindow.shownKeys[key] and NB.bankWindow) or NB.window
  local rec = w and w.model.slots[key]
  if not rec or not rec.itemID then return end
  menu = menu or buildMenu()
  menu.itemID = rec.itemID
  local d = Inv.Details(rec)
  menu.title:SetText((d and d.name) or (rec.link and rec.link:match("%[(.-)%]")) or "Item")
  local current = Cat.GetOverride(rec.itemID)
  local names = {}
  for _, n in ipairs(Cat.PICKABLE) do names[#names + 1] = n end
  for _, n in ipairs(customs()) do names[#names + 1] = n end
  local y = -24
  local i = 0
  local auto = row(1)
  auto.categoryName = nil
  auto:SetLabel("Automatic")
  auto.nyteSelected = current == nil
  auto:NyteRefresh()
  auto:ClearAllPoints()
  auto:SetPoint("TOPLEFT", 8, y)
  auto:Show()
  y = y - ROW_H - 2
  i = 1
  for _, n in ipairs(names) do
    i = i + 1
    local r = row(i)
    r.categoryName = n
    r:SetLabel(n)
    r.nyteSelected = current == n
    r:NyteRefresh()
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", 8, y)
    r:Show()
    y = y - ROW_H - 2
  end
  for j = i + 1, #menu.rows do menu.rows[j]:Hide() end
  menu.edit:ClearAllPoints()
  menu.edit:SetPoint("TOPLEFT", 8, y - 2)
  menu.edit:SetWidth(ROW_W)
  menu.edit:SetText("")
  menu.edit.hint:Show()
  menu:SetSize(ROW_W + 16, -y + ROW_H + 12)
  menu:ClearAllPoints()
  menu:SetPoint("TOPLEFT", button, "BOTTOMRIGHT", 2, 0)
  menu:Show()
end

function Cat.HideMenu()
  if menu then menu:Hide() end
end

-- Hooked onto every item button's OnClick (see ItemButton.lua).
function Cat.OnItemClick(button, mouseButton)
  if mouseButton == "RightButton" and IsAltKeyDown and IsAltKeyDown() then
    Cat.ShowMenu(button)
  end
end
