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
-- loaded yet count as 0).
function Junk.Find()
  local list, value = {}, 0
  local m = NB.bags
  for _, key in ipairs(m.order) do
    local rec = m.slots[key]
    if rec and rec.quality == 0 and not rec.noValue and not API.IsKeyring(rec.bag) then
      list[#list + 1] = rec
      local d = Inv.Details(rec)
      if d and type(d.sellPrice) == "number" then value = value + d.sellPrice * (rec.count or 1) end
    end
  end
  return list, value
end

local function say(msg) if NB.Print then NB.Print(msg) end end

local function log(entry)
  local s = NB.session
  if not s then return end
  s.junkSales = s.junkSales or {}
  if #s.junkSales < 20 then s.junkSales[#s.junkSales + 1] = entry end
end

-- Sells one batch of slots, then the next a frame later (fallback path).
local function sellSteps(list, i)
  if not Junk.merchantOpen or (InCombatLockdown and InCombatLockdown()) then return end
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
  if not Junk.merchantOpen then return false end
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

function Junk.MerchantShow()
  Junk.merchantOpen = true
  local p = NB.db and NB.db.profile
  if p and p.autoSellJunk then Junk.Sell("auto") end
  if NB.window then NB.window:UpdateSellButton() end
end

function Junk.MerchantClosed()
  Junk.merchantOpen = false
  Junk.pending = nil
  if NB.window then NB.window:UpdateSellButton() end
end
