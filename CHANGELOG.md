# Changelog

## 1.3.1 (2026-12-16)
- Fixed: if you first opened your bags during combat, using items from them could be blocked until you reloaded. The item slots are now made when you log in.

## 1.3.0 (2026-12-15)
- The settings window can be resized: drag its bottom-right corner, right-click the corner for the normal size.
- Color themes: pick one on the new Themes tab of the settings window. It applies to every Nyte addon after a reload.
- Less work in combat: item cooldowns on open bags are redrawn at most once per frame.
- Fixed: opening your bags now shows cooldowns that started while they were closed (a used Hearthstone, for example).
- Packaged with NyteCore v0.10.0.

## 1.2.0 (2026-12-11)
- The bank shows your empty bag slots next to its bags. Drop a bag on one to add it, or drag an empty bag off.
- New + button after the last bank bag slot: buys the next one. Hover it for the price; the game asks before you pay.

## 1.1.0 (2026-12-04)
- The bank window has its own columns, item size, spacing, scale and opacity. In the Bags settings, pick Bags or Bank at the top of Layout. The bank starts with your current bag settings.
- New Bank button on the bags: look through your bank from anywhere, as it was on your last visit. Search, View and tooltips work; moving items still needs a banker.
- Item tooltips show how many each of your characters has (bags, bank and worn gear). Log in to each character once so its items are saved; mail isn't counted. `/nytebags forget Name` removes a deleted character.
- Gear you can't wear gets a red outline (wrong armor or weapon type, class or skill). Gear you're too low level for gets a yellow one. Both can be turned off in the settings.
- Leftover quest items are marked: "x" when the quest that asked for them is finished, "?" when no current quest mentions them. Search `leftover` or type `/nytebags leftovers` to see them all. Nyte Bags never deletes anything; check an item before you do, because a later quest may want it. Alt + right-click an item and choose a category to remove its marker.
- Fixed: opening the bank, mailbox or a vendor could close bags that were already open.

