-- Bank.lua: the bank window (same Window and Inventory code as the bags,
-- with the bank's bag IDs) and keeping Blizzard's bank out of sight.
--
-- Blizzard's BankFrame has to stay open behind the scenes: right-clicking
-- an item in the bags asks BankFrame:GetActiveBankType() where to deposit,
-- and its OnShow / OnHide open and close the bags and end the interaction.
-- So it opens normally and is then made invisible and moved off screen,
-- using only widget calls (SetAlpha, SetPoint). NyteBags never calls its
-- Lua methods or writes its fields, so nothing Blizzard reads is tainted.
--
-- The "Default" button shows Blizzard's bank again (for what v1 doesn't
-- cover: buying slots and bags, the account bank, depositing gold).
--
-- Opening: BANKFRAME_OPENED (or the Banker interaction) -> scan, show.
-- Closing: our x / Escape -> C_Bank.CloseBankFrame(); walking away or the
-- server closing it -> BANKFRAME_CLOSED -> hide.
local _, NB = ...
local API = NB.API
local Bank = { blizzardShown = false }
NB.Bank = Bank

local OFFSCREEN_X = -5000

local function blizzardBank() return _G.BankFrame end

-- Widget calls only (no Blizzard Lua runs because of them).
function Bank.HideBlizzard()
  local f = blizzardBank()
  if not f or Bank.blizzardShown then return end
  f:SetAlpha(0)
  if f.SetClampedToScreen then f:SetClampedToScreen(false) end
  f:ClearAllPoints()
  f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", OFFSCREEN_X, 0)
end

function Bank.ShowBlizzard()
  local f = blizzardBank()
  if not f then return end
  Bank.blizzardShown = true
  f:SetAlpha(1)
  if f.SetClampedToScreen then f:SetClampedToScreen(true) end
  f:ClearAllPoints()
  f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 16, -116)
end

function Bank.ToggleBlizzard()
  if Bank.blizzardShown then
    Bank.blizzardShown = false
    Bank.HideBlizzard()
  else
    Bank.ShowBlizzard()
  end
end

