-- Supply Line: the loot alert, built like XP To Go's notification.
--
-- One item:
--     Save it: Runecloth x3 for Bob            (gold headline, white values)
--     Bob wants 20  |  you have 23             (white detail line)
-- Several items close together add a thin gold rule and one row each:
--     Found 3 things on watch lists
--     2 for guildmates  |  1 on your list
--     ----------------------------------------
--     Runecloth x3                 Bob wants 20
--     Dreamfoil                   you have 4 / 20
--
-- Looks (frame style, font, outline, text size, display time) are set in
-- Settings. While the Settings window is open the alert stays on screen as
-- a live preview: drag it to move it; Test plays one timed run.

local _, ns = ...

local STANDARD_FONT = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"

ns.ALERT_DEFAULTS = { x = 0, y = 170, hold = 8, size = 14, font = "friz", outline = "none", style = "dialog" }

ns.SOUNDS = {
    { "none", "No sound" },
    { "ready", "Ready check", "READY_CHECK", 8960 },
    { "warning", "Raid warning", "RAID_WARNING", 8959 },
    { "quest", "Quest complete", "IG_QUEST_LIST_COMPLETE", 878 },
    { "coin", "Coins", "LOOT_WINDOW_COIN_SOUND", 120 },
}

-- The four fonts every WoW client ships with.
ns.FONTS = {
    { key = "friz", name = "Friz Quadrata", path = STANDARD_FONT },
    { key = "arial", name = "Arial Narrow", path = "Fonts\\ARIALN.TTF" },
    { key = "morpheus", name = "Morpheus", path = "Fonts\\MORPHEUS.TTF" },
    { key = "skurri", name = "Skurri", path = "Fonts\\SKURRI.TTF" },
}
ns.OUTLINES = {
    { key = "none", name = "Shadow only", flags = "" },
    { key = "thin", name = "Thin outline", flags = "OUTLINE" },
    { key = "thick", name = "Thick outline", flags = "THICKOUTLINE" },
}
-- Frame looks, all drawn with the game's own classic window art.
ns.STYLES = {
    { key = "dialog", name = "Classic dialog", padX = 28, padY = 21, minW = 200,
      backdrop = {
          bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
          edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
          tile = true, tileSize = 32, edgeSize = 32,
          insets = { left = 11, right = 12, top = 12, bottom = 11 },
      } },
    { key = "gold", name = "Gold dialog", padX = 28, padY = 21, minW = 200,
      backdrop = {
          bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
          edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Gold-Border",
          tile = true, tileSize = 32, edgeSize = 32,
          insets = { left = 11, right = 12, top = 12, bottom = 11 },
      } },
    { key = "tooltip", name = "Tooltip", padX = 14, padY = 11, minW = 0,
      color = { 0.06, 0.06, 0.12, 0.92 },
      backdrop = {
          bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
          edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
          tile = true, tileSize = 16, edgeSize = 16,
          insets = { left = 4, right = 4, top = 4, bottom = 4 },
      } },
    { key = "none", name = "Text only", padX = 4, padY = 2, minW = 0 },
}

local FADE_IN, FADE_OUT = 0.15, 1.0
local LINE_GAP, RULE_GAP, ROW_GAP, ROW_COLUMN_GAP = 5, 7, 3, 28
local MAX_ROWS = 8

local function Find(list, key)
    for _, e in ipairs(list) do if e.key == key then return e end end
    return list[1]
end
ns.Find = Find

local function A() return ns.db and ns.db.alert or ns.ALERT_DEFAULTS end

-- A font the client lacks, or an unknown flag, must not leave the text blank.
local function SetFontSafe(fs, path, size, flags)
    local function try(p, f)
        local ok = pcall(fs.SetFont, fs, p, size, f)
        return ok and fs:GetFont() ~= nil
    end
    return try(path, flags) or try(STANDARD_FONT, flags) or try(STANDARD_FONT, "")
end
ns.SetFontSafe = SetFontSafe

