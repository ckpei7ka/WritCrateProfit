-- Pricing model. Reads every price once per refresh, then builds the two row
-- lists the window renders. Nothing is written to saved variables: prices are
-- another addon's data and must be re-read after every scan.

local _, ns = ...

ns.state = ns.state or {}
ns.state.prices = ns.state.prices or {}
ns.state.used = ns.state.used or {}

local function priceOf(itemID)
    local cached = ns.state.prices[itemID]
    if cached ~= nil then
        if cached == false then return nil end
        return cached
    end
    local info = ns.GetItemInfo(itemID)
    local price = ns.LookupPrice(ns.db.source, info and info.link or nil, itemID, ns.state.used)
    if price then
        ns.state.prices[itemID] = price
    else
        ns.state.prices[itemID] = false
    end
    return price
end

local function lowerName(itemID)
    local name = ns.ItemName(itemID)
    if type(name) ~= "string" then return "" end
    return name:lower()
end

-- Search matching is case- and locale-insensitive: string.lower only folds
-- ASCII, so Russian item names go through ns.NormalizeSearch instead. Names are
-- cached until the client item cache fills in, otherwise every keystroke would
-- normalize the same 450 strings again.
local function normalizedName(itemID)
    local cache = ns.state.searchNames
    if not cache then
        cache = {}
        ns.state.searchNames = cache
    end
    local cached = cache[itemID]
    if cached then return cached end
    local name = ns.ItemName(itemID)
    if type(name) ~= "string" then return nil end
    local normalized = ns.NormalizeSearch(name)
    cache[itemID] = normalized
    return normalized
end

local function itemMatches(itemID, query)
    if not itemID then return false end
    if query.id and itemID == query.id then return true end
    if query.text == "" then return false end
    local name = normalizedName(itemID)
    return name ~= nil and name:find(query.text, 1, true) ~= nil
end

local function writMatchesSearch(row, query)
    if query.text == "" and not query.id then return true end
    if itemMatches(row.writ, query) or itemMatches(row.item, query) then return true end
    -- Tier names are searchable too ("artisan"/"искусник"), so the table can be
    -- narrowed by rank with the search box alone.
    if query.text ~= "" and ns.TierLabel and row.tier then
        local label = ns.NormalizeSearch(ns.TierLabel(row.tier) or "")
        if label ~= "" and label:find(query.text, 1, true) then return true end
    end
    return false
end

local function crateMatchesSearch(row, query)
    if query.text == "" and not query.id then return true end
    if itemMatches(row.box, query) then return true end
    local options = row.options or {}
    for index = 1, #options do
        if itemMatches(options[index].item, query) then return true end
    end
    return false
end

local function currentQuery()
    local text = ns.NormalizeSearch(ns.view.search or "")
    local id = ns.SafeNumber(ns.view.searchItem, nil)
    if not id and text ~= "" then
        local digits = text:match("^%d+$")
        if digits then id = tonumber(digits) end
    end
    return { text = text, id = id }
end

-- Turn-in place: the client locale decides between the English and the Russian
-- strings the dataset holds; a missing translation falls back to English.
local function localizedPair(english, russian)
    if ns.language == "ru" and type(russian) == "string" and russian ~= "" then return russian end
    if type(english) == "string" and english ~= "" then return english end
    return nil
end

function ns.GetTurnin(itemID)
    local table_ = ns.Data and ns.Data.TURNIN
    local entry = table_ and table_[itemID]
    if not entry then return nil end
    local npc = localizedPair(entry[1], entry[2])
    local zone = localizedPair(entry[3], entry[4])
    local coords = entry[5]
    if not npc and not zone then return nil end
    local sortText = ((zone or "") .. " " .. (npc or "")):lower()
    return { npc = npc, zone = zone, coords = coords, sortText = sortText }
end


-- Profession of one writ, as a translated label ("Alchemy"/"Алхимия").
function ns.ProfessionLabel(profession)
    if not profession then return nil end
    return ns.L("PROF_" .. string.upper(profession))
end

-- Rank of the writ ("journeyman"/"expert"/"artisan"): the client only shows it
-- inside the English tooltip, so the translated label lives here.
function ns.TierLabel(tier)
    if not tier then return nil end
    return ns.L("TIER_" .. string.upper(tier))
end

-- Position of a tier in the rank order; unknown tiers sort after the known ones.
function ns.TierRank(tier)
    local order = ns.Data and ns.Data.TIER_ORDER or {}
    for index = 1, #order do
        if order[index] == tier then return index end
    end
    return #order + 1
end

-- Reputation one turn-in pays (both supply factions pay the same amount).
function ns.WritReputation(writId)
    local table_ = ns.Data and ns.Data.WRIT_REP
    return table_ and table_[writId] or nil
