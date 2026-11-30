-- Junk.lua: selling grey items at a vendor.
--   * the bag window's footer shows "Sell junk (N)" while a vendor is open
--   * optional: sell automatically when a vendor opens (off by default)
-- Junk = grey (poor) items that sell for money, as on the button overlays.
--
-- Selling uses the client's own C_MerchantFrame.SellAllJunkItems (Forever
-- has it), which follows Blizzard's junk rules and per-bag "don't sell
-- junk" flags. Without it, each item is sold with C_Container.UseContainerItem
-- while the vendor is open, a few per frame. Never during combat.
local _, NB = ...
local API, Inv = NB.API, NB.Inventory
local Junk = { merchantOpen = false }
NB.Junk = Junk

local SellAllFn = API.Resolve("C_MerchantFrame.SellAllJunkItems")
local UseItemFn = API.Resolve("C_Container.UseContainerItem") or API.Resolve("UseContainerItem")
local PER_STEP = 6

-- Junk in the bags: list of records, total sell value in copper (items not
-- loaded yet count as 0), and how many grey items sell for nothing (those
-- aren't junk to a vendor).
function Junk.Find()
  local list, value, noValue = {}, 0, 0
  local m = NB.bags
  for _, key in ipairs(m.order) do
    local rec = m.slots[key]
    if rec and rec.quality == 0 and rec.noValue then noValue = noValue + 1 end
    if rec and rec.quality == 0 and not rec.noValue and not API.IsKeyring(rec.bag) then
      list[#list + 1] = rec
      local d = Inv.Details(rec)
      if d and type(d.sellPrice) == "number" then value = value + d.sellPrice * (rec.count or 1) end
    end
  end
  return list, value, noValue
end

local function say(msg) if NB.Print then NB.Print(msg) end end

-- Is a vendor open right now? Blizzard's MerchantFrame is the answer when it
-- exists: in game this client sent more MERCHANT_CLOSED (7) than
-- MERCHANT_SHOW (4) events, so counting events can say "closed" while the
-- vendor is still open (that hid the Sell junk button in 0.6.0).
function Junk.IsMerchantOpen()
  local f = _G.MerchantFrame
  if type(f) == "table" and f.IsShown then
    local ok, shown = pcall(f.IsShown, f)
    if ok then return shown == true or Junk.merchantOpen == true end
  end
  return Junk.merchantOpen == true
end

-- Order of vendor events and button decisions (session log), to see what
-- this client sends.
function Junk.Trace(what)
  local s = NB.session
  if not s then return end
  s.merchantTrace = s.merchantTrace or {}
  if #s.merchantTrace >= 80 then return end
  local f = _G.MerchantFrame
  local shown = type(f) == "table" and f.IsShown and f:IsShown() or false
  s.merchantTrace[#s.merchantTrace + 1] = string.format("t=%.1f %s flag=%s frame=%s",
    (GetTime and GetTime() or 0) - (s.t0 or 0), what, tostring(Junk.merchantOpen), tostring(shown))
end

local function log(entry)
  local s = NB.session
  if not s then return end
  s.junkSales = s.junkSales or {}
  if #s.junkSales < 20 then s.junkSales[#s.junkSales + 1] = entry end
end

-- Sells one batch of slots, then the next a frame later (fallback path).
local function sellSteps(list, i)
  if not Junk.IsMerchantOpen() or (InCombatLockdown and InCombatLockdown()) then return end
  local last = math.min(#list, i + PER_STEP - 1)
  for j = i, last do
    local rec = list[j]
    local cur = NB.bags.slots[rec.bag .. ":" .. rec.slot]
    if cur and cur.itemID == rec.itemID and not cur.locked then pcall(UseItemFn, rec.bag, rec.slot) end
  end
  if last < #list and C_Timer then
    C_Timer.After(0.2, function() sellSteps(list, last + 1) end)
  end
end

-- Returns true when selling started.
function Junk.Sell(how)
  if not Junk.IsMerchantOpen() then return false end
  if InCombatLockdown and InCombatLockdown() then
    say("can't sell during combat.")
    return false
  end
  local list, value = Junk.Find()
  if #list == 0 then return false end
  Junk.pending = { before = API.Money(), items = #list, value = value }
  local method
  if SellAllFn then
    local ok, err = pcall(SellAllFn)
    method = ok and "SellAllJunkItems" or ("SellAllJunkItems error: " .. string.sub(tostring(err), 1, 120))
    if not ok and UseItemFn then
      method = method .. "; UseContainerItem"
      sellSteps(list, 1)
    end
  elseif UseItemFn then
    method = "UseContainerItem"
    sellSteps(list, 1)
  else
    say("this client has no way to sell items from an addon.")
    Junk.pending = nil
    return false
  end
  log({ how = how, items = #list, value = value, method = method })
  return true
end

-- Money arrives a moment after the sale; report the real amount once.
function Junk.OnMoney()
  local p = Junk.pending
  if not p then return end
  local gained = API.Money() - p.before
  if gained > 0 then
    Junk.pending = nil
    say(string.format("sold %d junk item%s for %s.", p.items, p.items == 1 and "" or "s",
      NB.Window.FormatMoney(gained)))
  end
end

local function refreshButton()
  if NB.window then NB.window:UpdateSellButton() end
end

-- MERCHANT_SHOW can arrive before Blizzard shows MerchantFrame, so the
-- button (and auto-sell) are checked again a moment later.
function Junk.MerchantShow()
  Junk.merchantOpen = true
  Junk.Trace("MERCHANT_SHOW")
  refreshButton()
  if C_Timer then
    C_Timer.After(0.1, function()
      Junk.Trace("after show")
      local p = NB.db and NB.db.profile
      if p and p.autoSellJunk and Junk.IsMerchantOpen() then Junk.Sell("auto") end
      refreshButton()
    end)
  end
end

function Junk.MerchantClosed()
  Junk.merchantOpen = false
  Junk.pending = nil
  Junk.Trace("MERCHANT_CLOSED")
  refreshButton()
end

-- Blizzard's MerchantFrame showing and hiding (hooks only; nothing of
-- Blizzard's runs because of them).
function Junk.Setup()
  local f = _G.MerchantFrame
  if type(f) ~= "table" or not f.HookScript then return end
  f:HookScript("OnShow", function()
    Junk.Trace("MerchantFrame OnShow")
    refreshButton()
  end)
  f:HookScript("OnHide", function()
    Junk.Trace("MerchantFrame OnHide")
    refreshButton()
  end)
end
