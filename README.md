# Supply Line

Keep a watch list of the materials you (or your guildmates) are after, and get told the moment you loot one.

Made for **WoW Forever**.

## What it does

- **Your watch list.** Add any item with how many you want in total (or leave it empty for "any amount"). Each row shows "need 3 more · have 5 of 8", counting your bags and your bank.
- **Loot alerts.** When you loot, receive or create something on your list, an alert pops up with how many you have and how many more you need. It stops once you have enough.
- **Tooltips.** Items on your list say so on their tooltip, and items a guildmate wants show "Wanted by Bob (20)".
- **Guild requests (optional).** Share your list with your guild, and see what your guildmates are looking for. Handy for remembering to save herbs, cloth or ore for the guild's alchemist, tailor or smith. When you loot something a guildmate wants, you get an alert for that too.

## Adding items

- Alt-click any item: in your bags, a chat link, a loot window, and so on.
- Drop an item on the slot at the top of the window, or Shift-click it into the box.
- Type a name in the box.
- `/supply add <item link or name> [how many]`

## Guild sharing

Everything that talks to the guild is **off until you turn it on** in Settings:

- **Share my list automatically:** sends your list at login (at most twice a day) and answers guildmates who ask.
- **Accept guildmates' requests:** shows their lists in the window, on tooltips and in alerts.

The **Share my list now** and **Ask the guild** buttons always work by hand. Only what you still need is shared, and only items you've ticked "share" on.

Sharing uses hidden guild addon messages, sent slowly so they stay well under the game's limits. Requests older than 21 days are dropped.

## Commands

- `/supply` or `/supplyline`: open the window
- `/supply add <item> [count]`, `/supply remove <item>`
- `/supply share`: share your list now
- `/supply ask`: ask the guild for their lists
- `/supply settings`: settings (alert look, sound, display time, guild options)
- `/supply test`: show a test alert
- `/supply count <item>`: show how Supply Line counts an item (for bug reports)

## Settings

The alert can be moved and styled: frame style, font, outline, text size, sound and display time. While Settings is open, the alert shows as a live preview that you can drag.

## Coming from Scrounger?

Supply Line used to be called Scrounger. Keep the old Scrounger enabled next to Supply Line for one login: your list and settings are copied over once, and you'll get a message saying so. Then remove Scrounger.

## Notes

- The game only reports your bank after you've opened it once in a session, so Supply Line remembers bank counts for the items you watch.
- Your watch list is per character; guild requests are shared across your account.
