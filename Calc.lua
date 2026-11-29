-- The turn-in planner. Three questions, one window:
--   route - every writ that can still be handed in today, grouped by zone;
--   cost  - the cheapest set of writs that reaches a reputation goal;
--   count - the smallest set of writs that reaches the same goal.
--
-- All three work from the same rows the table shows, so a price the addon could
-- not read simply makes that writ ineligible instead of pretending it is free.

local _, ns = ...

local Calc = {}
ns.Calc = Calc

-- Reputation granularity of the planner. Every writ pays a multiple of 25
-- (75 / 125 / 200), so the dynamic program works in these units and stays small.
local UNIT = 25
local MAX_TARGET = 50000
local MAX_SOURCE = 200000

local MODES = { "route", "cost", "count" }

-- Data access ----------------------------------------------------------------

local function allRows()
    return ns.state and ns.state.allWritRows or {}
end

-- A writ whose daily quest is already handed in cannot be planned again today.
local function available(row)
    if ns.Quests and ns.Quests.GetState then
        return ns.Quests.GetState(row.writ) ~= "done"
    end
    return true
end

local function costOf(row)
    local sum = ns.SafeNumber(row.sum, nil)
    if sum and sum > 0 then return sum end
    return nil
end

local function repOf(row)
    local rep = ns.SafeNumber(row.rep, nil)
    if rep and rep > 0 then return rep end
    return nil
end

-- Sorting helpers -------------------------------------------------------------

local function nameOf(row)
    return ns.UTF8Lower(ns.ItemName(row.writ) or "")
end

local function zoneOf(row)
    local turnin = ns.GetTurnin(row.writ)
    if turnin and turnin.zone then return turnin.zone end
    return ns.L("TURNIN_NO_DATA")
end

local function npcOf(row)
    local turnin = ns.GetTurnin(row.writ)
    if turnin and turnin.npc then return turnin.npc end
    return ""
end

-- Route ----------------------------------------------------------------------
-- Cross-zone travel cannot be measured from zone-local coordinates, so zones
-- are ordered by how many writs they hold and NPCs inside a zone are ordered by
-- proximity to the previous stop: that is the shortest route the data supports.

