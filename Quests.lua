-- Daily state of the Craftsman's Writ quests.
--
-- Every writ is its own daily quest, so one writ can be available while another
-- is already in the log and a third was handed in today. The state shown in the
-- table comes from three places, in this order of trust:
--
--   1. the quest log     - the writ is taken and may already be ready to hand in
--   2. the completion API - the quest is flagged completed for today
--   3. a turn-in we saw  - saved per character with the date, reset at midnight
--
-- The dataset maps every writ item to its quest id, so no title guessing is
-- needed when the client exposes the quest id. Title matching is kept as a
-- fallback for clients whose quest log returns only the title.

local _, ns = ...

local Quests = {}
ns.Quests = Quests

local PREFIXES = {
    "Craftsman's Writ: ",
    "Задание мастера: ",
}

local state = {
    taken = {},
    ready = {},
    done = {},
    scanned = false,
    dirty = true,
}
Quests.state = state

local reverseQuestIds

local function today()
    if type(date) == "function" then
        local ok, value = pcall(date, "%Y-%m-%d")
        if ok and type(value) == "string" then return value end
    end
    return "unknown"
end

-- The turn-in fallback is per character and per day. A daily quest resets with
-- the server day, so keeping a date string is enough; no timestamps are needed.
local function ensureDatabase()
    local db = ns.db
    if type(db) ~= "table" then return nil end
    if type(db.questLog) ~= "table" then db.questLog = {} end
    if type(db.questLog.done) ~= "table" then db.questLog.done = {} end
    local stamp = today()
    if db.questLog.date ~= stamp then
        db.questLog.date = stamp
        db.questLog.done = {}
    end
    return db.questLog
end

local function questIdFor(writId)
    local map = ns.Data and ns.Data.QUEST_IDS
    local id = map and map[writId]
    return ns.SafeNumber(id, nil)
end

local function buildReverseMap()
    local map = ns.Data and ns.Data.QUEST_IDS
    if type(map) ~= "table" then return {} end
    local reverse = {}
    for writId, questId in pairs(map) do
        reverse[questId] = writId
    end
    return reverse
end

local function questWritFromId(questId)
    local id = ns.SafeNumber(questId, nil)
    if not id then return nil end
    if not reverseQuestIds then reverseQuestIds = buildReverseMap() end
    return reverseQuestIds[id]
end

