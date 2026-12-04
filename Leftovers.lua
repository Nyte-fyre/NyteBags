-- Leftovers.lua: quest items whose quest is finished. They can't be sold and
-- the game doesn't always take them back, so they are marked for the player
-- to review. Nyte Bags never deletes anything.
--
-- The client doesn't say which quest an item belongs to, so this learns it:
-- while a quest is in the log, the items it asks for are written down.
--   "done"   a quest that asked for this item is finished, and no current
--            quest mentions it
--   "maybe"  a quest item no current quest mentions (its quest was finished
--            before Nyte Bags could write it down, or was abandoned)
-- Choosing a category for an item (Alt + right-click) takes the marker off.
--
-- Saved per character: db.char.quests[questID] = { title, items = { names } },
-- db.char.questDone[item name] = quest title, db.char.questKeep[name] = true
-- (wanted by a repeatable quest).
local _, NB = ...
local API = NB.API
local Left = {}
NB.Leftovers = Left

local QUEST_CLASS, KEY_CLASS = 12, 13
local logText, logComplete = "", false -- everything the current quests say, lower case

local function nameOf(rec)
  return type(rec.link) == "string" and rec.link:match("%[(.-)%]") or nil
end

-- "0/8 Crag Coyote Fang" or "Crag Coyote Fang: 0/8" -> "Crag Coyote Fang"
local function objectiveItem(text)
  local name = text:match("^%s*%d+%s*/%s*%d+%s+(.-)%s*$") or text:match("^%s*(.-)%s*:%s*%d+%s*/%s*%d+")
  if name and name ~= "" then return name end
end

-- Reads the quest log. Returns true when a marker may have changed.
function Left.Scan()
  local char = NB.db.char
  local quests, complete = API.QuestLog()
  local parts, changed = {}, false
  for _, q in ipairs(quests) do
    parts[#parts + 1] = q.text
    local saved = char.quests[q.id]
    for _, text in ipairs(q.items) do
      local name = objectiveItem(text)
      if name then
        saved = saved or { items = {} }
        char.quests[q.id] = saved
        saved.title = q.title
        saved.items[name] = true
        if q.repeatable then char.questKeep[name] = true end
      end
    end
  end
  for id, saved in pairs(char.quests) do
    if API.QuestFinished(id) then
      for name in pairs(saved.items) do char.questDone[name] = saved.title or "?" end
      char.quests[id] = nil
      changed = true
    end
  end
  local text = string.lower(table.concat(parts, "\n"))
  if text ~= logText or complete ~= logComplete then
    logText, logComplete, changed = text, complete, true
  end
  return changed
end

-- "done", quest title / "maybe" / nil for a slot record.
function Left.State(rec)
  if not (rec and rec.noValue) or API.IsKeyring(rec.bag) then return nil end
  local classID = API.ItemClass(rec.link or rec.itemID)
  if classID == KEY_CLASS then return nil end
  local q = API.QuestInfo(rec.bag, rec.slot)
  local flagged = q and q.isQuestItem
  if classID ~= QUEST_CLASS and not flagged then return nil end
  if q and q.questID then return nil end -- starts a quest
  local name = nameOf(rec)
  if not name or not logComplete then return nil end
  if NB.db.char.questKeep[name] or NB.Categories.GetOverride(rec.itemID) then return nil end
  if logText:find(string.lower(name), 1, true) then return nil end
  local title = NB.db.char.questDone[name]
  if title then return "done", title end
  return flagged and "maybe" or nil
end

function Left.Enabled() return NB.db.profile.markLeftovers ~= false end

local function describe(state, title)
  if state == "done" then return "Left over from " .. title end
  return "No current quest uses this"
end

-- /nytebags leftovers
function Left.List()
  local n = 0
  for _, m in ipairs({ NB.bags, NB.bank }) do
    for _, rec in ipairs(m:Items()) do
      local state, title = Left.State(rec)
      if state then
        if n == 0 then NB.Print("quest items you may not need. Check each one: a later quest can still want it.") end
        n = n + 1
        print("  " .. rec.link .. ((rec.count or 1) > 1 and (" x" .. rec.count) or "") .. (m == NB.bank and " (bank)" or "")
          .. "  |cff999999" .. describe(state, title) .. "|r")
      end
    end
  end
  if n == 0 then NB.Print("no leftover quest items found.") end
end

local function onTooltip(tooltip, itemID)
  if not Left.Enabled() then return end
  for _, m in ipairs({ NB.bags, NB.bank }) do
    for _, rec in pairs(m.slots) do
      if rec.itemID == itemID then
        local state, title = Left.State(rec)
        if state then
          tooltip:AddLine(describe(state, title) .. ". A later quest may still want it.", 1, 0.6, 0.4, true)
          return
        end
      end
    end
  end
end

-- Quest events come in bursts: one read a second later.
local queued = false
function Left.Queue()
  if queued then return end
  queued = true
  C_Timer.After(1, function()
    queued = false
    local ok, changed = pcall(Left.Scan)
    if not ok then NB.ReportError("quest log", changed) return end
    if changed then NB.RedrawOverlays() end
  end)
end

function Left.Setup()
  local char = NB.db.char
  for _, k in ipairs({ "quests", "questDone", "questKeep" }) do
    if type(char[k]) ~= "table" then char[k] = {} end
  end
  API.OnItemTooltip(function(tooltip, itemID)
    local ok, err = pcall(onTooltip, tooltip, itemID)
    if not ok then NB.ReportError("leftover tooltip", err) end
  end)
  Left.Queue()
end
