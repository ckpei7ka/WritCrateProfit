-- Headless smoke test for the addon sources.
--
-- The game client is not available while developing, so this script loads every
-- shipped file into a small mock of the WoW API, fires the login events, opens
-- the window and checks the parts that a syntax check cannot see: the obligations
-- column, the appearance settings, the LibDataBroker launcher, the settings panel
-- and the localization parity.
--
-- Run from the addon folder:  lua tools/smoke.lua
-- Exits non-zero when a check fails, so CI can use it like a test.

local FAILURES = 0
-- Kept aside before the addon print mock replaces the global.
local log = print

local function check(ok, label, detail)
    if ok then
        log("ok   " .. label)
    else
        FAILURES = FAILURES + 1
        local suffix = detail ~= nil and (": " .. tostring(detail)) or ""
        log("FAIL " .. label .. suffix)
    end
end

-- WoW globals the sources rely on ------------------------------------------

tinsert = table.insert
strtrim = function(text)
    return (string.gsub(text or "", "^%s*(.-)%s*$", "%1"))
end
wipe = function(t)
    for key in pairs(t) do t[key] = nil end
    return t
end

local created = {}

local function newRegion(kind)
    local region = { kind = kind, shown = true, width = 0, height = 0, children = {}, events = {}, hooks = {} }
    function region:Show()
        self.shown = true
        self:fire("OnShow")
    end
    function region:Hide()
        self.shown = false
        self:fire("OnHide")
    end
    function region:IsShown()
        return self.shown
    end
    function region:fire(name)
        if type(self[name]) == "function" then self[name](self) end
        local hooks = self.hooks[name]
        if hooks then
            for index = 1, #hooks do hooks[index](self) end
        end
    end
    function region:HookScript(name, fn)
        self.hooks[name] = self.hooks[name] or {}
        table.insert(self.hooks[name], fn)
    end
    function region:SetScript(name, fn)
        self[name] = fn
    end
    function region:GetScript(name)
        return self[name]
    end
    function region:RegisterEvent(event)
        self.events[event] = true
    end
    function region:UnregisterEvent(event)
        self.events[event] = nil
    end
    function region:SetPoint(point, relative, relativePoint, x, y)
        self.point = { point = point, relativePoint = relativePoint or point, x = x or 0, y = y or 0 }
    end
    function region:ClearAllPoints()
        self.point = nil
    end
    function region:GetPoint()
        local point = self.point or { point = "CENTER", relativePoint = "CENTER", x = 0, y = 0 }
        return point.point, nil, point.relativePoint, point.x, point.y
    end
    function region:SetAllPoints()
        return
    end
    function region:SetSize(width, height)
        self.width, self.height = width, height
    end
    function region:SetWidth(width)
        self.width = width
    end
    function region:SetHeight(height)
        self.height = height
    end
    function region:GetWidth()
        return self.width or 0
    end
    function region:GetHeight()
        return self.height or 0
    end
    function region:SetScale(scale)
        self.scale = scale
    end
    function region:GetScale()
        return self.scale or 1
    end
    function region:GetEffectiveScale()
        return self.scale or 1
    end
    function region:GetLeft()
        return 100
    end
    function region:GetTop()
        return 300
    end
    function region:GetRight()
        return 900
    end
    function region:GetBottom()
        return 40
    end
    function region:SetFrameLevel(level)
        self.level = level
    end
    function region:GetFrameLevel()
        if self.level then return self.level end
        if self.parent then return self.parent:GetFrameLevel() + 1 end
        return 1
    end
    function region:SetFrameStrata() end
    function region:SetToplevel() end
    function region:SetClampedToScreen() end
    function region:SetMovable() end
    function region:EnableMouse() end
    function region:EnableMouseWheel() end
    function region:RegisterForDrag() end
    function region:StartMoving() end
    function region:StopMovingOrSizing() end
    function region:Raise() end
    function region:LockHighlight()
        self.highlighted = true
    end
    function region:UnlockHighlight()
        self.highlighted = false
    end
    function region:SetBackdrop(backdrop)
        self.backdrop = backdrop
    end
    function region:SetBackdropColor() end
    function region:SetText(text)
        self.text = text
    end
    function region:GetFontString()
        self.Text = self.Text or newRegion("fontstring")
        return self.Text
    end
    function region:GetText()
        return self.text
    end
    function region:SetAutoFocus() end
    function region:SetTextInsets() end
    function region:SetMaxLetters() end
    function region:SetFocus()
        self.hasFocus = true
    end
    function region:ClearFocus()
        self.hasFocus = false
    end
    function region:HasFocus()
        return self.hasFocus and true or false
    end
    function region:SetTextColor(r, g, b, a)
        self.color = { r, g, b, a }
    end
    function region:SetColorTexture(r, g, b, a)
        self.color = { r, g, b, a }
    end
    function region:SetJustifyH() end
    function region:SetJustifyV() end
    function region:SetWordWrap() end
    function region:SetFont() end
    function region:SetAlpha() end
    function region:SetNormalTexture() end
    function region:SetPushedTexture() end
    function region:SetHighlightTexture() end
    function region:SetScrollChild(child)
        self.scrollChild = child
    end
    function region:SetVerticalScroll(value)
        self.scroll = value
    end
    function region:GetVerticalScroll()
        return self.scroll or 0
    end
    function region:GetChecked()
        return self.checked
    end
    function region:SetChecked(value)
        self.checked = value and true or false
    end
    function region:SetHyperlink(link)
        self.link = link
    end
    function region:SetItemByID(id)
        self.itemID = id
    end
    function region:CreateTexture(name, layer)
        local texture = newRegion("texture")
        texture.layer = layer
        texture.parent = self
        table.insert(self.children, texture)
        return texture
    end
    function region:CreateFontString(name, layer, template)
        local text = newRegion("fontstring")
        text.layer = layer
        text.template = template
        text.parent = self
        table.insert(self.children, text)
        return text
    end
    if kind == "CheckButton" then
        region.Text = newRegion("fontstring")
    end
    return region
