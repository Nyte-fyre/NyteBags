-- m7_spec.lua: Milestone 7. The Bags tab in the shared settings window,
-- movers and profile switches. Run with: python tests/run.py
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

local ns = M.loadToc(ROOT, "NyteBags")
M.fire("ADDON_LOADED", "NyteBags")
M.fire("PLAYER_LOGIN")
local NC, w, IB = ns.NC, ns.window, ns.ItemButton
local p = function() return ns.db.profile end

-- Open the tab through the chat command
M.printed = {}
SlashCmdList.NYTEBAGS("config")
local failed = false
for _, f in ipairs(M.frames) do
  for _, r in ipairs(f.regions or {}) do
    if type(r.text) == "string" and r.text:find("failed to build", 1, true) then failed = r.text end
  end
end
check(not failed, "Bags page built without errors: " .. tostring(failed))
check(ns.Options.categoryBox ~= nil, "page built through /nytebags config")

-- Widgets by their label
local function find(label)
  for _, f in ipairs(M.frames) do
    local t = (f.text and f.text.text) or (f.label and f.label.text)
    if t == label then return f end
  end
end
local columns = find("Columns")
check(columns and columns.slider, "Columns slider")
local itemLevel, autoSell = find("Item level on gear"), find("Sell junk automatically")
local view, strip = find("Show items"), find("Bag buttons under the title")
check(itemLevel and autoSell and view and strip, "checks and dropdown found")
for _, label in ipairs({ "Item size", "Spacing", "Scale", "Opacity", "Collapse empty slots (categories)",
  "Quality-colored borders", "Quest items (gold border, ! starts a quest)", "Junk: coin and dimmer icon",
  "Tint new items until hovered" }) do
  check(find(label) ~= nil, "control: " .. label)
end

-- Changing settings applies to the open window
ToggleAllBags()
columns.slider.scripts.OnValueChanged(columns.slider, 8)
check(p().columns == 8, "columns saved")
check(IB.buttons["0:9"].points[1][5] == -41, "window relaid out with 8 columns")
itemLevel.scripts.OnClick(itemLevel)
check(p().showItemLevel == false and not IB.buttons["1:1"].nyteOverlay.ilvl.shown, "item level off")
itemLevel.scripts.OnClick(itemLevel)
check(p().showItemLevel == true and IB.buttons["1:1"].nyteOverlay.ilvl.shown, "and back on")
check(p().autoSellJunk == false, "auto-sell off by default")
autoSell.scripts.OnClick(autoSell)
check(p().autoSellJunk == true, "auto-sell on")
view.setFn(true)
check(p().categoryMode == true and w.categoryLayout, "View dropdown switches to categories")
view.setFn(false)
check(p().categoryMode == false and not w.categoryLayout, "and back to one grid")
strip.scripts.OnClick(strip)
check(p().showBagStrip == false and not w.strip.shown, "bag strip off")
strip.scripts.OnClick(strip)

-- Bank layout: its own values, starting as a copy of the bags'
local bankL = function() return ns.LayoutOf("bank") end
check(bankL().columns == 12, "bank kept its own columns when the bags changed to 8")
local pick, size = find("Window"), find("Item size")
check(pick and pick.setFn, "Bags / Bank picker")
pick.setFn("bank")
check(columns.slider.value == 12, "sliders show the bank's values")
columns.slider.scripts.OnValueChanged(columns.slider, 16)
size.slider.scripts.OnValueChanged(size.slider, 30)
check(bankL().columns == 16 and bankL().itemSize == 30, "bank values saved")
check(p().columns == 8 and p().itemSize == 37, "bags unchanged")
check(ns.bankWindow:Settings().columns == 16 and w:Settings().columns == 8, "each window uses its own")
pick.setFn("bags")
check(columns.slider.value == 8, "back to the bags' values")

