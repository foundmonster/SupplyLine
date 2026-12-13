-- Supply Line: the window. Classic game art like Liminal Finder / XP To Go:
-- dialog border with a solid fill, gold header plate, red panel buttons.
--
--   +-------------------------------+-------------------------------+
--   | (gear)  My list               | Guild requests                |
--   | [drop] [item box] [#] [Add]   | item, who wants it, you have  |
--   | item  have/want  [#] [x]share |                               |
--   | ...                           | ...                           |
--   | [ Share my list now ]         | [ Ask the guild for lists ]   |
--   | last shared ...               | N guildmates seen ...         |
--   +-------------------------------+-------------------------------+
-- Settings window (the gear): sharing, accepting, alerts.

local _, ns = ...

local W, H, PAD = 790, 560, 24
local COL_W = (W - PAD * 3) / 2
local ROW_H = 36
local BACKDROP_TEMPLATE = BackdropTemplateMixin and "BackdropTemplate" or nil
local DIALOG_BACKDROP = {
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 32,
    insets = { left = 11, right = 12, top = 12, bottom = 11 },
}
local BOX_BACKDROP = {
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

local win, settings, shownError

------------------------------------------------------------------------
-- small builders
------------------------------------------------------------------------

local function Text(parent, font, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    return fs
end

local function Button(parent, label, width, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    b:SetText(label)
    if onClick then b:SetScript("OnClick", onClick) end
    return b
end

local function BigButton(parent, label, width, onClick)
    local b = Button(parent, label, width, onClick)
    b:SetHeight(30)
    if GameFontNormalLarge then b:SetNormalFontObject(GameFontNormalLarge) end
    if GameFontHighlightLarge then b:SetHighlightFontObject(GameFontHighlightLarge) end
    if GameFontDisableLarge then b:SetDisabledFontObject(GameFontDisableLarge) end
    return b
end

local function Tip(frame, fn)
    frame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        fn(GameTooltip, self)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function Box(parent)
    local box = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    if box.SetBackdrop then
        box:SetBackdrop(BOX_BACKDROP)
        box:SetBackdropColor(0.02, 0.02, 0.03, 1)
        box:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
    end
    return box
end

-- A classic dialog window with a solid fill, header plate and close button.
local function Dialog(name, w, h, title)
    local f = CreateFrame("Frame", name, UIParent, BACKDROP_TEMPLATE)
    f:Hide()
    f:SetSize(w, h)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    if f.SetBackdrop then f:SetBackdrop(DIALOG_BACKDROP) end
    local fill = f:CreateTexture(nil, "BACKGROUND", nil, -8)
    fill:SetPoint("TOPLEFT", 11, -11)
    fill:SetPoint("BOTTOMRIGHT", -11, 11)
    fill:SetColorTexture(0.06, 0.06, 0.08, 1)
    local header = f:CreateTexture(nil, "ARTWORK")
    header:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Header")
    header:SetSize(300, 64)
    header:SetPoint("TOP", f, "TOP", 0, 12)
    local t = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    t:SetPoint("TOP", header, "TOP", 0, -14)
    t:SetText(title)
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -5, -5)
    if UISpecialFrames then table.insert(UISpecialFrames, name) end   -- Escape closes it
    return f
end

-- A scrolling list in a box: rows made on demand and reused.
local function List(box, width, makeRow)
    local sf = CreateFrame("ScrollFrame", nil, box, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", box, "TOPLEFT", 6, -6)
    sf:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -26, 6)
    local child = CreateFrame("Frame", nil, sf)
    child:SetSize(width - 32, 1)
    sf:SetScrollChild(child)
    sf.rows, sf.child, sf.makeRow = {}, child, makeRow
    return sf
end

local function Rows(sf, n)
    for i = #sf.rows + 1, n do
        local row = sf.makeRow(sf.child)
        row:SetHeight(ROW_H)
        row:SetPoint("TOPLEFT", sf.child, "TOPLEFT", 0, -(i - 1) * ROW_H)
        row:SetPoint("RIGHT", sf.child, "RIGHT", 0, 0)
        sf.rows[i] = row
    end
    sf.child:SetHeight(math.max(1, n * ROW_H))
    for i, row in ipairs(sf.rows) do row:SetShown(i <= n) end
    return sf.rows
end

local function Ago(t)
    if not t or t == 0 then return "never" end
    local s = time() - t
    if s < 90 then return "just now" end
    if s < 5400 then return ("%d min ago"):format(math.floor(s / 60)) end
    if s < 172800 then return ("%d h ago"):format(math.floor(s / 3600)) end
    return ("%d days ago"):format(math.floor(s / 86400))
end

local function ItemTip(frame, getId)
    frame:SetScript("OnEnter", function(self)
        local id = getId(self)
        if not id then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if GameTooltip.SetItemByID then GameTooltip:SetItemByID(id)
        else GameTooltip:SetHyperlink("item:" .. id) end
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- Shift-click a row: put the item link in chat.
local function LinkToChat(id)
    local _, link = ns.ItemInfo(id)
    if link and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
end

------------------------------------------------------------------------
-- rows
------------------------------------------------------------------------

local function MakeMineRow(parent)
    local row = CreateFrame("Button", nil, parent)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(28, 28)
    row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)
    row.remove = Button(row, "X", 24, function(self)
        local id = self:GetParent().id
        if id then ns.Remove(id) end
    end)
    row.remove:SetPoint("RIGHT", row, "RIGHT", -2, 0)
    Tip(row.remove, function(t) t:AddLine("Remove from your list") end)
    row.share = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    row.share:SetSize(24, 24)
    row.share:SetPoint("RIGHT", row.remove, "LEFT", -4, 0)
    row.share:SetScript("OnClick", function(self)
        local id = self:GetParent().id
        if id then ns.SetShare(id, self:GetChecked()) end
    end)
    Tip(row.share, function(t)
        t:AddLine("Share with the guild")
        t:AddLine("Ticked: guildmates with Supply Line see that you want this when you share your list. Unticked: just for you.", 1, 1, 1, true)
    end)
    row.count = CreateFrame("EditBox", nil, row, "InputBoxTemplate")
    row.count:SetSize(38, 20)
    row.count:SetPoint("RIGHT", row.share, "LEFT", -8, 0)
    row.count:SetAutoFocus(false)
    row.count:SetNumeric(true)
    row.count:SetMaxLetters(4)
    row.count:SetJustifyH("CENTER")
    local function Save(self)
        local id = self:GetParent().id
        if id then ns.SetCount(id, self:GetText()) end
        self:ClearFocus()
    end
    row.count:SetScript("OnEnterPressed", Save)
    row.count:SetScript("OnEditFocusLost", function(self)
        local id = self:GetParent().id
        if id then ns.SetCount(id, self:GetText()) end
    end)
    row.count:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    Tip(row.count, function(t)
        t:AddLine("Total you want")
        t:AddLine("The whole amount, counting what you already have: the line under the name says how many more you still need, and guildmates only see that many. Empty or 0 = any amount.", 1, 1, 1, true)
    end)
    row.name = Text(row, "GameFontHighlight")
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, -1)
    row.totalLabel = Text(row, "GameFontDisableSmall", "RIGHT")
    row.totalLabel:SetPoint("RIGHT", row.count, "LEFT", -6, 0)
    row.totalLabel:SetText("total:")
    row.name:SetPoint("RIGHT", row.totalLabel, "LEFT", -8, 0)
    row.sub = Text(row, "GameFontHighlightSmall")
    row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -2)
    row.sub:SetPoint("RIGHT", row.totalLabel, "LEFT", -8, 0)
    row:SetScript("OnClick", function(self)
        if IsShiftKeyDown() and self.id then LinkToChat(self.id) end
    end)
    ItemTip(row, function(self) return self.id end)
    -- Drag a row up or down to reorder the list.
    row:RegisterForDrag("LeftButton")
    row:SetScript("OnDragStart", function(self) ns.StartRowDrag(self) end)
    row:SetScript("OnDragStop", function() ns.EndRowDrag() end)
    return row
end

local function MakeGuildRow(parent)
    local row = CreateFrame("Button", nil, parent)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(28, 28)
    row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)
    row.have = Text(row, "GameFontHighlightSmall", "RIGHT")
    row.have:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    row.have:SetWidth(80)
    row.name = Text(row, "GameFontHighlight")
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, -1)
    row.name:SetPoint("RIGHT", row.have, "LEFT", -6, 0)
    row.sub = Text(row, "GameFontHighlightSmall")
    row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -2)
    row.sub:SetPoint("RIGHT", row.have, "LEFT", -6, 0)
    row:SetScript("OnClick", function(self)
        if IsShiftKeyDown() and self.id then LinkToChat(self.id) end
    end)
    ItemTip(row, function(self) return self.id end)
    return row
