-- Writ & Crate Profit for World of Warcraft: Forever (Interface 16001, client 1.60.1).
-- This file is loaded first by the TOC; keep it free of side effects other than wiring.

local ADDON_NAME, ns = ...

ns.name = ADDON_NAME
ns.version = "0.1.0"
ns.prefix = "WRITCRATEPROFIT"

local DEFAULTS = {
    enabled = true,
    debug = false,
    -- nil on purpose: the first run fills it from the client locale.
    language = nil,
    -- "auto" walks the adapters in Price.lua and uses the first that answers.
    source = "auto",
    refreshOnOpen = true,
    autoRefresh = false,
    customFunction = "",
    -- Table look. Every key is read through a default in UI.lua, so an older
    -- saved database without this table keeps working.
    appearance = {
        stripes = true,
        dividers = true,
        density = "normal",
        scale = 100,
        -- Column widths as fractions of the table width, per tab. Saved when a
        -- divider is dragged; UI.lua clamps and renormalises whatever it reads,
        -- so a hand-edited or outdated value cannot break the layout.
        columnWidths = {},
        -- Last window size from the resize grip.
        size = { w = 820, h = 560 },
    },
    -- Own LibDBIcon button; LibDataBroker collectors need no setting at all.
    minimapButton = false,
    icon = { hide = false },
    -- Writs handed in today, per character. date is "YYYY-MM-DD"; when it does
    -- not match the current day the table is emptied (see Quests.lua).
    questLog = { date = "", done = {} },
}

local function copyDefaults(source, target)
    target = target or {}
    for key, value in pairs(source) do
        if type(value) == "table" then
            target[key] = copyDefaults(value, target[key])
        elseif target[key] == nil then
            target[key] = value
        end
    end
    return target
end

local function initialiseDatabase()
    _G["WRITCRATEPROFIT_DB"] = copyDefaults(DEFAULTS, _G["WRITCRATEPROFIT_DB"])
    ns.db = _G["WRITCRATEPROFIT_DB"]
    -- Guard against a stale or hand-edited value: an unknown source id falls
    -- back to auto so the window can never end up reading nothing.
    if type(ns.db.source) ~= "string" then ns.db.source = "auto" end
end

-- English is the base language. The client locale only decides the default on
-- the very first run; afterwards the player's choice in the settings wins.
function ns.DetectLanguage()
    local locale = type(GetLocale) == "function" and GetLocale() or "enUS"
    locale = tostring(locale or "enUS")
    if locale:sub(1, 2) == "ru" then return "ru" end
    return "en"
end

function ns.ApplyLanguage(code, persist)
    if code ~= "en" and code ~= "ru" then code = "en" end
    ns.language = code
    if persist and ns.db then ns.db.language = code end
    if ns.UI and ns.UI.RefreshLocalizedText then ns.UI.RefreshLocalizedText() end
    if ns.UpdateConfigPanel then ns.UpdateConfigPanel() end
end

function ns.Print(message)
    print(("|cff33ff99%s|r: %s"):format(ns.L("ADDON_TITLE"), tostring(message)))
end

function ns.Debug(message)
    if ns.db and ns.db.debug then
        ns.Print(message)
    end
end

function ns.OpenSettings()
    if type(Settings) == "table" and type(Settings.OpenToCategory) == "function" and ns.settingsCategory then
        local ok = pcall(Settings.OpenToCategory, ns.settingsCategory:GetID())
        if ok then return true end
    end
    if type(InterfaceOptionsFrame_OpenToCategory) == "function" then
        local ok = pcall(InterfaceOptionsFrame_OpenToCategory, ns.optionsPanel)
        if ok then
            pcall(InterfaceOptionsFrame_OpenToCategory, ns.optionsPanel)
            return true
        end
    end
    return false
end

function ns.PrintHelp()
    ns.Print(ns.L("HELP_TITLE"))
    ns.Print("  " .. ns.L("HELP_OPEN"))
    ns.Print("  " .. ns.L("HELP_REFRESH"))
    ns.Print("  " .. ns.L("HELP_CONFIG"))
    ns.Print("  " .. ns.L("HELP_DEBUG"))
