-- m10_spec.lua: leftover quest items, and the blocked-action report.
-- Run with: python tests/run.py
local ROOT = (arg and arg[0] or ""):match("^(.*)/tests/[^/]*$") or "."
local M = dofile(ROOT .. "/tests/mock.lua")
local failures, checks = 0, 0
local out = io.write
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failures = failures + 1
    out("FAIL: " .. msg .. "\n")
  end
end

-- quest log: log[i] = header or { questID, title, objectives, description, special item }
local log, done, hidden = {}, {}, 0
_G.C_QuestLog = {
  GetNumQuestLogEntries = function()
    local n = 0
    for _, q in ipairs(log) do if not q.header then n = n + 1 end end
    return #log, n + hidden
  end,
  GetInfo = function(i)
    local q = log[i]
    return { isHeader = q.header or false, questID = q.id or 0, title = q.title }
  end,
  GetQuestObjectives = function(id)
    for _, q in ipairs(log) do if q.id == id then return q.objectives end end
  end,
  IsOnQuest = function(id)
    for _, q in ipairs(log) do if q.id == id then return true end end
    return false
  end,
  IsQuestFlaggedCompleted = function(id) return done[id] == true end,
  IsRepeatableQuest = function(id) return id == 3 end,
}
_G.GetQuestLogQuestText = function(i) return log[i].text or "", "" end
_G.GetQuestLogSpecialItemInfo = function(i) return log[i].special end
local post = {}
Enum.TooltipDataType = { Item = 0 }
_G.TooltipDataProcessor = { AddTooltipPostCall = function(_, f) post[#post + 1] = f end }

M.uncached = {}
local function quest(id, name, class, value) M.itemDB[id] = { name, 1, 1, class or 12, 0, value or 0, "" } end
quest(200, "Coyote Fang") quest(201, "Taming Rod") quest(202, "Scourgestone") quest(203, "Old Tooth")
quest(204, "Ogre Key", 13) quest(205, "Plain Bar", 7, 50) quest(206, "Sacred Mallet") quest(207, "Magic Horn")
for i = 0, 7 do M.contents["4:" .. (i + 1)] = { 200 + i, 1 } end
local flagged = { [200] = true, [201] = true, [203] = true, [204] = true, [207] = true }
local orig = C_Container.GetContainerItemQuestInfo
C_Container.GetContainerItemQuestInfo = function(bag, slot)
  local c = M.contents[bag .. ":" .. slot]
  if c and flagged[c[1]] then return { isQuestItem = true, isActive = false } end
  return orig(bag, slot)
end
log = {
  { header = true, title = "Zone" },
  { id = 1, title = "Fangs", objectives = { { type = "item", text = "0/8 Coyote Fang" }, { type = "item", text = "Plain Bar: 0/2" },
    { type = "monster", text = "0/5 Coyote slain" } } },
  { id = 2, title = "Tame", objectives = {}, text = "Use the Taming Rod on a bear." },
  { id = 3, title = "Again", objectives = { { type = "item", text = "Scourgestone: 0/10" } } },
  { id = 4, title = "Horn", objectives = {}, special = M.link(207) },
}

local ns = M.loadToc(ROOT, "NyteBags")
M.fire("ADDON_LOADED", "NyteBags")
M.fire("PLAYER_LOGIN")
local w, IB = ns.window, ns.ItemButton
ToggleAllBags()
local function mark(i)
  local t = IB.buttons["4:" .. (i - 199)].nyteOverlay.left
  return t.shown and t.text or nil
end
check(mark(203) == nil, "nothing marked before the quest log was read")
M.runTimers()
check(mark(200) == nil, "needed by a current quest: not marked")
check(mark(201) == nil, "named in a quest's text: not marked")
check(mark(207) == nil, "a quest's usable item: not marked")
check(mark(203) == "?", "quest item no current quest mentions: ?")
check(mark(204) == nil, "keys are never marked")
check(mark(205) == nil and mark(206) == nil, "sellable items, and unflagged ones never asked for, aren't marked")

-- turned in: quests 1 and 3
done[1], done[3] = true, true
table.remove(log, 4) table.remove(log, 2)
M.fire("QUEST_REMOVED", 1) M.fire("QUEST_TURNED_IN", 1)
M.runTimers()
check(mark(200) == "x", "finished quest's item: x")
check(mark(205) == nil, "a trade good the quest asked for stays unmarked")
check(mark(202) == nil, "an item a repeatable quest wants stays unmarked")
check(mark(201) == nil, "other quests unaffected")

-- abandoned: not finished, so only "?"
table.remove(log, 2)
M.fire("QUEST_REMOVED", 2) M.runTimers()
check(mark(201) == "?", "abandoned quest's item: ?")

-- search, tooltip, list
local S = ns.Search
check(S.Matches(ns.bags.slots["4:1"], S.Parse("leftover")) and not S.Matches(ns.bags.slots["0:1"], S.Parse("leftovers")), "search: leftover")
local lines = {}
_G.GameTooltip = { AddLine = function(_, t) lines[#lines + 1] = t end, AddDoubleLine = function() end }
for _, f in ipairs(post) do f(GameTooltip, { id = 200 }) end
check(table.concat(lines, "|"):find("Left over from Fangs", 1, true), "tooltip names the quest")
SlashCmdList.NYTEBAGS("leftovers")

-- a quest wanting it again, a partial log, the player's choice, the setting
log[#log + 1] = { id = 9, title = "More fangs", objectives = { { type = "item", text = "0/1 Coyote Fang" } } }
M.fire("QUEST_ACCEPTED", 9) M.runTimers()
check(mark(200) == nil, "a new quest wanting it clears the mark")
table.remove(log)
hidden = 2
M.fire("QUEST_LOG_UPDATE") M.runTimers()
check(mark(200) == nil and mark(203) == nil, "quest log only partly readable: nothing marked")
hidden = 0
M.fire("QUEST_LOG_UPDATE") M.runTimers()
check(mark(200) == "x", "back when readable")
ns.Categories.SetOverride(200, "Quest")
w:UpdateOverlays()
check(mark(200) == nil, "choosing a category keeps the item")
ns.db.profile.markLeftovers = false
w:ApplySettings()
check(mark(203) == nil, "setting off")

-- blocked-action report
local b = IB.buttons["0:1"]
for _, h in ipairs(b.hooks.OnEnter) do h(b) end
M.fire("ADDON_ACTION_FORBIDDEN", "NyteBags", "UseContainerItem()")
local e = ns.session.blocked and ns.session.blocked[1]
check(e and type(e.click) == "table" and e.click.item == "[Hearthstone]" and e.click.slot == "0:1", "block names the item: " .. tostring(e and e.click))
check(e and #e.recentEvents > 0 and e.bagsShown == true, "and the events before it")

M.fire("PLAYER_LOGOUT")
check(M.findUnsaveable(NyteBagsCharDB) == nil and M.findUnsaveable(NyteBagsProbeDB) == nil, "saveable")
check(#M.errors == 0 and #ns.session.errors == 0, "no errors: " .. table.concat(M.errors, "; ") .. table.concat(ns.session.errors, "; "))
out(string.format("m10_spec: %d checks, %d failed\n", checks, failures))
return failures