local function routeGroups()
    local groups, byZone = {}, {}
    local rows = allRows()
    for index = 1, #rows do
        local row = rows[index]
        if available(row) then
            local zone = zoneOf(row)
            local group = byZone[zone]
            if not group then
                group = { zone = zone, rows = {} }
                byZone[zone] = group
                groups[#groups + 1] = group
            end
            group.rows[#group.rows + 1] = row
        end
    end
    table.sort(groups, function(left, right)
        if #left.rows ~= #right.rows then return #left.rows > #right.rows end
        return ns.UTF8Lower(left.zone) < ns.UTF8Lower(right.zone)
    end)
    return groups
end

-- Coordinates like "38.3, 61.2" or "38, 61"; nil when the dataset has none.
local function parseCoords(text)
    if type(text) ~= "string" then return nil end
    local x, y = text:match("(%d+%.?%d*)%s*[,;]%s*(%d+%.?%d*)")
    if not x or not y then return nil end
    return tonumber(x), tonumber(y)
end

-- Greedy nearest-neighbour inside one zone. Writs without coordinates keep
-- their name order and are appended after the located ones.
local function orderZone(rows)
    local located, unknown = {}, {}
    for index = 1, #rows do
        local row = rows[index]
        local x, y = parseCoords((ns.GetTurnin(row.writ) or {}).coords)
        if x and y then
            located[#located + 1] = { row = row, x = x, y = y }
        else
            unknown[#unknown + 1] = row
        end
    end
    local ordered = {}
    if #located == 0 then
        table.sort(unknown, function(left, right) return nameOf(left) < nameOf(right) end)
        return unknown
    end
    table.sort(located, function(left, right) return nameOf(left.row) < nameOf(right.row) end)
    local currentX, currentY = located[1].x, located[1].y
    local used = {}
    for _ = 1, #located do
        local bestIndex, bestDistance
        for index = 1, #located do
            if not used[index] then
                local dx, dy = located[index].x - currentX, located[index].y - currentY
                local distance = dx * dx + dy * dy
                if not bestDistance or distance < bestDistance then
                    bestIndex, bestDistance = index, distance
                end
            end
        end
        local stop = located[bestIndex]
        used[bestIndex] = true
        currentX, currentY = stop.x, stop.y
        ordered[#ordered + 1] = stop.row
    end
    table.sort(unknown, function(left, right) return nameOf(left) < nameOf(right) end)
    for index = 1, #unknown do ordered[#ordered + 1] = unknown[index] end
    return ordered
end

function Calc.Route()
    local groups = routeGroups()
    local entries, count = {}, 0
    for index = 1, #groups do
        local group = groups[index]
        entries[#entries + 1] = { header = group.zone, zoneCount = #group.rows }
        local ordered = orderZone(group.rows)
        for rowIndex = 1, #ordered do
            entries[#entries + 1] = { row = ordered[rowIndex], zone = group.zone }
            count = count + 1
        end
    end
    return {
        mode = "route",
        entries = entries,
        count = count,
        zones = #groups,
        rep = 0,
        cost = 0,
    }
end

-- Cheapest / smallest set -----------------------------------------------------
-- Exact 0/1 knapsack over reputation units. Reputation only grows, so the
-- answer is the best state at or above the goal; the cap allows one overshoot
-- item, which is all a set that is not exact could ever need.
--
-- Every writ is its own daily quest, so one set may hold a writ only once: the
-- same order can be handed in again on the next day, not today. The DP keeps a
-- per-writ bitset of the states that writ created. Reconstructing through a
-- "parent of state" chain instead is unsafe: a state can be improved after it
-- was already used as a parent, and the same writ would then appear twice in
-- the set.

local function isBetter(mode, cost, count, otherCost, otherCount)
    if otherCost == nil then return true end
    if mode == "count" then
        if count ~= otherCount then return count < otherCount end
        return cost < otherCost
    end
    if cost ~= otherCost then return cost < otherCost end
    return count < otherCount
end

-- Lua 5.1 has no bit library. A word holds 32 states; the bit value never
-- exceeds 2^31, so it stays exact in a double.
local WORD = 32

local function markTaken(bits, units)
    local word = math.floor(units / WORD) + 1
    bits[word] = (bits[word] or 0) + 2 ^ (units - (word - 1) * WORD)
end

local function wasTaken(bits, units)
    local word = math.floor(units / WORD) + 1
    local block = bits[word]
    if not block then return false end
    local value = 2 ^ (units - (word - 1) * WORD)
    return math.floor(block / value) % 2 == 1
end

local function planFor(mode, target)
    target = math.max(UNIT, math.min(MAX_TARGET, target or 0))
    local goal = math.ceil(target / UNIT)

    local items = {}
    local total = 0
    local rows = allRows()
    for index = 1, #rows do
        local row = rows[index]
        if available(row) then
            local rep, cost = repOf(row), costOf(row)
            if rep and cost then
                local units = math.floor(rep / UNIT + 0.5)
                items[#items + 1] = { row = row, units = units, cost = cost }
                total = total + units
            end
        end
    end

    -- Overshooting by more than the largest writ (8 units) cannot help, and no
    -- state above every usable writ combined exists.
    local cap = math.min(goal + 8, total)

    local cost = { [0] = 0 }
    local count = { [0] = 0 }
    local taken = {}

    for index = 1, #items do
        local item = items[index]
        local bits = {}
        taken[index] = bits
        for units = cap, 0, -1 do
            local currentCost = cost[units]
            if currentCost ~= nil then
                local next_ = units + item.units
                if next_ <= cap then
                    local nextCost = currentCost + item.cost
                    local nextCount = count[units] + 1
                    if isBetter(mode, nextCost, nextCount, cost[next_], count[next_]) then
                        cost[next_] = nextCost
                        count[next_] = nextCount
                        markTaken(bits, next_)
                    end
                end
            end
        end
    end

    local best
    for units = goal, cap do
        if cost[units] ~= nil then
            if not best then
                best = units
            elseif isBetter(mode, cost[units], count[units], cost[best], count[best]) then
                best = units
            end
        end
    end

    local result = {
        mode = mode,
        entries = {},
        count = 0,
        zones = 0,
        rep = 0,
        cost = 0,
        target = target,
        complete = false,
    }
    if best then
        local selected = {}
        local units = best
        -- Undo one take per writ, walking the writs backwards: a state is marked
        -- only on the writ that created it, so no writ can enter the set twice.
        for index = #items, 1, -1 do
            if wasTaken(taken[index], units) then
                selected[#selected + 1] = items[index].row
                units = units - items[index].units
                if units <= 0 then break end
            end
        end
        table.sort(selected, function(left, right)
            local leftRep, rightRep = repOf(left) or 0, repOf(right) or 0
            if leftRep ~= rightRep then return leftRep > rightRep end
            return nameOf(left) < nameOf(right)
        end)
        for index = 1, #selected do
            local row = selected[index]
            result.entries[#result.entries + 1] = { row = row, zone = zoneOf(row) }
            result.count = result.count + 1
            result.rep = result.rep + (repOf(row) or 0)
            result.cost = result.cost + (costOf(row) or 0)
        end
        result.complete = result.rep >= target
    end
    return result
end

-- Public entry point: mode "route" ignores the target.
function Calc.Plan(mode, target)
    if mode == "route" then return Calc.Route() end
    local number = ns.SafeNumber(target, nil)
    if not number or number <= 0 then
        return { mode = mode, entries = {}, count = 0, zones = 0, rep = 0, cost = 0, invalid = true }
    end
    if number > MAX_SOURCE then number = MAX_SOURCE end
    return planFor(mode, number)
end

function Calc.Modes()
    return MODES
end

-- Window ---------------------------------------------------------------------

local frame, scroll, content, rowPool, summaryText, noteText, targetBox, runButton, modeButtons
local emptyText, headerCells
local mode = "route"
local lastResult

local COLOR_TEXT = { 0.95, 0.92, 0.82 }
local COLOR_DIM = { 0.55, 0.55, 0.55 }
local COLOR_HEADER = { 0.95, 0.82, 0.35 }
local COLOR_GREEN = { 0.35, 0.95, 0.35 }
local COLOR_ZONE = { 0.55, 0.85, 1 }
local COLOR_STRIPE = { 0.30, 0.26, 0.16, 0.45 }

local CALC_COLUMNS = {
    { width = 0.50, justify = "LEFT" },
    { width = 0.12, justify = "RIGHT" },
    { width = 0.16, justify = "RIGHT" },
    { width = 0.22, justify = "LEFT" },
}
local ROW_HEIGHT = 18
local HEADER_HEIGHT = 18

local function setColor(fontString, color)
    if fontString and type(fontString.SetTextColor) == "function" then
        fontString:SetTextColor(color[1], color[2], color[3])
    end
end

local function frameWidth()
    return frame and frame:GetWidth() or 580
end

local function contentWidth()
    return math.max(200, frameWidth() - 30)
end

local function createRow(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(ROW_HEIGHT)
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints(row)
    row.bg:SetColorTexture(1, 1, 1, 0)
    row.cells = {}
    for index = 1, #CALC_COLUMNS do
        local cell = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        cell:SetJustifyV("MIDDLE")
        cell:SetWordWrap(false)
        row.cells[index] = cell
    end
    return row
end

local function layoutRow(row)
    local width = contentWidth()
    local x = 0
    for index = 1, #CALC_COLUMNS do
        local column = CALC_COLUMNS[index]
        local cellWidth = math.floor(width * column.width)
        local cell = row.cells[index]
        cell:ClearAllPoints()
        cell:SetWidth(math.max(20, cellWidth - 10))
        cell:SetJustifyH(column.justify)
        if column.justify == "RIGHT" then
            cell:SetPoint("RIGHT", row, "LEFT", x + cellWidth - 5, 0)
        else
            cell:SetPoint("LEFT", row, "LEFT", x + 5, 0)
        end
        x = x + cellWidth
    end
end

local function acquireRow(index)
    local row = rowPool[index]
    if not row then
        row = createRow(content)
        rowPool[index] = row
    end
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(index - 1) * ROW_HEIGHT)
    row:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, -(index - 1) * ROW_HEIGHT)
    row:SetHeight(ROW_HEIGHT)
    row:Show()
    layoutRow(row)
    return row
end

local function updateHeader()
    if not headerCells then return end
    local labels = { ns.L("CALC_COL_WRIT"), ns.L("CALC_COL_REP"), ns.L("CALC_COL_PRICE"), ns.L("CALC_COL_ZONE") }
    local width = contentWidth()
    local x = 0
    for index = 1, #CALC_COLUMNS do
        local label = headerCells[index]
        local column = CALC_COLUMNS[index]
        local cellWidth = math.floor(width * column.width)
        label:ClearAllPoints()
        label:SetWidth(math.max(20, cellWidth - 10))
        label:SetJustifyH(column.justify)
        if column.justify == "RIGHT" then
            label:SetPoint("RIGHT", frame, "TOPLEFT", 15 + x + cellWidth - 5, -112)
        else
            label:SetPoint("LEFT", frame, "TOPLEFT", 15 + x + 5, -112)
        end
        label:SetText(labels[index])
        setColor(label, COLOR_HEADER)
        x = x + cellWidth
    end
end

local function targetNumber()
    if not targetBox then return nil end
    return ns.SafeNumber(targetBox:GetText(), nil)
end

local function render()
    if not frame then return end
    local result = lastResult or Calc.Plan(mode, targetNumber())
    local entries = result.entries or {}
    local rowIndex = 0
    for index = 1, #entries do
        local entry = entries[index]
        rowIndex = rowIndex + 1
        local row = acquireRow(rowIndex)
        row.bg:SetColorTexture(1, 1, 1, 0)
        local cells = row.cells
        if entry.header then
            cells[1]:SetText(string.format(ns.L("CALC_ZONE_LINE"), entry.header, entry.zoneCount or 0))
            setColor(cells[1], COLOR_ZONE)
            for other = 2, #CALC_COLUMNS do cells[other]:SetText("") end
            cells[1]:SetScript("OnEnter", nil)
            cells[1]:SetScript("OnLeave", nil)
        else
            local writRow = entry.row
            cells[1]:SetText(ns.ItemName(writRow.writ))
            cells[2]:SetText(writRow.rep and ("+" .. tostring(writRow.rep)) or "—")
            cells[3]:SetText(ns.MoneyString(costOf(writRow)))
            cells[4]:SetText(entry.zone or zoneOf(writRow))
            setColor(cells[1], COLOR_TEXT)
            setColor(cells[2], COLOR_GREEN)
            setColor(cells[3], costOf(writRow) and COLOR_TEXT or COLOR_DIM)
            setColor(cells[4], COLOR_DIM)
            if rowIndex % 2 == 0 then
                row.bg:SetColorTexture(COLOR_STRIPE[1], COLOR_STRIPE[2], COLOR_STRIPE[3], COLOR_STRIPE[4])
            end
            cells[1]:SetScript("OnEnter", function(self)
                ns.ShowItemTooltip(self, writRow.writ)
            end)
            cells[1]:SetScript("OnLeave", function() ns.HideGameTooltip() end)
        end
    end
    for index = rowIndex + 1, #rowPool do rowPool[index]:Hide() end
    content:SetHeight(math.max(1, rowIndex * ROW_HEIGHT))
    if scroll then scroll:SetVerticalScroll(0) end

    if rowIndex == 0 then
        local key
        if result.invalid then
            key = "CALC_NEED_TARGET"
        elseif result.mode ~= "route" and result.target and not result.complete then
            -- Writs are dailies, so a set cannot repeat one writ to close a goal
            -- that the writs available today cannot reach at all.
            key = "CALC_NO_SET"
        else
            key = "CALC_EMPTY"
        end
        emptyText:SetText(ns.L(key))
        emptyText:Show()
    else
        emptyText:Hide()
    end

    local summary
    if result.mode == "route" then
        summary = string.format(ns.L("CALC_SUMMARY_ROUTE"), result.count or 0, result.zones or 0)
        noteText:SetText(ns.L("CALC_NOTE_ROUTE"))
    else
        summary = string.format(
            ns.L("CALC_SUMMARY"), result.rep or 0, result.count or 0, ns.MoneyString(result.cost)
        )
        if result.target and (result.rep or 0) < result.target then
            summary = summary .. "  " .. ns.L("CALC_SHORT")
        end
        noteText:SetText(result.mode == "count" and ns.L("CALC_NOTE_COUNT") or ns.L("CALC_NOTE_COST"))
    end
    summaryText:SetText(summary)
    setColor(summaryText, COLOR_TEXT)

    for index = 1, #modeButtons do
        local button = modeButtons[index]
        local active = MODES[index] == mode
        setColor(button:GetFontString(), active and COLOR_HEADER or COLOR_TEXT)
    end
    if runButton then
        if mode == "route" then runButton:Hide() else runButton:Show() end
    end
    if targetBox then
        if mode == "route" then targetBox:Hide() else targetBox:Show() end
    end
    if frame.modeTip then
        frame.modeTip:SetText(ns.L("CALC_MODE_" .. string.upper(mode) .. "_TIP"))
    end
end

local function setMode(nextMode)
    for index = 1, #MODES do
        if MODES[index] == nextMode then mode = nextMode end
    end
    lastResult = nil
    render()
end

local function run()
    lastResult = Calc.Plan(mode, targetNumber())
    render()
end

local function createFooterButton(parent, width, text, onClick)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width, 22)
    button:SetText(text)
    button:SetScript("OnClick", onClick)
    return button
end

local function create()
    if frame then return frame end
    local ok, created = pcall(CreateFrame, "Frame", "WritCrateProfitCalcFrame", UIParent, "BackdropTemplate")
    if ok and created then
        frame = created
    else
        frame = CreateFrame("Frame", "WritCrateProfitCalcFrame", UIParent)
    end
    frame:SetSize(580, 460)
    frame:SetFrameStrata("DIALOG")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    if type(frame.SetBackdrop) == "function" then
        frame:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = true,
            tileSize = 32,
            edgeSize = 24,
            insets = { left = 6, right = 6, top = 6, bottom = 6 },
        })
        frame:SetBackdropColor(0, 0, 0, 0.94)
    end
    frame:SetPoint("CENTER")
    frame:Hide()

    local title = frame:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 14, -12)
    title:SetText(ns.L("CALC_TITLE"))
    frame.title = title

    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -6, -6)
    close:SetScript("OnClick", function() frame:Hide() end)

    modeButtons = {}
    local previous
    for index = 1, #MODES do
        local key = MODES[index]
        local button = createFooterButton(frame, 128, ns.L("CALC_MODE_" .. string.upper(key)), function()
            setMode(key)
        end)
        if previous then
            button:SetPoint("LEFT", previous, "RIGHT", 6, 0)
        else
            button:SetPoint("TOPLEFT", 14, -36)
        end
        previous = button
        modeButtons[index] = button
    end

    targetBox = CreateFrame("EditBox", "WritCrateProfitCalcTarget", frame, "InputBoxTemplate")
    targetBox:SetSize(90, 22)
    targetBox:SetPoint("TOPLEFT", 14, -70)
    -- These EditBox methods exist on the Forever client, but the addon keeps
    -- working when a build is missing one of them.
    if type(targetBox.SetAutoFocus) == "function" then targetBox:SetAutoFocus(false) end
    if type(targetBox.SetNumeric) == "function" then targetBox:SetNumeric(false) end
    if type(targetBox.SetMaxLetters) == "function" then targetBox:SetMaxLetters(7) end
    targetBox:SetText("1000")
    targetBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    targetBox:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        run()
    end)
    frame.targetBox = targetBox

    local targetLabel = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    targetLabel:SetPoint("LEFT", targetBox, "RIGHT", 8, 0)
    targetLabel:SetText(ns.L("CALC_TARGET_LABEL"))

    runButton = createFooterButton(frame, 110, ns.L("CALC_RUN"), run)
    runButton:SetPoint("LEFT", targetLabel, "RIGHT", 10, 0)

    local modeTip = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    modeTip:SetPoint("TOPLEFT", 16, -96)
    modeTip:SetWidth(frameWidth() - 32)
    modeTip:SetJustifyH("LEFT")
    if type(modeTip.SetWordWrap) == "function" then modeTip:SetWordWrap(true) end
    frame.modeTip = modeTip

    headerCells = {}
    for index = 1, #CALC_COLUMNS do
        local label = frame:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
        headerCells[index] = label
    end
    updateHeader()

    local scrollOk, scrollFrame = pcall(CreateFrame, "ScrollFrame", "WritCrateProfitCalcScroll", frame, "UIPanelScrollFrameTemplate")
    if scrollOk and scrollFrame then
        scroll = scrollFrame
    else
        scroll = CreateFrame("ScrollFrame", "WritCrateProfitCalcScroll", frame)
    end
    scroll:SetPoint("TOPLEFT", 14, -126)
    scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -30, 74)
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(contentWidth(), 1)
    scroll:SetScrollChild(content)
    rowPool = {}

    emptyText = scroll:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    emptyText:SetPoint("TOP", scroll, "TOP", 0, -14)
    emptyText:SetText(ns.L("CALC_EMPTY"))
    emptyText:Hide()

    summaryText = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    summaryText:SetPoint("BOTTOMLEFT", 16, 52)
    summaryText:SetWidth(frameWidth() - 32)
    summaryText:SetJustifyH("LEFT")

    noteText = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    noteText:SetPoint("BOTTOMLEFT", 16, 32)
    noteText:SetWidth(frameWidth() - 32)
    noteText:SetJustifyH("LEFT")
    if type(noteText.SetWordWrap) == "function" then noteText:SetWordWrap(true) end
    setColor(noteText, COLOR_DIM)

    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local maxScroll = math.max(0, (content:GetHeight() or 0) - (self:GetHeight() or 0))
        local newScroll = (self:GetVerticalScroll() or 0) - delta * ROW_HEIGHT * 3
        if newScroll < 0 then newScroll = 0 end
        if newScroll > maxScroll then newScroll = maxScroll end
        self:SetVerticalScroll(newScroll)
    end)

    frame:HookScript("OnShow", function()
        lastResult = nil
        render()
    end)
    tinsert(UISpecialFrames, "WritCrateProfitCalcFrame")

    return frame
end

function Calc.Show()
    create()
    frame:Show()
    -- Raise() is not present on every client build this addon targets.
    if type(frame.Raise) == "function" then frame:Raise() end
    render()
end

function Calc.Hide()
    if frame then frame:Hide() end
end

-- Prices and daily quest states move while the window is open; the table calls
-- this so the plan is never shown against stale costs.
function Calc.Invalidate()
    lastResult = nil
    if frame and frame:IsShown() then render() end
end

-- Keeps the open window in the active language (called by the settings panel).
function Calc.RefreshLocalizedText()
    if not frame then return end
    frame.title:SetText(ns.L("CALC_TITLE"))
    for index = 1, #modeButtons do
        modeButtons[index]:SetText(ns.L("CALC_MODE_" .. string.upper(MODES[index])))
    end
    if runButton then runButton:SetText(ns.L("CALC_RUN")) end
    if frame.modeTip then frame.modeTip:SetText(ns.L("CALC_MODE_" .. string.upper(mode) .. "_TIP")) end
    updateHeader()
    lastResult = nil
    render()
end