## 1.0.0 (2026-12-01)
First release on CurseForge. Everything from 0.1 to 0.8.2 below, tested in game on WoW: Forever.
- Fixed: using an item at the bank (a recipe taken out of the bank and right-clicked) could be blocked with "NyteBags has been blocked from an action only available to the Blizzard UI". Nyte Bags no longer replaces Blizzard's bag functions: Blizzard opens and closes its own bag frames out of sight, and the Nyte window follows them, so the bank's state stays Blizzard's own. Nyte Bags also never calls Blizzard's bag code to ask whether bags are open (that call could build one of Blizzard's internal bag lists from addon code, which then blocked food, water and recipes after any bank or mailbox visit until a reload).
- Packaged with NyteCore v0.8.0 embedded (windows are saved by their top-left corner). If another Nyte addon ships a newer NyteCore, the newest copy is used.

## 0.8.2 (2026-12-01)
- Fixed: bags couldn't be removed or equipped from the bag buttons under the title. Drag a bag off to pick it up (the game only lets you remove an empty bag), and drop or click a bag onto a slot to equip or swap it. Empty bag slots now show in the strip so you have somewhere to drop a new bag.

## 0.8.1 (2026-12-01)
- With NyteCore 0.8.0 or newer, the bag and bank windows are saved by their top-left corner (NyteCore's new mover anchor), replacing Nyte Bags' own workaround. Saved spots convert once. With older NyteCore the 0.7.1 workaround still runs, so the title bar stays still either way.

## 0.8.0 (2026-12-01)
- **Drag the windows:** drag the bag or bank window by its title bar, edges or footer. The spot is saved per profile, the same place Move windows saves it. New setting: Lock windows (no dragging).
- **Deposit reagents:** a Reagents button on the bank window moves crafting reagents from your bags into the bank, the same as the default bank's Deposit All Reagents. New setting: Deposit reagents when the bank opens (off by default).

## 0.7.2 (2026-11-30)
- Title bar order is now Bags, View, Sort, search box, close (the bank window puts Default after Sort). View and Sort sit next to the title, so they no longer shift when the window gets wider or narrower.

## 0.7.1 (2026-11-30)
- Fixed: clicking View (or anything else that changes the window's size, like a new bag or a settings change) grew or shrank the bag and bank windows around their center, so the title bar moved away from the mouse. The top-left corner now stays where it is, and the saved position follows so a reload doesn't move it.

## 0.7.0 (2026-11-30)
Milestone 7: settings. All v1 milestones are built.
- **Bags tab** in the shared Nyte settings window (`/nyte`, or `/nytebags config`):
  - Layout: columns, item size, spacing, scale, opacity.
  - View: one grid or categories, collapse empty slots, bag buttons under the title, quality-colored borders.
  - Item overlays: item level, quest items, junk coin, new-item tint, each on or off.
  - Vendor: sell junk automatically (off by default).
  - Your categories: list with Delete, and "Reset item choices" (asks for a second click).
  - Windows: "Move windows" unlocks NyteCore's movers for the bag and bank windows; "Reset positions" (second click) puts them back.
- Positions and settings are saved per profile. NyteCore's Profiles tab switches, copies, imports and exports them, and both windows follow a profile switch at once.

## 0.6.1 (2026-11-30)
- Fixed: the Sell junk button didn't appear for the player at a vendor in 0.6.0 (the exact cause isn't known: the 0.6.0 log didn't record the button). The button now asks Blizzard's vendor window whether it's open, and checks again when that window shows and a moment later. Auto-sell waits for the vendor window too. Confirmed in game: button shown with 1 junk item, sold through SellAllJunkItems, hidden afterwards.
- The session log records the order of vendor events and each time the Sell junk button shows or hides, with how many junk items it found and how many grey items sell for nothing.

## 0.6.0 (2026-11-30)
Milestone 6: item overlays and selling junk.
- **Item level** on weapons and armor (top left), in the item's quality color. Shirts and tabards (level 1) are left blank.
- **Quest items** get a gold border; items that start a quest also show a gold **!**.
- **Junk** (grey items worth money) shows a small coin and a dimmer icon.
- **New items** are tinted in the Nyte accent color until you hover them or close the bags. This replaces Blizzard's glow that 0.3.2 turned off.
- **Sell junk (N)** button in the bag footer while a vendor is open. It uses the game's own "sell all junk", which follows Blizzard's junk rules and any bags you marked as "don't sell junk", and reports what you earned. Not during combat.
- Optional **automatic junk selling** when a vendor opens. Off by default; the switch arrives with the settings tab.
- Each overlay can be turned off (settings tab in Milestone 7).

## 0.5.0 (2026-11-30)
Milestone 5: categories.
- **View** button in the title bar switches both windows between one grid and category sections: Equipment, Consumables, Trade Goods, Quest, your own categories, Misc, Keys, Junk, Empty. Each section has a header with its item count.
- Empty slots collapse to one slot per bag kind (normal bags, reagent bag) showing how many are free; drop an item on it as usual. The rest stay hidden until needed.
- **Alt + right-click** an item to pick its category, go back to Automatic, or type a new category name. The choice applies to every stack of that item and is saved in your profile. A plain right-click still uses, sells or deposits as normal.
- `/nytebags categories` lists your own categories and `/nytebags removecategory Name` deletes one (its items go back to automatic). The settings tab in Milestone 7 will do this too.
- A button never changes which bag and slot it stands for; categories only move where it's drawn.

## 0.4.1 (2026-11-30)
After the Milestone 4 in-game run (no errors, empty taint log; Blizzard's bank stayed open behind the Nyte bank with its deposit target set).
- The bank also opens and closes from the banker interaction itself. This client reports the banker as CharacterBanker (67), not Banker (8); before, only BANKFRAME_OPENED opened it.

## 0.4.0 (2026-11-30)
Milestone 4: the bank window.
- A Nyte bank window opens with the bank and closes when you leave, with the same grid, borders, search, sort (the game's bank Clean Up), bag strip and free-slot footer as the bags. Your bags open next to it.
- Bank slots are Blizzard's own item buttons, so right-click moves items between bank and bags, and dragging, splitting and linking work as usual.
- Blizzard's bank window stays open behind the scenes but is invisible and off screen. Right-click deposits depend on it, so it isn't closed or changed. The **Default** button shows it again, for buying bank slots or bags, the account bank, or depositing gold.
- The x or Escape on the bank window ends the bank visit, like closing Blizzard's bank.

## 0.3.2 (2026-11-30)
- Fixed: every item showed a blue glow after logging in or reloading, until you hovered it. Blizzard's item button comes with a store-item highlight switched on, and Blizzard's bags hide it each time they draw a slot. Nyte Bags now hides it (and the new-item glow) when it creates each button. A proper new-item marker is part of Milestone 6.

## 0.3.1 (2026-11-30)
After the Milestone 3 in-game run (no errors, empty taint log).
- Locks on equipped gear (the game sends those with one argument) no longer trigger a bag rescan. A sort fired about 390 of them.

## 0.3.0 (2026-11-30)
Milestone 3: search, sort, footer, bag strip.
- **Search box** in the title bar. Items that don't match are dimmed. Matches part of the name, type, subtype or equip slot (`cloth`, `potion`, `head`), and `ilvl>50` / `ilvl<=30` (also `>=`, `<`, `=`) for gear. Several words must all match. Closing the window clears it.
- **Sort button**: the game's own Clean Up (`C_Container.SortBags`), so items move exactly as with Blizzard's button. Disabled during combat (the game can't move items then).
- **Footer**: free/total slots (the keyring doesn't count), tracked currencies, and gold with coin icons. Updates when money or currencies change.
- **Bag strip** under the title: one button per bag. Hover highlights that bag's slots, click shows only that bag, click again shows all. The key button shows or hides the keyring. The strip can be turned off (setting arrives with the settings tab).

## 0.2.0 (2026-11-30)
Milestone 2: the bag window.
- One window with every bag (backpack, four bags, reagent bag) in a flat grid, 12 columns. Flat Nyte style: dark fill, 1 px borders colored by item quality (grey for junk), stack counts, locked items greyed out, cooldown swipes, used/total slots in the footer.
- Item buttons are Blizzard's own bag buttons, so using, equipping, splitting (Shift-click), dragging, linking, vendor selling and tooltips behave exactly like the default bags, in and out of combat.
- B, the bag bar buttons, vendors, the mailbox and the bank now open Nyte Bags. Blizzard's bag frames never open. The keyring button adds the keyring to the window.
- Only the slots that change are redrawn; a new bag lays the grid out again. Changes while the window is closed are applied when it opens.
- Escape and the x close it. `/nytebags` alone toggles it. The window can be moved with NyteCore's movers (`/nyte`).

## 0.1.1 (2026-11-30)
After the first in-game run (no errors; bag IDs, bank tabs, item level, quest flags and keyring all read correctly).
- Locking an item in the main bank now updates the bank: the client reports those locks as bag -2, not as the bank's own tab.

## 0.1.0 (2026-11-30)
Milestone 1: compat layer and item model. No window yet.
- `API.lua`: one place for every bag and bank call. Finds the bag IDs from the client (backpack, four bags, reagent bag, keyring, character bank tabs, account bank tabs) and reads slots, quest info, item level, cooldowns and new-item flags without calling versioned APIs anywhere else.
- `Inventory.lua`: flat item model per window. Rescans only bags that changed and reports exactly which slots changed.
- `/nytebags dump` lists your bags, keyring and bank in chat. `/nytebags api` shows what this client supports.
- A session log (saved on `/reload`) records which bag events fire, which Blizzard bag functions B / the bag bar / vendors / the bank call, and a dump of the bags and the bank. It feeds Milestone 2.
- NyteCore is embedded (`Libs\NyteCore`, pinned to v0.6.0).
