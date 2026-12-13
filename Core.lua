-- Supply Line: your watch list, your guildmates' requests, and noticing when
-- you loot something on either.
--
-- My list (per character): items with a wanted count (0 = any) and a "share"
-- flag. Guild requests (per account, per guild): the shared lists of
-- guildmates, kept between sessions. Nothing is sent or shown from others
-- unless you turn it on (Settings); the Share now / Ask guild buttons always
-- work by hand.

local ADDON, ns = ...

ns.VERSION = (C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata)(ADDON, "Version") or "?"
local SHARE_EVERY = 12 * 3600      -- automatic sharing: at most twice a day
local ANSWER_GAP = 300             -- answer "send me your lists" at most every 5 minutes
local KEEP_DAYS = 21               -- guild requests older than this are dropped
local PER_PART = 18                -- items per message (stays under 255 bytes)

local DEFAULTS = {
    shareList = false,      -- share my list: at login twice a day, and answer guildmates who ask
    acceptRequests = false, -- show and alert guildmates' requests
    alertMine = true,       -- alert when I loot something on my list
    alertGuild = true,      -- alert when I loot something a guildmate wants (needs acceptRequests)
    sound = "ready",
    alert = { x = 0, y = 170, hold = 8, size = 14, font = "friz", outline = "none", style = "dialog", v = 2 },   -- looks and place (XP To Go style)
    guilds = {},            -- [guild key] = { players = { [name] = { t, ver, items = { [id] = count } } } }
    lastShare = 0,
    lastAsk = 0,
}
local CHAR_DEFAULTS = {
    items = {},   -- [id] = { count = n, share = bool, added = time }
    bank = {},    -- [id] = count last seen in the bank
}

ns.seen = {}   -- [name] = { ver, at }: guildmates heard from this session

------------------------------------------------------------------------
-- helpers
------------------------------------------------------------------------

function ns.Print(msg) print("|cffe0a040Supply Line:|r " .. tostring(msg)) end

local function Try(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d, e, f, g, h, i, j, k = pcall(fn, ...)
    if ok then return a, b, c, d, e, f, g, h, i, j, k end
end
ns.Try = Try

-- Values can be "secret" on this client: treat those as unknown.
local function Known(v)
    if issecretvalue and v ~= nil and issecretvalue(v) then return nil end
    return v
end
ns.Known = Known

local function Short(name) return (tostring(name or ""):gsub("%-.*$", "")) end
ns.Short = Short
-- Your name as guildmates' messages carry it. Forever names have a surname
-- ("Hover State"), which UnitName hands back separately.
local function Me()
    local name, surname = UnitName("player")
    name, surname = Known(name), Known(surname)
    if type(surname) == "string" and surname ~= "" then
        local sep = Constants and Constants.CharacterNameSeparatorConsts and Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR or " "
        return Short(tostring(name) .. sep .. surname)
    end
    return Short(name)
end
ns.Me = Me

function ns.ItemInfo(id)
    local name, link, quality, _, _, _, _, _, _, icon = Try(C_Item and C_Item.GetItemInfo or GetItemInfo, id)
    if not name and C_Item and C_Item.RequestLoadItemDataByID then Try(C_Item.RequestLoadItemDataByID, id) end
    if not icon then icon = Try(C_Item and C_Item.GetItemIconByID or GetItemIcon, id) end
    return name, link, quality, icon
end

function ns.ItemName(id)
    local name, _, quality = ns.ItemInfo(id)
    local hex = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality] and ITEM_QUALITY_COLORS[quality].hex
    return (hex or "|cffffffff") .. (name or ("item " .. id)) .. "|r", name ~= nil
end

-- Bags and bank. The game only counts the bank after you've opened it this
-- session, so Supply Line remembers what was in it (for the items you watch).
local function Count(id, bank)
    return tonumber(Try(C_Item and C_Item.GetItemCount, id, bank) or Try(GetItemCount, id, bank)) or 0
end
function ns.Have(id)
    local bags, all = Count(id, false), Count(id, true)
    local saved = ns.char and ns.char.bank and ns.char.bank[id] or 0
    return math.max(all, bags + saved)
end
local bankOpen = false
function ns.NoteBank()
    if not (bankOpen and ns.char) then return end
    for id in pairs(ns.char.items) do
        ns.char.bank[id] = math.max(0, Count(id, true) - Count(id, false))
    end
