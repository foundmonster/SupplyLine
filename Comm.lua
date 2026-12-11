-- Supply Line: hidden addon messages to your guild.
--
-- Only players with Supply Line get them; nothing shows in chat. Guild only:
-- WoW Forever refuses addon messages on custom channels, and the guild is
-- who this is for anyway. The server throttles at about ten addon messages
-- in ten seconds, so everything goes through a slow queue (one message every
-- 1.5 seconds), and lists are only sent a couple of times a day or when you
-- press a button.
--
-- Messages: fields joined by "~", the first one is the type.
--   N1~version~time~part~parts~id:count,id:count,...   my list (part 1 starts it over)
--   Q1~version                                           "send me your lists"

local _, ns = ...

ns.PREFIX = "SupplyLine"
ns.OLD_PREFIX = "Scrounger"   -- the old name: still read lists from guildmates who haven't updated
ns.SEP = "~"
local GAP = 1.5            -- seconds between messages we send
local queue, sending = {}, false

local function Pump()
    local msg = table.remove(queue, 1)
    if not msg then sending = false return end
    if C_ChatInfo and C_ChatInfo.SendAddonMessage and IsInGuild and IsInGuild() then
        pcall(C_ChatInfo.SendAddonMessage, ns.PREFIX, msg, "GUILD")
    end
    C_Timer.After(GAP, Pump)
end

function ns.SendGuild(msg)
    if #msg > 250 then msg = msg:sub(1, 250) end
    for _, q in ipairs(queue) do if q == msg then return end end   -- same one already waiting
    queue[#queue + 1] = msg
    if not sending then sending = true Pump() end
end

function ns.QueueLength() return #queue end

if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
    C_ChatInfo.RegisterAddonMessagePrefix(ns.PREFIX)
    C_ChatInfo.RegisterAddonMessagePrefix(ns.OLD_PREFIX)
end
