-- The settings panel under Interface -> AddOns -> Writ & Crate Profit.
-- Everything the player can change lives here: the language of the addon, the
-- auction addon prices are read from, and when prices are refreshed. Nothing on
-- this panel opens the main window by itself.

local _, ns = ...

local PANEL_NAME = "WritCrateProfitOptionsPanel"
local LABEL_WIDTH = 320
local BUTTON_WIDTH = 190
local ROW_SPACING = 30

local panel
local widgets = {}

-- Appearance values the two cycle buttons walk through, in display order.
local DENSITY_ORDER = { "compact", "normal", "spacious" }
local SCALE_ORDER = { 90, 100, 110, 120 }

local function appearance()
    ns.db.appearance = ns.db.appearance or {}
    return ns.db.appearance
end

local function densityName()
    local key = appearance().density
    if key == "compact" then return ns.L("DENSITY_COMPACT") end
    if key == "spacious" then return ns.L("DENSITY_SPACIOUS") end
    return ns.L("DENSITY_NORMAL")
end

-- One place that stores a look value, tells the window and refreshes the panel.
local function setAppearance(key, value)
    appearance()[key] = value
    if ns.UI and ns.UI.ApplyAppearance then ns.UI.ApplyAppearance() end
    ns.UpdateConfigPanel()
end

local function cycleDensity()
    local current = appearance().density
    local index = 1
    for position = 1, #DENSITY_ORDER do
        if DENSITY_ORDER[position] == current then
            index = position
            break
        end
    end
    index = index + 1
    if index > #DENSITY_ORDER then index = 1 end
    setAppearance("density", DENSITY_ORDER[index])
end

local function cycleScale()
    local current = tonumber(appearance().scale) or 100
    local index = 1
    for position = 1, #SCALE_ORDER do
        if SCALE_ORDER[position] == current then
            index = position
            break
        end
    end
    index = index + 1
    if index > #SCALE_ORDER then index = 1 end
    setAppearance("scale", SCALE_ORDER[index])
end

-- Build info is read at runtime so the platform number is never copied into the
-- source: the client tells us its own Interface version.
local function buildInfo()
    if type(GetBuildInfo) ~= "function" then return nil, nil end
    local version, _, _, toc = GetBuildInfo()
    return version, toc
end

local function sourceLabel()
    local id = ns.db and ns.db.source or "auto"
    for index = 1, #ns.PriceSources do
        local entry = ns.PriceSources[index]
        if entry.id == id then return entry.label end
    end
    return id
end

local function nextSource()
    local current = ns.db and ns.db.source or "auto"
    local index = 1
    for position = 1, #ns.PriceSources do
        if ns.PriceSources[position].id == current then
            index = position
            break
        end
    end
    index = index + 1
    if index > #ns.PriceSources then index = 1 end
    ns.db.source = ns.PriceSources[index].id
    -- Prices are read per source: an open window must not keep stale numbers.
    if ns.UI and ns.UI.IsShown and ns.UI.IsShown() then ns.RefreshPrices() end
end

local function nextLanguage()
    local order = ns.LANGUAGE_ORDER or { "en" }
    local current = ns.db and ns.db.language or "en"
    local index = 1
    for position = 1, #order do
        if order[position] == current then
            index = position
            break
        end
    end
    index = index + 1
    if index > #order then index = 1 end
    ns.ApplyLanguage(order[index], true)
end