-- Quest log titles end with the item name in the client locale. Data.NAMES is
-- the English fallback; the client cache covers the other locales. No item data
-- is requested from here: a cold cache simply matches on the next log update.
local function titleWrit(title)
    if type(title) ~= "string" then return nil end
    local suffix
    for index = 1, #PREFIXES do
        local prefix = PREFIXES[index]
        if title:sub(1, #prefix) == prefix then
            suffix = title:sub(#prefix + 1)
            break
        end
    end
    if not suffix then return nil end
    suffix = ns.NormalizeSearch(suffix)
    local writs = ns.Data and ns.Data.WRITS or {}
    for index = 1, #writs do
        local writId = writs[index][1]
        local fallback = ns.Data.NAMES and ns.Data.NAMES[writId]
        if fallback and ns.NormalizeSearch(fallback) == suffix then return writId end
        local info = ns.GetItemInfo(writId)
        if info and ns.NormalizeSearch(info.name) == suffix then return writId end
    end
    return nil
end

local function scanQuestLog()
    local taken, ready = {}, {}
    local readable = false
    if type(GetNumQuestLogEntries) ~= "function" or type(GetQuestLogTitle) ~= "function" then
        return taken, ready, readable
    end
    local ok, numEntries = pcall(GetNumQuestLogEntries)
    if not ok then return taken, ready, readable end
    local total = ns.SafeNumber(numEntries, 0)
    for index = 1, total do
        local entryOk, title, _, _, isHeader, _, isComplete, _, questId = pcall(GetQuestLogTitle, index)
        if entryOk and title and not isHeader then
            readable = true
            local writId = questWritFromId(questId) or titleWrit(title)
            if writId then
                if isComplete then
                    ready[writId] = true
                else
                    taken[writId] = true
                end
            end
        end
    end
    return taken, ready, readable
end

local function completionFunction()
    if type(C_QuestLog) == "table" and type(C_QuestLog.IsQuestFlaggedCompleted) == "function" then
        return C_QuestLog.IsQuestFlaggedCompleted
    end
    if type(IsQuestFlaggedCompleted) == "function" then
        return IsQuestFlaggedCompleted
    end
    return nil
end

-- Merges every source into one state table. Cheap enough to run on every quest
-- update: 150 flag checks, no item queries and no saved data writes.
function Quests.Refresh()
    local database = ensureDatabase()
    local taken, ready, logReadable = scanQuestLog()
    local done = {}
    local completion = completionFunction()
    local completionReadable = false
    local questIds = ns.Data and ns.Data.QUEST_IDS or {}

    if database then
        for writId in pairs(database.done) do
            done[writId] = true
        end
    end
    for writId, questId in pairs(questIds) do
        if completion then
            local ok, flagged = pcall(completion, questId)
            if ok then
                completionReadable = true
                if flagged then done[writId] = true end
            end
        end
    end

    -- A writ already flagged today must not also look taken; the log can still
    -- hold the quest for a moment while the turn-in is being processed.
    for writId in pairs(done) do
        taken[writId] = nil
        ready[writId] = nil
    end

    state.taken = taken
    state.ready = ready
    state.done = done
    state.scanned = logReadable or completionReadable
    state.dirty = false

    if ns.RebuildViews then ns.RebuildViews() end
end

-- One state per writ: available, taken, ready, done or unknown. "available"
-- only exists when the dataset knows the quest id, otherwise the addon would be
-- claiming knowledge it does not have.
function Quests.GetState(writId)
    if state.done[writId] then return "done" end
    if state.ready[writId] then return "ready" end
    if state.taken[writId] then return "taken" end
    if not state.scanned then return "unknown" end
    if questIdFor(writId) then return "available" end
    return "unknown"
end

function Quests.Label(stateKey)
    return ns.L("QUEST_" .. string.upper(stateKey or "unknown"))
end

function Quests.Rank(stateKey)
    if stateKey == "available" then return 1 end
    if stateKey == "taken" then return 2 end
    if stateKey == "ready" then return 3 end
    if stateKey == "done" then return 4 end
    return 5
end

function Quests.ShowTooltip(owner, stateKey)
    if type(GameTooltip) ~= "table" then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(ns.L("QUEST_TITLE"), 1, 1, 1)
    GameTooltip:AddLine(ns.L("QUEST_TIP_" .. string.upper(stateKey or "unknown")), 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
end

-- QUEST_TURNED_IN is not present on every client. When it is, remembering the
-- id here makes the state survive a reload even if the completion API is absent.
local function rememberTurnIn(questId)
    local writId = questWritFromId(questId)
    if not writId then return end
    local database = ensureDatabase()
    if database then database.done[writId] = true end
    state.done[writId] = true
    state.taken[writId] = nil
    state.ready[writId] = nil
    state.dirty = true
end

-- Quest events arrive in bursts (accept, log update, complete). One refresh per
-- burst is enough, and the window is not redrawn between them.
function Quests.Invalidate(delay)
    if state.refreshPending then return end
    state.refreshPending = true
    local function run()
        state.refreshPending = false
        Quests.Refresh()
        if ns.UI and ns.UI.IsShown and ns.UI.IsShown() then
            ns.UI.Render()
        end
    end
    if not ns.Schedule(delay or 0.2, run) then run() end
end

function Quests.Ensure()
    if not state.scanned or state.dirty then
        Quests.Refresh()
    end
end

local eventFrame = CreateFrame("Frame")
ns.questEventFrame = eventFrame
local EVENTS = {
    "QUEST_LOG_UPDATE",
    "QUEST_ACCEPTED",
    "QUEST_FINISHED",
    "QUEST_TURNED_IN",
    "PLAYER_ENTERING_WORLD",
}
for index = 1, #EVENTS do
    pcall(eventFrame.RegisterEvent, eventFrame, EVENTS[index])
end
eventFrame:SetScript("OnEvent", function(_, event, arg1)
    if event == "QUEST_TURNED_IN" then
        rememberTurnIn(arg1)
    end
    Quests.Invalidate(event == "PLAYER_ENTERING_WORLD" and 0.5 or 0.2)
end)