end

local function createFrame(kind, name, parent, template)
    local frame = newRegion(kind)
    frame.name = name
    frame.parent = parent
    frame.template = template
    table.insert(created, frame)
    if parent then
        parent.children = parent.children or {}
        table.insert(parent.children, frame)
    end
    return frame
end

CreateFrame = createFrame
local secureHooks = {}
hooksecurefunc = function(name, fn) secureHooks[name] = fn end
-- FrameXML calls this for every Shift-click on an item; the addon wraps it.
modifiedClicks = 0
HandleModifiedItemClick = function(link)
    modifiedClicks = modifiedClicks + 1
    return false
end
UIParent = createFrame("Frame", "UIParent")
UIParent.level = 0
UISpecialFrames = {}
SlashCmdList = {}
GetLocale = function() return "ruRU" end
GetBuildInfo = function() return "1.60.1", "16001", "Nov 29 2026", 16001 end
GetRealmName = function() return "Forever" end
UnitName = function() return "Tester" end
GetCursorPosition = function() return 0, 0 end
issecretvalue = nil

GetItemInfo = function(value)
    local id = value
    if type(value) == "string" then
        id = tonumber(value:match("item:(%d+)"))
    end
    if not id then return nil end
    local name = "Item " .. id
    return name, "|cff0070dd|Hitem:" .. id .. "::::::::1::::::::|h[" .. name .. "]|h|r", 3, 10
end

C_Item = nil
C_Timer = {
    After = function() end,
    NewTicker = function() return { Cancel = function() end } end,
}

local tooltipLines = {}
GameTooltip = {
    lines = tooltipLines,
    SetOwner = function(self, owner) self.owner = owner end,
    SetText = function(self, text) self.header = text end,
    AddLine = function(self, text) table.insert(tooltipLines, tostring(text)) end,
    AddDoubleLine = function(self, left, right) table.insert(tooltipLines, tostring(left) .. " " .. tostring(right)) end,
    Show = function(self) self.displayed = true end,
    Hide = function(self) self.displayed = false end,
    SetHyperlink = function(self, link) self.link = link end,
    SetItemByID = function(self, id) self.itemID = id end,
}

Settings = {
    RegisterCanvasLayoutCategory = function(panel, name) return { GetID = function() return 1 end, name = name } end,
    RegisterAddOnCategory = function() end,
    OpenToCategory = function() end,
}

local printed = {}
print = function(...)
    table.insert(printed, table.concat({ ... }, " "))
end

-- LibDataBroker / LibDBIcon mocks ------------------------------------------

local ldbMock = {
    objects = {},
    NewDataObject = function(self, name, object)
        self.objects[name] = object
        return object
    end,
}
local ldbIconMock = {
    registered = {},
    Register = function(self, name, object, db)
        self.registered[name] = { object = object, db = db }
    end,
    Show = function(self, name) self.lastShown = name end,
    Hide = function(self, name) self.lastHidden = name end,
}
LibStub = setmetatable({
    libs = {
        ["LibDataBroker-1.1"] = ldbMock,
        ["LibDBIcon-1.0"] = ldbIconMock,
    },
    NewLibrary = function(self, name) return self.libs[name] end,
}, {
    __call = function(self, name) return self.libs[name] end,
})

-- Load the addon -----------------------------------------------------------

local ns = {}
local FILES = {
    "Core.lua",
    "Util.lua",
    "Localization.lua",
    "Data.lua",
    "Quests.lua",
    "Price.lua",
    "Model.lua",
    "Calc.lua",
    "UI.lua",
    "Config.lua",
    "Broker.lua",
}
for _, file in ipairs(FILES) do
    local chunk = assert(loadfile(file), "cannot load " .. file)
    local ok, err = pcall(chunk, "WritCrateProfit", ns)
    check(ok, "loads " .. file, err)
end

check(ns.version == "0.1.0", "addon version is 0.1.0", ns.version)