-- Your categories
ns.Categories.AddCustom("Herbs")
ns.Categories.SetOverride(2318, "Herbs")
ns.Options.Refresh()
local box = ns.Options.categoryBox
check(box.rows[1] and box.rows[1].shown and box.rows[1].text.text == "Herbs", "category listed")
check(not box.empty.shown, "no 'none yet' text")
box.rows[1].delete.scripts.OnClick(box.rows[1].delete)
check(#p().customCategories == 0 and p().categoryOverrides[2318] == nil, "Delete removes it and its items' choice")
check(not box.rows[1].shown and box.empty.shown, "list updated")

-- Reset item choices needs two clicks
ns.Categories.SetOverride(6948, "Junk")
local clear = ns.Options.clearButton
clear.scripts.OnClick(clear)
check(p().categoryOverrides[6948] == "Junk" and clear.nyteText.text == "Click again to reset", "first click asks")
clear.scripts.OnClick(clear)
check(p().categoryOverrides[6948] == nil and clear.nyteText.text == "Reset item choices", "second click resets")
clear.scripts.OnClick(clear)
M.runTimers() -- the 3 s timeout disarms it
check(clear.nyteText.text == "Reset item choices" and not clear.armed, "times out")

-- Movers: both windows registered with the db, unlock from the page
check(NC:ApplyMover("bags:main") and NC:ApplyMover("bags:bank"), "bag and bank movers registered")
ns.Options.moveButton.scripts.OnClick(ns.Options.moveButton)
check(NC.moversUnlocked == true, "Move windows unlocks the movers")
ns.Options.moveButton.scripts.OnClick(ns.Options.moveButton)
check(NC.moversUnlocked == false, "and locks them again")

-- Profile switch: both windows follow the new profile
check(ns.db:NewProfile("Alt"), "new profile")
check(ns.db:SetProfile("Alt"), "switched")
check(ns.db.profile.columns == 12 and ns.db.profile.autoSellJunk == false, "new profile has the defaults")
check(IB.buttons["0:13"].points[1][5] == -41, "window back to 12 columns")
ns.db.profile.columns = 10
check(ns.db:SetProfile("Default"), "switch back")
check(ns.db.profile.columns == 8 and ns.db.profile.autoSellJunk == true, "Default profile kept its values")
check(bankL().columns == 16, "and the bank's")
check(IB.buttons["0:9"].points[1][5] == -41, "window follows: 8 columns again")
-- the page re-reads the profile when shown
ns.Options.Refresh()
check(box.empty.shown, "page refresh after a switch")

-- Reported in game: clicking View resized the window around its center, so
-- the View button moved away from the mouse. The top-left corner stays now.
w:Hide()
ToggleAllBags()
local f = w.frame
-- NyteCore build 8+: the mover is anchored by TOPLEFT, so a resize only
-- changes the size and the corner stays by itself.
check(w.anchoredMover == ((NC.BUILD or 0) >= 8), "TOPLEFT mover anchor used when NyteCore has it")
if w.anchoredMover then
  -- never moved: still at the BOTTOMRIGHT default, so the first resize
  -- saves the current top-left once
  ns.db.profile.nyteMovers = {}
  NC:ApplyMover("bags:main")
  check(f.points[#f.points][1] == "BOTTOMRIGHT", "default spot is BOTTOMRIGHT")
  f.left, f.top = 1500, 600
  local h1 = f.h
  w.viewButton.scripts.OnClick(w.viewButton)
  local sv = ns.db.profile.nyteMovers["bags:main"]
  check(f.h ~= h1 and sv and sv.point == "TOPLEFT" and sv.x == 1500 - 960 and sv.y == 600 - 540,
    "first resize at the default spot saves the old top-left")
  check(f.points[#f.points][1] == "TOPLEFT", "and places the window by it")
  w.viewButton.scripts.OnClick(w.viewButton)
  local n = #f.points
  local last = f.points[n]
  local h0 = f.h
  w.viewButton.scripts.OnClick(w.viewButton)
  check(f.h ~= h0 and #f.points == n and f.points[n] == last, "View resized without re-anchoring")
  check(last and last[1] == "TOPLEFT", "frame placed by its TOPLEFT (" .. tostring(last and last[1]) .. ")")
  w.viewButton.scripts.OnClick(w.viewButton)
end
-- older NyteCore (center-saved movers): Window:Resize keeps the corner itself
local wasAnchored = w.anchoredMover
w.anchoredMover = false
f.left, f.top = 100, 700
local oldH = f.h
w.viewButton.scripts.OnClick(w.viewButton)
local newW, newH = f.w, f.h
check(newH ~= oldH, "View changed the window height (" .. tostring(oldH) .. " -> " .. tostring(newH) .. ")")
local pt = f.points[#f.points]
local ex, ey = (100 + newW / 2) - 960, (700 - newH / 2) - 540
check(pt[1] == "CENTER" and pt[4] == ex and pt[5] == ey, "re-anchored so the top-left corner stays at 100, 700")
local saved = ns.db.profile.nyteMovers and ns.db.profile.nyteMovers["bags:main"]
check(saved and saved.x == math.floor(ex + 0.5) and saved.y == math.floor(ey + 0.5),
  "saved mover spot moved to match (no jump after a reload)")
-- switching back returns to the same top-left
f.left, f.top = 100, 700
w.viewButton.scripts.OnClick(w.viewButton)
pt = f.points[#f.points]
check(pt[5] == (700 - f.h / 2) - 540 and f.h == oldH, "and back, same corner")
-- a hidden window (or the first layout after login) keeps its saved spot
w:Hide()
local before = #f.points
ns.db.profile.columns = 10
w:ApplySettings()
check(#f.points == before, "hidden resize doesn't move the window")
w.anchoredMover = wasAnchored

-- Requested: title bar order is Bags, View, Sort, Search, X (bank adds Default after Sort)
local function anchoredTo(frame, target)
  for _, pt in ipairs(frame.points or {}) do if pt[2] == target then return pt end end
end
check(anchoredTo(w.viewButton, w.title) and anchoredTo(w.sortButton, w.viewButton), "View after the title, Sort after View")
check(anchoredTo(w.bankButton, w.sortButton) and anchoredTo(w.searchHolder, w.bankButton)
  and anchoredTo(w.searchHolder, w.closeButton), "Sort, Bank, search, X")
local bw = ns.bankWindow
check(anchoredTo(bw.defaultButton, bw.sortButton) and anchoredTo(bw.searchHolder, bw.defaultButton)
  and anchoredTo(bw.searchHolder, bw.closeButton), "bank: Sort, Default, search, X")

M.fire("PLAYER_LOGOUT")
check(M.findUnsaveable(NyteBagsDB) == nil, "settings DB saveable: " .. tostring((M.findUnsaveable(NyteBagsDB))))
check(#M.errors == 0, "no errors reached the error handler: " .. table.concat(M.errors, "; "))
check(#ns.session.errors == 0, "session caught no errors: " .. table.concat(ns.session.errors, "; "))
check(#NC.errors == 0, "NyteCore caught no errors: " .. table.concat(NC.errors or {}, "; "))

out(string.format("m7_spec: %d checks, %d failed\n", checks, failures))
return failures