local frame = CreateFrame("Frame", "SupplyLineAlertFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
frame:SetSize(320, 66)
frame:SetFrameStrata("HIGH")
frame:SetClampedToScreen(true)
frame:SetMovable(true)
frame:EnableMouse(false)
frame:RegisterForDrag("LeftButton")
frame:Hide()

-- Gold headline with white values, white detail line: the classic dialog palette.
local line1 = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
line1:SetTextColor(1, 0.82, 0)
local line2 = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
line2:SetTextColor(1, 1, 1)
local rule = frame:CreateTexture(nil, "ARTWORK")
rule:SetColorTexture(1, 0.82, 0, 0.3)
rule:SetHeight(1)
rule:Hide()
local rows, rowCount = {}, 0

local function SmallSize() return math.max(8, (A().size or 14) - 2) end
local function FontChoice() return Find(ns.FONTS, A().font).path, Find(ns.OUTLINES, A().outline).flags end

local function SetRows(list)
    rowCount = list and #list or 0
    for i = 1, rowCount do
        local row = rows[i]
        if not row then
            row = { left = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight"),
                    right = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight") }
            row.left:SetTextColor(1, 1, 1)
            row.right:SetTextColor(0.85, 0.85, 0.85)
            local path, flags = FontChoice()
            SetFontSafe(row.left, path, SmallSize(), flags)
            SetFontSafe(row.right, path, SmallSize(), flags)
            rows[i] = row
        end
        row.left:SetText(list[i][1])
        row.right:SetText(list[i][2])
        row.left:Show()
        row.right:Show()
    end
    for i = rowCount + 1, #rows do rows[i].left:Hide() rows[i].right:Hide() end
end

local dragging, anchorHalf = false, 0

-- Sizes the frame around its text. The saved position is the middle of the
-- two headline lines, so a list of rows grows downward from it.
local function Layout()
    local style = Find(ns.STYLES, A().style)
    local size, small = A().size or 14, SmallSize()
    local width = math.max(line1:GetStringWidth() or 0, line2:GetStringWidth() or 0)
    local h1, h2 = line1:GetStringHeight() or 0, line2:GetStringHeight() or 0
    if h1 <= 0 then h1 = size end
    if h2 <= 0 then h2 = small end
    local y = style.padY + h1 + LINE_GAP + h2
    anchorHalf = (y + style.padY) / 2
    line1:ClearAllPoints()
    line1:SetPoint("TOP", frame, "TOP", 0, -style.padY)
    line2:ClearAllPoints()
    line2:SetPoint("TOP", line1, "BOTTOM", 0, -LINE_GAP)
    if rowCount > 0 then
        y = y + RULE_GAP
        rule:ClearAllPoints()
        rule:SetPoint("TOPLEFT", frame, "TOPLEFT", style.padX, -y)
        rule:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -style.padX, -y)
        rule:Show()
        y = y + 1 + RULE_GAP
        for i = 1, rowCount do
            local row = rows[i]
            width = math.max(width, (row.left:GetStringWidth() or 0) + ROW_COLUMN_GAP + (row.right:GetStringWidth() or 0))
            row.left:ClearAllPoints()
            row.left:SetPoint("TOPLEFT", frame, "TOPLEFT", style.padX, -y)
            row.right:ClearAllPoints()
            row.right:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -style.padX, -y)
            y = y + math.max(row.left:GetStringHeight() or 0, small) + (i < rowCount and ROW_GAP or 0)
        end
    else
        rule:Hide()
    end
    frame:SetSize(math.max(style.minW, width + 2 * style.padX), y + style.padY)
    if not dragging then
        frame:ClearAllPoints()
        frame:SetPoint("TOP", UIParent, "CENTER", A().x or 0, (A().y or 0) + anchorHalf)
    end
end

function ns.ApplyStyle()
    local style = Find(ns.STYLES, A().style)
    if frame.SetBackdrop then
        frame:SetBackdrop(style.backdrop)            -- nil clears it
        if style.backdrop then
            local c = style.color
            frame:SetBackdropColor(c and c[1] or 1, c and c[2] or 1, c and c[3] or 1, c and c[4] or 1)
            frame:SetBackdropBorderColor(1, 1, 1, 1)
        end
    end
    local path, flags = FontChoice()
    SetFontSafe(line1, path, A().size or 14, flags)
    SetFontSafe(line2, path, SmallSize(), flags)
    for _, row in ipairs(rows) do
        SetFontSafe(row.left, path, SmallSize(), flags)
        SetFontSafe(row.right, path, SmallSize(), flags)
    end
    Layout()
end

------------------------------------------------------------------------
-- what it says
------------------------------------------------------------------------

local function White(t) return "|cffffffff" .. tostring(t) .. "|r" end
local SEP = "  |cff808080|||r  "

local active = {}   -- { id, n, why }, newest last
local shownAt, preview, testing = 0, false, false

local function ItemText(e)
    return ns.ItemName(e.id) .. (e.n > 1 and White(" x" .. e.n) or "")
end

