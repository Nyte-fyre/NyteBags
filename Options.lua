-- Options.lua: the "Bags" tab in the shared Nyte settings window (/nyte).
-- Every control reads and writes NB.db.profile directly (the settings
-- window re-reads them each time the tab is shown, so switching profiles
-- in the Profiles tab shows the new values). Profiles, import and export
-- live in NyteCore's Profiles tab, for every Nyte addon at once.
local _, NB = ...
local Options = {}
NB.Options = Options

local LEFT_W, RIGHT_X, RIGHT_W = 260, 290, 270

local function profile() return NB.db.profile end

-- Re-applies settings to both windows.
local function apply()
  for _, w in ipairs({ NB.window, NB.bankWindow }) do
    if w then w:ApplySettings() end
  end
end
Options.Apply = apply

local function set(key) return function(v) profile()[key] = v apply() end end
-- The Layout sliders edit one window at a time ("bags" or "bank").
local layoutKind = "bags"
local function getLayout(key) return function() return NB.LayoutOf(layoutKind)[key] end end
local function setLayout(key) return function(v) NB.LayoutOf(layoutKind)[key] = v apply() end end
-- Checkboxes for settings that default to on store true/false.
local function getOn(key) return function() return profile()[key] ~= false end end

---------------------------------------------------------------------------
-- Your categories: one row per category with a Delete button.
---------------------------------------------------------------------------
local function refreshCategories(box)
  local NC = NB.NC
  local list = NB.Categories.Customs()
  box.rows = box.rows or {}
  for i, name in ipairs(list) do
    local r = box.rows[i]
    if not r then
      r = CreateFrame("Frame", nil, box)
      r:SetSize(RIGHT_W, 22)
      r.text = NC:CreateText(r, "")
      r.text:SetPoint("LEFT", 4, 0)
      r.delete = NC:CreateButton(r, "Delete", function(btn)
        if NB.Categories.RemoveCustom(btn.categoryName) then
          NB.Categories.Relayout()
          refreshCategories(box)
        end
      end, 60)
      r.delete:SetHeight(18)
      r.delete:SetPoint("RIGHT", 0, 0)
      box.rows[i] = r
    end
    r.text:SetText(name)
    r.delete.categoryName = name
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", box, "TOPLEFT", 0, -(i - 1) * 24)
    r:Show()
  end
  for i = #list + 1, #box.rows do box.rows[i]:Hide() end
  box.empty:SetShown(#list == 0)
  box:SetHeight(math.max(#list * 24, 20))
end

-- A button that needs a second click within 3 seconds.
local function confirmButton(parent, text, confirmText, onConfirm, width)
  local NC = NB.NC
  local b
  b = NC:CreateButton(parent, text, function()
    if b.armed then
      b.armed = false
      b:SetLabel(text)
      onConfirm()
    else
      b.armed = true
      b:SetLabel(confirmText)
      if C_Timer then
        C_Timer.After(3, function()
          if b.armed then
            b.armed = false
            b:SetLabel(text)
          end
        end)
      end
    end
  end, width)
  return b
end

function Options.Build(parent)
  local NC = NB.NC
  local sliders
  local left = {
    NC:CreateHeader(parent, "Layout", LEFT_W),
    NC:CreateDropdown(parent, "Window", function()
      return { { "bags", "Bags" }, { "bank", "Bank" } }
    end, function() return layoutKind end, function(v)
      layoutKind = v
      for _, s in ipairs(sliders) do s:Refresh() end
    end, LEFT_W),
    NC:CreateSlider(parent, "Columns", 4, 24, 1, getLayout("columns"), setLayout("columns"), LEFT_W - 10),
    NC:CreateSlider(parent, "Item size", 24, 48, 1, getLayout("itemSize"), setLayout("itemSize"), LEFT_W - 10),
    NC:CreateSlider(parent, "Spacing", 0, 10, 1, getLayout("spacing"), setLayout("spacing"), LEFT_W - 10),
    NC:CreateSlider(parent, "Scale", 0.5, 2, 0.05, getLayout("scale"), setLayout("scale"), LEFT_W - 10),
    NC:CreateSlider(parent, "Opacity", 0.3, 1, 0.05, getLayout("alpha"), setLayout("alpha"), LEFT_W - 10),
    NC:CreateHeader(parent, "View", LEFT_W),
    NC:CreateDropdown(parent, "Show items", function()
      return { { false, "One grid" }, { true, "Categories" } }
    end, function() return profile().categoryMode == true end, function(v) NB.SetCategoryMode(v) end, LEFT_W),
    NC:CreateCheck(parent, "Collapse empty slots (categories)", getOn("collapseEmpty"), set("collapseEmpty"), LEFT_W),
    NC:CreateCheck(parent, "Bag buttons under the title", getOn("showBagStrip"), set("showBagStrip"), LEFT_W),
    NC:CreateCheck(parent, "Quality-colored borders", getOn("qualityBorders"), set("qualityBorders"), LEFT_W),
  }
  sliders = { left[3], left[4], left[5], left[6], left[7] }
  local y = NC:StackWidgets(parent, left, 0, 0)

  -- windows: movers (bottom of the left column)
  local header = NC:CreateHeader(parent, "Windows", LEFT_W)
  header:SetPoint("TOPLEFT", 0, y - 4)
  y = y - 30
  local move = NC:CreateButton(parent, "Move windows", function() NC:ToggleMovers() end, 120)
  move:SetPoint("TOPLEFT", 0, y)
  local reset = confirmButton(parent, "Reset positions", "Click again to reset", function()
    NC:ResetMover("bags:main")
    NC:ResetMover("bags:bank")
  end, 130)
  reset:SetPoint("LEFT", move, "RIGHT", 6, 0)
  local lock = NC:CreateCheck(parent, "Lock windows (no dragging)", function() return profile().lockWindows == true end,
    function(v) profile().lockWindows = v and true or false end, LEFT_W)
  lock:SetPoint("TOPLEFT", move, "BOTTOMLEFT", 0, -6)
  local note = NC:CreateText(parent, "Drag a window by its title bar or edge. Profiles, import and export: Profiles tab.",
    "small", "textDim")
  note:SetWidth(LEFT_W)
  note:SetPoint("TOPLEFT", lock, "BOTTOMLEFT", 0, -6)
  Options.moveButton, Options.resetButton = move, reset

  -- right column; your categories last, because the list grows
  local box = CreateFrame("Frame", nil, parent)
  box:SetSize(RIGHT_W, 20)
  box.empty = NC:CreateText(box, "None yet. Alt + right-click an item to make one.", "small", "textDim")
  box.empty:SetPoint("TOPLEFT", 4, -4)
  Options.categoryBox = box

  local right = {
    NC:CreateHeader(parent, "Item overlays", RIGHT_W),
    NC:CreateCheck(parent, "Item level on gear", getOn("showItemLevel"), set("showItemLevel"), RIGHT_W),
    NC:CreateCheck(parent, "Quest items (gold border, ! starts a quest)", getOn("showQuest"), set("showQuest"), RIGHT_W),
    NC:CreateCheck(parent, "Junk: coin and dimmer icon", getOn("markJunk"), set("markJunk"), RIGHT_W),
    NC:CreateCheck(parent, "Tint new items until hovered", getOn("showNew"), set("showNew"), RIGHT_W),
    NC:CreateCheck(parent, "Can't wear: red outline (low level: yellow)", getOn("showUnusable"),
      set("showUnusable"), RIGHT_W),
    NC:CreateCheck(parent, "Leftover quest items (x or ?)", getOn("markLeftovers"), set("markLeftovers"), RIGHT_W),
    NC:CreateCheck(parent, "Tooltips: item counts per character", getOn("showCounts"), set("showCounts"), RIGHT_W),
    NC:CreateHeader(parent, "Vendor and bank", RIGHT_W),
    NC:CreateCheck(parent, "Sell junk automatically", function() return profile().autoSellJunk == true end,
      set("autoSellJunk"), RIGHT_W),
    NC:CreateCheck(parent, "Deposit reagents when the bank opens",
      function() return profile().autoDepositReagents == true end, set("autoDepositReagents"), RIGHT_W),
    NC:CreateHeader(parent, "Your categories", RIGHT_W),
    box,
  }
  NC:StackWidgets(parent, right, RIGHT_X, 0)
  local clear = confirmButton(parent, "Reset item choices", "Click again to reset", function()
    profile().categoryOverrides = {}
    NB.Categories.Relayout()
  end, 150)
  clear:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -8)
  Options.clearButton = clear
  refreshCategories(box)
end

-- Every time the tab is shown (after a profile switch, too).
function Options.Refresh()
  if Options.categoryBox then refreshCategories(Options.categoryBox) end
end

function Options.Register(NC)
  NC:RegisterModule("bags", { title = "Bags", order = 20, build = Options.Build, refresh = Options.Refresh }, NB.db)
end