end

local function handleSlash(message)
    local command = strtrim((message or ""):lower())
    if command == "" then
        if ns.UI and ns.UI.Toggle then ns.UI.Toggle() end
        return
    end
    if command == "refresh" then
        if ns.UI and not ns.UI.IsCreated() then ns.UI.Create() end
        ns.RefreshPrices()
        ns.Print(ns.L("CHAT_REFRESHED"))
        return
    end
    if command == "config" or command == "options" or command == "settings" then
        if not ns.OpenSettings() then ns.Print(ns.L("HELP_CONFIG")) end
        return
    end
    if command == "debug" then
        ns.db.debug = not ns.db.debug
        ns.Print("debug " .. (ns.db.debug and "on" or "off"))
        return
    end
    if command == "reset" then
        _G["WRITCRATEPROFIT_DB"] = copyDefaults(DEFAULTS, {})
        ns.db = _G["WRITCRATEPROFIT_DB"]
        ns.db.language = ns.DetectLanguage()
        ns.ApplyLanguage(ns.db.language, true)
        if ns.UI and ns.UI.RefreshLocalizedText then ns.UI.RefreshLocalizedText() end
        ns.Print("settings reset")
        return
    end
    ns.PrintHelp()
end

SLASH_WRITCRATEPROFIT1 = "/wcp"
SLASH_WRITCRATEPROFIT2 = "/writcrateprofit"
SlashCmdList["WRITCRATEPROFIT"] = handleSlash

local frame = CreateFrame("Frame")
ns.frame = frame
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")

frame:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" and arg1 == ADDON_NAME then
        initialiseDatabase()
        if ns.db.language == nil then
            -- First run: follow the client, then remember the answer.
            ns.db.language = ns.DetectLanguage()
            ns.ApplyLanguage(ns.db.language, true)
        else
            ns.ApplyLanguage(ns.db.language, false)
        end
        -- Register the launcher before PLAYER_LOGIN. Minimap button collectors
        -- (EllesmereUI, ElvUI, ...) gather Minimap:GetChildren() during their own
        -- PLAYER_LOGIN handler, so a button created later never reaches their
        -- list until the next reload.
        if ns.ApplyMinimapButton then ns.ApplyMinimapButton() end
    elseif event == "ADDON_LOADED" then
        -- Another addon just finished loading. LibDataBroker or LibDBIcon may be
        -- embedded in an addon that loads after this one, so retry until the
        -- launcher is registered; a successful pass sets state.iconReady.
        if ns.db and not (ns.state and ns.state.iconReady) and ns.ApplyMinimapButton then
            ns.ApplyMinimapButton()
        end
    elseif event == "PLAYER_LOGIN" then
        -- Nothing is shown here on purpose: the window only opens from /wcp or
        -- from a minimap button. Settings are always registered, even while the
        -- addon is switched off, so the panel can be used to switch it back on.
        if ns.RegisterSettings then ns.RegisterSettings() end
        -- Every library is loaded by now; this pass only covers a button that
        -- could not be registered earlier.
        if ns.ApplyMinimapButton then ns.ApplyMinimapButton() end
        -- Blizzard's own addon compartment: a button next to the minimap that
        -- needs no library at all, which makes the addon reachable everywhere.
        if ns.RegisterCompartment then ns.RegisterCompartment() end
    end
end)

-- The addon is off: keep the window shut and ignore the commands that would
-- read prices, but still let the player reach the settings. Slash commands are
-- dispatch tables, so a wrapper has to be installed after the entries above.
local baseSlash = SlashCmdList["WRITCRATEPROFIT"]
SlashCmdList["WRITCRATEPROFIT"] = function(message)
    if ns.db and not ns.db.enabled then
        local command = strtrim((message or ""):lower())
        if command ~= "config" and command ~= "options" and command ~= "settings" then
            ns.Print(ns.L("CHAT_DISABLED"))
            return
        end
    end
    if type(baseSlash) == "function" then baseSlash(message) end
end
