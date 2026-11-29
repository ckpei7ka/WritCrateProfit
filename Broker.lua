-- Launcher data object for the "universal minimap button" addons.
--
-- Collectors (MinimapButtonButton, ElvUI, Titan Panel, Bazooka, ...) all read
-- LibDataBroker-1.1: registering one launcher object is enough for any of them
-- to show the addon next to the minimap. LibDBIcon is the fallback that draws
-- the button itself, and the Blizzard addon compartment is a third, built-in
-- channel that works with no library at all.
--
-- Timing matters as much as the libraries: EllesmereUI and similar collectors
-- gather Minimap:GetChildren() once, during their own PLAYER_LOGIN handler.
-- Addons load alphabetically, so a button created in our PLAYER_LOGIN is always
-- late and stays invisible to that list until the next reload. Registration is
-- therefore attempted from ADDON_LOADED, with a retry on every later
-- ADDON_LOADED in case a library is embedded in an addon that loads after this
-- one. See ns.ApplyMinimapButton in Core.lua.
--
-- Neither library is bundled: both are optional, and /wcp always works without
-- either of them.

local _, ns = ...

local BROKER_NAME = "WritCrateProfit"
local BROKER_ICON = "Interface\\Icons\\INV_Crate_05"

local broker
local iconRegistered = false
local compartmentRegistered = false

-- LibStub is a callable table, so it is neither nil nor a plain function: call it
-- through pcall and treat "no such library" as a normal answer.
local function loadLibrary(name)
    if LibStub == nil then return nil end
    local kind = type(LibStub)
    if kind ~= "table" and kind ~= "function" then return nil end
    local ok, library = pcall(LibStub, name, true)
    if not ok then return nil end
    return library
end

local function onClick(_, button)
    if button == "RightButton" then
        if ns.OpenSettings then ns.OpenSettings() end
        return
    end
    if ns.UI and ns.UI.Toggle then ns.UI.Toggle() end
end

local function onTooltipShow(tooltip)
    if not tooltip then return end
    tooltip:AddLine(ns.L("ADDON_TITLE"), 1, 0.82, 0.35)
    local text, ok, source = ns.GetStatusText()
    if text then tooltip:AddLine(text, 1, 1, 1, true) end
    if source then tooltip:AddLine(source, 0.8, 0.8, 0.8, true) end
    tooltip:AddLine(" ")
    tooltip:AddLine(ns.L("BROKER_TIP_CLICK"), 0.9, 0.9, 0.6)
    tooltip:AddLine(ns.L("BROKER_TIP_RIGHT"), 0.9, 0.9, 0.6)
end

-- Registers the launcher once. Returns nil when LibDataBroker is unavailable:
-- without a collector there is nothing to register into, and that is fine.
function ns.RegisterBroker()
    if broker then return broker end
    local ldb = loadLibrary("LibDataBroker-1.1")
    if not ldb or type(ldb.NewDataObject) ~= "function" then return nil end
    broker = ldb:NewDataObject(BROKER_NAME, {
        type = "launcher",
        icon = BROKER_ICON,
        label = ns.L("ADDON_TITLE"),
        OnClick = onClick,
        OnTooltipShow = onTooltipShow,
    })
    return broker
end

-- The button lib, only when the player asked for it. The frame is still
-- registered while the option is off: a hidden button is part of the minimap
-- scan, so switching the option on later only has to show an existing frame
-- instead of creating one after every collector has already finished.
function ns.ApplyMinimapButton()
    ns.state = ns.state or {}
    if not ns.db then return false end
    local data = ns.RegisterBroker()
    if not data then
        ns.state.launcherReady = false
        return false
    end
    ns.state.launcherReady = true

    local ldbIcon = loadLibrary("LibDBIcon-1.0")
    if not ldbIcon or type(ldbIcon.Register) ~= "function" then
        ns.state.minimapMissing = ns.db.minimapButton and true or false
        return false
    end

    ns.db.icon = ns.db.icon or { hide = false }
    ns.db.icon.hide = not ns.db.minimapButton
    if not iconRegistered then
        local ok = pcall(ldbIcon.Register, ldbIcon, BROKER_NAME, data, ns.db.icon)
        if not ok then
            ns.state.minimapMissing = ns.db.minimapButton and true or false
            return false
        end
        iconRegistered = true
    end
    ns.state.iconReady = true

    if ns.db.minimapButton then
        if type(ldbIcon.Show) == "function" then pcall(ldbIcon.Show, ldbIcon, BROKER_NAME) end
        -- Show the frame itself as well. LibDBIcon shows registered buttons in
        -- its own PLAYER_LOGIN handler, which runs after some collectors have
        -- already recorded button visibility for their scan.
        local button
        if type(ldbIcon.GetMinimapButton) == "function" then
            local ok, found = pcall(ldbIcon.GetMinimapButton, ldbIcon, BROKER_NAME)
            if ok then button = found end
        end
        if button and type(button.Show) == "function" then
            pcall(button.Show, button)
            if type(button.SetAlpha) == "function" then button:SetAlpha(1) end
        end
    elseif type(ldbIcon.Hide) == "function" then
        -- Keep the button registered: LibDBIcon remembers its position, and the
        -- player can bring it back by switching the option on again.
        pcall(ldbIcon.Hide, ldbIcon, BROKER_NAME)
    end
    ns.state.minimapMissing = false
    return true
end

-- Blizzard's addon compartment: a button next to the minimap for every player,
-- even without LibDBIcon or a LibDataBroker collector.
local function compartmentEntry()
    return {
        text = ns.L("ADDON_TITLE"),
        icon = BROKER_ICON,
        notCheckable = true,
        func = function(_, menuInputData)
            if menuInputData and menuInputData.buttonName == "RightButton" then
                if ns.OpenSettings then ns.OpenSettings() end
            elseif ns.UI and ns.UI.Toggle then
                ns.UI.Toggle()
            end
            return true
        end,
        funcOnEnter = function(self)
            if type(GameTooltip) ~= "table" then return end
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:SetText(ns.L("ADDON_TITLE"), 1, 0.82, 0.35)
            local text, _, source = ns.GetStatusText()
            if text then GameTooltip:AddLine(text, 1, 1, 1, true) end
            if source then GameTooltip:AddLine(source, 0.8, 0.8, 0.8, true) end
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(ns.L("BROKER_TIP_CLICK"), 0.9, 0.9, 0.6)
            GameTooltip:AddLine(ns.L("BROKER_TIP_RIGHT"), 0.9, 0.9, 0.6)
            GameTooltip:Show()
        end,
        funcOnLeave = function()
            if ns.HideGameTooltip then ns.HideGameTooltip() end
        end,
    }
end

function ns.RegisterCompartment()
    if compartmentRegistered then return true end
    local compartment = _G.AddonCompartmentFrame
    if not compartment or type(compartment.RegisterAddon) ~= "function" then return false end
    local ok = pcall(compartment.RegisterAddon, compartment, compartmentEntry())
    if not ok then return false end
    if type(compartment.UpdateDisplay) == "function" then pcall(compartment.UpdateDisplay, compartment) end
    compartmentRegistered = true
    return true
end