end

function ns.WritTier(writId)
    local table_ = ns.Data and ns.Data.WRIT_TIER
    return table_ and table_[writId] or nil
end

local function buildWritRows()
    local data = ns.Data and ns.Data.WRITS or {}
    local rows = {}
    for index = 1, #data do
        local entry = data[index]
        local writId, itemId = entry[1], entry[2]
        local writPrice = priceOf(writId)
        local itemPrice = priceOf(itemId)
        local sum
        if writPrice and itemPrice then sum = writPrice + itemPrice end
        rows[#rows + 1] = {
            writ = writId,
            item = itemId,
            prof = entry[3],
            tier = ns.WritTier(writId),
            rep = ns.WritReputation(writId),
            writPrice = writPrice,
            itemPrice = itemPrice,
            sum = sum,
        }
    end
    ns.state.allWritRows = rows
end

local function buildCrateRows()
    local data = ns.Data and ns.Data.CRATES or {}
    local rows = {}
    for index = 1, #data do
        local entry = data[index]
        local boxId = entry[1]
        local fill = entry[2]
        local boxPrice = priceOf(boxId)
        local options = {}
        local cheapestIndex, cheapestTotal
        for optionIndex = 1, #fill do
            local bundle = fill[optionIndex]
            local itemId, qty = bundle[1], bundle[2]
            local unit = priceOf(itemId)
            local total
            if unit then total = unit * qty end
            local sum
            if boxPrice and total then sum = boxPrice + total end
            options[#options + 1] = {
                item = itemId,
                qty = qty,
                unit = unit,
                total = total,
                sum = sum,
            }
            if sum and (cheapestTotal == nil or sum < cheapestTotal) then
                cheapestIndex, cheapestTotal = optionIndex, sum
            end
        end
        rows[#rows + 1] = {
            box = boxId,
            boxPrice = boxPrice,
            options = options,
            cheapest = cheapestIndex,
            cheapestTotal = cheapestTotal,
            -- Trade Obligations the crate pays. nil when no source confirms it.
            obligations = ns.Data and ns.Data.CRATE_PAYOUT and ns.Data.CRATE_PAYOUT[boxId] or nil,
        }
    end
    ns.state.allCrateRows = rows
end

-- Filter and sort ------------------------------------------------------------
-- Both live in memory only: a reload starts from the default name order.

ns.view = ns.view or {
    writs = { key = "name", dir = 1 },
    crates = { key = "name", dir = 1 },
    profession = nil,
    tier = nil,
    quest = nil,
    -- Crates tab has its own filter; the profession/quest filters do not apply
    -- there, because a crate is not tied to a profession.
    crateFilter = nil,
    search = "",
    searchItem = nil,
}

local function writSortValue(row, key)
    if key == "name" then return lowerName(row.writ) end
    if key == "quest" then
        local stateKey = ns.Quests and ns.Quests.GetState(row.writ) or "unknown"
        return ns.Quests and ns.Quests.Rank(stateKey) or 5
    end
    if key == "turnin" then
        local turnin = ns.GetTurnin(row.writ)
        return turnin and turnin.sortText or nil
    end
    if key == "prof" then return ns.ProfessionLabel(row.prof) end
    if key == "tier" then return ns.TierRank(row.tier) end
    return row[key]
end

local function crateSortValue(row, key)
    if key == "name" then return lowerName(row.box) end
    local option = row.options and row.options[row.cheapest or 1]
    if key == "fillName" then
        if not option then return nil end
        return lowerName(option.item)
    end
    if key == "fillTotal" then
        return option and option.total or nil
    end
    if key == "fillSum" then
        return option and option.sum or nil
    end
    return row[key]
end

-- Values a column can be sorted by, in column order, per tab.
ns.SORT_KEYS = {
    writs = { "name", "tier", "writPrice", "itemPrice", "sum", "quest", "turnin" },
    crates = { "name", "boxPrice", "fillName", "fillTotal", "fillSum", "obligations" },
}

-- Sorts one list in place. Rows without a value always go last; equal values
-- keep a stable name order so the table never looks shuffled.
local function sortRows(rows, view, getValue, nameValue)
    local key = view.key or "name"
    local dir = view.dir or 1
    table.sort(rows, function(left, right)
        local a, b = getValue(left, key), getValue(right, key)
        if type(a) == "string" then a = a:lower() end
        if type(b) == "string" then b = b:lower() end
        if a ~= nil and b ~= nil then
            if a ~= b then
                if dir > 0 then return a < b end
                return a > b
            end
        elseif a == nil and b ~= nil then
            return false
        elseif b == nil and a ~= nil then
            return true
        end
        return nameValue(left) < nameValue(right)
    end)
