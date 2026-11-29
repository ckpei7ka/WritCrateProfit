-- The window. Two tabs over one table: Craftsman's Writs and Waylaid Crates.
-- Nothing here is created until the player opens the window for the first time,
-- and nothing is ever shown on login.

local _, ns = ...

local FRAME_WIDTH = 820
local FRAME_HEIGHT = 560
local ROW_HEIGHT = 20
local WRIT_ROW_HEIGHT = 30
local HEADER_HEIGHT = 22
local PADDING = 14
local SCROLL_RIGHT_INSET = 26
-- Two footer rows now (four buttons on the first, two on the second), so the
-- table ends higher and the status lines sit above the buttons.
local SCROLL_BOTTOM_INSET = 104
local MAX_COLUMNS = 8
local CELL_PADDING = 8
-- Resizing. The column minimum keeps a header readable; the window minimum keeps
-- the footer buttons on screen and the maximum stops a stray drag from growing
-- the frame past the screen.
local MIN_COLUMN_PX = 48
local MIN_FRAME_WIDTH = 700
local MIN_FRAME_HEIGHT = 420
local MAX_FRAME_WIDTH = 1400
local MAX_FRAME_HEIGHT = 1000
local COLUMN_HANDLE_WIDTH = 9
local RESIZE_GRIP_SIZE = 22

-- Row heights per density setting: one table, so the settings panel and the
-- renderer can never disagree about what "normal" means.
local DENSITY_ROWS = {
    compact = { crate = 16, writ = 24 },
    normal = { crate = ROW_HEIGHT, writ = WRIT_ROW_HEIGHT },
    spacious = { crate = 26, writ = 38 },
}

local COLOR_TEXT = { 0.95, 0.92, 0.82 }
local COLOR_DIM = { 0.55, 0.55, 0.55 }
local COLOR_GREEN = { 0.35, 0.95, 0.35 }
local COLOR_HEADER = { 0.95, 0.82, 0.35 }
local COLOR_HEADER_ACTIVE = { 1, 1, 0.6 }
local COLOR_WARN = { 1, 0.35, 0.35 }
local COLOR_STRIPE = { 0.30, 0.26, 0.16, 0.45 }
local COLOR_CHEAP_BG = { 0.10, 0.45, 0.12, 0.55 }
local COLOR_OBLIGATION = { 0.55, 0.85, 1 }
local COLOR_DIVIDER = { 0.55, 0.45, 0.30, 0.30 }
local COLOR_GRID = { 0.55, 0.45, 0.30, 0.22 }
local COLOR_QUEST_AVAILABLE = { 0.35, 0.95, 0.35 }
local COLOR_QUEST_TAKEN = { 1, 0.82, 0.35 }
local COLOR_QUEST_READY = { 0.55, 0.85, 1 }
local COLOR_QUEST_DONE = { 0.45, 0.45, 0.45 }
-- One accent per writ rank, so the tier is readable at a glance in the table.
local COLOR_TIER = {
    journeyman = { 0.75, 0.88, 0.75 },
    expert = { 0.55, 0.85, 1 },
    artisan = { 0.98, 0.76, 0.42 },
}

-- width: share of the content width; justify: text alignment; key: order key
-- used when this header cell is clicked (see ns.SORT_KEYS in Model.lua).
local WRIT_COLUMNS = {
    { width = 0.22, justify = "LEFT", key = "name" },
    -- Rank and reputation share one cell ("Artisan +200"): a separate reputation
    -- column would be one number wide and unreadable at the minimum window size.
    { width = 0.15, justify = "LEFT", key = "tier" },
    { width = 0.095, justify = "RIGHT", key = "writPrice" },
    { width = 0.095, justify = "RIGHT", key = "itemPrice" },
    { width = 0.09, justify = "RIGHT", key = "sum" },
    { width = 0.10, justify = "LEFT", key = "quest" },
    { width = 0.25, justify = "LEFT", key = "turnin" },
}

local CRATE_COLUMNS = {
    { width = 0.24, justify = "LEFT", key = "name" },
    { width = 0.11, justify = "RIGHT", key = "boxPrice" },
    { width = 0.24, justify = "LEFT", key = "fillName" },
    { width = 0.13, justify = "RIGHT", key = "fillTotal" },
    { width = 0.16, justify = "RIGHT", key = "fillSum" },
    { width = 0.12, justify = "RIGHT", key = "obligations" },
}

-- The turn-in cell is the last writ column; it is two lines tall and lives on
-- its own index because the crate tab has a different column count. The quest
-- status sits right before it, and rank + reputation share the second cell.
local WRIT_RANK_CELL = 2
local WRIT_STATUS_CELL = #WRIT_COLUMNS - 1
local WRIT_TURNIN_CELL = #WRIT_COLUMNS

local UI = {}
ns.UI = UI

local frame
local tabs = {}
local rowPool = {}
local header
local scroll
local content
local statusText
local sourceText
local refreshButton
local sortResetButton
local filterButton
local calcButton
local addonsButton
local placeholder
local ticker
local currentTab = "writs"

local searchBox
local searchPlaceholder
local searchClearButton

local filterMenu
local filterButtons = {}
local statusButtons = {}
local tierButtons = {}
local crateButtons = {}
local FILTER_KEYS = { false, "alchemy", "blacksmithing", "engineering", "leatherworking", "tailoring" }
local QUEST_FILTER_KEYS = { false, "available", "taken", "ready", "done" }
local TIER_FILTER_KEYS = { false, "journeyman", "expert", "artisan" }
-- Crates are not tied to a profession, so that tab gets its own small set.
local CRATE_FILTER_KEYS = { false, "cheapest", "priced", "unpriced", "obligations", "noobligations" }
local CRATE_FILTER_LABELS = {
    cheapest = "CRATE_FILTER_CHEAPEST",
    priced = "CRATE_FILTER_PRICED",
    unpriced = "CRATE_FILTER_UNPRICED",
    obligations = "CRATE_FILTER_OBLIGATIONS",
    noobligations = "CRATE_FILTER_NO_OBLIGATIONS",
}

local function crateFilterLabel(key)
    if not key then return ns.L("CRATE_FILTER_ALL") end
    return ns.L(CRATE_FILTER_LABELS[key] or "CRATE_FILTER_ALL")
end

local addonsWindow
local addonsRows = {}
local gridLines = {}
local gridOverlay

local function setColor(fontString, color)
    if not fontString then return end
    if type(fontString.SetTextColor) == "function" then
        fontString:SetTextColor(color[1], color[2], color[3])
    end
end

local function columnsFor(tab)
    if tab == "crates" then return CRATE_COLUMNS end
    return WRIT_COLUMNS
end

-- Appearance settings live in saved variables and may be missing on a database
-- written before they existed, so every read goes through a default.
local function setting(key, fallback)
    local appearance = ns.db and ns.db.appearance
    if type(appearance) ~= "table" then return fallback end
    local value = appearance[key]
    if value == nil then return fallback end
    return value
end

local function densityKey()
    local key = setting("density", "normal")
    if not DENSITY_ROWS[key] then key = "normal" end
    return key
end

local function rowHeightFor(tab)
    local rows = DENSITY_ROWS[densityKey()]
    if tab == "crates" then return rows.crate end
    return rows.writ
end

local function contentWidth()
    local width = frame and frame:GetWidth() or FRAME_WIDTH
    return math.max(200, width - PADDING - SCROLL_RIGHT_INSET - 2)
end

-- Scale is stored as a percentage; anything outside a sane range is ignored so
-- a hand-edited saved variable cannot make the window unusable.
local function windowScale()
    local scale = ns.SafeNumber(setting("scale", 100), 100)
    if scale < 70 or scale > 150 then scale = 100 end
    return scale / 100
end

-- Window size ----------------------------------------------------------------
-- The resize grip stores the size. Every read clamps it, so a hand-edited or
-- outdated saved value can never make the window unusable.
local function windowSize()
    local appearance = ns.db and ns.db.appearance or {}
    local saved = type(appearance.size) == "table" and appearance.size or {}
    local width = ns.SafeNumber(saved.w, FRAME_WIDTH)
    local height = ns.SafeNumber(saved.h, FRAME_HEIGHT)
    width = math.max(MIN_FRAME_WIDTH, math.min(MAX_FRAME_WIDTH, width))
    height = math.max(MIN_FRAME_HEIGHT, math.min(MAX_FRAME_HEIGHT, height))
    return width, height
