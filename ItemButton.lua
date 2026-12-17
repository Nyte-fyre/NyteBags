-- ItemButton.lua: the item buttons. Each is Blizzard's own
-- ContainerFrameItemButtonTemplate, so using, picking up, splitting,
-- equipping, selling, socketing, tooltips and modified clicks all run
-- Blizzard's secure code. NyteBags never sets a click handler on them.
--
-- How a button knows its slot (from Blizzard's ContainerFrameItemButtonMixin):
--   GetBagID() = self.bagID or self:GetParent():GetID()
--   SetBagID(id) stores it through an attribute ("bagid") so an addon setting
--   it doesn't taint item use. The parent is a per-bag holder frame whose ID
--   is the bag too.
--   SetID(slot) holds the slot.
--
-- Buttons are made once per bag:slot and reused (shown, hidden, moved);
-- a button is never switched to another slot, so a bag/slot can't go stale.
--
-- Buttons must be made OUT OF COMBAT. Both logged sessions whose buttons were
-- first made in combat (2026-12-15 and 12-16) had item use blocked until a
-- reload, the second one even without a stored bagID. So Window:Prepare makes
-- them at login, and one that had to be made in combat (nyteCombat) is
-- replaced when combat ends.
local _, NB = ...
local API = NB.API
local IB = {}
NB.ItemButton = IB

local TEMPLATE = "ContainerFrameItemButtonTemplate"
local FLAT = "Interface\\Buttons\\WHITE8X8"
local buttons = {}   -- key -> button
local count = 0

IB.buttons = buttons
IB.combatMade = 0 -- buttons made in combat and not replaced yet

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

  -- Nyte overlays, on a child frame above the cooldown swipe:
  --   item level (top left), quest "!" (top right), junk coin (bottom left),
  --   new-item tint (whole slot, accent, until hovered or the bags close)
  local o = CreateFrame("Frame", nil, b)
  o:SetAllPoints(b)
  o:SetFrameLevel((b:GetFrameLevel() or 0) + 5)
  if o.EnableMouse then o:EnableMouse(false) end
  b.nyteOverlay = o
  o.ilvl = nc:CreateText(o, "", s.fontSizeSmall, "text")
  nc:StyleFont(o.ilvl, s.fontSizeSmall, "text", "OUTLINE")
  o.ilvl:SetPoint("TOPLEFT", 2, -2)
  o.quest = nc:CreateText(o, "!", s.fontSizeSection, "gold")
  nc:StyleFont(o.quest, s.fontSizeSection, "gold", "OUTLINE")
  o.quest:SetPoint("TOPRIGHT", -3, -1)
  o.junk = o:CreateTexture(nil, "OVERLAY")
  o.junk:SetTexture(IB.COIN_ICON)
  o.junk:SetSize(12, 12)
  o.junk:SetPoint("BOTTOMLEFT", 2, 2)
  -- leftover quest item: "x" (its quest is finished) or "?" (no current quest)
  o.left = nc:CreateText(o, "", s.fontSizeSection, "text")
  nc:StyleFont(o.left, s.fontSizeSection, "text", "OUTLINE")
  o.left:SetPoint("BOTTOMLEFT", 3, 1)
  o.left:Hide()
  o.new = o:CreateTexture(nil, "ARTWORK")
  o.new:SetTexture(FLAT)
  o.new:SetPoint("TOPLEFT", 1, -1)
  o.new:SetPoint("BOTTOMRIGHT", -1, 1)
  local a = s.colors.accent
  o.new:SetVertexColor(a[1], a[2], a[3], 0.28)
  if o.new.SetBlendMode then o.new:SetBlendMode("ADD") end
  -- gear this character can't wear: a 2 px outline inside the quality border
  o.wear = nc:AddBorder(o, "danger", { size = 2, offset = -1, key = "wear" })
  o.wear:Hide()
  o.ilvl:Hide()
  o.quest:Hide()
  o.junk:Hide()
  o.new:Hide()
end

IB.COIN_ICON = "Interface\\MoneyFrame\\UI-GoldIcon"
IB.JUNK_ALPHA = 0.55
local GEAR = { [2] = true, [4] = true }
IB.WEAR_COLORS = { no = { 1, 0.15, 0.15 }, level = { 1, 0.85, 0.1 } }

-- Item level, quest, junk and new-item overlays for one slot.
function IB.UpdateOverlays(b, rec, opts)
  local o = b.nyteOverlay
  if not o then return end
  if not rec then
    o.ilvl:Hide()
    o.quest:Hide()
    o.junk:Hide()
    o.new:Hide()
    o.wear:Hide()
    o.left:Hide()
    b.nyteQuest, b.nyteJunk, b.nyteNew, b.nyteWear = nil, nil, nil, nil
    return
  end
  local nc = NC()
  local gear = GEAR[API.ItemClass(rec.link or rec.itemID)]
  -- red: can't be worn; yellow: not at this level. (Details also asks the
  -- client for an item it hasn't loaded; the slot is redrawn when it has.)
  b.nyteWear = gear and opts.showUnusable ~= false and NB.Inventory.Details(rec) and API.WearState(rec.link) or nil
  local wc = b.nyteWear and IB.WEAR_COLORS[b.nyteWear]
  if wc then nc:SetBorderColor(o.wear, wc[1], wc[2], wc[3], 1) end
  o.wear:SetShown(wc ~= nil)
  -- item level: weapons and armor above level 1 (shirts and tabards are 1)
  local shown = false
  if opts.showItemLevel ~= false then
    if gear then
      local lvl = API.ItemLevel(rec.bag, rec.slot, rec.link)
      if lvl and lvl > 1 then
        o.ilvl:SetText(lvl)
        local q = rec.quality
        if type(q) == "number" and q >= 2 then
          o.ilvl:SetTextColor(nc:QualityColor(q))
        else
          o.ilvl:SetTextColor(1, 1, 1)
        end
        shown = true
      end
    end
  end
  o.ilvl:SetShown(shown)
  -- quest: "!" on items that start a quest, gold border on the rest
  local q = opts.showQuest ~= false and API.QuestInfo(rec.bag, rec.slot) or nil
  local startsQuest = q and q.questID ~= nil and not q.isActive
  b.nyteQuest = q and (q.isQuestItem or q.questID ~= nil) or nil
  o.quest:SetShown(startsQuest and true or false)
  if b.nyteQuest then
    local g = nc.style.colors.gold
    NC():SetBorderColor(b, g[1], g[2], g[3], 1)
  end
  -- junk: grey items worth money get a coin and a dimmer icon
  b.nyteJunk = opts.markJunk ~= false and rec.quality == 0 and not rec.noValue or nil
  o.junk:SetShown(b.nyteJunk and true or false)
  if b.icon then b.icon:SetAlpha(b.nyteJunk and IB.JUNK_ALPHA or 1) end
  local left = opts.markLeftovers ~= false and NB.Leftovers.State(rec) or nil
  if left == "done" then
    o.left:SetText("x")
    o.left:SetTextColor(1, 0.4, 0.3)
  elseif left then
    o.left:SetText("?")
    o.left:SetTextColor(0.8, 0.8, 0.8)
  end
  o.left:SetShown(left ~= nil)
  -- new item
  b.nyteNew = opts.showNew ~= false and API.IsNewItem(rec.bag, rec.slot) or nil
  o.new:SetShown(b.nyteNew and true or false)
end

-- Forgets a button made in combat, so the next Get makes a clean one.
-- (Frames can't be deleted; the old one stays hidden and unused.)
function IB.Discard(key)
  local b = buttons[key]
  if not (b and b.nyteCombat) then return false end
  b:Hide()
  buttons[key] = nil
  IB.combatMade = IB.combatMade - 1
  return true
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
  b:SetID(slot)
  if InCombatLockdown and InCombatLockdown() then
    b.nyteCombat = true -- replaced after combat; the parent's ID names the bag
    IB.combatMade = IB.combatMade + 1
  elseif b.SetBagID then
    b:SetBagID(bag)
  end
  b.nyteKey = key
  b.nyteBag = bag
  b.nyteSlot = slot
  styleButton(b)
  -- Runs after Blizzard's own click code (a hook, not a replacement): Alt +
  -- right-click opens the category menu; Blizzard does nothing for it.
  b:HookScript("OnClick", function(btn, mouseButton)
    if NB.LogClick then NB.LogClick(btn, mouseButton) end
    if NB.Categories then NB.Categories.OnItemClick(btn, mouseButton) end
  end)
  -- Blizzard's OnEnter clears the item's "new" flag; drop our marker too.
  b:HookScript("OnEnter", function(btn)
    IB.lastHover = btn -- for the blocked-action log
    IB.ClearNew(btn)
  end)
  buttons[key] = b
  return b
end

-- View only (the remembered bank, away from a banker): a cover over the
-- button takes the mouse, so no click reaches the real slot. It shows the
-- saved item's tooltip and lets Shift-click link it in chat.
function IB.SetViewOnly(b, on, model)
  local c = b.nyteCover
  if not on then
    if c then c:Hide() end
    return
  end
  if not c then
    c = CreateFrame("Button", nil, b)
    c:SetAllPoints(b)
    c:SetFrameLevel((b:GetFrameLevel() or 1) + 10)
    c:RegisterForClicks("LeftButtonUp")
    local function link()
      local rec = model.slots[b.nyteKey]
      return rec and rec.link
    end
    c:SetScript("OnEnter", function(self)
      local l = link()
      if not (l and GameTooltip) then return end
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      pcall(GameTooltip.SetHyperlink, GameTooltip, l)
      GameTooltip:Show()
    end)
    c:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    c:SetScript("OnClick", function()
      local l = link()
      if l and IsModifiedClick and IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then
        pcall(ChatEdit_InsertLink, l)
      end
    end)
    b.nyteCover = c
  end
  c:Show()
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
  IB.UpdateOverlays(b, rec, opts)
  IB.UpdateCooldown(b, rec ~= nil)
end

-- The item stops being "new" (hovered, or the bags closed).
function IB.ClearNew(b)
  if not b.nyteNew then return end
  API.RemoveNewItem(b.nyteBag, b.nyteSlot)
  b.nyteNew = nil
  if b.nyteOverlay then b.nyteOverlay.new:Hide() end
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