end

local function writName(row) return lowerName(row.writ) end
local function crateName(row) return lowerName(row.box) end

-- Crates tab filter. "cheapest" keeps every crate on purpose: the renderer then
-- shows only the cheapest bundle, which is a cheaper table, not a shorter one.
local function crateMatchesFilter(row, filter)
    if not filter or filter == "cheapest" then return true end
    local option = row.options and row.options[row.cheapest or 1]
    local priced = row.boxPrice ~= nil and option ~= nil and option.total ~= nil
    if filter == "priced" then return priced end
    if filter == "unpriced" then return not priced end
    if filter == "obligations" then return row.obligations ~= nil end
    if filter == "noobligations" then return row.obligations == nil end
    return true
end

function ns.RebuildViews()
    local profession = ns.view.profession
    local tier = ns.view.tier
    local questFilter = ns.view.quest
    local crateFilter = ns.view.crateFilter
    local query = currentQuery()
    local allWrits = ns.state.allWritRows or {}
    local writs = {}
    for index = 1, #allWrits do
        local row = allWrits[index]
        local keep = (not profession or row.prof == profession) and
            (not tier or row.tier == tier) and
            writMatchesSearch(row, query)
        if keep and questFilter then
            local stateKey = ns.Quests and ns.Quests.GetState(row.writ) or "unknown"
            keep = stateKey == questFilter
        end
        if keep then
            writs[#writs + 1] = row
        end
    end
    sortRows(writs, ns.view.writs, writSortValue, writName)
    ns.state.writRows = writs
    ns.state.writShown = #writs
    ns.state.writTotal = #allWrits

    local allCrates = ns.state.allCrateRows or {}
    local crates = {}
    for index = 1, #allCrates do
        local row = allCrates[index]
        if crateMatchesSearch(row, query) and crateMatchesFilter(row, crateFilter) then
            crates[#crates + 1] = row
        end
    end
    sortRows(crates, ns.view.crates, crateSortValue, crateName)
    ns.state.crateRows = crates
    ns.state.crateShown = #crates
    ns.state.crateTotal = #allCrates
end

-- Click on a column header: same column flips direction, another column starts
-- ascending with itself.
function ns.ToggleSort(tab, key)
    local view = ns.view[tab]
    if not view or not key then return end
    if view.key == key then
        view.dir = (view.dir == 1) and -1 or 1
    else
        view.key, view.dir = key, 1
    end
    ns.RebuildViews()
    if ns.UI and ns.UI.Render then ns.UI.Render() end
end

function ns.ResetSort(tab)
    local view = ns.view[tab]
    if not view then return end
    view.key, view.dir = "name", 1
    ns.RebuildViews()
    if ns.UI and ns.UI.Render then ns.UI.Render() end
end

function ns.SetProfessionFilter(profession)
    ns.view.profession = profession
    ns.RebuildViews()
    if ns.UI and ns.UI.Render then ns.UI.Render() end
end

function ns.GetProfessionFilter()
    return ns.view.profession
end

-- Quest state filter for the writs tab. nil means "every state".
function ns.SetQuestFilter(stateKey)
    ns.view.quest = stateKey
    ns.RebuildViews()
    if ns.UI and ns.UI.Render then ns.UI.Render() end
end

function ns.GetQuestFilter()
    return ns.view.quest
end

-- Tier filter for the writs tab. nil means "every tier".
function ns.SetTierFilter(tier)
    ns.view.tier = tier
    ns.RebuildViews()
    if ns.UI and ns.UI.Render then ns.UI.Render() end
end

function ns.GetTierFilter()
    return ns.view.tier
end

-- Crates tab filter: nil = every crate; see crateMatchesFilter for the keys.
function ns.SetCrateFilter(filter)
    ns.view.crateFilter = filter
    ns.RebuildViews()
    if ns.UI and ns.UI.Render then ns.UI.Render() end
end

function ns.GetCrateFilter()
    return ns.view.crateFilter
end

-- One search term for both tabs. text is what the player typed; itemID is set
-- when an item was Shift-clicked into the box and keeps the match exact even if
-- the client name is not loaded yet.
function ns.SetSearch(text, itemID)
    ns.view.search = type(text) == "string" and text or ""
    ns.view.searchItem = ns.SafeNumber(itemID, nil)
    ns.RebuildViews()
    if ns.UI and ns.UI.Render then ns.UI.Render() end
end

function ns.GetSearch()
    return ns.view.search, ns.view.searchItem
end

-- True when something narrows the writs table; the filter button uses it to
-- show that a filter is active.
function ns.HasWritFilters()
    return ns.view.profession ~= nil or ns.view.tier ~= nil or ns.view.quest ~= nil or
        (ns.view.search or "") ~= "" or ns.view.searchItem ~= nil
end

-- Same question for the crates tab, where the profession and quest filters are
-- not used: only the crate filter and the shared search narrow that table.
function ns.HasCrateFilters()
    return ns.view.crateFilter ~= nil or
        (ns.view.search or "") ~= "" or ns.view.searchItem ~= nil
end

function ns.GetSort(tab)
    return ns.view[tab]
end

-- Counts the prices the refresh managed to read, for the status line.
local function countKnown()
    local known, total = 0, 0
    local seen = {}
    local function visit(itemID)
        if not itemID or seen[itemID] then return end
        seen[itemID] = true
        total = total + 1
        local price = ns.state.prices[itemID]
        if price and price ~= false then known = known + 1 end
    end
    local writs = ns.Data and ns.Data.WRITS or {}
    for index = 1, #writs do
        visit(writs[index][1])
        visit(writs[index][2])
    end
    local crates = ns.Data and ns.Data.CRATES or {}
    for index = 1, #crates do
        visit(crates[index][1])
        local fill = crates[index][2]
        for optionIndex = 1, #fill do
            visit(fill[optionIndex][1])
        end
    end
    ns.state.knownPrices = known
    ns.state.totalPrices = total
end

-- True while the client has not loaded every item yet: the window retries once
-- after a short delay instead of leaving rows blank forever.
local function countPendingItems()
    local pending = 0
    local seen = {}
    local function visit(itemID)
        if not itemID or seen[itemID] then return end
        seen[itemID] = true
        if not ns.GetItemInfo(itemID) then pending = pending + 1 end
    end
    local writs = ns.Data and ns.Data.WRITS or {}
    for index = 1, #writs do
        visit(writs[index][1])
        visit(writs[index][2])
    end
    local crates = ns.Data and ns.Data.CRATES or {}
    for index = 1, #crates do
        visit(crates[index][1])
        local fill = crates[index][2]
        for optionIndex = 1, #fill do
            visit(fill[optionIndex][1])
        end
    end
    ns.state.pendingItems = pending
end

-- How many times one refresh may retry while the client is still loading item
-- data. A bounded number matters: an item the client will never cache (server
-- removed it) must not turn into an endless timer loop.
local MAX_PENDING_RETRIES = 3

function ns.RefreshPrices()
    ns.state.prices = {}
    ns.state.used = {}
    ns.state.retryCount = 0
    ns.state.stamp = ns.TimeString()
    buildWritRows()
    buildCrateRows()
    ns.RebuildViews()
    countKnown()
    countPendingItems()
    if ns.UI and ns.UI.Render then ns.UI.Render() end
    if ns.UI and ns.UI.UpdateStatus then ns.UI.UpdateStatus() end
    ns.state.pendingItems = ns.state.pendingItems or 0
    if ns.state.pendingItems > 0 then ns.ScheduleItemRetry() end
    return true
end

-- Re-reads prices once item data arrives, at most MAX_PENDING_RETRIES times per
-- refresh. Safe to call when the window is closed: it does nothing then.
function ns.ScheduleItemRetry()
    if (ns.state.pendingItems or 0) <= 0 then return end
    if ns.state.retryScheduled then return end
    if not (ns.UI and ns.UI.IsShown and ns.UI.IsShown()) then return end
    ns.state.retryScheduled = true
    ns.Schedule(1.5, function()
        ns.state.retryScheduled = false
        if not (ns.UI and ns.UI.IsShown and ns.UI.IsShown()) then return end
        ns.state.retryCount = (ns.state.retryCount or 0) + 1
        if ns.state.retryCount > MAX_PENDING_RETRIES then return end
        local count = ns.state.retryCount
        ns.RefreshPrices()
        ns.state.retryCount = count
    end)
end

-- Called when the window opens: reuse a recent result, otherwise read prices.
function ns.EnsurePrices()
    if ns.state.writRows and ns.state.crateRows then
        if ns.db and ns.db.refreshOnOpen then ns.RefreshPrices() end
        return
    end
    ns.RefreshPrices()
end

function ns.GetStatusText()
    if not ns.HasPriceSource(ns.db and ns.db.source) then
        return ns.L("NO_SOURCE"), false
    end
    local known = ns.state.knownPrices or 0
    local total = ns.state.totalPrices or 0
    local source = ns.DescribeSource(ns.db and ns.db.source, ns.state.used)
    return ns.L("STATUS_UPDATED", ns.state.stamp or "—", known, total), true, source
end

function ns.GetSourceText()
    return ns.DescribeSource(ns.db and ns.db.source, ns.state.used)
end
