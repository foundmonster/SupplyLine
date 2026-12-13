# Supply Line changelog

## 0.5.2

- Resize the window by dragging its bottom-right corner. The size is remembered.
- Reorder your list by dragging a row up or down. New items go to the bottom. The order is only for you; it isn't shared.

## 0.5.1

- Shift-click an item in the auction house, a profession window, your bags or chat to put it in the add box, whenever the Supply Line window is open and you aren't typing in chat (before, the box had to have focus).
- The add box also takes an item ID.

## 0.5.0
- Renamed from Scrounger to Supply Line (another addon already uses the name Scrounger). Commands are now `/supply` and `/supplyline`.
- Your list and settings carry over: keep the old Scrounger enabled for one login next to Supply Line, and they're copied once. Then remove Scrounger.
- Lists shared by guildmates still on Scrounger keep arriving until they update.

## 0.4.4
- The alert counts your bags again 0.5, 1.5 and 3 seconds after it appears, so it shows the right number when the bags update late.
- New `/scr count <item>` (now `/supply count`) to show how an item is counted.

## 0.4.3
- The alert fixes its count once your bags update (it could show one less than you have).

## 0.4.2
- List rows read "need 3 more · have 5 of 8", "enough", or "any amount · have 5".

## 0.4.1
- Sharing sends only what you still need; items you have enough of are left off.
- Bank counts are remembered for watched items.
- Your own list no longer shows up under guild requests.

## 0.4.0
- New alert look, with frame styles, fonts, outline, size, sound and display time in Settings, and a live preview.
- `SupplyLineAPI.Add(id, count)` and `SupplyLineAPI.Count(id)` for other addons.

## 0.1.0
- First version: watch list, loot alerts, tooltips, and optional guild sharing.
