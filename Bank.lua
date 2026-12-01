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
  default:SetPoint("RIGHT", w.viewButton, "LEFT", -4, 0)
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
  -- the search box ends left of the Default button
  w.searchHolder:SetPoint("RIGHT", default, "LEFT", -6, 0)

  w.moverId = "bags:bank"
  NC:RegisterMover(w.frame, "bags:bank", { "TOPLEFT", 20, -120 }, "Bank", NB.db)

  local f = blizzardBank()
  if f then
    -- after Blizzard shows or re-anchors it, put it back out of sight
    f:HookScript("OnShow", function()
      Bank.blizzardOnShows = (Bank.blizzardOnShows or 0) + 1
      Bank.HideBlizzard()
    end)
    f:HookScript("OnHide", function() Bank.blizzardShown = false end)
    if type(_G.UpdateUIPanelPositions) == "function" then
      hooksecurefunc("UpdateUIPanelPositions", function()
        if f:IsShown() then Bank.HideBlizzard() end
      end)
    end
  end
end

-- The bank opened: show our window (the bags open through Blizzard's
-- BankFrame OnShow -> OpenAllBags(BankFrame), which is ours).
function Bank.Opened()
  Bank.HideBlizzard()
  if NB.bankWindow then NB.bankWindow:Show() end
  -- Blizzard shows its frame from the same event; read its state a frame later
  if NB.session and not NB.session.bankCheck and C_Timer then C_Timer.After(0, Bank.Check) end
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
  if NB.bankWindow then NB.bankWindow:Hide() end
  Bank.blizzardShown = false
end