end

------------------------------------------------------------------------
-- refresh
------------------------------------------------------------------------

local function SortedIds(t, getName)
    local ids = {}
    for id in pairs(t) do ids[#ids + 1] = id end
    table.sort(ids, function(a, b)
        local na, nb = getName(a) or "", getName(b) or ""
        if na ~= nb then return na < nb end
        return a < b
    end)
    return ids
end

local function PlainName(id) return (ns.ItemInfo(id)) or ("~" .. id) end

-- My list in the order I dragged it into. Items with no place yet (older saves) go
-- after the rest, by name; then every item is renumbered 1..n.
local function OrderedMine(items)
    local ids = {}
    for id in pairs(items) do ids[#ids + 1] = id end
    table.sort(ids, function(a, b)
        local oa, ob = items[a].order or math.huge, items[b].order or math.huge
        if oa ~= ob then return oa < ob end
        local na, nb = PlainName(a), PlainName(b)
        if na ~= nb then return na < nb end
        return a < b
    end)
    for i, id in ipairs(ids) do items[id].order = i end
    return ids
end

local function UpdateMine()
    local items = ns.Mine()
    local ids = OrderedMine(items)
    win.mineIds = ids
    local rows = Rows(win.mine, #ids)
    local shared = 0
    for i, id in ipairs(ids) do
        local row, e = rows[i], items[id]
        row.id = id
        local _, _, _, icon = ns.ItemInfo(id)
        row.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
        row.name:SetText(ns.ItemName(id))
        local have, want = ns.Have(id), e.count or 0
        -- "need 1 more · have 7 of 8": what's still missing first.
        local dot = "  |cff808080·|r  "
        if want <= 0 then
            row.sub:SetText(("|cffbbbbbbany amount%shave %d|r"):format(dot, have))
        elseif have >= want then
            row.sub:SetText(("|cff40ff40enough|r%s|cffbbbbbbhave %d of %d|r"):format(dot, have, want))
        else
            row.sub:SetText(("|cffff9933need %d more|r%s|cffbbbbbbhave %d of %d|r"):format(want - have, dot, have, want))
        end
        if not row.count:HasFocus() then row.count:SetText(want > 0 and tostring(want) or "") end
        row.share:SetChecked(e.share and true or false)
        if e.share then shared = shared + 1 end
    end
    win.mineEmpty:SetShown(#ids == 0)
    local inGuild = IsInGuild and IsInGuild()
    win.shareBtn:SetEnabled(inGuild and true or false)
    win.mineStatus:SetText(not inGuild and "|cffff9933Not in a guild: your list is just for you.|r"
        or (("%d shared item%s. Last shared: %s.%s"):format(shared, shared == 1 and "" or "s", Ago(ns.db.lastShare),
            ns.dirty and " |cffffd100Changed since.|r" or "")))
end

local function UpdateGuild()
    local on = ns.db.acceptRequests
    win.guildOff:SetShown(not on)
    win.guild:GetParent():SetShown(on)
    local players, lists = 0, 0
    for _ in pairs(ns.seen) do players = players + 1 end
    for _ in pairs(ns.GuildPlayers()) do lists = lists + 1 end
    win.askBtn:SetEnabled(on and IsInGuild and IsInGuild() or false)
    win.guildStatus:SetText(("Lists from %d guildmate%s. Seen online with Supply Line: %d."):format(
        lists, lists == 1 and "" or "s", players))
    if not on then return end
    local wants = ns.GuildWants()
    local ids = SortedIds(wants, PlainName)
    local rows = Rows(win.guild, #ids)
    for i, id in ipairs(ids) do
        local row = rows[i]
        row.id = id
        local _, _, _, icon = ns.ItemInfo(id)
        row.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
        -- "Runecloth x 2000" (all requests added up; "any" adds nothing).
        local who, total = {}, 0
        local several = #wants[id] > 1
        table.sort(wants[id], function(a, b) return a.name < b.name end)
        for _, w in ipairs(wants[id]) do
            total = total + (w.count or 0)
            who[#who + 1] = "|cffffd100" .. w.name .. "|r" .. (several and (" " .. ns.CountText(w.count)) or "")
        end
        row.name:SetText(ns.ItemName(id) .. (total > 0 and (" |cffffffffx " .. total .. "|r") or ""))
        row.sub:SetText(table.concat(who, ", "))
        local have = ns.Have(id)
        row.have:SetText(have > 0 and ("|cff40ff40you have " .. have .. "|r") or "|cff9d9d9dyou have 0|r")
    end
    win.guildEmpty:SetShown(#ids == 0)
end

local function RefreshNow()
    UpdateMine()
    UpdateGuild()
end

function ns.Refresh()
    if not (win and win:IsShown()) then return end
    local ok, err = pcall(RefreshNow)
    if not ok and err ~= shownError then
        shownError = err
        ns.Print("|cffff5555window error:|r " .. tostring(err))
    end
end

------------------------------------------------------------------------
-- drag to reorder my list
------------------------------------------------------------------------

local drag   -- { id, from } while a row is being dragged

-- Where the dragged row would land: before row n (n = #ids + 1 is the end).
local function DropIndex()
    local child = win.mine.child
    local _, y = GetCursorPosition()
    y = y / child:GetEffectiveScale()
    local n = #(win.mineIds or {})
    local i = math.floor((child:GetTop() - y) / ROW_H + 0.5) + 1
    return math.max(1, math.min(n + 1, i))
end

local function DragUpdate()
    if not drag then return end
    local sf = win.mine
    -- the gold line shows where it will go
    local i = DropIndex()
    win.dropLine:ClearAllPoints()
    win.dropLine:SetPoint("TOPLEFT", sf.child, "TOPLEFT", 0, -(i - 1) * ROW_H + 1)
    win.dropLine:SetPoint("RIGHT", sf.child, "RIGHT", 0, 0)
    win.dropLine:Show()
    -- scroll when held near the top or bottom of the list
    local _, y = GetCursorPosition()
    y = y / sf:GetEffectiveScale()
    local cur, max = sf:GetVerticalScroll(), sf:GetVerticalScrollRange()
    if y > sf:GetTop() - 12 then sf:SetVerticalScroll(math.max(0, cur - 6))
    elseif y < sf:GetBottom() + 12 then sf:SetVerticalScroll(math.min(max, cur + 6)) end
    -- the item follows the cursor
    local gx, gy = GetCursorPosition()
    local s = UIParent:GetEffectiveScale()
    win.ghost:ClearAllPoints()
    win.ghost:SetPoint("LEFT", UIParent, "BOTTOMLEFT", gx / s + 12, gy / s)
end

function ns.StartRowDrag(row)
    if not row.id or not win.mineIds then return end
    GameTooltip:Hide()
    if not win.ghost then
        local g = CreateFrame("Frame", nil, UIParent, BACKDROP_TEMPLATE)
        g:SetFrameStrata("TOOLTIP")
        g:SetSize(220, 30)
        if g.SetBackdrop then
            g:SetBackdrop(BOX_BACKDROP)
            g:SetBackdropColor(0.02, 0.02, 0.03, 0.9)
            g:SetBackdropBorderColor(1, 0.82, 0, 1)
        end
        g.icon = g:CreateTexture(nil, "ARTWORK")
        g.icon:SetSize(22, 22)
        g.icon:SetPoint("LEFT", 5, 0)
        g.text = Text(g, "GameFontHighlight")
        g.text:SetPoint("LEFT", g.icon, "RIGHT", 6, 0)
        g.text:SetPoint("RIGHT", -6, 0)
        g:SetScript("OnUpdate", DragUpdate)
        win.ghost = g
        local line = win.mine.child:CreateTexture(nil, "OVERLAY")
        line:SetHeight(2)
        line:SetColorTexture(1, 0.82, 0, 1)
        win.dropLine = line
    end
    local from
    for i, id in ipairs(win.mineIds) do if id == row.id then from = i end end
    if not from then return end
    drag = { id = row.id, from = from }
    win.ghost.icon:SetTexture(row.icon:GetTexture())
    win.ghost.text:SetText(row.name:GetText())
    row:SetAlpha(0.4)
    win.ghost:Show()
    DragUpdate()
end

function ns.EndRowDrag()
    if not drag then return end
    local d = drag
    local to = DropIndex()
    drag = nil
    win.ghost:Hide()
    win.dropLine:Hide()
    for _, row in ipairs(win.mine.rows) do row:SetAlpha(1) end
    local ids = {}
    for i, id in ipairs(win.mineIds) do ids[i] = id end
    table.remove(ids, d.from)
    if to > d.from then to = to - 1 end
    table.insert(ids, to, d.id)
    ns.SetOrder(ids)
end

------------------------------------------------------------------------
-- build
------------------------------------------------------------------------

-- Sizes everything that depends on the window's size: two columns side by side,
-- lists filling the height. Runs when the window is resized.
local MIN_W, MIN_H, MAX_W, MAX_H = 660, 440, 1600, 1150
local function Layout()
    if not (win and win.mineBox) then return end
    local w, h = win:GetSize()
    local colW = math.floor((w - PAD * 3) / 2)
    local R = PAD * 2 + colW
    local boxH = h - 220
    win.addBox:SetWidth(colW - 160)
    for _, box in ipairs({ win.mineBox, win.guildBox, win.guildOff }) do box:SetSize(colW + 8, boxH) end
    win.mine.child:SetWidth(colW - 24)
    win.guild.child:SetWidth(colW - 24)
    for _, fs in ipairs({ win.mineStatus, win.guildStatus, win.guildNote }) do fs:SetWidth(colW) end
    for _, fs in ipairs({ win.mineEmpty, win.guildEmpty, win.offText }) do fs:SetWidth(colW - 40) end
    win.shareBtn:SetWidth(colW + 8)
    win.askBtn:SetWidth(colW + 8)
    -- the right column moves with the width
    win.guildLabel:SetPoint("TOPLEFT", win, "TOPLEFT", R, -34)
    win.guildNote:SetPoint("TOPLEFT", win, "TOPLEFT", R, -52)
    win.guildBox:SetPoint("TOPLEFT", win, "TOPLEFT", R - 4, -100)
    win.guildOff:SetPoint("TOPLEFT", win, "TOPLEFT", R - 4, -100)
end

local function AddFromBox()
    local text = ns.addBox:GetText() or ""
    local id = ns.IdFrom(text)
    if not id then
        if text:find("%S") then ns.Print("couldn't find that item by name (the game only knows names of items it has shown you this session). Shift-click it from your bags, the auction house or a profession window, or type its item ID.") end
        return
    end
    ns.Add(id, tonumber(win.addCount:GetText()) or 0)
    ns.addBox:SetText("")
    win.addCount:SetText("")
    ns.addBox:ClearFocus()
end

local function Build()
    win = Dialog("SupplyLineFrame", W, H, "Supply Line")
    local L, R = PAD, PAD * 2 + COL_W
    local size = ns.db.window
    if size and size.w and size.h then
        win:SetSize(math.max(MIN_W, math.min(MAX_W, size.w)), math.max(MIN_H, math.min(MAX_H, size.h)))
    end

    -- Settings: a gear in the top-left corner.
    local gear = CreateFrame("Button", nil, win)
    gear:SetSize(26, 26)
    gear:SetPoint("TOPLEFT", win, "TOPLEFT", 14, -12)
    gear:SetNormalTexture("Interface\\Icons\\INV_Misc_Gear_01")
    gear:SetPushedTexture("Interface\\Icons\\INV_Misc_Gear_01")
    gear:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    gear:SetScript("OnClick", function() ns.ShowSettings() end)
    Tip(gear, function(t)
        t:AddLine("Settings")
        t:AddLine("Sharing with the guild, accepting guildmates' requests, and alerts. Also /supply settings.", 1, 1, 1, true)
    end)

    ---------------- left: my list ----------------
    local mineLabel = Text(win, "GameFontNormal")
    mineLabel:SetPoint("TOPLEFT", win, "TOPLEFT", L + 22, -34)
    mineLabel:SetText("My list  |cff9d9d9d(this character)|r")

    -- Add: drop an item on the slot, or Shift-click / type one in the box.
    local slot = CreateFrame("Button", nil, win)
    slot:SetSize(36, 36)
    slot:SetPoint("TOPLEFT", win, "TOPLEFT", L, -56)
    slot:SetNormalTexture("Interface\\PaperDoll\\UI-Backpack-EmptySlot")
    slot:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    local function TakeCursor()
        local kind, id = GetCursorInfo()
        if kind == "item" and id then
            ns.Add(id, tonumber(win.addCount:GetText()) or 0)
            win.addCount:SetText("")
            ClearCursor()
        end
    end
    slot:SetScript("OnReceiveDrag", TakeCursor)
    slot:SetScript("OnClick", TakeCursor)
    Tip(slot, function(t)
        t:AddLine("Drop an item here")
        t:AddLine("Pick up an item in your bags and drop it on this slot to add it to your list.", 1, 1, 1, true)
    end)
    local box = CreateFrame("EditBox", nil, win, "InputBoxTemplate")
    box:SetSize(COL_W - 160, 20)
    box:SetPoint("TOPLEFT", win, "TOPLEFT", L + 48, -64)
    box:SetAutoFocus(false)
    box:SetMaxLetters(200)
    local hint = Text(box, "GameFontDisableSmall")
    hint:SetPoint("LEFT", 2, 0)
    hint:SetText("Shift-click an item, or type its name or ID")
    box:SetScript("OnTextChanged", function(self) hint:SetShown((self:GetText() or "") == "" and not self:HasFocus()) end)
    box:SetScript("OnEditFocusGained", function() hint:Hide() end)
    box:SetScript("OnEditFocusLost", function(self) hint:SetShown((self:GetText() or "") == "") end)
    box:SetScript("OnEnterPressed", AddFromBox)
    box:SetScript("OnEscapePressed", function(self) self:SetText("") self:ClearFocus() end)
    ns.addBox = box
    win.addBox = box
    local count = CreateFrame("EditBox", nil, win, "InputBoxTemplate")
    count:SetSize(38, 20)
    count:SetPoint("LEFT", box, "RIGHT", 10, 0)
    count:SetAutoFocus(false)
    count:SetNumeric(true)
    count:SetMaxLetters(4)
    count:SetJustifyH("CENTER")
    count:SetScript("OnEnterPressed", AddFromBox)
    count:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    Tip(count, function(t) t:AddLine("Total") t:AddLine("The whole amount you want, counting what you already have. Empty = any amount.", 1, 1, 1, true) end)
    win.addCount = count
    local add = Button(win, "Add", 56, AddFromBox)
    add:SetPoint("LEFT", count, "RIGHT", 6, 0)

    local mineBox = Box(win)
    mineBox:SetPoint("TOPLEFT", win, "TOPLEFT", L - 4, -100)
    mineBox:SetSize(COL_W + 8, 340)
    win.mineBox = mineBox
    win.mine = List(mineBox, COL_W + 8, MakeMineRow)
    win.mineEmpty = Text(mineBox, "GameFontDisableSmall", "CENTER")
    win.mineEmpty:SetPoint("CENTER")
    win.mineEmpty:SetWidth(COL_W - 40)
    win.mineEmpty:SetWordWrap(true)
    win.mineEmpty:SetText("Nothing yet. Drop an item on the slot above, Shift-click one into the box, or Alt-click any item in your bags.")
    local colHead = Text(win, "GameFontDisableSmall", "RIGHT")
    colHead:SetPoint("BOTTOMRIGHT", mineBox, "TOPRIGHT", -32, 2)
    colHead:SetText("total    share")

    win.shareBtn = BigButton(win, "Share my list now", COL_W + 8, function() ns.Share(true) end)
    win.shareBtn:SetPoint("TOPLEFT", mineBox, "BOTTOMLEFT", 0, -8)
    if win.shareBtn.SetMotionScriptsWhileDisabled then win.shareBtn:SetMotionScriptsWhileDisabled(true) end
    Tip(win.shareBtn, function(t)
        t:AddLine("Share my list now")
        t:AddLine("Sends the ticked items to guildmates who have Supply Line and accept requests. It only reaches people online right now; with sharing on in Settings, it also goes out at login twice a day.", 1, 1, 1, true)
    end)
    win.mineStatus = Text(win, "GameFontHighlightSmall")
    win.mineStatus:SetPoint("TOPLEFT", win.shareBtn, "BOTTOMLEFT", 4, -6)
    win.mineStatus:SetWidth(COL_W)
    win.mineStatus:SetWordWrap(true)

    ---------------- right: guild requests ----------------
    local guildLabel = Text(win, "GameFontNormal")
    guildLabel:SetPoint("TOPLEFT", win, "TOPLEFT", R, -34)
    guildLabel:SetText("Guild requests")
    win.guildLabel = guildLabel
    local guildNote = Text(win, "GameFontDisableSmall")
    guildNote:SetPoint("TOPLEFT", win, "TOPLEFT", R, -52)
    guildNote:SetWidth(COL_W)
    guildNote:SetWordWrap(true)
    guildNote:SetText("What guildmates are looking for. Loot one and you get an alert; its tooltip says who wants it.")
    win.guildNote = guildNote

    local guildBox = Box(win)
    guildBox:SetPoint("TOPLEFT", win, "TOPLEFT", R - 4, -100)
    guildBox:SetSize(COL_W + 8, 340)
    win.guildBox = guildBox
    win.guild = List(guildBox, COL_W + 8, MakeGuildRow)
    win.guildEmpty = Text(guildBox, "GameFontDisableSmall", "CENTER")
    win.guildEmpty:SetPoint("CENTER")
    win.guildEmpty:SetWidth(COL_W - 40)
    win.guildEmpty:SetWordWrap(true)
    win.guildEmpty:SetText("No requests yet. Ask the guild below: guildmates with Supply Line who share their list will answer.")

    -- Off (the default): a note and a button to turn it on.
    local off = Box(win)
    off:SetPoint("TOPLEFT", win, "TOPLEFT", R - 4, -100)
    off:SetSize(COL_W + 8, 340)
    local offText = Text(off, "GameFontHighlight", "CENTER")
    offText:SetPoint("CENTER", off, "CENTER", 0, 24)
    offText:SetWidth(COL_W - 40)
    offText:SetWordWrap(true)
    win.offText = offText
    offText:SetText("Guildmates' requests are off.\n\nTurn them on to see what guildmates with Supply Line are looking for, get an alert when you loot it, and see who wants it on the item's tooltip.")
    local turnOn = Button(off, "Turn on", 120, function()
        ns.db.acceptRequests = true
        ns.Refresh()
        if settings and settings:IsShown() then settings:Hide() settings:Show() end
    end)
    turnOn:SetPoint("TOP", offText, "BOTTOM", 0, -16)
    win.guildOff = off

    win.askBtn = BigButton(win, "Ask the guild for lists", COL_W + 8, function() ns.Ask(true) end)
    win.askBtn:SetPoint("TOPLEFT", guildBox, "BOTTOMLEFT", 0, -8)
    if win.askBtn.SetMotionScriptsWhileDisabled then win.askBtn:SetMotionScriptsWhileDisabled(true) end
    Tip(win.askBtn, function(t)
        t:AddLine("Ask the guild for lists")
        t:AddLine("Guildmates online with Supply Line and sharing turned on send you their lists (within a minute). Lists are kept between sessions for 3 weeks.", 1, 1, 1, true)
    end)
    win.guildStatus = Text(win, "GameFontHighlightSmall")
    win.guildStatus:SetPoint("TOPLEFT", win.askBtn, "BOTTOMLEFT", 4, -6)
    win.guildStatus:SetWidth(COL_W)
    win.guildStatus:SetWordWrap(true)

    local help = Text(win, "GameFontDisableSmall")
    help:SetPoint("BOTTOMLEFT", win, "BOTTOMLEFT", L, 20)
    help:SetText("Alt-click any item to add it.  Shift-click a row to link it in chat.  Drag rows to reorder.  Drag the corner to resize.")

    -- Resize: drag the bottom-right corner. The size is remembered.
    win:SetResizable(true)
    if win.SetResizeBounds then win:SetResizeBounds(MIN_W, MIN_H, MAX_W, MAX_H)
    elseif win.SetMinResize then win:SetMinResize(MIN_W, MIN_H) win:SetMaxResize(MAX_W, MAX_H) end
    local grip = CreateFrame("Button", nil, win)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -10, 10)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function(_, button)
        if button == "LeftButton" then win:StartSizing("BOTTOMRIGHT") end
    end)
    grip:SetScript("OnMouseUp", function()
        win:StopMovingOrSizing()
        local w, h = win:GetSize()
        ns.db.window = { w = math.floor(w + 0.5), h = math.floor(h + 0.5) }
    end)
    Tip(grip, function(t) t:AddLine("Drag to resize") end)
    win:SetScript("OnSizeChanged", Layout)

    win:SetScript("OnShow", ns.Refresh)
    Layout()
end

function ns.Toggle(show)
    if not win then
        local ok, err = pcall(Build)
        if not ok then ns.Print("|cffff5555couldn't build the window:|r " .. tostring(err)) return end
    end
    if show == nil then show = not win:IsShown() end
    win:SetShown(show)
end

------------------------------------------------------------------------
-- Settings window
------------------------------------------------------------------------

local function BuildSettings()
    settings = Dialog("SupplyLineSettings", 520, 450, "Supply Line Settings")
    -- Beside the alert, not over it: the alert is shown while this is open.
    settings:ClearAllPoints()
    settings:SetPoint("RIGHT", UIParent, "CENTER", -180, -20)
    settings:SetFrameLevel(60)
    local X, CW = 26, 520 - 52
    local y = -36
    local syncs = {}

    local function Header(text)
        local t = Text(settings, "GameFontNormal")
        t:SetPoint("TOPLEFT", settings, "TOPLEFT", X, y)
        t:SetText(text)
        y = y - 20
    end
    local function Check(label, key, tip)
        local c = CreateFrame("CheckButton", nil, settings, "UICheckButtonTemplate")
        c:SetSize(24, 24)
        c:SetPoint("TOPLEFT", settings, "TOPLEFT", X - 4, y + 3)
        local t = Text(settings, "GameFontHighlightSmall")
        t:SetPoint("LEFT", c, "RIGHT", 2, 0)
        t:SetWidth(CW - 26)
        t:SetText(label)
        c:SetScript("OnClick", function(self)
            ns.db[key] = self:GetChecked() and true or false
            ns.Refresh()
        end)
        Tip(c, function(g) g:AddLine(label) g:AddLine(tip, 1, 1, 1, true) end)
        syncs[#syncs + 1] = function() c:SetChecked(ns.db[key] and true or false) end
        y = y - 26
    end
    local dropCount = 0
    -- tbl: where the setting lives (ns.db by default, or the alert table);
    -- col 2 puts it in the right-hand column of the same row.
    local function Dropdown(label, key, choices, tip, tbl, col)
        local x = col == 2 and (X + 240) or X
        local t = Text(settings, "GameFontNormalSmall")
        t:SetPoint("TOPLEFT", settings, "TOPLEFT", x, y)
        t:SetText(label)
        dropCount = dropCount + 1
        local dd = CreateFrame("Frame", "SupplyLineDropdown" .. dropCount, settings, "UIDropDownMenuTemplate")
        dd:SetPoint("TOPLEFT", settings, "TOPLEFT", x - 16, y - 12)
        UIDropDownMenu_SetWidth(dd, 190)
        UIDropDownMenu_JustifyText(dd, "LEFT")
        local function T() return tbl and tbl() or ns.db end
        local function Sync()
            for _, c in ipairs(choices) do
                if c[1] == T()[key] then UIDropDownMenu_SetText(dd, c[2]) return end
            end
            UIDropDownMenu_SetText(dd, tostring(T()[key]))
        end
        UIDropDownMenu_Initialize(dd, function(_, level)
            for _, c in ipairs(choices) do
                local info = UIDropDownMenu_CreateInfo()
                info.text = c[2]
                info.checked = T()[key] == c[1]
                info.func = function()
                    T()[key] = c[1]
                    Sync()
                    if CloseDropDownMenus then CloseDropDownMenus() end
                    if c.after then c.after() end
                end
                UIDropDownMenu_AddButton(info, level)
            end
        end)
        if tip then Tip(dd, function(g) g:AddLine(label) g:AddLine(tip, 1, 1, 1, true) end) end
        syncs[#syncs + 1] = Sync
        if col ~= 1 then y = y - 50 end   -- col 1: the next dropdown shares this row
    end

    Header("The guild")
    Check("Share my list automatically", "shareList",
        "At login (at most twice a day) your ticked items go out to guildmates with Supply Line, and you answer guildmates who ask for lists. Off: your list only goes out when you press Share my list now.")
    Check("Accept guildmates' requests", "acceptRequests",
        "Shows what guildmates are looking for, alerts you when you loot it, and adds \"wanted by\" to the item's tooltip. Also asks the guild for lists once a day.")

    y = y - 8
    Header("Alerts")
    Check("When I loot something on my list", "alertMine",
        "Shows the alert when you receive an item on your list (looting, fishing, opening crates...), until you have as many as you want.")
    Check("When I loot something a guildmate wants", "alertGuild",
        "Needs \"Accept guildmates' requests\". The alert says who wants it, so you remember to keep it and mail it.")
    local sounds = {}
    for _, s in ipairs(ns.SOUNDS) do
        sounds[#sounds + 1] = { s[1], s[2], after = function()
            for _, x in ipairs(ns.SOUNDS) do
                if x[1] == ns.db.sound and x[4] then pcall(PlaySound, SOUNDKIT and SOUNDKIT[x[3]] or x[4], "Master") end
            end
        end }
    end
    Dropdown("Sound", "sound", sounds, nil, nil, 1)
    local alertT = function() return ns.db.alert end
    local restyle = function() ns.ApplyStyle() end
    Dropdown("Display time", "hold", {
        { 3, "3 seconds" }, { 5, "5 seconds" }, { 8, "8 seconds" }, { 12, "12 seconds" }, { 20, "20 seconds" }, { 30, "30 seconds" },
    }, "How long the alert stays up before it fades.", alertT, 2)
    local styles, fonts, outlines, sizes = {}, {}, {}, {}
    for _, e in ipairs(ns.STYLES) do styles[#styles + 1] = { e.key, e.name, after = restyle } end
    for _, e in ipairs(ns.FONTS) do fonts[#fonts + 1] = { e.key, e.name, after = restyle } end
    for _, e in ipairs(ns.OUTLINES) do outlines[#outlines + 1] = { e.key, e.name, after = restyle } end
    for n = 10, 28, 2 do sizes[#sizes + 1] = { n, tostring(n), after = restyle } end
    Dropdown("Frame style", "style", styles, nil, alertT, 1)
    Dropdown("Font", "font", fonts, nil, alertT, 2)
    Dropdown("Text outline", "outline", outlines, nil, alertT, 1)
    Dropdown("Text size", "size", sizes, nil, alertT, 2)

    local hint = Text(settings, "GameFontHighlightSmall")
    hint:SetPoint("TOPLEFT", settings, "TOPLEFT", X, y - 2)
    hint:SetWidth(CW)
    hint:SetWordWrap(true)
    hint:SetText("The alert stays on screen while this window is open: drag it to move it.\nTest plays one alert with its real timing.")

    local test = Button(settings, "Test", 76, function() ns.TestAlert() end)
    test:SetPoint("BOTTOMLEFT", settings, "BOTTOMLEFT", 22, 18)
    local resetPos = Button(settings, "Reset position", 124, function() ns.ResetAlertPosition() end)
    resetPos:SetPoint("LEFT", test, "RIGHT", 8, 0)
    local defaults = Button(settings, "Defaults", 90, function()
        ns.ResetAlertLooks()
        for _, fn in ipairs(syncs) do fn() end
    end)
    defaults:SetPoint("LEFT", resetPos, "RIGHT", 8, 0)
    Tip(defaults, function(g) g:AddLine("Defaults") g:AddLine("Puts the alert's look and display time back to the defaults. Its position stays.", 1, 1, 1, true) end)

    settings:SetScript("OnHide", function() ns.SetPreview(false) end)

    local done = Button(settings, "Done", 100, function() settings:Hide() end)
    done:SetPoint("BOTTOMRIGHT", settings, "BOTTOMRIGHT", -22, 18)

    settings:SetScript("OnShow", function()
        for _, fn in ipairs(syncs) do fn() end
        ns.SetPreview(true)
    end)
end

function ns.ShowSettings(show)
    if not settings then
        local ok, err = pcall(BuildSettings)
        if not ok then ns.Print("|cffff5555couldn't build the settings window:|r " .. tostring(err)) return end
    end
    if show == nil then show = not settings:IsShown() end
    settings:SetShown(show)
end