-- "Bob wants 20, Sue wants any" / "you have 23 / 40"
local function Wants(e)
    local parts = {}
    for _, w in ipairs(e.why.wanted or {}) do
        parts[#parts + 1] = ("%s wants %s"):format(White(w.name), White(ns.CountText(w.count)))
    end
    return table.concat(parts, ", ")
end
local function Mine(e)
    local have = ns.Have(e.id)
    local want = e.why.mine and e.why.mine.count or 0
    if e.why.mine and want > 0 then return ("you have %s / %s"):format(White(have), White(want)) end
    return ("you have %s"):format(White(have))
end

local recounting = false   -- updating counts on an alert already up: keep its timing
local function Show(text1, text2, list)
    line1:SetText(text1)
    line2:SetText(text2)
    SetRows(list)
    Layout()
    if recounting then return end
    if frame:IsShown() then shownAt = GetTime() - FADE_IN   -- already up: no second fade-in
    else
        shownAt = GetTime()
        frame:SetAlpha(0)
        frame:Show()
    end
end

local function Render()
    if #active == 1 then
        local e = active[1]
        local wanted = e.why.wanted or {}
        if #wanted > 0 then
            local who = #wanted == 1 and White(wanted[1].name) or (White(#wanted) .. " guildmates")
            Show(("Save it: %s for %s"):format(ItemText(e), who), Wants(e) .. SEP .. Mine(e))
        else
            Show(("Found %s"):format(ItemText(e)), Mine(e) .. (e.why.mine and "  |cff808080(on your list)|r" or ""))
        end
        return
    end
    local guild, mine, list = 0, 0, {}
    for i = math.max(1, #active - MAX_ROWS + 1), #active do
        local e = active[i]
        if #(e.why.wanted or {}) > 0 then guild = guild + 1 else mine = mine + 1 end
        list[#list + 1] = { ItemText(e), #(e.why.wanted or {}) > 0 and Wants(e) or Mine(e) }
    end
    local summary = {}
    if guild > 0 then summary[#summary + 1] = White(guild) .. " for guildmates" end
    if mine > 0 then summary[#summary + 1] = White(mine) .. " on your list" end
    Show(("Found %s things on watch lists"):format(White(#active)), table.concat(summary, SEP), list)
end

local lastSound = -100
local function Sound()
    if GetTime() - lastSound < 3 then return end
    for _, s in ipairs(ns.SOUNDS) do
        if s[1] == ns.db.sound and s[4] then
            lastSound = GetTime()
            pcall(PlaySound, SOUNDKIT and SOUNDKIT[s[3]] or s[4], "Master")
        end
    end
end

function ns.ShowAlert(id, n, why)
    if preview and not testing then active = {} end   -- a real loot replaces the sample
    for i, e in ipairs(active) do
        if e.id == id then table.remove(active, i) break end
    end
    active[#active + 1] = { id = id, n = n or 1, why = why }
    Render()
    Sound()
    -- The loot line can come before the item is in your bags: count again shortly.
    C_Timer.After(0.5, ns.RecountAlert)
    C_Timer.After(1.5, ns.RecountAlert)
    C_Timer.After(3, ns.RecountAlert)
end

-- Bags changed while the alert is up: redo its "you have" numbers.
function ns.RecountAlert()
    if not frame:IsShown() or #active == 0 then return end
    recounting = true
    pcall(Render)
    recounting = false
end

frame:SetScript("OnUpdate", function(self)
    local t = GetTime() - shownAt
    if preview and not testing then
        self:SetAlpha(math.max(0, math.min(1, t / FADE_IN)))
        return
    end
    local hold = A().hold or 8
    if t < FADE_IN then self:SetAlpha(math.max(0, t / FADE_IN))
    elseif t < FADE_IN + hold then self:SetAlpha(1)
    elseif t < FADE_IN + hold + FADE_OUT then self:SetAlpha(1 - (t - FADE_IN - hold) / FADE_OUT)
    elseif preview then
        testing = false                -- timed run over: pause, then the preview fades back in
        self:SetAlpha(0)
        shownAt = GetTime() + 0.5
    else
        self:Hide()
    end
end)
frame:SetScript("OnHide", function() active = {} end)
frame:SetScript("OnDragStart", function(self)
    if preview then dragging = true self:StartMoving() end
end)
frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    dragging = false
    if self.SetUserPlaced then self:SetUserPlaced(false) end   -- position is kept in SupplyLineDB
    local cx, top = self:GetCenter(), self:GetTop()
    local ux, uy = UIParent:GetCenter()
    if cx and top and ux then
        A().x, A().y = math.floor(cx - ux + 0.5), math.floor(top - uy - anchorHalf + 0.5)
    end
    Layout()
end)

------------------------------------------------------------------------
-- preview, test, reset (used by the Settings window)
------------------------------------------------------------------------

local function Sample()
    local id = next(ns.char and ns.char.items or {}) or 14047
    local id2 = next(ns.char and ns.char.items or {}, id) or 2589
    return {
        { id = id, n = 3, why = { wanted = { { name = "Guildmate", count = 20 } } } },
        { id = id2, n = 1, why = { mine = ns.char and ns.char.items[id2] or { count = 20 }, wanted = {} } },
    }
end

-- Preview: the alert stays on screen with sample text and can be dragged.
function ns.SetPreview(on)
    preview, testing = on and true or false, false
    frame:EnableMouse(preview)
    if preview then
        active = { Sample()[1] }
        Render()
    else
        frame:Hide()
    end
end

-- One alert with real timing (two items, to show the list). Inside the
-- preview it fades out, pauses and comes back.
function ns.TestAlert()
    active = Sample()
    Render()
    Sound()
    testing = preview
end

function ns.ResetAlertPosition()
    A().x, A().y = ns.ALERT_DEFAULTS.x, ns.ALERT_DEFAULTS.y
    Layout()
end

function ns.ResetAlertLooks()
    for k, v in pairs(ns.ALERT_DEFAULTS) do
        if k ~= "x" and k ~= "y" then A()[k] = v end
    end
    ns.ApplyStyle()
end
