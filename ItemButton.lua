-- ItemButton.lua: the item buttons. Each is Blizzard's own
-- ContainerFrameItemButtonTemplate, so using, picking up, splitting,
-- equipping, selling, socketing, tooltips and modified clicks all run
-- Blizzard's secure code. NyteBags never sets a click handler on them.
--
-- How a button knows its slot (from Blizzard's ContainerFrameItemButtonMixin):
--   GetBagID() = self.bagID or self:GetParent():GetID()
--   SetBagID(id) stores it through an attribute ("bagid") on purpose, so an
--   addon setting it doesn't taint item use. We call SetBagID and also
--   parent the button to a per-bag holder frame whose ID is the bag, so the
--   fallback gives the same answer. SetID(slot) holds the slot.
--
-- Buttons are made once per bag:slot and reused (shown, hidden, moved);
-- a button is never switched to another slot, so a bag/slot can't go stale.
local _, NB = ...
local API = NB.API
local IB = {}
NB.ItemButton = IB

local TEMPLATE = "ContainerFrameItemButtonTemplate"
local FLAT = "Interface\\Buttons\\WHITE8X8"
local buttons = {}   -- key -> button
local count = 0

IB.buttons = buttons

local function NC() return NB.NC end

-- Blizzard textures on the template that don't fit the flat look.
local function hideTexture(t)
  if type(t) == "table" and t.SetAlpha then t:SetAlpha(0) end
end

local function styleButton(b)
  local nc = NC()
  local s = nc.style
  hideTexture(b.GetNormalTexture and b:GetNormalTexture())
  hideTexture(b.IconBorder)
  hideTexture(b.IconOverlay)
  hideTexture(b.ItemSlotBackground)
  -- The template's store-item highlight (blue, "store-item-highlight") is
  -- visible by default; Blizzard's bags hide it in UpdateNewItem, which we
  -- don't call. Same for the new-item glow and flash. The new-item marker
  -- comes back as a Nyte overlay in Milestone 6.
  for _, key in ipairs({ "BattlepayItemTexture", "NewItemTexture", "flash", "BagIndicator" }) do
    local t = b[key]
    if type(t) == "table" and t.Hide then
      t:Hide()
      t:SetAlpha(0)
    end
  end
  -- flat fill for empty slots + 1 px border we recolor by quality
  nc:StyleFrame(b, { bg = "bgAlt", border = "border" })
  if b.icon then
    -- trim only (StyleIcon's black backing would hide the empty-slot fill)
    nc:StyleIcon(b.icon, { noInset = true })
    b.icon:ClearAllPoints()
    b.icon:SetPoint("TOPLEFT", 1, -1)
    b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
  end
  local pushed = b.GetPushedTexture and b:GetPushedTexture()
  if pushed then
    pushed:SetTexture(FLAT)
    pushed:SetVertexColor(s.colors.down[1], s.colors.down[2], s.colors.down[3], 0.35)
  end
  local hl = b.GetHighlightTexture and b:GetHighlightTexture()
  if hl then
    hl:SetTexture(FLAT)
    hl:SetVertexColor(s.colors.hover[1], s.colors.hover[2], s.colors.hover[3], 0.35)
    if hl.SetBlendMode then hl:SetBlendMode("ADD") end
  end
  if b.Count then
    nc:StyleFont(b.Count, s.fontSizeSmall + 1, "text", "OUTLINE")
    b.Count:ClearAllPoints()
    b.Count:SetPoint("BOTTOMRIGHT", -2, 2)
    b.Count:SetJustifyH("RIGHT")
  end
end

-- The button for bag:slot, created on first use. holder: the per-bag frame.
function IB.Get(bag, slot, holder)
  local key = bag .. ":" .. slot
  local b = buttons[key]
  if b then
    if b:GetParent() ~= holder then b:SetParent(holder) end
    return b
  end
  count = count + 1
  b = CreateFrame("ItemButton", "NyteBagsItem" .. count, holder, TEMPLATE)
  if b.SetBagID then b:SetBagID(bag) end
  b:SetID(slot)
  b.nyteKey = key
  b.nyteBag = bag
  b.nyteSlot = slot
  styleButton(b)
  -- Runs after Blizzard's own click code (a hook, not a replacement): Alt +
  -- right-click opens the category menu; Blizzard does nothing for it.
  b:HookScript("OnClick", function(btn, mouseButton)
    if NB.Categories then NB.Categories.OnItemClick(btn, mouseButton) end
  end)
  buttons[key] = b
  return b
end

function IB.Count() return count end

local function setBorder(b, r, g, bl)
  NC():SetBorderColor(b, r, g, bl, 1)
end

-- Draws a slot from its model record (nil = empty slot). Plain values only.
function IB.Update(b, rec, opts)
  opts = opts or {}
  local nc = NC()
  local icon = b.icon
  if rec then
    if icon then
      icon:SetTexture(rec.icon)
      icon:Show()
      icon:SetDesaturated(rec.locked == true)
    end
    if b.Count then
      if (rec.count or 1) > 1 then
        b.Count:SetText(rec.count)
        b.Count:Show()
      else
        b.Count:Hide()
      end
    end
    local q = rec.quality
    if opts.qualityBorders ~= false and type(q) == "number" and q >= 2 then
      setBorder(b, nc:QualityColor(q))
    elseif opts.qualityBorders ~= false and q == 0 then
      setBorder(b, 0.35, 0.35, 0.35)
    else
      local c = nc.style.colors.border
      setBorder(b, c[1], c[2], c[3])
    end
    if b.SetHasItem then pcall(b.SetHasItem, b, true) end
    if b.SetReadable then pcall(b.SetReadable, b, rec.readable) end
  else
    if icon then
      icon:SetTexture(nil)
      icon:Hide()
    end
    if b.Count then b.Count:Hide() end
    local c = nc.style.colors.border
    setBorder(b, c[1], c[2], c[3])
    if b.SetHasItem then pcall(b.SetHasItem, b, false) end
  end
  IB.UpdateCooldown(b, rec ~= nil)
end

-- Cooldown swipe. Values may be secret on this client: they go straight to
-- the Cooldown widget (which accepts them) and are never compared.
function IB.UpdateCooldown(b, hasItem)
  local cd = b.Cooldown
  if not cd then return end
  if not hasItem then
    cd:Hide()
    return
  end
  local start, duration, enable = API.ItemCooldown(b.nyteBag, b.nyteSlot)
  if start == nil then
    cd:Hide()
    return
  end
  if API.IsSecret(start) or API.IsSecret(duration) or API.IsSecret(enable) then
    cd:SetCooldown(start, duration)
    cd:Show()
    return
  end
  if enable ~= 0 and enable ~= false and start > 0 and duration > 0 then
    cd:SetCooldown(start, duration)
    cd:Show()
  else
    cd:Hide()
  end
end

function IB.SetSize(b, size)
  b:SetSize(size, size)
end
