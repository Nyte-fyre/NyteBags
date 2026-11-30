-- Sort.lua: the sort button. Uses the client's own sort
-- (C_Container.SortBags / SortBankBags), which the first in-game probe
-- found on Forever, so items move server-side exactly like Blizzard's
-- "Clean Up" button and nothing here moves items by hand.
--
-- Not in combat: the client refuses to move items during combat anyway,
-- so the button is disabled there and a click says why.
local _, NB = ...
local API = NB.API
local Sort = {}
NB.Sort = Sort

function Sort.Available(kind)
  if kind == "bank" then return API.CanSortBank() end
  return API.CanSortBags()
end

-- Returns true when a sort was started.
function Sort.Run(kind)
  if InCombatLockdown and InCombatLockdown() then
    if NB.Print then NB.Print("can't sort during combat.") end
    return false
  end
  if CursorHasItem and CursorHasItem() then
    if NB.Print then NB.Print("put down the item on your cursor first.") end
    return false
  end
  local ok
  if kind == "bank" then ok = API.SortBank() else ok = API.SortBags() end
  if ok and PlaySound and SOUNDKIT and SOUNDKIT.UI_BAG_SORTING_01 then pcall(PlaySound, SOUNDKIT.UI_BAG_SORTING_01) end
  return ok
end