local function addTooltip(widget, textKey)
    widget:SetScript("OnEnter", function(self)
        if type(GameTooltip) ~= "table" then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(ns.L(textKey), 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    widget:SetScript("OnLeave", function() ns.HideGameTooltip() end)
end

local function createPanel()
    local frame = CreateFrame("Frame", PANEL_NAME, UIParent)
    frame.name = ns.L("OPTIONS_TITLE")
    frame:SetSize(600, 640)

    local title = frame:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText(ns.L("OPTIONS_TITLE"))
    widgets.title = title

    local version, toc = buildInfo()
    local footer = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    footer:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
    footer:SetText(ns.L("OPT_FOOTER", tostring(toc or "?"), tostring(ns.version or "?")))
    if not toc and version then
        footer:SetText(ns.L("OPT_FOOTER", tostring(version), tostring(ns.version or "?")))
    end
    widgets.footer = footer

    -- Language ------------------------------------------------------------
    local languageLabel = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    languageLabel:SetPoint("TOPLEFT", footer, "BOTTOMLEFT", 0, -22)
    languageLabel:SetWidth(LABEL_WIDTH)
    languageLabel:SetJustifyH("LEFT")
    widgets.languageLabel = languageLabel

    local languageButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    languageButton:SetSize(BUTTON_WIDTH, 22)
    languageButton:SetPoint("LEFT", languageLabel, "RIGHT", 12, 0)
    languageButton:SetScript("OnClick", function()
        nextLanguage()
    end)
    addTooltip(languageButton, "OPT_LANGUAGE_TIP")
    widgets.languageButton = languageButton

    -- Price source --------------------------------------------------------
    local sourceButtonLabel = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    sourceButtonLabel:SetPoint("TOPLEFT", languageLabel, "BOTTOMLEFT", 0, -ROW_SPACING)
    sourceButtonLabel:SetWidth(LABEL_WIDTH)
    sourceButtonLabel:SetJustifyH("LEFT")
    widgets.sourceLabel = sourceButtonLabel

    local sourceButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    sourceButton:SetSize(BUTTON_WIDTH, 22)
    sourceButton:SetPoint("LEFT", sourceButtonLabel, "RIGHT", 12, 0)
    sourceButton:SetScript("OnClick", function()
        nextSource()
        ns.UpdateConfigPanel()
    end)
    addTooltip(sourceButton, "OPT_SOURCE_TIP")
    widgets.sourceButton = sourceButton

    -- Toggles -------------------------------------------------------------
    local function addCheckbox(anchor, key, onClick)
        local checkbox = CreateFrame("CheckButton", nil, frame, "InterfaceOptionsCheckButtonTemplate")
        checkbox:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -10)
        checkbox.Text:SetText(ns.L(key))
        checkbox:SetScript("OnClick", onClick)
        widgets[key] = checkbox
        return checkbox
    end

    local enabledCheckbox = addCheckbox(sourceButtonLabel, "OPT_ENABLED", function(self)
        ns.db.enabled = self:GetChecked() and true or false
        if not ns.db.enabled and ns.UI and ns.UI.Hide then ns.UI.Hide() end
    end)

    local refreshOnOpenCheckbox = addCheckbox(enabledCheckbox, "OPT_REFRESH_ON_OPEN", function(self)
        ns.db.refreshOnOpen = self:GetChecked() and true or false
    end)

    local autoRefreshCheckbox = addCheckbox(refreshOnOpenCheckbox, "OPT_AUTO_REFRESH", function(self)
        ns.db.autoRefresh = self:GetChecked() and true or false
        if ns.UI and ns.UI.EnsureAutoRefresh then ns.UI.EnsureAutoRefresh() end
    end)

    -- Window look ---------------------------------------------------------
    -- Four options only: shading, lines, row height, scale. That is enough to
    -- make the table readable without turning the panel into a theme editor.
    local lookTitle = frame:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    lookTitle:SetPoint("TOPLEFT", autoRefreshCheckbox, "BOTTOMLEFT", 0, -18)
    lookTitle:SetText(ns.L("LOOK_TITLE"))
    widgets.lookTitle = lookTitle

    local stripesCheckbox = addCheckbox(lookTitle, "OPT_STRIPES", function(self)
        setAppearance("stripes", self:GetChecked() and true or false)
    end)
    addTooltip(stripesCheckbox, "OPT_STRIPES_TIP")

    local dividersCheckbox = addCheckbox(stripesCheckbox, "OPT_DIVIDERS", function(self)
        setAppearance("dividers", self:GetChecked() and true or false)
    end)
    addTooltip(dividersCheckbox, "OPT_DIVIDERS_TIP")

    local densityLabel = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    densityLabel:SetPoint("TOPLEFT", dividersCheckbox, "BOTTOMLEFT", 4, -14)
    densityLabel:SetWidth(LABEL_WIDTH)
    densityLabel:SetJustifyH("LEFT")
    widgets.densityLabel = densityLabel

    local densityButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    densityButton:SetSize(BUTTON_WIDTH, 22)
    densityButton:SetPoint("LEFT", densityLabel, "RIGHT", 12, 0)
    densityButton:SetScript("OnClick", function() cycleDensity() end)
    addTooltip(densityButton, "OPT_DENSITY_TIP")
    widgets.densityButton = densityButton

    local scaleLabel = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    scaleLabel:SetPoint("TOPLEFT", densityLabel, "BOTTOMLEFT", 0, -ROW_SPACING)
    scaleLabel:SetWidth(LABEL_WIDTH)
    scaleLabel:SetJustifyH("LEFT")
    widgets.scaleLabel = scaleLabel

    local scaleButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    scaleButton:SetSize(BUTTON_WIDTH, 22)
    scaleButton:SetPoint("LEFT", scaleLabel, "RIGHT", 12, 0)
    scaleButton:SetScript("OnClick", function() cycleScale() end)
    addTooltip(scaleButton, "OPT_SCALE_TIP")
    widgets.scaleButton = scaleButton

    local minimapCheckbox = addCheckbox(scaleLabel, "OPT_MINIMAP", function(self)
        ns.db.minimapButton = self:GetChecked() and true or false
        if ns.ApplyMinimapButton then ns.ApplyMinimapButton() end
        ns.UpdateConfigPanel()
    end)
    addTooltip(minimapCheckbox, "OPT_MINIMAP_TIP")

    local minimapNote = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    minimapNote:SetPoint("TOPLEFT", minimapCheckbox, "BOTTOMLEFT", 26, -2)
    minimapNote:SetWidth(520)
    minimapNote:SetJustifyH("LEFT")
    minimapNote:SetText(ns.L("MINIMAP_MISSING"))
    minimapNote:Hide()
    widgets.minimapNote = minimapNote

    -- Actions -------------------------------------------------------------
    local openButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    openButton:SetSize(BUTTON_WIDTH, 22)
    openButton:SetPoint("TOPLEFT", minimapCheckbox, "BOTTOMLEFT", 2, -22)
    openButton:SetScript("OnClick", function()
        if ns.UI and ns.UI.Show then ns.UI.Show() end
    end)
    widgets.openButton = openButton

    -- Read-only status block ----------------------------------------------
    local detected = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    detected:SetPoint("TOPLEFT", openButton, "BOTTOMLEFT", 0, -20)
    detected:SetWidth(560)
    detected:SetJustifyH("LEFT")
    widgets.detected = detected

    local dataset = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    dataset:SetPoint("TOPLEFT", detected, "BOTTOMLEFT", 0, -8)
    dataset:SetWidth(560)
    dataset:SetJustifyH("LEFT")
    widgets.dataset = dataset

    local note = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    note:SetPoint("TOPLEFT", dataset, "BOTTOMLEFT", 0, -12)
    note:SetWidth(560)
    note:SetJustifyH("LEFT")
    note:SetText(ns.L("OPT_STATUS"))
    widgets.note = note

    return frame
end

function ns.UpdateConfigPanel()
    if not panel then return end
    local language = ns.db and ns.db.language or "en"

    widgets.title:SetText(ns.L("OPTIONS_TITLE"))
    local version, toc = buildInfo()
    widgets.footer:SetText(ns.L("OPT_FOOTER", tostring(toc or version or "?"), tostring(ns.version or "?")))

    widgets.languageLabel:SetText(ns.L("OPT_LANGUAGE", ns.LanguageName(language)))
    widgets.languageButton:SetText(ns.LanguageName(language))
    widgets.sourceLabel:SetText(ns.L("OPT_SOURCE", sourceLabel()))
    widgets.sourceButton:SetText(sourceLabel())

    widgets.OPT_ENABLED.Text:SetText(ns.L("OPT_ENABLED"))
    widgets.OPT_REFRESH_ON_OPEN.Text:SetText(ns.L("OPT_REFRESH_ON_OPEN"))
    widgets.OPT_AUTO_REFRESH.Text:SetText(ns.L("OPT_AUTO_REFRESH"))
    widgets.OPT_ENABLED:SetChecked(ns.db and ns.db.enabled and true or false)
    widgets.OPT_REFRESH_ON_OPEN:SetChecked(ns.db and ns.db.refreshOnOpen and true or false)
    widgets.OPT_AUTO_REFRESH:SetChecked(ns.db and ns.db.autoRefresh and true or false)

    widgets.lookTitle:SetText(ns.L("LOOK_TITLE"))
    widgets.OPT_STRIPES.Text:SetText(ns.L("OPT_STRIPES"))
    widgets.OPT_DIVIDERS.Text:SetText(ns.L("OPT_DIVIDERS"))
    widgets.OPT_STRIPES:SetChecked(appearance().stripes ~= false)
    widgets.OPT_DIVIDERS:SetChecked(appearance().dividers ~= false)
    widgets.densityLabel:SetText(ns.L("OPT_DENSITY", densityName()))
    widgets.densityButton:SetText(densityName())
    local scale = tonumber(appearance().scale) or 100
    widgets.scaleLabel:SetText(ns.L("OPT_SCALE", scale))
    widgets.scaleButton:SetText(("%d%%"):format(scale))
    widgets.OPT_MINIMAP.Text:SetText(ns.L("OPT_MINIMAP"))
    widgets.OPT_MINIMAP:SetChecked(ns.db and ns.db.minimapButton and true or false)
    if ns.db and ns.db.minimapButton and ns.state and ns.state.minimapMissing then
        widgets.minimapNote:Show()
    else
        widgets.minimapNote:Hide()
    end

    widgets.openButton:SetText(ns.L("OPT_OPEN"))

    local summary = ns.DetectedSourceSummary()
    widgets.detected:SetText(ns.L("OPT_DETECTED", summary or ns.L("OPT_NONE_DETECTED")))

    local writCount = ns.Data and ns.Data.WRITS and #ns.Data.WRITS or 0
    local crateCount = ns.Data and ns.Data.CRATES and #ns.Data.CRATES or 0
    widgets.dataset:SetText(ns.L("OPT_DATASET", writCount, crateCount))
    widgets.note:SetText(ns.L("OPT_STATUS"))
end

local registered = false

-- Called from Core.lua on PLAYER_LOGIN, and safe to call more than once.
function ns.RegisterSettings()
    if registered then return panel end
    if type(Settings) ~= "table" then return nil end
    if type(Settings.RegisterCanvasLayoutCategory) ~= "function" then return nil end

    panel = createPanel()
    ns.optionsPanel = panel

    local ok, category = pcall(Settings.RegisterCanvasLayoutCategory, panel, ns.L("OPTIONS_TITLE"))
    if not ok or not category then
        panel = nil
        ns.optionsPanel = nil
        return nil
    end
    ns.settingsCategory = category
    if type(Settings.RegisterAddOnCategory) == "function" then
        pcall(Settings.RegisterAddOnCategory, category)
    end
    registered = true
    ns.UpdateConfigPanel()
    return category
end
