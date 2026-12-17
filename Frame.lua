-- Frame.lua: a bag window (the bag window now, the bank window in
-- Milestone 4: same code, different model). It shows the model's slots as
-- item buttons and follows the model's change reports:
--   * slots changed      -> only those buttons are redrawn
--   * bags resized/added -> the grid is laid out again
--   * hidden             -> changes are remembered and applied on show
-- Nothing here is protected, so it can open, close and update in combat.
--
--   title bar   title, View, Sort, search box, close
--   bag strip   one button per bag: click = show only that bag, hover =
--               highlight it; the keyring button adds/removes the keyring
--   grid        the item buttons
--   footer      free/total slots, tracked currencies, gold
local _, NB = ...
local API, IB, Layout, Inv = NB.API, NB.ItemButton, NB.Layout, NB.Inventory
local Window = {}
Window.__index = Window
NB.Window = Window

local TITLE_H, STRIP_H, FOOTER_H, EDGE = 26, 24, 22, 8
local STRIP_BUTTON = 20
local DIM = 0.25

local function NC() return NB.NC end

local function profile()
  return (NB.db and NB.db.profile) or {}
end

---------------------------------------------------------------------------
-- Search. Terms are separated by spaces and all must match:
--   text        part of the name, type, subtype or equip slot ("cloth", "head")
--   ilvl>N      gear item level (also <, >=, <=, =); weapons and armor only
--   leftover    quest items no current quest needs
---------------------------------------------------------------------------
local Search = {}
NB.Search = Search

local OPS = {
  [">"] = function(a, b) return a > b end, ["<"] = function(a, b) return a < b end,
  [">="] = function(a, b) return a >= b end, ["<="] = function(a, b) return a <= b end,
  ["="] = function(a, b) return a == b end,
}