-- Every key must exist in both languages: a missing key would show the raw id.
local missingRu, missingEn = 0, 0
for key in pairs(ns.Locales.en) do
    if ns.Locales.ru[key] == nil then missingRu = missingRu + 1 end
end
for key in pairs(ns.Locales.ru) do
    if ns.Locales.en[key] == nil then missingEn = missingEn + 1 end
end
check(missingRu == 0 and missingEn == 0, "localization keys match in en and ru", missingRu .. "/" .. missingEn)

-- Login events -------------------------------------------------------------

local handler = ns.frame and ns.frame.OnEvent
check(type(handler) == "function", "addon registers an event handler")
if type(handler) == "function" then
    handler(ns.frame, "ADDON_LOADED", "WritCrateProfit")
    check(type(ns.db) == "table", "saved variables initialised")
    check(ns.db.language == "ru", "client locale detected", ns.db.language)
    check(type(ns.db.appearance) == "table", "appearance defaults created")
    check(ns.db.appearance.stripes == true and ns.db.appearance.dividers == true, "stripes and dividers on by default")
    check(ns.db.minimapButton == false, "own minimap icon off by default")
    handler(ns.frame, "PLAYER_LOGIN")
    check(ns.optionsPanel ~= nil, "settings panel registered")
end

-- Data integrity -----------------------------------------------------------

local payouts = ns.Data and ns.Data.CRATE_PAYOUT or {}
local known, invalid = 0, 0
local crateIds = {}
for index = 1, #ns.Data.CRATES do
    crateIds[ns.Data.CRATES[index][1]] = true
end
for id in pairs(payouts) do
    known = known + 1
    if not crateIds[id] then invalid = invalid + 1 end
end
check(known == 22, "22 crates have a confirmed payout", known)
check(invalid == 0, "every payout belongs to a known crate", invalid)

local function findByName(name)
    for index = 1, #created do
        if created[index].name == name then return created[index] end
    end
    return nil
end

local function findByText(text)
    for index = 1, #created do
        local frame = created[index]
        if frame.text == text and type(frame.OnClick) == "function" then return frame end
    end
    return nil
end

local function rowsOf(content)
    local rows = {}
    for index = 1, #content.children do
        local child = content.children[index]
        if child.cells then table.insert(rows, child) end
    end
    return rows
end

-- Window and the crates tab ------------------------------------------------

ns.UI.Show()
local frame = findByName("WritCrateProfitFrame")
check(frame ~= nil and frame:IsShown(), "window opens")
local scroll = findByName("WritCrateProfitScroll")
check(scroll ~= nil and scroll.scrollChild ~= nil, "scroll frame owns the table content")
local content = scroll and scroll.scrollChild

