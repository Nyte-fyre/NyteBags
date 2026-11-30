# Changelog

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