-- "Cloth ilvl>=50" -> { {kind="text", text="cloth"}, {kind="ilvl", op=">=", n=50} }
function Search.Parse(text)
  local terms = {}
  for word in string.gmatch(string.lower(text or ""), "%S+") do
    local op, n = word:match("^i?lvl([<>=]=?)(%d+)$")
    if op and OPS[op] then
      terms[#terms + 1] = { kind = "ilvl", op = op, n = tonumber(n) }
    elseif word == "leftover" or word == "leftovers" then
      terms[#terms + 1] = { kind = "leftover" }
    else
      terms[#terms + 1] = { kind = "text", text = word }
    end
  end
  return terms
end

local function contains(hay, needle)
  return type(hay) == "string" and string.find(string.lower(hay), needle, 1, true) ~= nil
end

-- true when the slot record matches every term (an empty search matches all,
-- an empty slot matches only an empty search).
function Search.Matches(rec, terms)
  if #terms == 0 then return true end
  if not rec then return false end
  local d = Inv.Details(rec)
  for _, t in ipairs(terms) do
    if t.kind == "ilvl" then
      if not d or (d.classID ~= 2 and d.classID ~= 4) then return false end
      local lvl = API.ItemLevel(rec.bag, rec.slot, rec.link)
      if not lvl or not OPS[t.op](lvl, t.n) then return false end
    elseif t.kind == "leftover" then
      if not NB.Leftovers.State(rec) then return false end
    else
      local slotName = d and d.equipLoc and d.equipLoc ~= "" and _G[d.equipLoc]
      local nameFromLink = type(rec.link) == "string" and rec.link:match("%[(.-)%]")
      if not (contains(d and d.name, t.text) or contains(nameFromLink, t.text) or contains(d and d.type, t.text)
        or contains(d and d.subType, t.text) or contains(slotName, t.text)) then
        return false
      end
    end
  end
  return true
end

---------------------------------------------------------------------------
-- Money
---------------------------------------------------------------------------
local COIN = {
  gold = "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:2:0|t",
  silver = "|TInterface\\MoneyFrame\\UI-SilverIcon:12:12:2:0|t",
  copper = "|TInterface\\MoneyFrame\\UI-CopperIcon:12:12:2:0|t",
}

local function group(n)
  local s = tostring(n)
  if _G.BreakUpLargeNumbers then
    local ok, v = pcall(_G.BreakUpLargeNumbers, n)
    if ok and type(v) == "string" then return v end
  end
  return s
end

function Window.FormatMoney(copper)
  copper = math.max(0, math.floor(tonumber(copper) or 0))
  local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
  local parts = {}
  if g > 0 then parts[#parts + 1] = group(g) .. COIN.gold end
  if g > 0 or s > 0 then parts[#parts + 1] = s .. COIN.silver end
  parts[#parts + 1] = c .. COIN.copper
  return table.concat(parts, " ")
end

---------------------------------------------------------------------------
-- Construction
---------------------------------------------------------------------------
-- opts: { name, title, kind }
function Window.New(model, opts)
  local nc = NC()
  local f = CreateFrame("Frame", opts.name, UIParent)
  f:Hide()
  f:SetFrameStrata("MEDIUM")
  f:SetToplevel(true)
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:SetMovable(true)
  f:RegisterForDrag("LeftButton")
  nc:StyleFrame(f)

  local w = setmetatable({ frame = f, model = model, kind = opts.kind, holders = {}, shownKeys = {},
    dirty = true, terms = {}, stripButtons = {}, headers = {}, keySection = {} }, Window)
  f.nyteWindow = w
  -- drag the window by any empty spot (title bar, edges, footer)
  f:SetScript("OnDragStart", function() w:StartDrag() end)
  f:SetScript("OnDragStop", function() w:StopDrag() end)

  -- title bar
  local title = nc:CreateText(f, opts.title or "Bags", "section", "accent")
  title:SetPoint("TOPLEFT", EDGE, -7)
  w.title = title
  local close = nc:CreateButton(f, "x", function() w:Hide() end, 20)
  close:SetHeight(18)
  close:SetPoint("TOPRIGHT", -4, -4)
  w.closeButton = close
  w:BuildViewButton()
  w:BuildSortButton()
  w:BuildSearch()
  w.titleButtons = { w.viewButton, w.sortButton }
  w:LayoutTitleBar()

  -- bag strip, slots, footer
  w.strip = CreateFrame("Frame", nil, f)
  w.strip:SetHeight(STRIP_BUTTON)
  w.content = CreateFrame("Frame", nil, f)
  w:BuildFooter()

  f:SetScript("OnShow", function() w:OnShow() end)
  f:SetScript("OnHide", function() w:OnHide() end)

  if opts.name and UISpecialFrames then table.insert(UISpecialFrames, opts.name) end

  model:OnChange(function(_, keys, layoutChanged) w:OnModelChange(keys, layoutChanged) end)
  w:ApplySettings()
  return w
end

function Window:BuildSortButton()
  local nc = NC()
  local b = nc:CreateButton(self.frame, "Sort", function() NB.Sort.Run(self.kind) end, 40)
  b:SetHeight(18)
  -- HookScript: SetScript would drop NyteCore's hover colors
  b:HookScript("OnEnter", function(btn)
    if not GameTooltip then return end
    GameTooltip:SetOwner(btn, "ANCHOR_TOP")
    GameTooltip:SetText("Sort")
    GameTooltip:AddLine("Uses the game's own Clean Up. Not during combat.", 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  b:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  b:SetShown(NB.Sort.Available(self.kind))
  self.sortButton = b
end

-- Flat grid <-> category sections (one setting for both windows).
function Window:BuildViewButton()
  local nc = NC()
  local b = nc:CreateButton(self.frame, "View", function()
    if NB.SetCategoryMode then NB.SetCategoryMode(not profile().categoryMode) end
  end, 40)
  b:SetHeight(18)
  b:HookScript("OnEnter", function(btn)
    if not GameTooltip then return end
    GameTooltip:SetOwner(btn, "ANCHOR_TOP")
    GameTooltip:SetText(profile().categoryMode and "Showing categories" or "Showing one grid")
    GameTooltip:AddLine("Click to switch between one grid and category sections.", 0.8, 0.8, 0.8, true)
    GameTooltip:AddLine("Alt + right-click an item to choose its category.", 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  b:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  self.viewButton = b
end

-- Title bar, left to right: title, buttons (View, Sort, ...), search, close.
-- Hidden buttons are skipped so the search box fills their space.
function Window:LayoutTitleBar()
  local prev, gap = self.title, 10
  for _, b in ipairs(self.titleButtons or {}) do
    if b:IsShown() then
      b:ClearAllPoints()
      b:SetPoint("LEFT", prev, "RIGHT", gap, 0)
      prev, gap = b, 4
    end
  end
  local h = self.searchHolder
  h:ClearAllPoints()
  h:SetPoint("LEFT", prev, "RIGHT", prev == self.title and 10 or 6, 0)
  h:SetPoint("RIGHT", self.closeButton, "LEFT", -6, 0)
end

function Window:BuildSearch()
  local nc = NC()
  local holder = CreateFrame("Frame", nil, self.frame)
  holder:SetHeight(18)
  nc:StyleFrame(holder, { bg = "bgAlt" })
  local e = CreateFrame("EditBox", (self.frame:GetName() or "NyteBagsWindow") .. "Search", holder)
  e:SetPoint("TOPLEFT", 1, -1)
  e:SetPoint("BOTTOMRIGHT", -1, 1)
  e:SetAutoFocus(false)
  e:SetTextInsets(6, 6, 0, 0)
  nc:StyleFont(e, "small")
  local hint = nc:CreateText(holder, "Search", "small", "textDim")
  hint:SetPoint("LEFT", 7, 0)
  e:SetScript("OnEscapePressed", function(box) box:ClearFocus() end)
  e:SetScript("OnEnterPressed", function(box) box:ClearFocus() end)
  e:SetScript("OnTextChanged", function(box) self:SetSearch(box:GetText()) end)
  e:SetScript("OnEditFocusGained", function() hint:Hide() end)
  e:SetScript("OnEditFocusLost", function(box)
    local t = box:GetText()
    hint:SetShown(t == nil or t == "")
  end)
  e:SetScript("OnEnter", function(box)
    if not GameTooltip then return end
    GameTooltip:SetOwner(box, "ANCHOR_TOP")
    GameTooltip:SetText("Search")
    GameTooltip:AddLine("Name, type or slot (cloth, potion, head).", 0.8, 0.8, 0.8, true)
    GameTooltip:AddLine("ilvl>50, ilvl<=30: item level of gear.", 0.8, 0.8, 0.8, true)
    GameTooltip:AddLine("leftover: quest items you may not need.", 0.8, 0.8, 0.8, true)
    GameTooltip:AddLine("Several words: all must match.", 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  e:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  self.searchBox, self.searchHint, self.searchHolder = e, hint, holder
end

function Window:BuildFooter()
  local nc = NC()
  self.footer = nc:CreateText(self.frame, "", "small", "textDim")
  self.footer:SetPoint("BOTTOMLEFT", EDGE, 7)
  self.money = nc:CreateText(self.frame, "", "small", "text")
  self.money:SetPoint("BOTTOMRIGHT", -EDGE, 7)
  self.money:SetJustifyH("RIGHT")
  self.currencies = nc:CreateText(self.frame, "", "small", "text")
  self.currencies:SetPoint("RIGHT", self.money, "LEFT", -12, 0)
  self.currencies:SetJustifyH("RIGHT")
  if self.kind == "bags" then
    local b = nc:CreateButton(self.frame, "Sell junk", function() if NB.Junk then NB.Junk.Sell("button") end end, 90)
    b:SetHeight(16)
    b:SetPoint("BOTTOMLEFT", EDGE, 4)
    b:HookScript("OnEnter", function(btn)
      if not GameTooltip or not NB.Junk then return end
      local list, value = NB.Junk.Find()
      GameTooltip:SetOwner(btn, "ANCHOR_TOP")
      GameTooltip:SetText("Sell junk")
      GameTooltip:AddLine(string.format("Sells %d grey item%s for about %s.", #list, #list == 1 and "" or "s",
        Window.FormatMoney(value)), 0.8, 0.8, 0.8, true)
      GameTooltip:Show()
    end)
    b:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    b:Hide()
    self.sellButton = b
  end
end

-- "Sell junk (N)" while a vendor is open and there's junk; the slot count
-- moves right of it.
function Window:UpdateSellButton()
  local b = self.sellButton
  if not b then return end
  local n = 0
  local open = NB.Junk and NB.Junk.IsMerchantOpen() or false
  local noValue = 0
  if open then
    local list
    list, _, noValue = NB.Junk.Find()
    n = #list
  end
  local show = n > 0
  if NB.Junk and open then
    local sig = n .. "/" .. noValue
    if sig ~= self.sellSig then
      NB.Junk.Trace("button " .. (show and "shown" or "hidden") .. " (" .. n .. " junk, " .. noValue .. " grey worth nothing)")
      self.sellSig = sig
    end
  end
  self.sellShown = show
  if show then b:SetLabel("Sell junk (" .. n .. ")") end
  b:SetShown(show)
  self.footer:ClearAllPoints()
  if show then
    self.footer:SetPoint("LEFT", b, "RIGHT", 8, 0)
  else
    self.footer:SetPoint("BOTTOMLEFT", EDGE, 7)
  end
end

-- Per-bag parent frame: its ID is the bag, so the template's
-- GetParent():GetID() fallback names the right bag.
function Window:Holder(bag)
  local h = self.holders[bag]
  if not h then
    h = CreateFrame("Frame", nil, self.content)
    h:SetID(bag)
    h:SetAllPoints(self.content)
    self.holders[bag] = h
  end
  return h
end

local function splitKey(key)
  local bag, slot = key:match("^(-?%d+):(%d+)$")
  return tonumber(bag), tonumber(slot)
end

-- Where a window's size settings live: the profile for the bags, and
-- profile.bankLayout for the bank. A bank value that isn't there yet starts
-- as a copy of the bags' value, then the two are independent.
local LAYOUT_DEFAULTS = { columns = 12, itemSize = 37, spacing = 4, scale = 1, alpha = 1 }
function NB.LayoutOf(kind)
  local p = profile()
  if kind ~= "bank" then return p end
  if type(p.bankLayout) ~= "table" then p.bankLayout = {} end
  local b = p.bankLayout
  for key, default in pairs(LAYOUT_DEFAULTS) do
    if type(b[key]) ~= "number" then b[key] = p[key] or default end
  end
  return b
end

function Window:Settings()
  local p = profile()
  local l = NB.LayoutOf(self.kind)
  return {
    columns = l.columns or 12,
    size = l.itemSize or 37,
    spacing = l.spacing or 4,
    qualityBorders = p.qualityBorders ~= false,
    showBagStrip = p.showBagStrip ~= false,
    categoryMode = p.categoryMode == true,
    collapseEmpty = p.collapseEmpty ~= false,
    showItemLevel = p.showItemLevel ~= false,
    showQuest = p.showQuest ~= false,
    markJunk = p.markJunk ~= false,
    showNew = p.showNew ~= false,
    showUnusable = p.showUnusable ~= false,
    markLeftovers = p.markLeftovers ~= false,
  }
end

function Window:ApplySettings()
  local l = NB.LayoutOf(self.kind)
  self.frame:SetScale(l.scale or 1)
  self.frame:SetAlpha(l.alpha or 1)
  self.dirty = true
  if self.frame:IsShown() then self:Refresh() end
end

---------------------------------------------------------------------------
-- Bag strip
---------------------------------------------------------------------------
local function stripTooltip(b)
  if not GameTooltip then return end
  local w, bag = b.nyteWindow, b.nyteBag
  GameTooltip:SetOwner(b, "ANCHOR_TOP")
  if b.isKeyring then
    GameTooltip:SetText("Keyring")
    GameTooltip:AddLine(NB.keyringOpen and "Click to hide the keyring." or "Click to show the keyring.", 0.8, 0.8, 0.8, true)
  elseif b.isEmptySlot then
    GameTooltip:SetText("Empty bag slot")
    GameTooltip:AddLine("Drop a bag here to equip it.", 0.8, 0.8, 0.8, true)
  else
    local used, total = w.model:Counts(bag)
    GameTooltip:SetText(API.BagName(bag) or (bag == API.BACKPACK and "Backpack") or ("Bag " .. bag))
    GameTooltip:AddLine(string.format("%d of %d slots free", total - used, total), 0.8, 0.8, 0.8)
    GameTooltip:AddLine(w.filterBag == bag and "Click to show all bags." or "Click to show only this bag.", 0.8, 0.8, 0.8, true)
    if w.model.available and API.CanMoveBag(bag) then
      GameTooltip:AddLine("Drag to remove it (it has to be empty), or drop a bag here to swap.", 0.8, 0.8, 0.8, true)
    end
  end
  GameTooltip:Show()
end

function Window:StripButton(i)
  local b = self.stripButtons[i]
  if b then return b end
  local nc = NC()
  b = CreateFrame("Button", nil, self.strip)
  b:SetSize(STRIP_BUTTON, STRIP_BUTTON)
  nc:StyleFrame(b, { bg = "bgAlt" })
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetPoint("TOPLEFT", 1, -1)
  b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
  nc:StyleIcon(b.icon, { noInset = true })
  b.nyteWindow = self
  b:RegisterForDrag("LeftButton")
  -- pick the bag up / put the bag on the cursor in this slot, like the
  -- default bag bar
  b:SetScript("OnDragStart", function(btn)
    if not btn.isKeyring and self.model.available then API.PickupBag(btn.nyteBag) end
  end)
  b:SetScript("OnReceiveDrag", function(btn)
    if not btn.isKeyring and self.model.available then API.PutInBagSlot(btn.nyteBag) end
  end)
  b:SetScript("OnClick", function(btn)
    if not btn.isKeyring and self.model.available and API.CursorHasItem() then
      API.PutInBagSlot(btn.nyteBag)
      return
    end
    if btn.isEmptySlot then return end
    if btn.isKeyring then
      if NB.SetKeyring then NB.SetKeyring(not NB.keyringOpen) end
    else
      self:SetBagFilter(self.filterBag ~= btn.nyteBag and btn.nyteBag or nil)
    end
    if btn:IsMouseOver() then stripTooltip(btn) end
  end)
  b:SetScript("OnEnter", function(btn)
    if not btn.isKeyring and not btn.isEmptySlot then
      self.hoverBag = btn.nyteBag
      self:ApplyDimAll()
    end
    stripTooltip(btn)
  end)
  b:SetScript("OnLeave", function()
    self.hoverBag = nil
    self:ApplyDimAll()
    if GameTooltip then GameTooltip:Hide() end
  end)
  self.stripButtons[i] = b
  return b
end

-- "+" after the last bank bag slot: buys the next one. after: how many
-- buttons come before it. Returns true when it's shown.
function Window:RefreshBuyButton(after)
  local b = self.buyButton
  local show = self.model.available and API.BankSlotOffer() ~= nil
  if show and not b then
    b = API.CreateBuyBankSlotButton(self.strip)
    if not b then return false end
    local nc = NC()
    b:SetSize(STRIP_BUTTON, STRIP_BUTTON)
    nc:StyleFrame(b, { bg = "bgAlt", border = "border" })
    b.plus = nc:CreateText(b, "+", nc.style.fontSizeSection, "accent")
    b.plus:SetPoint("CENTER", 0, 0)
    b:HookScript("OnEnter", function(btn)
      nc:SetBorderColor(btn, nc.style.colors.accent)
      local cost, canAfford = API.BankSlotOffer()
      if not (GameTooltip and cost) then return end
      GameTooltip:SetOwner(btn, "ANCHOR_TOP")
      GameTooltip:SetText("Buy a bank bag slot")
      GameTooltip:AddLine("Cost: " .. Window.FormatMoney(cost), 1, 1, 1)
      if not canAfford then GameTooltip:AddLine("You can't afford it yet.", 1, 0.4, 0.4) end
      GameTooltip:Show()
    end)
    b:HookScript("OnLeave", function(btn)
      nc:SetBorderColor(btn, nc.style.colors.border)
      if GameTooltip then GameTooltip:Hide() end
    end)
    self.buyButton = b
  end
  if not b then return false end
  b:ClearAllPoints()
  b:SetPoint("LEFT", self.strip, "LEFT", after * (STRIP_BUTTON + 3), 0)
  b:SetShown(show)
  return show
end

function Window:RefreshStrip(opts)
  local bags = {}
  for _, bag in ipairs(self.model.bagList) do
    -- empty bag slots too, so a new bag can be dropped in (the bank's only
    -- at a banker, and only the ones already bought)
    if not API.IsKeyring(bag) and ((self.model.sizes[bag] or 0) > 0
        or (self.kind == "bags" and API.BagInvSlot(bag))
        or (self.kind == "bank" and self.model.available and API.OwnsBankSlot(bag))) then
      bags[#bags + 1] = bag
    end
  end
  local i = 0
  for _, bag in ipairs(bags) do
    i = i + 1
    local b = self:StripButton(i)
    b.nyteBag, b.isKeyring = bag, false
    b.isEmptySlot = (self.model.sizes[bag] or 0) == 0
    b.icon:SetTexture(API.BagIcon(bag) or API.ICON_EMPTY_BAG)
    b:ClearAllPoints()
    b:SetPoint("LEFT", self.strip, "LEFT", (i - 1) * (STRIP_BUTTON + 3), 0)
    b:Show()
  end
  if API.KEYRING and self.kind == "bags" then
    i = i + 1
    local b = self:StripButton(i)
    b.nyteBag, b.isKeyring, b.isEmptySlot = API.KEYRING, true, false
    b.icon:SetTexture(API.ICON_KEYRING)
    b:ClearAllPoints()
    b:SetPoint("LEFT", self.strip, "LEFT", (i - 1) * (STRIP_BUTTON + 3) + 6, 0)
    b:Show()
  end
  for j = i + 1, #self.stripButtons do self.stripButtons[j]:Hide() end
  if self.kind == "bank" and self:RefreshBuyButton(i) then i = i + 1 end
  self:UpdateStripStates()
  self.strip:SetShown(opts.showBagStrip)
  return i * (STRIP_BUTTON + 3) + 6
end

-- Selected look: the filtered bag (and the keyring while it's shown).
function Window:UpdateStripStates()
  local nc = NC()
  local c = nc.style.colors
  for _, b in ipairs(self.stripButtons) do
    local on = b.isKeyring and NB.keyringOpen or (not b.isKeyring and self.filterBag == b.nyteBag)
    nc:SetBorderColor(b, on and c.accent or c.border)
  end
end

function Window:SetBagFilter(bag)
  self.filterBag = bag
  self:UpdateStripStates()
  self:ApplyDimAll()
end

---------------------------------------------------------------------------
-- Search and dimming
---------------------------------------------------------------------------
function Window:SetSearch(text)
  self.searchText = text or ""
  self.terms = Search.Parse(self.searchText)
  if self.searchHint and not (self.searchBox and self.searchBox:HasFocus()) then
    self.searchHint:SetShown(self.searchText == "")
  end
  self:ApplyDimAll()
end

function Window:Matches(key, bag)
  local focus = self.hoverBag or self.filterBag
  if focus ~= nil and bag ~= focus then return false end
  return Search.Matches(self.model.slots[key], self.terms)
end

function Window:ApplyDim(key, b)
  local bag = b.nyteBag
  b:SetAlpha(self:Matches(key, bag) and 1 or DIM)
end

function Window:ApplyDimAll()
  for key in pairs(self.shownKeys) do
    local b = IB.buttons[key]
    if b then self:ApplyDim(key, b) end
  end
end

---------------------------------------------------------------------------
-- Layout and drawing
---------------------------------------------------------------------------
-- Resizes the window keeping its top-left corner where it is, so the
-- title bar (View, Sort, search) stays under the mouse. NyteCore's mover
-- saves a window by its center, so the saved spot is moved to match;
-- otherwise the next reload would put it back around the old center.
-- Only when the window was already on screen at a real size: the first
-- layout after login keeps the saved center as is.
-- With NyteCore build 8+ the mover keeps the TOPLEFT itself (see
-- RegisterMover below), so only the size changes here.
function Window:Resize(w, h)
  local f = self.frame
  local oldW, oldH = f:GetWidth(), f:GetHeight()
  local left, top = f:GetLeft(), f:GetTop()
  f:SetSize(w, h)
  if not (type(oldW) == "number" and type(oldH) == "number" and oldW > 1 and oldH > 1) then return end
  if oldW == w and oldH == h then return end
  if type(left) ~= "number" or type(top) ~= "number" or not f:IsShown() then return end
  local fs = f:GetEffectiveScale() or 1
  local us = UIParent:GetEffectiveScale() or 1
  if fs <= 0 or us <= 0 then return end
  if self.anchoredMover then
    -- Saved spots are kept by the TOPLEFT already. Still at the default
    -- spot (anchored BOTTOMRIGHT, never moved): save the old corner once.
    local nc = NC()
    if nc:GetMoverPosition(self.moverId) == nil then
      local ux, uy = UIParent:GetCenter()
      if type(ux) == "number" then
        nc:SetMoverPosition(self.moverId, left * fs / us - ux, top * fs / us - uy, "TOPLEFT")
      end
    end
    return
  end
  -- new center, in UIParent units
  self:PlaceCenter((left + w / 2) * fs / us, (top - h / 2) * fs / us)
end

-- Anchors the window CENTER at screen point (cx, cy) (UIParent units) and
-- saves that spot the way NyteCore's mover does (CENTER offset from
-- UIParent's center, in profile.nyteMovers[id]), so reloads keep it.
function Window:PlaceCenter(cx, cy)
  local f = self.frame
  local fs = f:GetEffectiveScale() or 1
  local us = UIParent:GetEffectiveScale() or 1
  local ux, uy = UIParent:GetCenter()
  if type(ux) ~= "number" or type(cx) ~= "number" or fs <= 0 or us <= 0 then return end
  local x, y = cx - ux, cy - uy
  f:ClearAllPoints()
  f:SetPoint("CENTER", UIParent, "CENTER", x * us / fs, y * us / fs)
  local p = NB.db and NB.db.profile
  if self.moverId and p then
    if type(p.nyteMovers) ~= "table" then p.nyteMovers = {} end
    p.nyteMovers[self.moverId] = { x = math.floor(x + 0.5), y = math.floor(y + 0.5) }
  end
end

-- Registers the window with NyteCore's mover. Build 8+ saves it by its
-- TOPLEFT, so size changes (View, a new bag, settings) keep the title bar
-- still; older builds save the center and Resize / PlaceCenter keep the
-- corner instead.
function Window:RegisterMover(id, default, label)
  local nc = NC()
  self.moverId = id
  self.anchoredMover = (tonumber(nc.BUILD) or 0) >= 8
  if self.anchoredMover then
    nc:RegisterMover(self.frame, id, default, label, NB.db, { anchor = "TOPLEFT" })
  else
    nc:RegisterMover(self.frame, id, default, label, NB.db)
  end
end

-- Dragging the window itself (unless "Lock windows" is on).
function Window:StartDrag()
  local f = self.frame
  if NB.db and NB.db.profile.lockWindows then return end
  if InCombatLockdown and InCombatLockdown() and f:IsProtected() then return end
  self.dragging = true
  f:StartMoving()
end

function Window:StopDrag()
  if not self.dragging then return end
  self.dragging = false
  local f = self.frame
  f:StopMovingOrSizing()
  -- the mover owns the position: don't let the game's layout cache keep it
  if f.SetUserPlaced then pcall(f.SetUserPlaced, f, false) end
  if self.anchoredMover then
    NC():SaveMoverFromFrame(self.moverId)
    return
  end
  local cx, cy = f:GetCenter()
  if type(cx) ~= "number" or type(cy) ~= "number" then return end
  local fs = f:GetEffectiveScale() or 1
  local us = UIParent:GetEffectiveScale() or 1
  if us <= 0 then return end
  self:PlaceCenter(cx * fs / us, cy * fs / us)
end

-- Section headers (a pool of font strings on the content frame).
function Window:Header(i)
  local h = self.headers[i]
  if not h then
    h = NC():CreateText(self.content, "", "small", "accent")
    self.headers[i] = h
  end
  return h
end

-- Free-slot count drawn on the one empty slot that stands for all of them.
local function setEmptyCount(b, n)
  if n then
    if not b.nyteEmptyCount then
      b.nyteEmptyCount = NC():CreateText(b, "", "small", "textDim")
      b.nyteEmptyCount:SetPoint("CENTER")
    end
    b.nyteEmptyCount:SetText(n)
    b.nyteEmptyCount:Show()
  elseif b.nyteEmptyCount then
    b.nyteEmptyCount:Hide()
  end
end

-- Out of combat only: replaces buttons that were made in combat and, with
-- all = true, makes the missing ones ahead of time, so the first opening
-- doesn't have to make them during a fight (see ItemButton.lua).
function Window:Prepare(all)
  if InCombatLockdown and InCombatLockdown() then return end
  local replaced = false
  if IB.combatMade > 0 then
    for key in pairs(self.shownKeys) do
      if IB.Discard(key) then replaced = true end
    end
    for _, key in ipairs(self.model.order) do
      if IB.Discard(key) then replaced = true end
    end
  end
  if all then
    for _, key in ipairs(self.model.order) do
      if not IB.buttons[key] then
        local bag, slot = splitKey(key)
        IB.Get(bag, slot, self:Holder(bag)):Hide()
      end
    end
  end
  if replaced then
    self.dirty = true
    if self:IsShown() then self:Refresh() end
  end
end

-- Lays out and redraws every slot.
function Window:Refresh()
  local m, opts = self.model, self:Settings()
  local Cat = NB.Categories
  local keys, pos, width, height, headers, emptyCounts
  if opts.categoryMode and Cat then
    local sections = Cat.Sections(m, opts.collapseEmpty)
    pos, headers, width, height = Layout.Sections(sections, opts)
    keys, emptyCounts = {}, {}
    for _, s in ipairs(sections) do
      for _, key in ipairs(s.keys) do keys[#keys + 1] = key end
      if s.emptyCounts then
        local total = 0
        for key, n in pairs(s.emptyCounts) do
          emptyCounts[key] = n
          total = total + n
        end
        for _, h in ipairs(headers) do if h.name == s.name then h.count = total end end
      end
    end
    self.keySection = {}
    for _, key in ipairs(m.order) do self.keySection[key] = Cat.Of(m.slots[key]) end
  else
    keys = m.order
    pos, width, height = Layout.Flat(keys, opts)
    headers, emptyCounts = {}, {}
    self.keySection = {}
  end
  self.categoryLayout = opts.categoryMode and Cat ~= nil

  for i, hd in ipairs(headers) do
    local h = self:Header(i)
    h:ClearAllPoints()
    h:SetPoint("TOPLEFT", self.content, "TOPLEFT", 0, hd.y - 2)
    h:SetText(hd.name .. "  |cff888888" .. hd.count .. "|r")
    h:Show()
  end
  for i = #headers + 1, #self.headers do self.headers[i]:Hide() end

  local keep = {}
  for _, key in ipairs(keys) do
    local bag, slot = splitKey(key)
    local b = IB.Get(bag, slot, self:Holder(bag))
    IB.SetSize(b, opts.size)
    local p = pos[key]
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", self.content, "TOPLEFT", p[1], p[2])
    IB.Update(b, m.slots[key], opts)
    setEmptyCount(b, emptyCounts[key])
    IB.SetViewOnly(b, not m.available, m)
    b:Show()
    keep[key] = true
  end
  for key in pairs(self.shownKeys) do
    if not keep[key] then
      local b = IB.buttons[key]
      if b then b:Hide() end
    end
  end
  self.shownKeys = keep
  if self.filterBag ~= nil and not m.sizes[self.filterBag] then self.filterBag = nil end

  local stripWidth = self:RefreshStrip(opts)
  local stripH = opts.showBagStrip and STRIP_H or 0
  self.strip:ClearAllPoints()
  self.strip:SetPoint("TOPLEFT", EDGE, -TITLE_H)
  self.strip:SetPoint("RIGHT", -EDGE, 0)
  self.content:ClearAllPoints()
  self.content:SetPoint("TOPLEFT", EDGE, -(TITLE_H + stripH))
  self.content:SetSize(math.max(width, 1), math.max(height, 1))

  local minWidth = math.max(320, stripWidth)
  self:Resize(math.max(width + 2 * EDGE, minWidth), height + TITLE_H + stripH + FOOTER_H + 6)
  self.dirty = false
  self:ApplyDimAll()
  self:UpdateFooter()
end

function Window:UpdateKeys(keys)
  local m, opts = self.model, self:Settings()
  for _, key in ipairs(keys) do
    local b = IB.buttons[key]
    if b and self.shownKeys[key] then
      IB.Update(b, m.slots[key], opts)
      self:ApplyDim(key, b)
    end
  end
  self:UpdateFooter()
end

function Window:UpdateCooldowns()
  if not self.frame:IsShown() then return end
  for key in pairs(self.shownKeys) do
    local b = IB.buttons[key]
    if b then IB.UpdateCooldown(b, self.model.slots[key] ~= nil) end
  end
end

-- Free/total counts normal bags only (the keyring isn't general space).
function Window:UpdateFooter()
  local used, total = 0, 0
  for _, bag in ipairs(self.model.bagList) do
    if not API.IsKeyring(bag) then
      local u, t = self.model:Counts(bag)
      used, total = used + u, total + t
    end
  end
  self.footer:SetText(string.format("%d/%d free", total - used, total))
  self:UpdateSellButton()
  if self.kind == "bags" then
    self.money:SetText(Window.FormatMoney(API.Money()))
    local parts = {}
    for _, c in ipairs(API.BackpackCurrencies()) do
      local icon = c.icon and ("|T" .. c.icon .. ":12:12:2:0|t") or ""
      parts[#parts + 1] = tostring(c.quantity or "?") .. icon
    end
    self.currencies:SetText(table.concat(parts, "  "))
  else
    self.money:SetText("")
    self.currencies:SetText("")
  end
end

function Window:OnModelChange(keys, layoutChanged)
  if not self.frame:IsShown() then
    self.dirty = true
    return
  end
  if layoutChanged or self.dirty then
    self:Refresh()
    return
  end
  -- Categories: a slot whose item moved to another section (or emptied /
  -- filled) changes the layout; anything else redraws in place.
  if self.categoryLayout and NB.Categories then
    for _, key in ipairs(keys) do
      if NB.Categories.Of(self.model.slots[key]) ~= self.keySection[key] then
        self:Refresh()
        return
      end
    end
  end
  if #keys > 0 then self:UpdateKeys(keys) end
end

local function playSound(id)
  if id and PlaySound then pcall(PlaySound, id) end
end

function Window:OnShow()
  local m = self.model
  -- a closed bank reads as empty: keep what was seen last
  if m.available and m:HasDirty() then m:Flush() end
  if self.dirty or #m.order == 0 then
    if m.available and #m.order == 0 then m:ScanAll() end
    self:Refresh()
  else
    self:UpdateFooter()
    self:UpdateCooldowns() -- may have started while closed
  end
  self:UpdateCombat()
  -- quiet when Blizzard's own (hidden) bags just played theirs
  if not self.quietSound then playSound(SOUNDKIT and SOUNDKIT.IG_BACKPACK_OPEN) end
  if self.onShow then self.onShow(self) end
end

-- Redraws the overlays of every shown slot (new-item flags changed).
function Window:UpdateOverlays()
  if not self.frame:IsShown() then return end
  local opts = self:Settings()
  for key in pairs(self.shownKeys) do
    local b = IB.buttons[key]
    if b then IB.UpdateOverlays(b, self.model.slots[key], opts) end
  end
end

-- Closing clears the search, the bag filter and the new-item markers
-- (like Blizzard's bags).
function Window:OnHide()
  for key in pairs(self.shownKeys) do
    local b = IB.buttons[key]
    if b then IB.ClearNew(b) end
  end
  if self.searchBox then
    self.searchBox:ClearFocus()
    if (self.searchBox:GetText() or "") ~= "" then self.searchBox:SetText("") end
  end
  self.filterBag, self.hoverBag = nil, nil
  self:SetSearch("")
  self:UpdateStripStates()
  if not self.quietSound then playSound(SOUNDKIT and SOUNDKIT.IG_BACKPACK_CLOSE) end
  if self.onHide then self.onHide(self) end
end

-- Sort button off during combat.
function Window:UpdateCombat()
  if not self.sortButton then return end
  local combat = InCombatLockdown and InCombatLockdown()
  if combat then self.sortButton:Disable() else self.sortButton:Enable() end
end

function Window:Show() self.frame:Show() end
function Window:Hide() self.frame:Hide() end
function Window:IsShown() return self.frame:IsShown() end
function Window:Toggle()
  if self.frame:IsShown() then self.frame:Hide() else self.frame:Show() end
end