end

-- Column widths ---------------------------------------------------------------
-- Saved per tab as fractions of the table width. A drag rewrites all six, so a
-- saved entry always describes a whole row; a table that does not sum to 1 is
-- ignored instead of being half applied.
local function loadColumnWidths()
    local appearance = ns.db and ns.db.appearance
    local saved = appearance and appearance.columnWidths
    if type(saved) ~= "table" then return end
    local tabs = { writs = WRIT_COLUMNS, crates = CRATE_COLUMNS }
    for tab, columns in pairs(tabs) do
        local widths = saved[tab]
        -- A saved row describes one full table. A row written by a version with
        -- a different column count (the writ table gained a rank column) is
        -- ignored instead of being half applied.
        if type(widths) == "table" and #widths == #columns then
            local total, valid = 0, true
            for index = 1, #columns do
                local value = ns.SafeNumber(widths[index], 0)
                if value <= 0 then valid = false end
                total = total + value
            end
            if valid and total > 0.99 and total < 1.01 then
                for index = 1, #columns do
                    columns[index].width = ns.SafeNumber(widths[index], columns[index].width)
                end
            end
        end
    end
end

local function saveColumnWidths(tab)
    if not (ns.db and ns.db.appearance) then return end
    local columns = columnsFor(tab)
    local widths = {}
    for index = 1, #columns do
        widths[index] = columns[index].width
    end
    ns.db.appearance.columnWidths = ns.db.appearance.columnWidths or {}
    ns.db.appearance.columnWidths[tab] = widths
end

-- Pushes the current frame size into every element that depends on it. The rows
-- and the scroll frame are anchored, so only explicit widths need an update.
local function applyFrameLayout()
    if not frame then return end
    local width = frame:GetWidth()
    local inner = contentWidth()
    if header then header:SetWidth(inner) end
    if content then content:SetWidth(inner) end
    if statusText then statusText:SetWidth(math.max(200, width - PADDING * 2)) end
    if sourceText then sourceText:SetWidth(math.max(200, width - PADDING * 2)) end
end

-- Positions every cell of one row. Cells past the current tab's column count
-- are hidden, so one row pool serves both tabs. The last writ cell is two
-- lines tall (NPC on top, zone and coordinates below) and uses row.sub.
local function layoutCells(owner, cells, tab, width)
    local columns = columnsFor(tab)
    local sub = owner.sub
    if sub and tab ~= "writs" then sub:Hide() end
    local height = owner.GetHeight and owner:GetHeight() or WRIT_ROW_HEIGHT
    local x = 0
    for index = 1, MAX_COLUMNS do
        local cell = cells[index]
        local column = columns[index]
        if column and cell then
            local cellWidth = math.floor(width * column.width)
            local twoLine = sub ~= nil and tab == "writs" and index == #columns
            cell:ClearAllPoints()
            cell:SetWidth(math.max(20, cellWidth - CELL_PADDING * 2))
            cell:SetJustifyH(column.justify)
            if twoLine then
                cell:SetJustifyV("TOP")
                cell:SetPoint("TOPLEFT", owner, "TOPLEFT", x + CELL_PADDING, -4)
                sub:ClearAllPoints()
                sub:SetPoint("TOPLEFT", owner, "TOPLEFT", x + CELL_PADDING, -math.floor(height / 2 + 2))
                sub:SetWidth(math.max(20, cellWidth - CELL_PADDING * 2))
                sub:SetJustifyH("LEFT")
                sub:Show()
            else
                cell:SetJustifyV("MIDDLE")
                if column.justify == "RIGHT" then
                    cell:SetPoint("RIGHT", owner, "LEFT", x + cellWidth - CELL_PADDING, 0)
                else
                    cell:SetPoint("LEFT", owner, "LEFT", x + CELL_PADDING, 0)
                end
            end
            cell:Show()
            x = x + cellWidth
        elseif cell then
            cell:ClearAllPoints()
            cell:SetText("")
            cell:Hide()
        end
    end
end

-- Thin vertical lines at the column boundaries. Shared by the header and the
-- scroll content so both always line up. Lines are created on first use and only
-- while the "dividers" setting is on.
local function layoutColumnLines(owner, lines, tab, width)
    local columns = columnsFor(tab)
    local show = setting("dividers", true)
    local x = 0
    for index = 1, MAX_COLUMNS - 1 do
        local column = columns[index]
        local line = lines[index]
        if column then
            x = x + math.floor(width * column.width)
        end
        if column and index < #columns then
            if not line and show then
                line = owner:CreateTexture(nil, "BORDER")
                line:SetWidth(1)
                lines[index] = line
            end
            if line then
                line:ClearAllPoints()
                line:SetPoint("TOPLEFT", owner, "TOPLEFT", x + 2, 0)
                line:SetPoint("BOTTOMLEFT", owner, "BOTTOMLEFT", x + 2, 0)
                line:SetColorTexture(COLOR_GRID[1], COLOR_GRID[2], COLOR_GRID[3], COLOR_GRID[4])
                if show then line:Show() else line:Hide() end
            end
        elseif line then
            line:Hide()
        end
    end
end

-- Trade Obligations tooltip: what one filled crate pays when it is handed in.
local function showObligationTooltip(owner, payout)
    if type(GameTooltip) ~= "table" then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(ns.L("OBLIGATIONS_TITLE"), COLOR_OBLIGATION[1], COLOR_OBLIGATION[2], COLOR_OBLIGATION[3])
    if payout then
        GameTooltip:AddLine(ns.L("OBLIGATIONS_TIP_VALUE", payout), 1, 1, 1, true)
    else
        GameTooltip:AddLine(ns.L("OBLIGATIONS_TIP_UNKNOWN"), 1, 1, 1, true)
    end
    GameTooltip:AddLine(ns.L("OBLIGATIONS_TIP_NOTE"), 0.75, 0.75, 0.75, true)
    GameTooltip:Show()
end

-- Rank + reputation tooltip. Both supply factions pay the same amount, so one
-- number describes the whole hand-in.
local function showRankTooltip(owner, entry)
    if type(GameTooltip) ~= "table" then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(ns.L("REP_TIP_TITLE"), COLOR_HEADER[1], COLOR_HEADER[2], COLOR_HEADER[3])
    if entry.rep then
        GameTooltip:AddLine(string.format(ns.L("REP_TIP_BODY"), entry.rep), 1, 1, 1, true)
    end
    if entry.tier then
        GameTooltip:AddLine(ns.L("TIER_TIP", ns.TierLabel(entry.tier)), 0.8, 0.8, 0.8)
    end
    GameTooltip:AddLine(ns.L("REP_TIP_FACTIONS"), 0.75, 0.75, 0.75, true)
    GameTooltip:Show()
end