-- Called once at start-up.
function Bank.Setup(NC)
  local w = NB.Window.New(NB.bank, { name = "NyteBagsBankFrame", title = "Bank", kind = "bank" })
  NB.bankWindow = w
  w.onHide = function()
    -- closed by the player (x, Escape): end the interaction too
    if NB.bank.available then API.CloseBank() end
  end
  local default = NC:CreateButton(w.frame, "Default", function() Bank.ToggleBlizzard() end, 56)
  default:SetHeight(18)
  default:HookScript("OnEnter", function(btn)
    if not GameTooltip then return end
    GameTooltip:SetOwner(btn, "ANCHOR_TOP")
    GameTooltip:SetText("Blizzard bank")
    GameTooltip:AddLine("Shows or hides the default bank window, for buying bank slots, the account bank or gold.",
      0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  default:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  w.defaultButton = default
  -- Deposit All Reagents, like the default bank's button
  local deposit = NC:CreateButton(w.frame, "Reagents", function() Bank.DepositReagents("button") end, 64)
  deposit:SetHeight(18)
  deposit:HookScript("OnEnter", function(btn)
    if not GameTooltip then return end
    GameTooltip:SetOwner(btn, "ANCHOR_TOP")
    GameTooltip:SetText("Deposit all reagents")
    GameTooltip:AddLine("Moves crafting reagents from your bags into the bank.", 0.8, 0.8, 0.8, true)
    GameTooltip:AddLine("Settings: do it every time the bank opens.", 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  deposit:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  deposit:SetShown(API.CanDepositReagents())
  w.depositButton = deposit
  -- Bank, View, Sort, Default, Reagents, then the search box
  table.insert(w.titleButtons, default)
  table.insert(w.titleButtons, deposit)
  w:LayoutTitleBar()

  w.onShow = Bank.UpdateMode

  -- Bank button on the bags: the bank from anywhere
  local bags = NB.window
  local open = NC:CreateButton(bags.frame, "Bank", function() Bank.Toggle() end, 40)
  open:SetHeight(18)
  open:HookScript("OnEnter", function(btn)
    if not GameTooltip then return end
    GameTooltip:SetOwner(btn, "ANCHOR_TOP")
    GameTooltip:SetText("Bank")
    GameTooltip:AddLine("Shows your bank from anywhere, as it was on your last visit. Moving items needs a banker.",
      0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  open:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  bags.bankButton = open
  table.insert(bags.titleButtons, open)
  bags:LayoutTitleBar()

  w:RegisterMover("bags:bank", { "TOPLEFT", 20, -120 }, "Bank")

  local f = blizzardBank()
  if f then
    -- after Blizzard shows or re-anchors it, put it back out of sight
    f:HookScript("OnShow", function()
      Bank.blizzardOnShows = (Bank.blizzardOnShows or 0) + 1
      Bank.TraceBankType("BankFrame OnShow done")
      Bank.HideBlizzard()
    end)
    -- Diagnostics: who writes BankPanel.bankType, and was it secure?
    local panel = f.BankPanel
    if type(panel) == "table" and type(panel.SetBankType) == "function" then
      hooksecurefunc(panel, "SetBankType", function() Bank.TraceBankType("SetBankType", true) end)
    end
    f:HookScript("OnHide", function() Bank.blizzardShown = false end)
    if type(_G.UpdateUIPanelPositions) == "function" then
      hooksecurefunc("UpdateUIPanelPositions", function()
        if f:IsShown() then Bank.HideBlizzard() end
      end)
    end
  end
end

-- At a banker: the full window. Anywhere else: view only, without the
-- buttons that need a banker.
function Bank.UpdateMode()
  local w, live = NB.bankWindow, NB.bank.available
  w.title:SetText(live and "Bank" or "Bank (last visit)")
  w.sortButton:SetShown(live and NB.Sort.Available("bank"))
  w.defaultButton:SetShown(live)
  w.depositButton:SetShown(live and API.CanDepositReagents())
  w:LayoutTitleBar()
end

function Bank.Toggle()
  local w = NB.bankWindow
  if not w:IsShown() and #NB.bank.order == 0 then
    NB.Print("visit a banker once, and your bank can be viewed from anywhere after that.")
    return
  end
  w:Toggle()
end

-- Session log of whether Blizzard's BankPanel.bankType (read by every
-- right-click on a bag item) is still secure. Reads only.
function Bank.TraceBankType(where, withStack)
  local s = NB.session
  local f = blizzardBank()
  local panel = f and f.BankPanel
  if not (s and type(panel) == "table" and _G.issecurevariable) then return end
  s.bankTypeTrace = s.bankTypeTrace or {}
  if #s.bankTypeTrace >= 40 then return end
  local function sec(tbl, key)
    if type(tbl) ~= "table" then return "-" end
    local ok, yes, by = pcall(_G.issecurevariable, tbl, key)
    return not ok and "error" or (yes and "ok" or ("TAINT:" .. tostring(by)))
  end
  local state = sec(panel, "bankType")
  -- checkpoints inside BankFrame:OnShow, in order: CallbackRegistrant
  -- (line 98) writes handlers[1].registered, OpenAllBags (99) writes the
  -- bag frames' size, SelectDefaultTab (101) writes bankType
  local handlers = rawget(f, "callbackRegistrantHandlers")
  local extra = string.format(" [registered %s, CF1.size %s, combined.size %s]",
    sec(type(handlers) == "table" and handlers[1] or nil, "registered"),
    sec(_G.ContainerFrame1, "size"), sec(_G.ContainerFrameCombinedBags, "size"))
  local entry = string.format("t=%.1f %s: %s%s", (GetTime and GetTime() or 0) - (s.t0 or 0), where, state, extra)
  if withStack and _G.debugstack then
    local okS, st = pcall(_G.debugstack, 3, 8, 0)
    if okS and type(st) == "string" then entry = entry .. " | " .. (st:gsub("\n", " < ")) end
  end
  s.bankTypeTrace[#s.bankTypeTrace + 1] = entry
end

-- The bank opened: show our window (the bags open through Blizzard's
-- BankFrame OnShow -> OpenAllBags(BankFrame), Blizzard's own function,
-- which the Mirror in Core.lua follows).
function Bank.Opened()
  Bank.TraceBankType("bank opened (our event)")
  Bank.HideBlizzard()
  local w = NB.bankWindow
  if w then
    w.dirty = true -- redraw without the view-only covers
    if w:IsShown() then
      w:Refresh()
      Bank.UpdateMode()
    else
      w:Show()
    end
  end
  if NB.db and NB.db.profile.autoDepositReagents and C_Timer then
    -- a moment later, once the bank's contents have arrived
    C_Timer.After(0.3, function()
      if NB.bank.available then Bank.DepositReagents("auto") end
    end)
  end
  -- Blizzard shows its frame from the same event; read its state a frame later
  if NB.session and not NB.session.bankCheck and C_Timer then C_Timer.After(0, Bank.Check) end
end

-- how: "button" or "auto". Each try goes into the session log with the
-- bag slots used before and a moment after, to see whether it worked.
function Bank.DepositReagents(how)
  if not NB.bank.available then return false end
  local before = NB.bags and NB.bags:Counts() or 0
  local ok, err = API.DepositReagents()
  local s = NB.session
  local entry
  if s then
    s.deposits = s.deposits or {}
    if #s.deposits < 30 then
      entry = { how = how, ok = ok, err = err, usedBefore = before }
      s.deposits[#s.deposits + 1] = entry
    end
  end
  if entry and C_Timer then
    C_Timer.After(1.5, function() entry.usedAfter = NB.bags and NB.bags:Counts() or 0 end)
  end
  if not ok and how == "button" then
    print("|cff8a7dffNyte Bags|r: couldn't deposit reagents (" .. tostring(err) .. ").")
  end
  return ok
end

-- One-time record (session log) of how Blizzard's bank behaves here.
function Bank.Check()
  if NB.session and not NB.session.bankCheck then
    local f = blizzardBank()
    local okType, bankType = false, nil
    if f and f.GetActiveBankType then okType, bankType = pcall(f.GetActiveBankType, f) end
    NB.session.bankCheck = {
      blizzardOnShows = Bank.blizzardOnShows or 0,
      blizzardShown = f and f:IsShown() or false,
      blizzardVisible = f and f:IsVisible() or false,
      activeBankType = okType and (API.Plain(bankType) or "nil") or "error",
      bagsOpen = NB.window and NB.window:IsShown() or false,
    }
  end
end

function Bank.Closed()
  Bank.TraceBankType("bank closed")
  if NB.bankWindow then
    NB.bankWindow:Hide()
    NB.bankWindow.dirty = true -- view only next time
  end
  Bank.blizzardShown = false
end
