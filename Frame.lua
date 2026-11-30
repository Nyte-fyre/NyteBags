-- Frame.lua: a bag window (the bag window now, the bank window in
-- Milestone 4: same code, different model). It shows the model's slots as
-- item buttons and follows the model's change reports:
--   * slots changed     -> only those buttons are redrawn
--   * bags resized/added -> the grid is laid out again
--   * hidden            -> changes are remembered and applied on show
-- Nothing here is protected, so it can open, close and update in combat.
local _, NB = ...
local API, IB, Layout = NB.API, NB.ItemButton, NB.Layout
local Window = {}
Window.__index = Window
NB.Window = Window

local TITLE_H, FOOTER_H = 24, 20

local function NC() return NB.NC end

local function profile()
  return (NB.db and NB.db.profile) or {}
end

-- opts: { name, title, kind }
function Window.New(model, opts)
  local nc = NC()
  local s = nc.style
  local f = CreateFrame("Frame", opts.name, UIParent)
  f:Hide()
  f:SetFrameStrata("MEDIUM")
  f:SetToplevel(true)
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  nc:StyleFrame(f)

  local w = setmetatable({ frame = f, model = model, kind = opts.kind, holders = {}, shownKeys = {},
    dirty = true }, Window)
  f.nyteWindow = w

  -- title bar
  local title = nc:CreateText(f, opts.title or "Bags", "section", "accent")
  title:SetPoint("TOPLEFT", 8, -6)
  w.title = title
  local close = nc:CreateButton(f, "x", function() w:Hide() end, 20)
  close:SetHeight(18)
  close:SetPoint("TOPRIGHT", -4, -3)
  w.closeButton = close

  -- slots
  local content = CreateFrame("Frame", nil, f)
  content:SetPoint("TOPLEFT", 8, -TITLE_H)
  w.content = content

  -- footer
  local footer = nc:CreateText(f, "", "small", "textDim")
  footer:SetPoint("BOTTOMLEFT", 8, 6)
  w.footer = footer

  f:SetScript("OnShow", function() w:OnShow() end)
  f:SetScript("OnHide", function() w:OnHide() end)

  if opts.name and UISpecialFrames then table.insert(UISpecialFrames, opts.name) end

  model:OnChange(function(_, keys, layoutChanged) w:OnModelChange(keys, layoutChanged) end)
  w:ApplySettings()
  return w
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

function Window:Settings()
  local p = profile()
  return {
    columns = p.columns or 12,
    size = p.itemSize or 37,
    spacing = p.spacing or 4,
    qualityBorders = p.qualityBorders ~= false,
  }
end

function Window:ApplySettings()
  local p = profile()
  self.frame:SetScale(p.scale or 1)
  self.frame:SetAlpha(p.alpha or 1)
  self.dirty = true
  if self.frame:IsShown() then self:Refresh() end
end

-- Lays out and redraws every slot.
function Window:Refresh()
  local m, opts = self.model, self:Settings()
  local pos, width, height = Layout.Flat(m.order, opts)
  local keep = {}
  for _, key in ipairs(m.order) do
    local bag, slot = splitKey(key)
    local b = IB.Get(bag, slot, self:Holder(bag))
    IB.SetSize(b, opts.size)
    local p = pos[key]
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", self.content, "TOPLEFT", p[1], p[2])
    IB.Update(b, m.slots[key], opts)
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
  self.content:SetSize(math.max(width, 1), math.max(height, 1))
  local minWidth = 160
  self.frame:SetSize(math.max(width + 16, minWidth), height + TITLE_H + FOOTER_H + 8)
  self.dirty = false
  self:UpdateFooter()
end

function Window:UpdateKeys(keys)
  local m, opts = self.model, self:Settings()
  for _, key in ipairs(keys) do
    local b = IB.buttons[key]
    if b and self.shownKeys[key] then IB.Update(b, m.slots[key], opts) end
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

function Window:UpdateFooter()
  local used, total = self.model:Counts()
  self.footer:SetText(string.format("%d/%d", used, total))
end

function Window:OnModelChange(keys, layoutChanged)
  if not self.frame:IsShown() then
    self.dirty = true
    return
  end
  if layoutChanged or self.dirty then
    self:Refresh()
  elseif #keys > 0 then
    self:UpdateKeys(keys)
  end
end

local function playSound(id)
  if id and PlaySound then pcall(PlaySound, id) end
end

function Window:OnShow()
  local m = self.model
  if m:HasDirty() then m:Flush() end
  if self.dirty or #m.order == 0 then
    if #m.order == 0 then m:ScanAll() end
    self:Refresh()
  end
  playSound(SOUNDKIT and SOUNDKIT.IG_BACKPACK_OPEN)
  if self.onShow then self.onShow(self) end
end

function Window:OnHide()
  playSound(SOUNDKIT and SOUNDKIT.IG_BACKPACK_CLOSE)
  if self.onHide then self.onHide(self) end
end

function Window:Show() self.frame:Show() end
function Window:Hide() self.frame:Hide() end
function Window:IsShown() return self.frame:IsShown() end
function Window:Toggle()
  if self.frame:IsShown() then self.frame:Hide() else self.frame:Show() end
end