local function createRow(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(ROW_HEIGHT)
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints(row)
    row.bg:SetColorTexture(1, 1, 1, 0)
    row.divider = row:CreateTexture(nil, "BORDER")
    row.divider:SetHeight(1)
    row.divider:SetPoint("BOTTOMLEFT", 0, 0)
    row.divider:SetPoint("BOTTOMRIGHT", 0, 0)
    row.divider:SetColorTexture(COLOR_DIVIDER[1], COLOR_DIVIDER[2], COLOR_DIVIDER[3], COLOR_DIVIDER[4])
    row.divider:Hide()
    row.cells = {}
    row.items = {}
    row.cellTooltips = {}
    for index = 1, MAX_COLUMNS do
        local cell = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        cell:SetJustifyV("MIDDLE")
        cell:SetWordWrap(false)
        cell.row = row
        cell.cellIndex = index
        cell:SetScript("OnEnter", function(self)
            local ownerRow = self.row
            if not ownerRow then return end
            local custom = ownerRow.cellTooltips and ownerRow.cellTooltips[self.cellIndex]
            if custom then
                custom(self)
                return
            end
            local itemID = ownerRow.items and ownerRow.items[self.cellIndex]
            if itemID then ns.ShowItemTooltip(self, itemID) end
        end)
        cell:SetScript("OnLeave", function()
            ns.HideGameTooltip()
        end)
        row.cells[index] = cell
    end
    local sub = row:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    sub:SetJustifyV("TOP")
    sub:SetWordWrap(false)
    sub:Hide()
    row.sub = sub
    return row
end

local function acquireRow(index, tab, width)
    local row = rowPool[index]
    if not row then
        row = createRow(content)
        rowPool[index] = row
    end
    local height = rowHeightFor(tab)
    local offset = -(index - 1) * height
    row:SetHeight(height)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", content, "TOPLEFT", 2, offset)
    row:SetPoint("TOPRIGHT", content, "TOPRIGHT", -2, offset)
    row:Show()
    row.tab = tab
    layoutCells(row, row.cells, tab, width)
    row.items = {}
    row.cellTooltips = {}
    return row
end

local function hideRowsFrom(index)
    for rowIndex = index, #rowPool do
        if rowPool[rowIndex] then rowPool[rowIndex]:Hide() end
    end
end

-- Row background: optional zebra stripes and a thin separating line. Both are
-- settings, so a player who dislikes the extra decoration can turn them off.
local function stripe(row, index)
    row.bg:SetColorTexture(1, 1, 1, 0)
    if setting("stripes", true) and index % 2 == 0 then
        row.bg:SetColorTexture(COLOR_STRIPE[1], COLOR_STRIPE[2], COLOR_STRIPE[3], COLOR_STRIPE[4])
    end
    if setting("dividers", true) then
        row.divider:Show()
    else
        row.divider:Hide()
    end
end

-- A writ is bought one at a time: quantity is always 1 here.
local function renderWrits()
    local data = ns.state.writRows or {}
    local width = contentWidth()
    for index = 1, #data do
        local entry = data[index]
        local row = acquireRow(index, "writs", width)
        stripe(row, index)

        row.cells[1]:SetText(ns.ItemName(entry.writ))

        -- Rank and reputation in one cell: the RU client prints every writ as
        -- "Задание мастера", so this is the only place that shows the real tier
        -- (Журнейман/Умелец/Искусник in English tooltip terms) and its reward.
        local rankText = ns.TierLabel(entry.tier) or ns.L("TIER_UNKNOWN")
        if entry.rep then rankText = rankText .. "  +" .. tostring(entry.rep) end
        row.cells[WRIT_RANK_CELL]:SetText(rankText)
        setColor(row.cells[WRIT_RANK_CELL], COLOR_TIER[entry.tier] or COLOR_DIM)
        row.cellTooltips[WRIT_RANK_CELL] = function(owner) showRankTooltip(owner, entry) end

        row.cells[3]:SetText(ns.MoneyString(entry.writPrice))
        row.cells[4]:SetText(ns.MoneyString(entry.itemPrice))
        row.cells[5]:SetText(ns.MoneyString(entry.sum))

        -- Daily state of the matching quest. The label is short because the
        -- column is narrow; the tooltip explains what it means.
        local stateKey = ns.Quests and ns.Quests.GetState(entry.writ) or "unknown"
        row.cells[WRIT_STATUS_CELL]:SetText(ns.Quests and ns.Quests.Label(stateKey) or ns.L("QUEST_UNKNOWN"))
        local questColor = COLOR_DIM
        if stateKey == "available" then questColor = COLOR_QUEST_AVAILABLE
        elseif stateKey == "taken" then questColor = COLOR_QUEST_TAKEN
        elseif stateKey == "ready" then questColor = COLOR_QUEST_READY
        elseif stateKey == "done" then questColor = COLOR_QUEST_DONE end
        setColor(row.cells[WRIT_STATUS_CELL], questColor)
        row.cellTooltips[WRIT_STATUS_CELL] = function(owner)
            if ns.Quests then ns.Quests.ShowTooltip(owner, stateKey) end
        end

        -- Turn-in: NPC on the first line, zone and coordinates below. Writs
        -- without any known turn-in place say so instead of guessing.
        local turnin = ns.GetTurnin(entry.writ)
        if turnin then
            row.cells[WRIT_TURNIN_CELL]:SetText(turnin.npc or turnin.zone or ns.L("TURNIN_NO_DATA"))
            local parts = {}
            if turnin.npc and turnin.zone then parts[#parts + 1] = turnin.zone end
            if turnin.coords then parts[#parts + 1] = turnin.coords end
            row.sub:SetText(table.concat(parts, "  "))
            setColor(row.cells[WRIT_TURNIN_CELL], COLOR_TEXT)
            setColor(row.sub, COLOR_DIM)
        else
            row.cells[WRIT_TURNIN_CELL]:SetText(ns.L("TURNIN_NO_DATA"))
            row.sub:SetText("")
            setColor(row.cells[WRIT_TURNIN_CELL], COLOR_DIM)
        end

        row.items[1] = entry.writ
        row.items[4] = entry.item

        setColor(row.cells[1], COLOR_TEXT)
        setColor(row.cells[3], entry.writPrice and COLOR_TEXT or COLOR_DIM)
        setColor(row.cells[4], entry.itemPrice and COLOR_TEXT or COLOR_DIM)
        setColor(row.cells[5], entry.sum and COLOR_GREEN or COLOR_DIM)
    end
    return #data
end

-- Renders the crates tab. The crate name and its price are written only on the
-- first row of a group, so a crate and its fill alternatives read as one block;
-- the cheapest alternative is painted green across the whole row.
local function renderCrates()
    local data = ns.state.crateRows or {}
    local width = contentWidth()
    local rowIndex = 0
    -- "cheapest" is not a row filter: every crate stays, but only its cheapest
    -- bundle is drawn, so that row also carries the crate name and obligations.
    local onlyCheapest = ns.GetCrateFilter and ns.GetCrateFilter() == "cheapest" or false
    for index = 1, #data do
        local entry = data[index]
        local target = entry.cheapest
        if onlyCheapest and not target then
            -- No known price yet: draw the first bundle without the green
            -- highlight instead of hiding the crate from the table.
            target = 1
        end
        for optionIndex = 1, #entry.options do
            if not onlyCheapest or optionIndex == target then
                local option = entry.options[optionIndex]
                rowIndex = rowIndex + 1
                local row = acquireRow(rowIndex, "crates", width)
                stripe(row, rowIndex)

                local cheapest = entry.cheapest == optionIndex
                if cheapest then
                    row.bg:SetColorTexture(
                        COLOR_CHEAP_BG[1], COLOR_CHEAP_BG[2], COLOR_CHEAP_BG[3], COLOR_CHEAP_BG[4]
                    )
                end

                local groupRow = onlyCheapest or optionIndex == 1
                if groupRow then
                    row.cells[1]:SetText(ns.ItemName(entry.box))
                    row.cells[2]:SetText(ns.MoneyString(entry.boxPrice))
                    row.items[1] = entry.box
                    -- Trade Obligations are paid for the crate itself, so the value
                    -- sits on the group's first row and never repeats.
                    local payout = entry.obligations
                    row.cells[6]:SetText(payout and tostring(payout) or ns.L("OBLIGATIONS_UNKNOWN"))
                    setColor(row.cells[6], payout and COLOR_OBLIGATION or COLOR_DIM)
                    row.cellTooltips[6] = function(owner) showObligationTooltip(owner, payout) end
                else
                    row.cells[1]:SetText("")
                    row.cells[2]:SetText("")
                    row.cells[6]:SetText("")
                end

                row.cells[3]:SetText(ns.L("BUNDLE_FORMAT", option.qty, ns.ItemName(option.item)))
                row.cells[4]:SetText(ns.MoneyString(option.total))
                row.cells[5]:SetText(ns.MoneyString(option.sum))
                row.items[3] = option.item

                setColor(row.cells[1], COLOR_TEXT)
                setColor(row.cells[2], entry.boxPrice and COLOR_TEXT or COLOR_DIM)
                setColor(row.cells[3], COLOR_TEXT)
                if cheapest then
                    setColor(row.cells[4], COLOR_GREEN)
                    setColor(row.cells[5], COLOR_GREEN)
                else
                    setColor(row.cells[4], option.total and COLOR_TEXT or COLOR_DIM)
                    setColor(row.cells[5], option.sum and COLOR_TEXT or COLOR_DIM)
                end
            end
        end
    end
    return rowIndex
end

-- Header ---------------------------------------------------------------------

-- Draggable dividers. The handles are children of the header, so they sit above
-- its background and text and swallow the click that would otherwise sort.
local columnHandles = {}

local function placeColumnHandles(tab, width)
    local columns = columnsFor(tab)
    local x = 0
    for index = 1, MAX_COLUMNS - 1 do
        local column = columns[index]
        local handle = columnHandles[index]
        if column then x = x + math.floor(width * column.width) end
        if handle then
            if column and index < #columns then
                local offset = x - math.floor(COLUMN_HANDLE_WIDTH / 2)
                handle:ClearAllPoints()
                handle:SetPoint("TOPLEFT", header, "TOPLEFT", offset, 0)
                handle:SetPoint("BOTTOMLEFT", header, "BOTTOMLEFT", offset, 0)
                handle:Show()
            else
                handle:Hide()
            end
        end
    end
end

local function headerCellText(tab, index)
    if tab == "crates" then
        local labels = {
            ns.L("COL_CRATE_NAME"),
            ns.L("COL_CRATE_PRICE"),
            ns.L("COL_FILL_ITEM"),
            ns.L("COL_FILL_PRICE"),
            ns.L("COL_CRATE_SUM"),
            ns.L("COL_CRATE_OBLIGATIONS"),
        }
        return labels[index]
    end
    local labels = {
        ns.L("COL_WRIT_NAME"),
        ns.L("COL_TIER"),
        ns.L("COL_WRIT_PRICE"),
        ns.L("COL_ITEM_PRICE"),
        ns.L("COL_SUM"),
        ns.L("COL_QUEST"),
        ns.L("COL_TURNIN"),
    }
    return labels[index]
end

local function updateHeader(tab)
    if not header then return end
    local columns = columnsFor(tab)
    local view = ns.GetSort and ns.GetSort(tab) or nil
    for index = 1, MAX_COLUMNS do
        local cell = header.cells[index]
        if not cell then
            cell = header:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
            cell:SetJustifyV("MIDDLE")
            cell:SetWordWrap(false)
            header.cells[index] = cell
        end
        local text = headerCellText(tab, index) or ""
        local column = columns[index]
        local active = column and view and view.key == column.key
        if active then
            if view.dir == 1 then
                text = text .. "  ^"
            else
                text = text .. "  v"
            end
        end
        cell:SetText(text)
        setColor(cell, active and COLOR_HEADER_ACTIVE or COLOR_HEADER)
    end
    layoutCells(header, header.cells, tab, contentWidth())
    header.lines = header.lines or {}
    layoutColumnLines(header, header.lines, tab, contentWidth())
    placeColumnHandles(tab, contentWidth())
end

-- Cheap re-layout used while dragging a divider or the resize grip: it moves
-- cells and lines without rebuilding the model or resetting the scroll.
local function relayoutTable()
    if not frame then return end
    local width = contentWidth()
    updateHeader(currentTab)
    for index = 1, #rowPool do
        local row = rowPool[index]
        if row and row.tab and row:IsShown() then
            layoutCells(row, row.cells, row.tab, width)
        end
    end
    if gridOverlay then layoutColumnLines(gridOverlay, gridLines, currentTab, width) end
end

local function startColumnDrag(handle, index)
    if not header then return end
    local columns = columnsFor(currentTab)
    if not columns[index] or not columns[index + 1] then return end
    local width = contentWidth()
    local scale = header:GetEffectiveScale() or 1
    local left = header:GetLeft() or 0
    handle.dragging = true
    handle.dragIndex = index
    handle.startCursor = GetCursorPosition() / scale - left
    handle.dragWidth = width
    handle.startFirst = width * columns[index].width
    handle.pairWidth = width * (columns[index].width + columns[index + 1].width)
end

local function updateColumnDrag(handle)
    if not handle.dragging then return end
    if not IsMouseButtonDown("LeftButton") then
        handle.dragging = false
        saveColumnWidths(currentTab)
        return
    end
    -- Two columns share a fixed number of pixels: one cannot grow without the
    -- other shrinking, and both keep their minimum.
    if handle.pairWidth <= MIN_COLUMN_PX * 2 then return end
    local columns = columnsFor(currentTab)
    local leftColumn = columns[handle.dragIndex]
    local rightColumn = columns[handle.dragIndex + 1]
    if not leftColumn or not rightColumn then return end
    local scale = header:GetEffectiveScale() or 1
    local left = header:GetLeft() or 0
    local cursor = GetCursorPosition() / scale - left
    local first = handle.startFirst + (cursor - handle.startCursor)
    first = math.max(MIN_COLUMN_PX, math.min(handle.pairWidth - MIN_COLUMN_PX, first))
    leftColumn.width = first / handle.dragWidth
    rightColumn.width = (handle.pairWidth - first) / handle.dragWidth
    relayoutTable()
end

local function createColumnHandles()
    if not header then return end
    for index = 1, MAX_COLUMNS - 1 do
        local handle = CreateFrame("Button", nil, header)
        handle:SetSize(COLUMN_HANDLE_WIDTH, HEADER_HEIGHT)
        handle:SetFrameLevel((header:GetFrameLevel() or 1) + 5)
        handle:SetScript("OnMouseDown", function(self, button)
            if button == "LeftButton" then startColumnDrag(self, index) end
        end)
        handle:SetScript("OnUpdate", updateColumnDrag)
        handle:SetScript("OnEnter", function(self)
            if type(GameTooltip) ~= "table" then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
            GameTooltip:SetText(ns.L("RESIZE_COLUMN_TIP"), 1, 1, 1, true)
            GameTooltip:Show()
        end)
        handle:SetScript("OnLeave", function() ns.HideGameTooltip() end)
        columnHandles[index] = handle
    end
end

-- Turns a click on the header into "sort this tab by that column".
local function onHeaderClick(_, button)
    if button ~= "LeftButton" or not header then return end
    local scale = header:GetEffectiveScale() or 1
    local left = header:GetLeft()
    if not left then return end
    local x = (GetCursorPosition() / scale) - left
    local columns = columnsFor(currentTab)
    local width = contentWidth()
    local cursor = 0
    for index = 1, #columns do
        local cellWidth = math.floor(width * columns[index].width)
        if x >= cursor and x < cursor + cellWidth then
            if columns[index].key then ns.ToggleSort(currentTab, columns[index].key) end
            return
        end
        cursor = cursor + cellWidth
    end
end

local function updateTabVisuals()
    for id, button in pairs(tabs) do
        if id == currentTab then
            button:LockHighlight()
        else
            button:UnlockHighlight()
        end
    end
end

-- Search box ----------------------------------------------------------------
-- One box for both tabs. Typing filters by item name; a Shift-clicked item is
-- stored by id as well, so the row stays matched even before the client has its
-- localized name cached.

local function updateSearchPlaceholder()
    if not searchPlaceholder or not searchBox then return end
    local empty = (searchBox:GetText() or "") == ""
    if empty and not (searchBox.HasFocus and searchBox:HasFocus()) then
        searchPlaceholder:Show()
    else
        searchPlaceholder:Hide()
    end
end

local function applySearchText(self, userInput)
    if userInput then self.itemID = nil end
    updateSearchPlaceholder()
    ns.SetSearch(self:GetText() or "", self.itemID)
end

local function clearSearch()
    if not searchBox then return end
    searchBox.itemID = nil
    searchBox:SetText("")
    updateSearchPlaceholder()
    ns.SetSearch("", nil)
end

-- Puts one item link into the search box. Kept separate from the focus check so
-- a Shift-click in the world can reuse it while the window is open.
local function applyItemLink(link)
    if not searchBox or type(link) ~= "string" then return false end
    local itemID = tonumber(link:match("item:(%d+)"))
    if not itemID then return false end
    local name = ns.ItemName(itemID)
    if type(name) ~= "string" or name == "" then
        name = link:match("%[(.-)%]")
    end
    if type(name) ~= "string" or name == "" then name = tostring(itemID) end
    searchBox.itemID = itemID
    searchBox:SetText(name)
    updateSearchPlaceholder()
    -- SetText fires OnTextChanged on the live client, but calling once here keeps
    -- the filter correct on clients that do not.
    ns.SetSearch(name, itemID)
    return true
end

-- Chat focus wins: a Shift-click into a chat edit box must reach the chat, not
-- the addon search box.
local function chatHasFocus()
    if type(GetCurrentKeyBoardFocus) ~= "function" then return false end
    local focus = GetCurrentKeyBoardFocus()
    if not focus or type(focus.GetName) ~= "function" then return false end
    local name = focus:GetName()
    if type(name) ~= "string" then return false end
    return name:find("ChatFrame", 1, true) ~= nil or name:find("ChatEdit", 1, true) ~= nil
end

local function insertItemLink(link)
    if not searchBox or not (searchBox.HasFocus and searchBox:HasFocus()) then return end
    applyItemLink(link)
end

-- HandleModifiedItemClick is what the bag buttons, the character sheet and item
-- tooltips call for a Shift-click. The old hook only listened to the chat edit
-- box, so a Shift-click with the search box focused never reached the addon.
local function insertItemLinkFromWorld(link)
    if type(link) ~= "string" or not frame or not frame:IsShown() then return false end
    if chatHasFocus() then return false end
    if not applyItemLink(link) then return false end
    if searchBox and searchBox.SetFocus then searchBox:SetFocus() end
    return true
end

-- Filter menu ----------------------------------------------------------------

local function hideFilterMenu()
    if filterMenu then filterMenu:Hide() end
end

local function updateFilterButton()
    if not filterButton then return end
    local parts = {}
    if currentTab == "crates" then
        local crateFilter = ns.GetCrateFilter and ns.GetCrateFilter() or nil
        if crateFilter then parts[#parts + 1] = crateFilterLabel(crateFilter) end
    else
        local profession = ns.GetProfessionFilter and ns.GetProfessionFilter() or nil
        if profession then parts[#parts + 1] = ns.ProfessionLabel(profession) or profession end
        local tier = ns.GetTierFilter and ns.GetTierFilter() or nil
        if tier then parts[#parts + 1] = ns.TierLabel(tier) or tier end
        local quest = ns.GetQuestFilter and ns.GetQuestFilter() or nil
        if quest and ns.Quests then parts[#parts + 1] = ns.Quests.Label(quest) end
    end
    local label = ns.L("BTN_FILTER")
    if #parts > 0 then label = label .. ": " .. table.concat(parts, ", ") end
    filterButton:SetText(label)
end

local function setShown(region, shown)
    if not region then return end
    if type(region.SetShown) == "function" then
        region:SetShown(shown)
    elseif shown then
        region:Show()
    else
        region:Hide()
    end
end

-- One section per tab: profession and quest status on the writs tab, a single
-- crate section on the crates tab. Hidden sections are removed from the menu
-- height too, so the crates menu does not open with a tall empty area.
local function layoutFilterMenu()
    if not filterMenu then return end
    local crates = currentTab == "crates"
    setShown(filterMenu.professionTitle, not crates)
    setShown(filterMenu.questTitle, not crates)
    setShown(filterMenu.tierTitle, not crates)
    setShown(filterMenu.crateTitle, crates)
    for index = 1, #filterButtons do setShown(filterButtons[index], not crates) end
    for index = 1, #statusButtons do setShown(statusButtons[index], not crates) end
    for index = 1, #tierButtons do setShown(tierButtons[index], not crates) end
    for index = 1, #crateButtons do setShown(crateButtons[index], crates) end
    if crates then
        filterMenu:SetHeight(16 + #CRATE_FILTER_KEYS * 24 + 8)
    else
        -- Writs: three sections; 396 fits profession, status and rank without
        -- clipping the last rank button.
        filterMenu:SetHeight(396)
    end
end

local function refreshFilterMenu()
    local profession = ns.GetProfessionFilter and ns.GetProfessionFilter() or nil
    for index = 1, #FILTER_KEYS do
        local button = filterButtons[index]
        if button then
            local key = FILTER_KEYS[index] or nil
            local label = key and ns.ProfessionLabel(key) or ns.L("FILTER_ALL")
            if key == profession then label = "> " .. label end
            button:SetText(label)
        end
    end
    local questCurrent = ns.GetQuestFilter and ns.GetQuestFilter() or nil
    for index = 1, #QUEST_FILTER_KEYS do
        local button = statusButtons[index]
        if button then
            local key = QUEST_FILTER_KEYS[index] or nil
            local label = key and ns.Quests and ns.Quests.Label(key) or ns.L("QUEST_FILTER_ALL")
            if key == questCurrent then label = "> " .. label end
            button:SetText(label)
        end
    end
    local tierCurrent = ns.GetTierFilter and ns.GetTierFilter() or nil
    for index = 1, #TIER_FILTER_KEYS do
        local button = tierButtons[index]
        if button then
            local key = TIER_FILTER_KEYS[index] or nil
            local label = key and ns.TierLabel(key) or ns.L("TIER_FILTER_ALL")
            if key == tierCurrent then label = "> " .. label end
            button:SetText(label)
        end
    end
    local crateCurrent = ns.GetCrateFilter and ns.GetCrateFilter() or nil
    for index = 1, #CRATE_FILTER_KEYS do
        local button = crateButtons[index]
        if button then
            local key = CRATE_FILTER_KEYS[index] or nil
            local label = crateFilterLabel(key)
            if key == crateCurrent then label = "> " .. label end
            button:SetText(label)
        end
    end
    layoutFilterMenu()
end

local function applyProfessionFilter(key)
    ns.SetProfessionFilter(key)
    updateFilterButton()
    hideFilterMenu()
end

local function applyQuestFilter(key)
    ns.SetQuestFilter(key)
    updateFilterButton()
    hideFilterMenu()
end

local function applyTierFilter(key)
    ns.SetTierFilter(key)
    updateFilterButton()
    hideFilterMenu()
end

local function applyCrateFilter(key)
    ns.SetCrateFilter(key)
    updateFilterButton()
    hideFilterMenu()
end

local function resetAllFilters()
    ns.SetProfessionFilter(nil)
    ns.SetTierFilter(nil)
    ns.SetQuestFilter(nil)
    if ns.SetCrateFilter then ns.SetCrateFilter(nil) end
    if searchBox then
        searchBox.itemID = nil
        searchBox:SetText("")
    end
    updateSearchPlaceholder()
    ns.SetSearch("", nil)
    updateFilterButton()
end

local function createFilterMenu()
    local ok, created = pcall(CreateFrame, "Frame", "WritCrateProfitFilterMenu", frame, "BackdropTemplate")
    if ok and created then
        filterMenu = created
    else
        filterMenu = CreateFrame("Frame", "WritCrateProfitFilterMenu", frame)
    end
    filterMenu:SetSize(224, 300)
    filterMenu:SetFrameStrata("DIALOG")
    filterMenu:SetFrameLevel((frame:GetFrameLevel() or 1) + 10)
    filterMenu:SetPoint("BOTTOMLEFT", filterButton, "TOPLEFT", 0, 4)
    if type(filterMenu.SetBackdrop) == "function" then
        filterMenu:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = true,
            tileSize = 32,
            edgeSize = 24,
            insets = { left = 6, right = 6, top = 6, bottom = 6 },
        })
        filterMenu:SetBackdropColor(0, 0, 0, 0.96)
    end
    local professionTitle = filterMenu:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    professionTitle:SetPoint("TOPLEFT", 10, -8)
    professionTitle:SetText(ns.L("FILTER_PROFESSIONS_TITLE"))
    setColor(professionTitle, COLOR_HEADER)
    filterMenu.professionTitle = professionTitle

    for index = 1, #FILTER_KEYS do
        local button = CreateFrame("Button", nil, filterMenu, "UIPanelButtonTemplate")
        button:SetSize(208, 22)
        button:SetPoint("TOPLEFT", 8, -24 - (index - 1) * 24)
        local key = FILTER_KEYS[index]
        button:SetScript("OnClick", function() applyProfessionFilter(key or nil) end)
        filterButtons[index] = button
    end

    local questTitle = filterMenu:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    questTitle:SetPoint("TOPLEFT", 10, -158)
    questTitle:SetText(ns.L("FILTER_QUESTS_TITLE"))
    setColor(questTitle, COLOR_HEADER)
    filterMenu.questTitle = questTitle

    for index = 1, #QUEST_FILTER_KEYS do
        local button = CreateFrame("Button", nil, filterMenu, "UIPanelButtonTemplate")
        button:SetSize(208, 22)
        button:SetPoint("TOPLEFT", 8, -174 - (index - 1) * 24)
        local key = QUEST_FILTER_KEYS[index]
        button:SetScript("OnClick", function() applyQuestFilter(key or nil) end)
        statusButtons[index] = button
    end

    local tierTitle = filterMenu:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    tierTitle:SetPoint("TOPLEFT", 10, -282)
    tierTitle:SetText(ns.L("FILTER_TIERS_TITLE"))
    setColor(tierTitle, COLOR_HEADER)
    filterMenu.tierTitle = tierTitle

    for index = 1, #TIER_FILTER_KEYS do
        local button = CreateFrame("Button", nil, filterMenu, "UIPanelButtonTemplate")
        button:SetSize(208, 22)
        button:SetPoint("TOPLEFT", 8, -298 - (index - 1) * 24)
        local key = TIER_FILTER_KEYS[index]
        button:SetScript("OnClick", function() applyTierFilter(key or nil) end)
        tierButtons[index] = button
    end

    local crateTitle = filterMenu:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    crateTitle:SetPoint("TOPLEFT", 10, -8)
    crateTitle:SetText(ns.L("FILTER_CRATES_TITLE"))
    setColor(crateTitle, COLOR_HEADER)
    filterMenu.crateTitle = crateTitle

    for index = 1, #CRATE_FILTER_KEYS do
        local button = CreateFrame("Button", nil, filterMenu, "UIPanelButtonTemplate")
        button:SetSize(208, 22)
        button:SetPoint("TOPLEFT", 8, -24 - (index - 1) * 24)
        local key = CRATE_FILTER_KEYS[index]
        button:SetScript("OnClick", function() applyCrateFilter(key or nil) end)
        crateButtons[index] = button
    end

    layoutFilterMenu()
    filterMenu:Hide()
    return filterMenu
end

-- Addons window --------------------------------------------------------------
-- Lists every auction addon this addon can read prices from, whether it is
-- present in this client, and how many prices it answered in the last scan.

local function renderAddons()
    if not addonsWindow then return end
    local status = ns.GetPriceSourceStatus and ns.GetPriceSourceStatus() or {}
    local used = ns.state.used or {}
    local top = -42
    for index = 1, #status do
        local row = addonsRows[index]
        if not row then
            row = CreateFrame("Frame", nil, addonsWindow)
            row:SetSize(360, 24)
            row:SetPoint("TOPLEFT", 14, top - (index - 1) * 26)
            row.name = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
            row.name:SetPoint("LEFT", 0, 0)
            row.name:SetWidth(190)
            row.name:SetJustifyH("LEFT")
            row.status = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
            row.status:SetPoint("LEFT", row.name, "RIGHT", 8, 0)
            row.status:SetWidth(150)
            row.status:SetJustifyH("LEFT")
            addonsRows[index] = row
        end
        local entry = status[index]
        row.name:SetText(entry.label)
        local detected = entry.detected
        local text = detected and ns.L("ADDONS_DETECTED") or ns.L("ADDONS_MISSING")
        local count = used[entry.id]
        if detected and count then
            text = text .. " - " .. ns.L("ADDONS_USED", count)
        end
        row.status:SetText(text)
        setColor(row.name, detected and COLOR_GREEN or COLOR_DIM)
        setColor(row.status, detected and COLOR_TEXT or COLOR_DIM)
        row:Show()
    end
    for index = #status + 1, #addonsRows do
        addonsRows[index]:Hide()
    end
end

local function createAddonsWindow()
    if addonsWindow then return addonsWindow end
    local ok, created = pcall(CreateFrame, "Frame", "WritCrateProfitAddonsFrame", UIParent, "BackdropTemplate")
    if ok and created then
        addonsWindow = created
    else
        addonsWindow = CreateFrame("Frame", "WritCrateProfitAddonsFrame", UIParent)
    end
    addonsWindow:SetSize(400, 380)
    addonsWindow:SetFrameStrata("DIALOG")
    addonsWindow:SetClampedToScreen(true)
    addonsWindow:SetMovable(true)
    addonsWindow:EnableMouse(true)
    addonsWindow:RegisterForDrag("LeftButton")
    addonsWindow:SetScript("OnDragStart", function(self) self:StartMoving() end)
    addonsWindow:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    addonsWindow:SetPoint("CENTER")
    addonsWindow:SetToplevel(true)
    if type(addonsWindow.SetBackdrop) == "function" then
        addonsWindow:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = true,
            tileSize = 32,
            edgeSize = 24,
            insets = { left = 6, right = 6, top = 6, bottom = 6 },
        })
        addonsWindow:SetBackdropColor(0, 0, 0, 0.95)
    end

    addonsWindow.title = addonsWindow:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    addonsWindow.title:SetPoint("TOPLEFT", 16, -14)
    addonsWindow.title:SetText(ns.L("ADDONS_TITLE"))

    local close = CreateFrame("Button", nil, addonsWindow, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -6, -6)
    close:SetScript("OnClick", function() addonsWindow:Hide() end)

    addonsWindow.hint = addonsWindow:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    addonsWindow.hint:SetPoint("BOTTOMLEFT", 16, 42)
    addonsWindow.hint:SetWidth(368)
    addonsWindow.hint:SetJustifyH("LEFT")
    if type(addonsWindow.hint.SetWordWrap) == "function" then addonsWindow.hint:SetWordWrap(true) end
    addonsWindow.hint:SetText(ns.L("ADDONS_HINT"))
    setColor(addonsWindow.hint, COLOR_DIM)

    local closeButton = CreateFrame("Button", nil, addonsWindow, "UIPanelButtonTemplate")
    closeButton:SetSize(120, 22)
    closeButton:SetPoint("BOTTOM", 0, 12)
    closeButton:SetText(ns.L("ADDONS_CLOSE"))
    closeButton:SetScript("OnClick", function() addonsWindow:Hide() end)
    addonsWindow.closeButton = closeButton

    tinsert(UISpecialFrames, "WritCrateProfitAddonsFrame")
    return addonsWindow
end

function UI.ShowAddonsWindow()
    UI.Create()
    createAddonsWindow()
    renderAddons()
    addonsWindow:Show()
    addonsWindow:Raise()
end

-- Render ---------------------------------------------------------------------

function UI.Render()
    if not frame then return end
    local count
    if currentTab == "crates" then
        count = renderCrates()
    else
        count = renderWrits()
    end
    hideRowsFrom(count + 1)
    updateHeader(currentTab)
    updateTabVisuals()
    content:SetHeight(math.max(1, count * rowHeightFor(currentTab)))
    if gridOverlay then layoutColumnLines(gridOverlay, gridLines, currentTab, contentWidth()) end
    if scroll then scroll:SetVerticalScroll(0) end
    if placeholder then
        if count == 0 then
            local narrowed
            if currentTab == "writs" then
                narrowed = ns.HasWritFilters and ns.HasWritFilters() or false
            else
                narrowed = ns.HasCrateFilters and ns.HasCrateFilters() or false
            end
            placeholder:SetText(ns.L(narrowed and "STATUS_NO_MATCH" or "STATUS_NO_DATA"))
            placeholder:Show()
        else
            placeholder:Hide()
        end
    end
    UI.UpdateStatus()
    -- Prices, quest states and the search change the plan; an open calculator
    -- is redrawn instead of showing a stale result.
    if ns.Calc and ns.Calc.Invalidate then ns.Calc.Invalidate() end
end

-- Called from the settings panel when a look option changed: the frame and every
-- row pick the new value up on the next render.
function UI.ApplyAppearance()
    if not frame then return end
    frame:SetScale(windowScale())
    applyFrameLayout()
    UI.Render()
end

function UI.UpdateStatus()
    if not statusText or not sourceText then return end
    local text, ok, source = ns.GetStatusText()
    if currentTab == "writs" then
        local filtered = ns.HasWritFilters and ns.HasWritFilters() or false
        if filtered and ns.state.writShown and ns.state.writTotal then
            text = text .. " - " .. ns.L("STATUS_FILTERED", ns.state.writShown, ns.state.writTotal)
        end
    else
        local filtered = ns.HasCrateFilters and ns.HasCrateFilters() or false
        if filtered and ns.state.crateShown and ns.state.crateTotal then
            text = text .. " - " .. ns.L("STATUS_FILTERED_CRATES", ns.state.crateShown, ns.state.crateTotal)
        end
    end
    statusText:SetText(text)
    setColor(statusText, ok and COLOR_DIM or COLOR_WARN)
    sourceText:SetText(ns.L("SOURCE_LABEL", source or ns.L("OPT_NONE_DETECTED")))
    setColor(sourceText, COLOR_DIM)
end

function UI.RefreshLocalizedText()
    if not frame then return end
    frame.title:SetText(ns.L("ADDON_TITLE"))
    tabs.writs:SetText(ns.L("TAB_WRITS"))
    tabs.crates:SetText(ns.L("TAB_CRATES"))
    refreshButton:SetText(ns.L("BTN_REFRESH"))
    sortResetButton:SetText(ns.L("BTN_SORT_RESET"))
    updateFilterButton()
    if calcButton then calcButton:SetText(ns.L("BTN_CALC")) end
    addonsButton:SetText(ns.L("BTN_ADDONS"))
    if placeholder then placeholder:SetText(ns.L("STATUS_NO_DATA")) end
    if searchPlaceholder then searchPlaceholder:SetText(ns.L("SEARCH_PLACEHOLDER")) end
    if filterMenu then
        if filterMenu.professionTitle then filterMenu.professionTitle:SetText(ns.L("FILTER_PROFESSIONS_TITLE")) end
        if filterMenu.questTitle then filterMenu.questTitle:SetText(ns.L("FILTER_QUESTS_TITLE")) end
        if filterMenu.tierTitle then filterMenu.tierTitle:SetText(ns.L("FILTER_TIERS_TITLE")) end
        if filterMenu.crateTitle then filterMenu.crateTitle:SetText(ns.L("FILTER_CRATES_TITLE")) end
        refreshFilterMenu()
    end
    if ns.Calc and ns.Calc.RefreshLocalizedText then ns.Calc.RefreshLocalizedText() end
    if addonsWindow then
        addonsWindow.title:SetText(ns.L("ADDONS_TITLE"))
        addonsWindow.closeButton:SetText(ns.L("ADDONS_CLOSE"))
        addonsWindow.hint:SetText(ns.L("ADDONS_HINT"))
        if addonsWindow:IsShown() then renderAddons() end
    end
    UI.Render()
end

local function selectTab(tab)
    if tab ~= "writs" and tab ~= "crates" then return end
    currentTab = tab
    hideFilterMenu()
    -- The button describes the filter of the active tab, so it changes too.
    updateFilterButton()
    UI.Render()
end

-- Creation -------------------------------------------------------------------

local function createFooterButton(parent, width, text, onClick)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width, 22)
    button:SetText(text)
    button:SetScript("OnClick", onClick)
    return button
end

local function setButtonTooltip(button, key)
    button:SetScript("OnEnter", function(self)
        if type(GameTooltip) ~= "table" then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
        GameTooltip:SetText(ns.L(key))
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() ns.HideGameTooltip() end)
end

function UI.Create()
    if frame then return frame end

    -- Saved sizes are applied before the first cell is laid out, so the window
    -- opens exactly as the player left it.
    loadColumnWidths()

    -- Templates are optional: a client without BackdropTemplate still gets a
    -- usable window instead of an error at open time.
    local ok, created = pcall(CreateFrame, "Frame", "WritCrateProfitFrame", UIParent, "BackdropTemplate")
    if ok and created then
        frame = created
    else
        frame = CreateFrame("Frame", "WritCrateProfitFrame", UIParent)
    end
    frame:SetSize(windowSize())
    frame:SetScale(windowScale())
    frame:SetFrameStrata("DIALOG")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relativePoint, x, y = self:GetPoint()
        ns.db.position = { point = point, relativePoint = relativePoint, x = x, y = y }
    end)

    if type(frame.SetBackdrop) == "function" then
        frame:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = true,
            tileSize = 32,
            edgeSize = 24,
            insets = { left = 6, right = 6, top = 6, bottom = 6 },
        })
        frame:SetBackdropColor(0, 0, 0, 0.92)
    end

    local position = ns.db.position
    if type(position) == "table" and position.point then
        frame:SetPoint(
            position.point, UIParent, position.relativePoint or position.point, position.x or 0, position.y or 0
        )
    else
        frame:SetPoint("CENTER")
    end

    local title = frame:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", PADDING, -12)
    title:SetText(ns.L("ADDON_TITLE"))
    frame.title = title

    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -6, -6)
    close:SetScript("OnClick", function() frame:Hide() end)

    -- Tabs -----------------------------------------------------------------
    local writsTab = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    writsTab:SetSize(170, 22)
    writsTab:SetPoint("TOPLEFT", 18, -40)
    writsTab:SetText(ns.L("TAB_WRITS"))
    writsTab:SetScript("OnClick", function() selectTab("writs") end)
    tabs.writs = writsTab

    local cratesTab = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    cratesTab:SetSize(170, 22)
    cratesTab:SetPoint("LEFT", writsTab, "RIGHT", 6, 0)
    cratesTab:SetText(ns.L("TAB_CRATES"))
    cratesTab:SetScript("OnClick", function() selectTab("crates") end)
    tabs.crates = cratesTab

    -- Search ---------------------------------------------------------------
    searchBox = CreateFrame("EditBox", "WritCrateProfitSearchBox", frame, "InputBoxTemplate")
    searchBox:SetSize(250, 22)
    searchBox:SetPoint("TOPRIGHT", -16, -40)
    searchBox:SetAutoFocus(false)
    searchBox:SetScript("OnTextChanged", applySearchText)
    searchBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    searchBox:SetScript("OnEscapePressed", function(self)
        self:SetText("")
        self.itemID = nil
        self:ClearFocus()
        clearSearch()
    end)
    searchBox:SetScript("OnEditFocusGained", function() updateSearchPlaceholder() end)
    searchBox:SetScript("OnEditFocusLost", function() updateSearchPlaceholder() end)
    searchBox:SetScript("OnEnter", function(self)
        if type(GameTooltip) ~= "table" then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(ns.L("SEARCH_TIP"), 1, 1, 1, true)
        GameTooltip:Show()
    end)
    searchBox:SetScript("OnLeave", function() ns.HideGameTooltip() end)

    searchPlaceholder = searchBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    searchPlaceholder:SetPoint("LEFT", searchBox, "LEFT", 8, 0)
    searchPlaceholder:SetJustifyH("LEFT")
    searchPlaceholder:SetText(ns.L("SEARCH_PLACEHOLDER"))
    if type(searchPlaceholder.SetWordWrap) == "function" then searchPlaceholder:SetWordWrap(false) end
    setColor(searchPlaceholder, COLOR_DIM)
    searchPlaceholder:Show()

    searchClearButton = createFooterButton(frame, 20, "X", clearSearch)
    searchClearButton:SetHeight(22)
    searchClearButton:SetPoint("RIGHT", searchBox, "LEFT", -4, 0)
    setButtonTooltip(searchClearButton, "SEARCH_CLEAR_TIP")

    if type(hooksecurefunc) == "function" then
        hooksecurefunc("ChatEdit_InsertLink", insertItemLink)
    end
    -- Shift-click on a bag item, a tooltip or the character sheet goes through
    -- HandleModifiedItemClick; wrapping it makes the search box work from there.
    if type(HandleModifiedItemClick) == "function" then
        local originalModifiedClick = HandleModifiedItemClick
        HandleModifiedItemClick = function(link)
            if insertItemLinkFromWorld(link) then return true end
            return originalModifiedClick(link)
        end
    end

    -- Header ---------------------------------------------------------------
    header = CreateFrame("Frame", nil, frame)
    header:SetHeight(HEADER_HEIGHT)
    header:SetPoint("TOPLEFT", PADDING, -72)
    header:SetWidth(contentWidth())
    header.cells = {}
    header:EnableMouse(true)
    header:SetScript("OnMouseDown", onHeaderClick)
    header:SetScript("OnEnter", function(self)
        if type(GameTooltip) ~= "table" then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
        GameTooltip:SetText(ns.L("SORT_TIP"))
        GameTooltip:Show()
    end)
    header:SetScript("OnLeave", function() ns.HideGameTooltip() end)
    local headerBg = header:CreateTexture(nil, "BACKGROUND")
    headerBg:SetAllPoints(header)
    headerBg:SetColorTexture(0.25, 0.22, 0.12, 0.6)
    createColumnHandles()

    -- Table ----------------------------------------------------------------
    local scrollOk, scrollFrame = pcall(CreateFrame, "ScrollFrame", "WritCrateProfitScroll", frame, "UIPanelScrollFrameTemplate")
    if scrollOk and scrollFrame then
        scroll = scrollFrame
    else
        scroll = CreateFrame("ScrollFrame", "WritCrateProfitScroll", frame)
    end
    scroll:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -2)
    scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -SCROLL_RIGHT_INSET, SCROLL_BOTTOM_INSET)
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(contentWidth(), 1)
    scroll:SetScrollChild(content)

    -- Column lines need their own frame: textures of a parent draw below child
    -- frames, so lines put directly on content would hide behind the rows.
    gridOverlay = CreateFrame("Frame", nil, content)
    gridOverlay:SetAllPoints(content)
    gridOverlay:SetFrameLevel(content:GetFrameLevel() + 5)

    placeholder = scroll:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    placeholder:SetPoint("TOP", scroll, "TOP", 0, -20)
    placeholder:SetText(ns.L("STATUS_NO_DATA"))
    placeholder:Hide()

    -- Footer ---------------------------------------------------------------
    -- Two short rows: planning and window buttons below, the two table-wide
    -- buttons above them, then the status lines. Everything fits the minimum
    -- window width instead of squeezing four buttons into one row.
    statusText = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    statusText:SetPoint("BOTTOMLEFT", PADDING, 80)
    statusText:SetWidth(FRAME_WIDTH - PADDING * 2)
    statusText:SetJustifyH("LEFT")
    if type(statusText.SetWordWrap) == "function" then statusText:SetWordWrap(false) end
    statusText:SetText("")

    sourceText = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    sourceText:SetPoint("BOTTOMLEFT", PADDING, 62)
    sourceText:SetWidth(FRAME_WIDTH - PADDING * 2)
    sourceText:SetJustifyH("LEFT")
    if type(sourceText.SetWordWrap) == "function" then sourceText:SetWordWrap(false) end
    sourceText:SetText("")

    refreshButton = createFooterButton(frame, 120, ns.L("BTN_REFRESH"), function()
        ns.RefreshPrices()
    end)
    refreshButton:SetPoint("BOTTOMLEFT", PADDING, 8)
    setButtonTooltip(refreshButton, "BTN_REFRESH_TIP")

    calcButton = createFooterButton(frame, 140, ns.L("BTN_CALC"), function()
        if ns.Calc and ns.Calc.Show then ns.Calc.Show() end
    end)
    calcButton:SetPoint("LEFT", refreshButton, "RIGHT", 6, 0)
    setButtonTooltip(calcButton, "BTN_CALC_TIP")

    addonsButton = createFooterButton(frame, 110, ns.L("BTN_ADDONS"), function()
        UI.ShowAddonsWindow()
    end)
    addonsButton:SetPoint("LEFT", calcButton, "RIGHT", 6, 0)
    setButtonTooltip(addonsButton, "BTN_ADDONS_TIP")

    filterButton = createFooterButton(frame, 230, ns.L("BTN_FILTER"), function()
        if not filterMenu then createFilterMenu() end
        if filterMenu:IsShown() then
            filterMenu:Hide()
        else
            refreshFilterMenu()
            filterMenu:Show()
        end
    end)
    filterButton:SetPoint("BOTTOMLEFT", PADDING, 34)
    setButtonTooltip(filterButton, "BTN_FILTER_TIP")

    sortResetButton = createFooterButton(frame, 150, ns.L("BTN_SORT_RESET"), function()
        ns.ResetSort(currentTab)
        resetAllFilters()
    end)
    sortResetButton:SetPoint("LEFT", filterButton, "RIGHT", 6, 0)
    setButtonTooltip(sortResetButton, "BTN_SORT_RESET_TIP")

    -- Resize grip ----------------------------------------------------------
    -- Its own frame, so dragging the corner resizes the window instead of
    -- moving it: the frame itself is a move handle.
    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(RESIZE_GRIP_SIZE, RESIZE_GRIP_SIZE)
    grip:SetPoint("BOTTOMRIGHT", -4, 4)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetScript("OnMouseDown", function(self)
        self.dragging = true
        self.startCursorX, self.startCursorY = GetCursorPosition()
        self.startWidth, self.startHeight = frame:GetWidth(), frame:GetHeight()
        -- Freeze the top-left corner, otherwise a CENTER-anchored frame grows in
        -- both directions while the player drags one corner. GetLeft/GetTop are
        -- in the frame's own scale, so convert them to UIParent units first.
        local left, top = frame:GetLeft(), frame:GetTop()
        local frameScale = frame:GetEffectiveScale() or 1
        local uiScale = UIParent:GetEffectiveScale() or 1
        if left and top then
            frame:ClearAllPoints()
            frame:SetPoint(
                "TOPLEFT", UIParent, "BOTTOMLEFT",
                left * frameScale / uiScale, top * frameScale / uiScale
            )
        end
    end)
    grip:SetScript("OnUpdate", function(self)
        if not self.dragging then return end
        if not IsMouseButtonDown("LeftButton") then
            self.dragging = false
            if ns.db and ns.db.appearance then
                ns.db.appearance.size = {
                    w = math.floor(frame:GetWidth()),
                    h = math.floor(frame:GetHeight()),
                }
            end
            return
        end
        local scale = frame:GetEffectiveScale() or 1
        local x, y = GetCursorPosition()
        local width = self.startWidth + (x - self.startCursorX) / scale
        local height = self.startHeight - (y - self.startCursorY) / scale
        width = math.max(MIN_FRAME_WIDTH, math.min(MAX_FRAME_WIDTH, width))
        height = math.max(MIN_FRAME_HEIGHT, math.min(MAX_FRAME_HEIGHT, height))
        frame:SetSize(width, height)
        applyFrameLayout()
        relayoutTable()
    end)
    grip:SetScript("OnEnter", function(self)
        if type(GameTooltip) ~= "table" then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
        GameTooltip:SetText(ns.L("RESIZE_TIP"), 1, 1, 1, true)
        GameTooltip:Show()
    end)
    grip:SetScript("OnLeave", function() ns.HideGameTooltip() end)

    -- Scroll behaviour -----------------------------------------------------
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local maxScroll = math.max(0, (content:GetHeight() or 0) - (self:GetHeight() or 0))
        local newScroll = (self:GetVerticalScroll() or 0) - delta * rowHeightFor(currentTab) * 3
        if newScroll < 0 then newScroll = 0 end
        if newScroll > maxScroll then newScroll = maxScroll end
        self:SetVerticalScroll(newScroll)
    end)

    applyFrameLayout()
    tinsert(UISpecialFrames, "WritCrateProfitFrame")
    frame:HookScript("OnShow", function()
        UI.EnsureAutoRefresh()
        ns.EnsurePrices()
        if ns.Quests then ns.Quests.Ensure() end
        UI.Render()
    end)
    frame:HookScript("OnHide", function()
        UI.StopAutoRefresh()
        hideFilterMenu()
        ns.HideGameTooltip()
    end)
    return frame
end

function UI.IsCreated()
    return frame ~= nil
end

function UI.IsShown()
    return frame ~= nil and frame:IsShown()
end

function UI.StartAutoRefresh()
    UI.StopAutoRefresh()
    if not (ns.db and ns.db.autoRefresh) then return end
    if type(C_Timer) ~= "table" or type(C_Timer.NewTicker) ~= "function" then return end
    ticker = C_Timer.NewTicker(30, function()
        if frame and frame:IsShown() then ns.RefreshPrices() end
    end)
end

function UI.StopAutoRefresh()
    if ticker and type(ticker.Cancel) == "function" then ticker:Cancel() end
    ticker = nil
end

function UI.EnsureAutoRefresh()
    if ns.db and ns.db.autoRefresh then UI.StartAutoRefresh() else UI.StopAutoRefresh() end
end

function UI.Show()
    UI.Create()
    frame:Show()
end

function UI.Hide()
    if frame then frame:Hide() end
end

function UI.Toggle()
    if frame and frame:IsShown() then
        UI.Hide()
    else
        UI.Show()
    end
end