end

-- What to tell the guild you still need: wanted minus what you have.
-- 0 = "any amount"; nil = you have enough, leave it off.
function ns.StillNeed(e, id)
    local want = e.count or 0
    if want <= 0 then return 0 end
    local need = want - ns.Have(id)
    return need > 0 and need or nil
end

-- A fingerprint of what Share would send, to notice when it's out of date.
local function ShareSignature()
    local list = {}
    for id, e in pairs(ns.char.items) do
        if e.share then
            local need = ns.StillNeed(e, id)
            if need then list[#list + 1] = id .. ":" .. need end
        end
    end
    table.sort(list)
    return table.concat(list, ","), list
end

function ns.CountText(n) return (n or 0) > 0 and tostring(n) or "any" end

local function Changed() if ns.Refresh then ns.Refresh() end end
ns.Changed = Changed

-- "item:1234", a link, or an id: the item id.
function ns.IdFrom(text)
    if type(text) == "number" then return text end
    if type(text) ~= "string" then return nil end
    local id = text:match("item:(%d+)") or text:match("^%s*(%d+)%s*$")
    if id then return tonumber(id) end
    -- A typed name: works for items the game has seen this session.
    local name = text:gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then return nil end
    local _, link = Try(C_Item and C_Item.GetItemInfo or GetItemInfo, name)
    return link and tonumber(link:match("item:(%d+)")) or nil
end

------------------------------------------------------------------------
-- my list
------------------------------------------------------------------------

function ns.Mine() return ns.char.items end

function ns.Add(id, count)
    id = tonumber(id)
    if not id then return false end
    local e = ns.char.items[id]
    if e then
        if count then e.count = count end
    else
        -- New items go to the bottom of the list.
        local last = 0
        for _, other in pairs(ns.char.items) do last = math.max(last, other.order or 0) end
        ns.char.items[id] = { count = count or 0, share = true, added = time(), order = last + 1 }
    end
    ns.dirty = true
    ns.ItemInfo(id)
    Changed()
    return true
end

function ns.Remove(id)
    ns.char.items[id] = nil
    ns.dirty = true
    Changed()
end

-- The order of my list, as dragged in the window. Only for this character's view: not shared.
function ns.SetOrder(ids)
    for i, id in ipairs(ids) do
        local e = ns.char.items[id]
        if e then e.order = i end
    end
    Changed()
end

function ns.SetCount(id, count)
    local e = ns.char.items[id]
    if e then e.count = math.max(0, math.floor(tonumber(count) or 0)) ns.dirty = true Changed() end
end

function ns.SetShare(id, on)
    local e = ns.char.items[id]
    if e then e.share = on and true or false ns.dirty = true Changed() end
end

------------------------------------------------------------------------
-- guild requests
------------------------------------------------------------------------

function ns.GuildKey()
    if not (IsInGuild and IsInGuild()) then return nil end
    local guild = Known(Try(GetGuildInfo, "player"))
    if type(guild) ~= "string" or guild == "" then return nil end
    local realm = Known(Try(GetRealmName)) or ""
    return guild .. "-" .. realm
end

local function GuildData()
    local key = ns.GuildKey()
    if not key then return nil end
    ns.db.guilds[key] = ns.db.guilds[key] or { players = {} }
    return ns.db.guilds[key]
end

local function Prune()
    local cutoff = time() - KEEP_DAYS * 86400
    local me = Me()
    for _, g in pairs(ns.db.guilds) do
        for name, p in pairs(g.players or {}) do
            -- old lists, and your own (stored by 0.1-0.4 under your full name)
            if (p.t or 0) < cutoff or name == me then g.players[name] = nil end
        end
    end
end

-- Everyone who wants this item: { { name, count, t }, ... } (only when
-- accepting requests). Your own other characters count too: handy for mail.
function ns.WantedBy(id)
    local out = {}
    if not ns.db.acceptRequests then return out end
    local g = GuildData()
    if not g then return out end
    local me = Me()
    for name, p in pairs(g.players) do
        if name ~= me and p.items and p.items[id] then
            out[#out + 1] = { name = name, count = p.items[id], t = p.t }
        end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

-- Items guildmates want: { [id] = { {name, count, t}, ... } }.
function ns.GuildWants()
    local out = {}
    if not ns.db.acceptRequests then return out end
    local g = GuildData()
    if not g then return out end
    local me = Me()
    for name, p in pairs(g.players) do
        if name ~= me then
            for id, count in pairs(p.items or {}) do
                out[id] = out[id] or {}
                table.insert(out[id], { name = name, count = count, t = p.t })
            end
        end
    end
    return out
end

function ns.GuildPlayers()
    local g = GuildData()
    return g and g.players or {}
end

------------------------------------------------------------------------
-- sharing
------------------------------------------------------------------------

function ns.Share(byHand)
    if not (IsInGuild and IsInGuild()) then
        if byHand then ns.Print("you're not in a guild.") end
        return
    end
    -- How many you still need, not how many you want in all.
    local sig, list = ShareSignature()
    ns.char.sharedSig = sig
    local t = GetServerTime and GetServerTime() or time()
    local parts = math.max(1, math.ceil(#list / PER_PART))
    for i = 1, parts do
        local chunk = {}
        for j = (i - 1) * PER_PART + 1, math.min(#list, i * PER_PART) do chunk[#chunk + 1] = list[j] end
        ns.SendGuild(table.concat({ "N1", ns.VERSION, t, i, parts, table.concat(chunk, ",") }, ns.SEP))
    end
    ns.db.lastShare = time()
    ns.dirty = false
    if byHand then ns.Print(("shared %d item%s with the guild."):format(#list, #list == 1 and "" or "s")) end
    Changed()
end

function ns.Ask(byHand)
    if not (IsInGuild and IsInGuild()) then
        if byHand then ns.Print("you're not in a guild.") end
        return
    end
    ns.SendGuild(table.concat({ "Q1", ns.VERSION }, ns.SEP))
    ns.db.lastAsk = time()
    if byHand then ns.Print("asked guildmates with Supply Line for their lists. Answers come in over the next minute.") end
    Changed()
end

local lastAnswer = -math.huge
local function OnAddonMessage(prefix, text, dist, sender)
    prefix, text, dist, sender = Known(prefix), Known(text), Known(dist), Known(sender)
    if (prefix ~= ns.PREFIX and prefix ~= ns.OLD_PREFIX) or dist ~= "GUILD" or type(text) ~= "string" or type(sender) ~= "string" then return end
    local name = Short(sender)
    if name == Me() then return end
    local f = { strsplit(ns.SEP, text) }
    local kind = f[1]
    ns.seen[name] = { ver = f[2], at = time() }
    if kind == "Q1" then
        -- Answer only if you share your list, and not too often.
        if ns.db.shareList and GetTime() - lastAnswer > ANSWER_GAP then
            lastAnswer = GetTime()
            C_Timer.After(2 + math.random() * 10, function() ns.Share(false) end)
        end
    elseif kind == "N1" then
        local t, part, parts = tonumber(f[3]), tonumber(f[4]), tonumber(f[5])
        if not (t and part and parts) or parts > 50 then return end
        local g = GuildData()
        if not g then return end
        local p = g.players[name]
        if part == 1 or not p or p.t ~= t then
            if p and p.t and t < p.t then return end      -- older than what we have
            p = { t = t, ver = f[2], items = {} }
            g.players[name] = p
        end
        for pair in (f[6] or ""):gmatch("[^,]+") do
            local id, count = pair:match("^(%d+):(%d+)$")
            if id then p.items[tonumber(id)] = tonumber(count) end
        end
    end
    Changed()
end

------------------------------------------------------------------------
-- noticing what you loot
------------------------------------------------------------------------

-- Blizzard's "You receive loot: %s." as a pattern (handles %1$s forms).
local function Pattern(fmt)
    if type(fmt) ~= "string" then return nil end
    fmt = fmt:gsub("%%%d%$", "%%")
    fmt = fmt:gsub("([%^%$%(%)%.%[%]%*%+%-%?])", "%%%1")
    return "^" .. fmt:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)") .. "$"
end

-- Multiple first, so "x5" is read as a count.
local SELF_LINES = { "LOOT_ITEM_SELF_MULTIPLE", "LOOT_ITEM_PUSHED_SELF_MULTIPLE", "LOOT_ITEM_CREATED_SELF_MULTIPLE",
    "LOOT_ITEM_SELF", "LOOT_ITEM_PUSHED_SELF", "LOOT_ITEM_CREATED_SELF" }

-- What it means that you got this item: nil if nobody is looking for it.
function ns.Why(id, n)
    local mine = ns.char.items[id]
    local wanted = ns.WantedBy(id)
    -- Your own list: only until you have as many as you want. The loot line
    -- can come before or after the bags update, so count what you had before
    -- this loot (at worst one alert too many, never one too few).
    local enough = mine and (mine.count or 0) > 0 and ns.Have(id) - (n or 1) >= mine.count
    local forMe = mine and ns.db.alertMine and not enough
    local forGuild = #wanted > 0 and ns.db.alertGuild
    if not (forMe or forGuild) then return nil end
    return { mine = forMe and mine or nil, wanted = forGuild and wanted or {} }
end

local function OnLoot(text)
    text = Known(text)
    if type(text) ~= "string" then return end
    for _, key in ipairs(SELF_LINES) do
        local p = Pattern(_G[key])
        if p then
            local link, n = text:match(p)
            if link then
                local id = tonumber(link:match("item:(%d+)"))
                if id then
                    local why = ns.Why(id, tonumber(n) or 1)
                    if why and ns.ShowAlert then ns.ShowAlert(id, tonumber(n) or 1, why) end
                    Changed()
                end
                return
            end
        end
    end
end

------------------------------------------------------------------------
-- tooltips: "On your Supply Line list" / "Wanted by Bob (20)"
------------------------------------------------------------------------

local function AddLines(tooltip, id)
    if not id or not ns.char then return end
    local mine = ns.char.items[id]
    if mine then
        local want = mine.count or 0
        tooltip:AddLine(("|cffe0a040Supply Line:|r on your list (have %d%s)"):format(ns.Have(id),
            want > 0 and (" / want " .. want) or ""), 1, 1, 1)
    end
    local wanted = ns.WantedBy(id)
    if #wanted > 0 then
        local names = {}
        for _, w in ipairs(wanted) do names[#names + 1] = w.name .. " (" .. ns.CountText(w.count) .. ")" end
        tooltip:AddLine("|cffe0a040Supply Line:|r wanted by " .. table.concat(names, ", "), 1, 1, 1, true)
    end
end

local function HookTooltips()
    if TooltipDataProcessor and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
            if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
            local id = data and Known(data.id)
            if type(id) == "number" then pcall(AddLines, tooltip, id) end
        end)
        return
    end
    for _, tip in ipairs({ GameTooltip, ItemRefTooltip }) do
        if tip and tip.HookScript then
            tip:HookScript("OnTooltipSetItem", function(self)
                local _, link = self:GetItem()
                local id = link and tonumber(link:match("item:(%d+)"))
                if id then pcall(AddLines, self, id) end
            end)
        end
    end
end

------------------------------------------------------------------------
-- Alt-click an item (bags, chat links...) to add it to your list
------------------------------------------------------------------------

local function HookClicks()
    if type(HandleModifiedItemClick) ~= "function" then return end
    hooksecurefunc("HandleModifiedItemClick", function(link)
        if not (IsAltKeyDown and IsAltKeyDown()) or IsShiftKeyDown() or IsControlKeyDown() then return end
        local id = ns.IdFrom(Known(link))
        if not id then return end
        if ns.char.items[id] then
            ns.Print(ns.ItemName(id) .. " is already on your list.")
        else
            ns.Add(id, 0)
            ns.Print("added " .. ns.ItemName(id) .. " to your list. /supply to set how many.")
        end
    end)
    -- Shift-click an item anywhere (bags, auction house, profession
    -- window, chat) while the Supply Line window is open and you are not
    -- typing in chat: put the link in the add box. Different windows reach
    -- links through different functions, so listen to all of them.
    local function ChatOpen()
        local eb = (ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow())
            or (ChatFrameUtil and ChatFrameUtil.GetActiveWindow and ChatFrameUtil.GetActiveWindow())
        return eb ~= nil
    end
    local function TakeLink(link)
        local box = ns.addBox
        if not (box and type(link) == "string" and link:find("item:", 1, true)) then return end
        if not (box:IsVisible() and (box:HasFocus() or not ChatOpen())) then return end
        box:SetText(link)
        box:SetFocus()
        box:SetCursorPosition(#link)
    end
    hooksecurefunc("HandleModifiedItemClick", function(link)
        if IsShiftKeyDown and IsShiftKeyDown() and not (IsAltKeyDown() or IsControlKeyDown()) then TakeLink(link) end
    end)
    if type(ChatEdit_InsertLink) == "function" then hooksecurefunc("ChatEdit_InsertLink", TakeLink) end
    if ChatFrameUtil and type(ChatFrameUtil.InsertLink) == "function" then hooksecurefunc(ChatFrameUtil, "InsertLink", TakeLink) end
end

------------------------------------------------------------------------
-- automatic sharing (only with "Share my list" on): at login and every
-- 12 hours, plus asking for lists once a day
------------------------------------------------------------------------

local function Tick()
    if ns.db.shareList and IsInGuild and IsInGuild() then
        if time() - (ns.db.lastShare or 0) >= SHARE_EVERY then ns.Share(false) end
    end
    if ns.db.acceptRequests and IsInGuild and IsInGuild() then
        if time() - (ns.db.lastAsk or 0) >= SHARE_EVERY then ns.Ask(false) end
    end
    C_Timer.After(1800, Tick)
end

------------------------------------------------------------------------
-- events
------------------------------------------------------------------------

-- Missing settings get their defaults, also inside tables saved by an
-- older version.
local function Fill(t, defaults)
    for k, v in pairs(defaults) do
        if type(v) == "table" then
            if type(t[k]) ~= "table" then t[k] = {} end
            Fill(t[k], v)
        elseif t[k] == nil then
            t[k] = v
        end
    end
end

------------------------------------------------------------------------
-- Coming from Scrounger (this addon's old name). With both installed for
-- one login, your list and settings are copied over once; then the old
-- addon can be removed. Only copies what looks like ours (another addon
-- is also called Scrounger).
------------------------------------------------------------------------

local function Copy(t)
    if type(t) ~= "table" then return t end
    local c = {}
    for k, v in pairs(t) do c[k] = Copy(v) end
    return c
end

local function LooksLikeOurList(items)
    if type(items) ~= "table" then return false end
    for id, e in pairs(items) do
        if type(id) ~= "number" or type(e) ~= "table" or type(e.count) ~= "number" then return false end
    end
    return true
end

local function MigrateFromScrounger()
    local old, oldChar = rawget(_G, "ScroungerDB"), rawget(_G, "ScroungerCharDB")
    local copied = 0
    if type(oldChar) == "table" and not ns.char.fromScrounger and LooksLikeOurList(oldChar.items) then
        ns.char.fromScrounger = true
        if next(ns.char.items) == nil then
            ns.char.items = Copy(oldChar.items)
            ns.char.bank = Copy(type(oldChar.bank) == "table" and oldChar.bank or {})
            ns.char.sharedSig = oldChar.sharedSig
            for _ in pairs(ns.char.items) do copied = copied + 1 end
        end
    end
    if type(old) == "table" and not ns.db.fromScrounger and type(old.guilds) == "table" then
        ns.db.fromScrounger = true
        for k, v in pairs(DEFAULTS) do
            if old[k] ~= nil and type(old[k]) == type(v) then ns.db[k] = Copy(old[k]) end
        end
        if type(ns.db.alert) ~= "table" or ns.db.alert.v ~= 2 then ns.db.alert = nil end
        Fill(ns.db, DEFAULTS)
        if ns.ApplyStyle then ns.ApplyStyle() end
        ns.Print("copied your Scrounger settings and guild requests.")
    end
    if copied > 0 then
        ns.Print(("copied your Scrounger list (%d item%s). You can remove the old Scrounger addon now."):format(
            copied, copied == 1 and "" or "s"))
    end
    Changed()
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("CHAT_MSG_ADDON")
events:RegisterEvent("CHAT_MSG_LOOT")
events:RegisterEvent("BAG_UPDATE_DELAYED")
events:RegisterEvent("BANKFRAME_OPENED")
events:RegisterEvent("BANKFRAME_CLOSED")
events:RegisterEvent("PLAYERBANKSLOTS_CHANGED")
events:RegisterEvent("GET_ITEM_INFO_RECEIVED")
events:SetScript("OnEvent", function(_, event, ...)
    local ok, err = pcall(function(...)
        if event == "ADDON_LOADED" then
            if ... ~= ADDON then return end
            SupplyLineDB = SupplyLineDB or {}
            SupplyLineCharDB = SupplyLineCharDB or {}
            Fill(SupplyLineCharDB, CHAR_DEFAULTS)
            -- 0.1-0.3 saved the alert's top edge: start the new alert at its default spot.
            if SupplyLineDB.alert and SupplyLineDB.alert.v ~= 2 then SupplyLineDB.alert = nil end
            Fill(SupplyLineDB, DEFAULTS)
            ns.db, ns.char = SupplyLineDB, SupplyLineCharDB
            SupplyLineDB.hold = nil
            if ns.ApplyStyle then ns.ApplyStyle() end
            Prune()
            HookTooltips()
            HookClicks()
        elseif event == "PLAYER_LOGIN" then
            MigrateFromScrounger()
            Prune()   -- your name (with surname) is certain by now
            -- Guild info takes a moment after login.
            C_Timer.After(30, Tick)
        elseif event == "CHAT_MSG_ADDON" then
            OnAddonMessage(...)
        elseif event == "CHAT_MSG_LOOT" then
            OnLoot(...)
        else
            if event == "BANKFRAME_OPENED" then bankOpen = true end
            ns.NoteBank()
            if event == "BANKFRAME_CLOSED" then bankOpen = false end
            -- Counts changed: is the list guildmates have out of date now?
            if ns.char.sharedSig and ShareSignature() ~= ns.char.sharedSig then ns.dirty = true end
            if event == "BAG_UPDATE_DELAYED" and ns.RecountAlert then ns.RecountAlert() end
            Changed()
        end
    end, ...)
    if not ok then ns.Print("|cffff5555error (" .. event .. "):|r " .. tostring(err)) end
end)

------------------------------------------------------------------------
-- /supply, /supplyline
------------------------------------------------------------------------

SLASH_SUPPLYLINE1 = "/supplyline"
SLASH_SUPPLYLINE2 = "/supply"
SlashCmdList.SUPPLYLINE = function(msg)
    msg = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local cmd, rest = msg:match("^(%S+)%s*(.*)$")
    cmd = (cmd or ""):lower()
    if cmd == "add" then
        local count = tonumber(rest:match("(%d+)%s*$"))
        local item = count and rest:gsub("%s*%d+%s*$", "") or rest
        local id = ns.IdFrom(item)
        if not id then ns.Print("usage: /supply add <item link or name> [how many]") return end
        ns.Add(id, count)
        ns.Print(("added %s (%s)."):format(ns.ItemName(id), ns.CountText(ns.char.items[id].count)))
    elseif cmd == "remove" or cmd == "rm" then
        local id = ns.IdFrom(rest)
        if id and ns.char.items[id] then ns.Remove(id) ns.Print("removed " .. ns.ItemName(id) .. ".")
        else ns.Print("usage: /supply remove <item link or name>") end
    elseif cmd == "count" then
        -- What the game reports for one item, to check the numbers.
        local id = ns.IdFrom(rest)
        if not id then ns.Print("usage: /supply count <item link or name>") return end
        local bags = Try(C_Item and C_Item.GetItemCount, id, false)
        local all = Try(C_Item and C_Item.GetItemCount, id, true)
        local old = Try(GetItemCount, id, true)
        ns.Print(("%s: bags %s, bags+bank %s (old API %s), remembered bank %s -> Supply Line counts %d"):format(
            ns.ItemName(id), tostring(bags), tostring(all), tostring(old), tostring(ns.char.bank[id]), ns.Have(id)))
    elseif cmd == "share" then ns.Share(true)
    elseif cmd == "ask" then ns.Ask(true)
    elseif cmd == "settings" or cmd == "options" then if ns.ShowSettings then ns.ShowSettings(true) end
    elseif cmd == "test" then
        if ns.TestAlert then ns.TestAlert() end
    else
        if ns.Toggle then ns.Toggle() end
    end
end

-- For other addons (Quest Scrounger's "Add what's missing" button).
SupplyLineAPI = {
    Add = function(id, count) return ns.Add(id, count) end,
    Count = function(id) local e = ns.char and ns.char.items[id] return e and (e.count or 0) or nil end,
}

function SupplyLine_OnAddonCompartmentClick()
    if ns.Toggle then ns.Toggle() end
end