local writRows = content and rowsOf(content) or {}
check(#writRows > 0, "writs tab rendered rows", #writRows)
local writHeader = nil
for index = 1, #created do
    local candidate = created[index]
    if candidate.cells and candidate.cells[1] and candidate.cells[1].text and candidate.cells[1].text:find(ns.L("COL_WRIT_NAME"), 1, true) then
        writHeader = candidate
    end
end
check(writHeader ~= nil, "writs header built")
if writHeader then
    check(writHeader.cells[2].text == ns.L("COL_TIER"), "rank header in the second column", writHeader.cells[2].text)
    check(writHeader.cells[6].text == ns.L("COL_QUEST"), "quest status header in the sixth column", writHeader.cells[6].text)
    check(writHeader.cells[7] ~= nil and writHeader.cells[7].text == ns.L("COL_TURNIN") and writHeader.cells[7]:IsShown(),
        "turn-in header moved to the seventh column", writHeader.cells[7] and writHeader.cells[7].text)
    check(not writHeader.cells[8]:IsShown(), "no eighth writ column")
end

local cratesTab = findByText(ns.L("TAB_CRATES"))
check(cratesTab ~= nil, "crates tab button found")
if cratesTab then cratesTab.OnClick(cratesTab) end

local crateHeader = nil
for index = 1, #created do
    local candidate = created[index]
    if candidate.cells and candidate.cells[1] and candidate.cells[1].text and candidate.cells[1].text:find(ns.L("COL_CRATE_NAME"), 1, true) then
        crateHeader = candidate
    end
end
check(crateHeader ~= nil, "crates header built")
if crateHeader then
    check(crateHeader.cells[6].text == ns.L("COL_CRATE_OBLIGATIONS"), "obligations header present", crateHeader.cells[6].text)
end

local crateRows = content and rowsOf(content) or {}
check(#crateRows > 0, "crates tab rendered rows", #crateRows)

local function firstRowFor(itemID, rows)
    local name = ns.ItemName(itemID)
    for index = 1, #rows do
        if rows[index].cells[1].text == name then return rows[index] end
    end
    return nil
end

local knownRow = firstRowFor(248682, crateRows)
check(knownRow ~= nil, "crate 248682 has a row")
if knownRow then
    check(knownRow.cells[6].text == "5", "known payout shown on the group row", knownRow.cells[6].text)
    check(type(knownRow.cellTooltips[6]) == "function", "payout cell has a tooltip")
    if type(knownRow.cellTooltips[6]) == "function" then
        wipe(tooltipLines)
        knownRow.cellTooltips[6](knownRow.cells[6])
        if GameTooltip.header then table.insert(tooltipLines, GameTooltip.header) end
        local hasTitle, hasValue = false, false
        for index = 1, #tooltipLines do
            if tooltipLines[index]:find(ns.L("OBLIGATIONS_TITLE"), 1, true) then hasTitle = true end
            if tooltipLines[index]:find("5", 1, true) then hasValue = true end
        end
        check(hasTitle and hasValue, "payout tooltip names the currency and the value")
    end
end

local unknownRow = firstRowFor(248695, crateRows)
check(unknownRow ~= nil, "crate 248695 has a row")
if unknownRow then
    check(unknownRow.cells[6].text == ns.L("OBLIGATIONS_UNKNOWN"), "unknown payout shows a question mark", unknownRow.cells[6].text)
end

-- Sorting by the new column -------------------------------------------------

ns.ToggleSort("crates", "obligations")
local view = ns.GetSort("crates")
check(view.key == "obligations" and view.dir == 1, "crates sort by obligations")
local sorted = ns.state.crateRows or {}
check(sorted[1] and sorted[1].obligations == 5, "ascending sort starts with the smallest payout")
check(sorted[#sorted] and sorted[#sorted].obligations == nil, "unknown payouts sort last")
ns.ToggleSort("crates", "obligations")
check(ns.GetSort("crates").dir == -1, "second click reverses the order")
ns.ResetSort("crates")
check(ns.GetSort("crates").key == "name", "reset returns to name order")

-- Appearance settings -------------------------------------------------------

local function visibleTextureCount(owner)
    local visible = 0
    for index = 1, #owner.children do
        local child = owner.children[index]
        if child.kind == "texture" and child:IsShown() then visible = visible + 1 end
    end
    return visible
end

ns.db.appearance.density = "compact"
ns.db.appearance.scale = 110
ns.UI.ApplyAppearance()
check(math.abs(frame:GetScale() - 1.1) < 0.001, "window scale applied", frame:GetScale())
crateRows = content and rowsOf(content) or {}
check(crateRows[1] and crateRows[1]:GetHeight() == 16, "compact row height", crateRows[1] and crateRows[1]:GetHeight())

ns.db.appearance.density = "spacious"
ns.UI.ApplyAppearance()
crateRows = content and rowsOf(content) or {}
check(crateRows[1] and crateRows[1]:GetHeight() == 26, "spacious row height", crateRows[1] and crateRows[1]:GetHeight())

ns.db.appearance.density = "normal"
ns.db.appearance.scale = 100
ns.db.appearance.stripes = true
ns.db.appearance.dividers = true
ns.UI.ApplyAppearance()
crateRows = content and rowsOf(content) or {}
check(crateRows[1] and crateRows[1]:GetHeight() == 20, "normal row height", crateRows[1] and crateRows[1]:GetHeight())

local striped = {}
for index = 1, #crateRows do
    local row = crateRows[index]
    local color = row.bg.color
    if row:IsShown() and color[4] and color[4] > 0 and not (color[1] == 0.10 and color[2] == 0.45) then
        table.insert(striped, index)
    end
end
check(#striped > 0, "alternate row shading is drawn", #striped)
check(crateRows[2] and crateRows[2].divider:IsShown(), "row dividers are drawn")

ns.db.appearance.stripes = false
ns.db.appearance.dividers = false
ns.UI.ApplyAppearance()
crateRows = content and rowsOf(content) or {}
local stillShaded = 0
for index = 1, #striped do
    local color = crateRows[striped[index]].bg.color
    if color[4] and color[4] > 0 then stillShaded = stillShaded + 1 end
end
check(stillShaded == 0, "stripes can be switched off", stillShaded)
local dividersShown = 0
for index = 1, #crateRows do
    local row = crateRows[index]
    if row:IsShown() and row.divider:IsShown() then dividersShown = dividersShown + 1 end
end
check(dividersShown == 0, "row dividers can be switched off", dividersShown)
local gridCount = 0
for index = 1, #content.children do
    local child = content.children[index]
    if not child.cells then
        gridCount = gridCount + visibleTextureCount(child)
    end
end
check(gridCount == 0, "column lines can be switched off", gridCount)

ns.db.appearance.stripes = true
ns.db.appearance.dividers = true
ns.UI.ApplyAppearance()
crateRows = content and rowsOf(content) or {}
local back = 0
for index = 1, #striped do
    local color = crateRows[striped[index]].bg.color
    if color[4] and color[4] > 0 then back = back + 1 end
end
check(back > 0, "stripes come back", back)
check(crateRows[1] and crateRows[1].divider:IsShown(), "row dividers come back")

-- Settings panel ------------------------------------------------------------

local panel = ns.optionsPanel or findByName("WritCrateProfitOptionsPanel")
check(panel ~= nil, "settings panel frame exists")
local panelTexts = {}
if panel then
    for index = 1, #panel.children do
        if panel.children[index].text then panelTexts[panel.children[index].text] = true end
    end
end
check(panelTexts[ns.L("LOOK_TITLE")] ~= nil, "settings panel shows the look section", ns.L("LOOK_TITLE"))
check(ns.UpdateConfigPanel ~= nil, "settings panel can refresh")
local okPanel = pcall(ns.UpdateConfigPanel)
check(okPanel, "settings panel refresh does not raise")

-- LibDataBroker launcher ----------------------------------------------------

local launcher = ldbMock.objects["WritCrateProfit"]
check(launcher ~= nil, "LibDataBroker launcher registered")
if launcher then
    check(launcher.type == "launcher", "launcher type")
    wipe(tooltipLines)
    launcher.OnTooltipShow(GameTooltip)
    local hasClick, hasRight = false, false
    for index = 1, #tooltipLines do
        if tooltipLines[index]:find(ns.L("BROKER_TIP_CLICK"), 1, true) then hasClick = true end
        if tooltipLines[index]:find(ns.L("BROKER_TIP_RIGHT"), 1, true) then hasRight = true end
    end
    check(hasClick and hasRight, "launcher tooltip explains both clicks")
    launcher.OnClick(nil, "LeftButton")
    check(not frame:IsShown(), "left click on the launcher closes the window")
    launcher.OnClick(nil, "LeftButton")
    check(frame:IsShown(), "left click on the launcher opens the window again")
end

ns.db.minimapButton = true
local applied = ns.ApplyMinimapButton()
check(applied == true, "minimap button registers when LibDBIcon is present")
check(ldbIconMock.registered["WritCrateProfit"] ~= nil, "LibDBIcon got the data object")
ns.db.minimapButton = false
ns.ApplyMinimapButton()
check(ldbIconMock.lastHidden == "WritCrateProfit", "turning the option off hides the icon")

-- Slash command stays the primary entry point, and respects the master switch -

SlashCmdList["WRITCRATEPROFIT"]("")
check(not frame:IsShown(), "/wcp toggles the window")
SlashCmdList["WRITCRATEPROFIT"]("")
check(frame:IsShown(), "/wcp toggles it back")
local before = #printed
ns.db.enabled = false
SlashCmdList["WRITCRATEPROFIT"]("refresh")
check(#printed > before and printed[#printed]:find(ns.L("CHAT_DISABLED"), 1, true) ~= nil, "disabled addon refuses to refresh")
ns.db.enabled = true

-- Quest state and item search ------------------------------------------------

local writsTab = findByText(ns.L("TAB_WRITS"))
check(writsTab ~= nil, "writs tab button found")
if writsTab then writsTab.OnClick(writsTab) end

local w1, q1 = 264011, 94004
local w2, q2 = 264030, 94230
local w3
for writ in pairs(ns.Data.QUEST_IDS) do
    if writ ~= w1 and writ ~= w2 then w3 = writ break end
end
check(w3 ~= nil, "a third writ with a known quest id exists")

local questLog, completed = {}, {}
GetNumQuestLogEntries = function() return #questLog end
GetQuestLogTitle = function(index)
    local entry = questLog[index]
    if not entry then return nil end
    return entry.title or "", 0, 0, false, false, entry.complete and true or false, 0, entry.questId
end
C_QuestLog = {
    IsQuestFlaggedCompleted = function(questId) return completed[questId] == true end,
}

questLog = { { questId = q1 }, { questId = q2, complete = true } }
ns.Quests.Refresh()
check(ns.Quests.GetState(w1) == "taken", "quest in the log is marked taken", ns.Quests.GetState(w1))
check(ns.Quests.GetState(w2) == "ready", "completed quest objectives are marked ready", ns.Quests.GetState(w2))
check(ns.Quests.GetState(w3) == "available", "unseen quest with a known id is available", ns.Quests.GetState(w3))

completed[q1] = true
questLog = {}
ns.Quests.Refresh()
check(ns.Quests.GetState(w1) == "done", "flagged completion marks the writ done", ns.Quests.GetState(w1))
check(ns.Quests.GetState(w2) == "available", "stale log entries are cleared on refresh", ns.Quests.GetState(w2))

ns.SetProfessionFilter(nil)
ns.SetQuestFilter(nil)
ns.SetSearch("", nil)

local function writRow(writId)
    local rows = rowsOf(content)
    for index = 1, #rows do
        if rows[index].items and rows[index].items[1] == writId then return rows[index] end
    end
    return nil
end

local doneRow = writRow(w1)
check(doneRow ~= nil, "done writ has a row")
if doneRow then
    check(doneRow.cells[6].text == ns.L("QUEST_DONE"), "done state is written in the status column", doneRow.cells[6].text)
    check(doneRow.cells[6].color[1] == 0.45, "done state is dimmed", doneRow.cells[6].color[1])
    check(type(doneRow.cellTooltips[6]) == "function", "status cell has a quest tooltip")
    if type(doneRow.cellTooltips[6]) == "function" then
        wipe(tooltipLines)
        doneRow.cellTooltips[6](doneRow.cells[6])
        if GameTooltip.header then table.insert(tooltipLines, GameTooltip.header) end
        local explained = false
        for index = 1, #tooltipLines do
            if tooltipLines[index]:find(ns.L("QUEST_TIP_DONE"), 1, true) then explained = true end
        end
        check(explained, "quest tooltip explains the done state")
    end
end

ns.SetQuestFilter("done")
check(ns.state.writShown == 1, "done filter keeps only the finished writ", ns.state.writShown)
check(ns.state.writRows[1] and ns.state.writRows[1].writ == w1, "done filter keeps the right writ")
ns.SetQuestFilter(nil)
check(ns.state.writShown == ns.state.writTotal, "clearing the quest filter shows every writ")

ns.ToggleSort("writs", "quest")
local firstState = ns.Quests.GetState(ns.state.writRows[1].writ)
local lastState = ns.Quests.GetState(ns.state.writRows[#ns.state.writRows].writ)
check(firstState == "available", "quest sort starts with available writs", firstState)
check(lastState == "done", "quest sort ends with finished writs", lastState)
ns.ResetSort("writs")

-- Search by printed name, by item id and by a Shift-clicked link.
ns.SetSearch(ns.ItemName(w1), nil)
check(ns.state.writShown == 1 and ns.state.writRows[1].writ == w1, "search by name finds one writ", ns.state.writShown)
ns.SetSearch(tostring(w1), nil)
check(ns.state.writShown == 1 and ns.state.writRows[1].writ == w1, "search by item id finds one writ", ns.state.writShown)
check(ns.GetSearch() == tostring(w1), "typed search text is kept")

local searchBox = findByName("WritCrateProfitSearchBox")
check(searchBox ~= nil, "search box exists")
if searchBox then
    searchBox:SetFocus()
    if secureHooks.ChatEdit_InsertLink then
        secureHooks.ChatEdit_InsertLink("|cff0070dd|Hitem:" .. w2 .. "::::::::1::::::::|h[" .. ns.ItemName(w2) .. "]|h|r")
        local text, itemID = ns.GetSearch()
        check(itemID == w2, "Shift-click stores the item id", itemID)
        check(text == ns.ItemName(w2), "Shift-click writes the item name", text)
        check(searchBox:GetText() == ns.ItemName(w2), "Shift-click fills the search box")
        check(ns.state.writShown == 1 and ns.state.writRows[1].writ == w2, "Shift-click narrows the table", ns.state.writShown)
    else
        check(false, "ChatEdit_InsertLink hook was registered")
    end
end

check(ns.NormalizeSearch("ЭЛИКСИР СИЛЫ ОГРА") == "эликсир силы огра", "search lowercases Cyrillic")
check(ns.NormalizeSearch("  ЁЖ  ") == "ёж", "search trims spaces and lowercases Ё")

-- The same search filters crates by any of their fill items.
local cratesTabAgain = findByText(ns.L("TAB_CRATES"))
if cratesTabAgain then cratesTabAgain.OnClick(cratesTabAgain) end
ns.SetSearch("", nil)
local sampleCrateRow, sampleFill
for index = 1, #ns.state.crateRows do
    local row = ns.state.crateRows[index]
    if row.options and row.options[1] then
        sampleCrateRow, sampleFill = row, row.options[1].item
        break
    end
end
check(sampleFill ~= nil, "a crate with a fill item exists")
if sampleFill then
    ns.SetSearch(ns.ItemName(sampleFill), sampleFill)
    check(ns.state.crateShown ~= nil and ns.state.crateShown > 0, "crate search keeps matching crates", ns.state.crateShown)
    local foundCrate = false
    for index = 1, #ns.state.crateRows do
        if ns.state.crateRows[index].box == sampleCrateRow.box then foundCrate = true end
    end
    check(foundCrate, "crate search keeps the crate that owns the item")
end

-- Reset returns the table to its unfiltered state and clears the search box.
local filterButton
for index = 1, #created do
    local candidate = created[index]
    if type(candidate.text) == "string" and candidate.text:find(ns.L("BTN_FILTER"), 1, true)
        and type(candidate.OnClick) == "function" then
        filterButton = candidate
    end
end
check(filterButton ~= nil, "filter button found")
if filterButton then
    filterButton.OnClick(filterButton)
    local readyButton = findByText(ns.L("QUEST_READY"))
    check(readyButton ~= nil, "ready status button in the filter menu")
    if readyButton then
        readyButton.OnClick(readyButton)
        check(ns.GetQuestFilter() == "ready", "filter menu sets the quest filter", ns.GetQuestFilter())
    end
end

-- The crates tab has its own filter section instead of profession and quest.
local cratesTab
for index = 1, #created do
    local candidate = created[index]
    if candidate.text == ns.L("TAB_CRATES") and type(candidate.OnClick) == "function" then
        cratesTab = candidate
    end
end
check(cratesTab ~= nil, "crates tab button found")
if cratesTab and filterButton then
    cratesTab.OnClick(cratesTab)
    filterButton.OnClick(filterButton)
    local cheapestButton = findByText(ns.L("CRATE_FILTER_CHEAPEST"))
    check(cheapestButton ~= nil, "crate filter button in the filter menu")
    if cheapestButton then
        cheapestButton.OnClick(cheapestButton)
        check(ns.GetCrateFilter() == "cheapest", "crate filter is applied", ns.GetCrateFilter())
        check(ns.HasCrateFilters(), "crate filter narrows the crates table")
    end
end

local resetButton = findByText(ns.L("BTN_SORT_RESET"))
check(resetButton ~= nil, "reset button found")
if resetButton then
    resetButton.OnClick(resetButton)
    check(ns.GetQuestFilter() == nil, "reset clears the quest filter")
    check(ns.GetProfessionFilter() == nil, "reset clears the profession filter")
    check(ns.GetCrateFilter() == nil, "reset clears the crate filter")
    local text, itemID = ns.GetSearch()
    check(text == "" and itemID == nil, "reset clears the search")
    check(searchBox and searchBox:GetText() == "", "reset clears the search box")
end

-- Rank, reputation and the turn-in calculator --------------------------------

local tierCounts = { journeyman = 0, expert = 0, artisan = 0 }
local rowsWithTier, rowsWithRep = 0, 0
for index = 1, #ns.state.allWritRows do
    local row = ns.state.allWritRows[index]
    if row.tier then
        tierCounts[row.tier] = (tierCounts[row.tier] or 0) + 1
        rowsWithTier = rowsWithTier + 1
    end
    if row.rep then rowsWithRep = rowsWithRep + 1 end
end
check(rowsWithTier == 150 and rowsWithRep == 150, "every writ has a tier and a reputation", rowsWithTier)
check(tierCounts.journeyman == 45 and tierCounts.expert == 60 and tierCounts.artisan == 45,
    "tier blocks are 45/60/45",
    tierCounts.journeyman .. "/" .. tierCounts.expert .. "/" .. tierCounts.artisan)

check(ns.WritReputation(264011) == 75, "journeyman writ pays 75", ns.WritReputation(264011))
check(ns.WritReputation(264056) == 125, "expert writ pays 125", ns.WritReputation(264056))
check(ns.WritReputation(264116) == 200, "artisan writ pays 200", ns.WritReputation(264116))
check(ns.TierRank("artisan") > ns.TierRank("journeyman"), "tier rank grows with the tier")

-- The rank cell shows the rank and its reputation in one place.
local writsTabAgain = findByText(ns.L("TAB_WRITS"))
if writsTabAgain then writsTabAgain.OnClick(writsTabAgain) end
ns.SetSearch("", nil)
local rankRow = writRow(264011)
if rankRow then
    check(rankRow.cells[2].text and rankRow.cells[2].text:find("+75", 1, true) ~= nil,
        "rank cell shows the reputation", rankRow.cells[2].text)
    check(type(rankRow.cellTooltips[2]) == "function", "rank cell has a tooltip")
end

ns.SetTierFilter("artisan")
local artisanRows, wrongTier = 0, 0
for index = 1, #ns.state.writRows do
    local row = ns.state.writRows[index]
    if row.tier == "artisan" then artisanRows = artisanRows + 1 else wrongTier = wrongTier + 1 end
end
check(artisanRows == 45 and wrongTier == 0, "tier filter keeps only that rank", artisanRows)
ns.SetTierFilter(nil)

ns.SetSearch(ns.TierLabel("artisan"), nil)
check(ns.state.writShown == 45, "search understands a tier name", ns.state.writShown)
ns.SetSearch("", nil)

-- Prices are not mocked by the login path; give the rows deterministic sums so
-- the planner can be checked without an auction house.
for index = 1, #ns.state.allWritRows do
    local row = ns.state.allWritRows[index]
    local rep = row.rep or 75
    row.writPrice = rep * 100
    row.itemPrice = 5000
    row.sum = row.writPrice + row.itemPrice
end

local route = ns.Calc.Plan("route")
check(route.count > 0 and route.zones > 0, "route plan covers the world",
    tostring(route.count) .. "/" .. tostring(route.zones))
local headerSeen = false
for index = 1, #route.entries do
    if route.entries[index].header then headerSeen = true end
end
check(headerSeen, "route plan groups by zone header")

local costPlan = ns.Calc.Plan("cost", 1000)
check(costPlan.rep >= 1000 and costPlan.count > 0 and costPlan.cost > 0,
    "cheapest plan reaches the goal", tostring(costPlan.rep) .. "/" .. tostring(costPlan.count))
local countPlan = ns.Calc.Plan("count", 1000)
check(countPlan.rep >= 1000 and countPlan.count > 0, "fewest plan reaches the goal", countPlan.rep)
check(countPlan.count <= costPlan.count, "fewest plan is never longer",
    tostring(countPlan.count) .. "/" .. tostring(costPlan.count))
check(ns.Calc.Plan("cost", 0).invalid == true, "a missing target is reported")

-- Regression: every writ is its own daily quest, so a plan must never hand in
-- the same writ twice. The earlier parent-chain planner reused a writ once a
-- large goal forced a state to be improved after it had been used as a parent.
local function repeatedWrits(plan)
    local seen, repeats = {}, 0
    for index = 1, #plan.entries do
        local row = plan.entries[index].row
        if row then
            if seen[row.writ] then repeats = repeats + 1 end
            seen[row.writ] = true
        end
    end
    return repeats
end

local repeats, badSums = 0, 0
for _, mode in ipairs({ "cost", "count" }) do
    for goal = 500, 6000, 500 do
        local plan = ns.Calc.Plan(mode, goal)
        repeats = repeats + repeatedWrits(plan)
        local rep = 0
        for index = 1, #plan.entries do
            local row = plan.entries[index].row
            if row then rep = rep + (row.rep or 0) end
        end
        if rep ~= plan.rep then
            badSums = badSums + 1
            log(string.format("smoke: %s/%d reported %d reputation, rows add up to %d",
                mode, goal, plan.rep, rep))
        end
    end
end
check(repeats == 0, "no plan hands in the same writ twice", repeats)
check(badSums == 0, "plan reputation matches the rows it lists", badSums)

-- The planner is a 0/1 knapsack, so its optimum can be checked against an
-- exhaustive subset search on a small synthetic set (2^12 subsets is cheap).
local savedRows = ns.state.allWritRows
local synthetic = {}
local reps = { 75, 125, 200 }
for index = 1, 12 do
    synthetic[index] = {
        writ = 900000 + index,
        rep = reps[(index % 3) + 1],
        sum = ((index * 37) % 9 + 1) * 25,
    }
end
ns.state.allWritRows = synthetic
ns.Calc.Invalidate()

local function bruteForce(mode, target)
    local bestCost, bestCount
    for mask = 0, 2 ^ #synthetic - 1 do
        local rep, cost, count = 0, 0, 0
        for index = 1, #synthetic do
            if math.floor(mask / 2 ^ (index - 1)) % 2 == 1 then
                local row = synthetic[index]
                rep = rep + row.rep
                cost = cost + row.sum
                count = count + 1
            end
        end
        if rep >= target then
            if mode == "count" then
                if not bestCost or count < bestCount or (count == bestCount and cost < bestCost) then
                    bestCost, bestCount = cost, count
                end
            elseif not bestCost or cost < bestCost then
                bestCost, bestCount = cost, count
            end
        end
    end
    return bestCost, bestCount
end

local notOptimal = 0
for _, mode in ipairs({ "cost", "count" }) do
    for target = 100, 700, 100 do
        local plan = ns.Calc.Plan(mode, target)
        local bestCost, bestCount = bruteForce(mode, target)
        local ok
        if mode == "count" then
            ok = plan.cost == bestCost and plan.count == bestCount
        else
            ok = plan.cost == bestCost
        end
        if not ok then
            notOptimal = notOptimal + 1
            log(string.format("smoke: %s/%d cost %s count %d, optimum cost %s count %s",
                mode, target, tostring(plan.cost), plan.count, tostring(bestCost), tostring(bestCount)))
        end
    end
end
check(notOptimal == 0, "planner matches the exhaustive optimum", notOptimal)

ns.state.allWritRows = savedRows
ns.Calc.Invalidate()

-- The calculator window itself: build it, render a plan, switch language while
-- open and hide it again. The plan math is checked above; this catches missing
-- widgets, anchors or localization keys the headless client would not.
local calcOk, calcError = pcall(function()
    ns.Calc.Show()
    ns.Calc.Invalidate()
    ns.Calc.RefreshLocalizedText()
    ns.Calc.Hide()
end)
check(calcOk, "calculator window builds and redraws", calcError)

-- Shift-click from the world (bag, tooltip, character sheet) is consumed by the
-- addon instead of being thrown away by ChatEdit_InsertLink.
ns.SetSearch("", nil)
local handled = HandleModifiedItemClick("|cff0070dd|Hitem:" .. w1 .. "::::::::1::::::::|h[" .. ns.ItemName(w1) .. "]|h|r")
local worldText, worldItem = ns.GetSearch()
check(handled == true, "world Shift-click is consumed by the addon", tostring(handled))
check(worldItem == w1, "world Shift-click searches the item", worldItem)
ns.SetSearch("", nil)

-- Summary -------------------------------------------------------------------

log("")
if FAILURES == 0 then
    log("smoke: all checks passed")
    return
end
log("smoke: " .. FAILURES .. " check(s) failed")
error("smoke test failed", 0)
