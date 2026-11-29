-- Forever-safe helpers. Combat values can be "secret" on WoW Forever: they can be
-- passed around and displayed, but arithmetic/comparison raises a Lua error.
-- Always gate math behind issecretvalue().

local _, ns = ...

function ns.IsSecret(value)
    return type(issecretvalue) == "function" and issecretvalue(value) and true or false
end

function ns.SafeNumber(value, fallback)
    if ns.IsSecret(value) then return fallback end
    local number = tonumber(value)
    if number == nil then return fallback end
    return number
end

function ns.SafePercent(current, maximum)
    if ns.IsSecret(current) or ns.IsSecret(maximum) then return nil end
    local c = tonumber(current)
    local m = tonumber(maximum)
    if not c or not m or m <= 0 then return nil end
    return (c / m) * 100
end

-- Lua 5.1 string.lower only folds ASCII. Item and quest names are displayed in
-- the client locale, so Russian has to be folded by hand or "ЭЛИКСИР" would
-- never match "эликсир". The map is built from two UTF-8 strings instead of
-- byte ranges: Cyrillic uppercase lives in two different byte blocks.
local UPPER_CYRILLIC = "АБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯ"
local LOWER_CYRILLIC = "абвгдеёжзийклмнопрстуфхцчшщъыьэюя"

local function utf8CharAt(text, index)
    local byte = text:byte(index)
    if not byte then return nil, index end
    if byte < 0x80 then return text:sub(index, index), index + 1 end
    if byte < 0xE0 then return text:sub(index, index + 1), index + 2 end
    if byte < 0xF0 then return text:sub(index, index + 2), index + 3 end
    return text:sub(index, index + 3), index + 4
end

local cyrillicLower = {}
do
    local upperIndex, lowerIndex = 1, 1
    while upperIndex <= #UPPER_CYRILLIC do
        local upper, nextUpper = utf8CharAt(UPPER_CYRILLIC, upperIndex)
        local lower, nextLower = utf8CharAt(LOWER_CYRILLIC, lowerIndex)
        if not upper or not lower then break end
        cyrillicLower[upper] = lower
        upperIndex, lowerIndex = nextUpper, nextLower
    end
end

function ns.UTF8Lower(text)
    text = tostring(text or "")
    local out = {}
    local index = 1
    while index <= #text do
        local char, nextIndex = utf8CharAt(text, index)
        if not char then break end
        local mapped = cyrillicLower[char]
        if mapped then
            out[#out + 1] = mapped
        else
            local byte = char:byte()
            if byte >= 65 and byte <= 90 then
                out[#out + 1] = string.char(byte + 32)
            else
                out[#out + 1] = char
            end
        end
        index = nextIndex
    end
    return table.concat(out)
end

-- One normalization for both sides of every search: lower case and no outer
-- spaces. Substring matching stays plain-text (never a Lua pattern).
function ns.NormalizeSearch(text)
    local lower = ns.UTF8Lower(text)
    return (lower:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Realm APIs can return an empty string on Forever. Never key saved data by an
-- unguarded realm name: fall back to a stable literal.
function ns.RealmKey()
    local realm = type(GetRealmName) == "function" and GetRealmName() or "Forever"
    if not realm or realm == "" then realm = "Forever" end
    return realm
end

function ns.CharacterKey()
    local name = type(UnitName) == "function" and UnitName("player") or nil
    if not name or name == "" then name = "Unknown" end
    return name .. "-" .. ns.RealmKey()
end

function ns.Round(value, decimals)
    local number = ns.SafeNumber(value, 0)
    local factor = 10 ^ (decimals or 0)
    return math.floor(number * factor + 0.5) / factor
end

function ns.FormatNumber(value)
    local number = ns.SafeNumber(value, nil)
    if number == nil then return "—" end
    if number >= 1e6 then return ("%.2fM"):format(number / 1e6) end
    if number >= 1e3 then return ("%.1fK"):format(number / 1e3) end
    return tostring(math.floor(number))
end

-- Copper to "1g 29s 99c". Plain text on purpose: the table has to stay aligned
-- and readable at a glance, so coin icons are not used here.
function ns.MoneyString(copper, emptyText)
    local number = ns.SafeNumber(copper, nil)
    if number == nil then return emptyText or "—" end
    number = math.floor(number + 0.5)
    if number <= 0 then return emptyText or "—" end
    local gold = math.floor(number / 10000)
    local silver = math.floor(number / 100) % 100
    local cops = number % 100
    if gold > 0 then
        return ("%dg %02ds %02dc"):format(gold, silver, cops)
    end
    if silver > 0 then
        return ("%ds %02dc"):format(silver, cops)
    end
    return ("%dc"):format(cops)
end

function ns.TimeString()
    if type(date) == "function" then
        local ok, text = pcall(date, "%H:%M:%S")
        if ok and type(text) == "string" then return text end
    end
    return "?"
end

-- C_Timer can be missing very early during login; callers treat scheduling as
-- best effort and simply recompute on the next event if it is unavailable.
function ns.Schedule(delay, callback)
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
        C_Timer.After(delay, callback)
        return true
    end
    return false
end

local function getItemInfoFunction()
    if type(C_Item) == "table" and type(C_Item.GetItemInfo) == "function" then
        return C_Item.GetItemInfo
    end
    if type(GetItemInfo) == "function" then
        return GetItemInfo
    end
    return nil
end

-- Returns a small table, or nil while the client has not loaded this item yet.
-- Item info is not guaranteed on Forever right after login: callers count nil as
-- "pending" and retry once the client has the data.
function ns.GetItemInfo(linkOrID)
    if linkOrID == nil then return nil end
    local getInfo = getItemInfoFunction()
    if not getInfo then return nil end
    local ok, name, link, quality, itemLevel = pcall(getInfo, linkOrID)
    if not ok or type(name) ~= "string" then return nil end
    return {
        name = name,
        link = type(link) == "string" and link or nil,
        quality = ns.SafeNumber(quality, 1),
        itemLevel = ns.SafeNumber(itemLevel, 0),
    }
end

-- Requests the item data so GetItemInfo can answer on a later tick.
function ns.RequestItemData(itemID)
    local id = ns.SafeNumber(itemID, nil)
    if not id then return end
    id = math.floor(id)
    if type(C_Item) == "table" and type(C_Item.RequestLoadItemDataByID) == "function" then
        pcall(C_Item.RequestLoadItemDataByID, id)
        return
    end
    if type(Item) == "table" and type(Item.CreateFromItemID) == "function" then
        local ok, item = pcall(Item.CreateFromItemID, Item, id)
        if ok and type(item) == "table" and type(item.ContinueOnItemLoad) == "function" then
            pcall(item.ContinueOnItemLoad, item, function() end)
        end
        return
    end
    if type(GetItemInfo) == "function" then
        pcall(GetItemInfo, id)
    end
end

-- Name and link for one item id. The client is authoritative (it localizes),
-- the static dataset only keeps the table readable while the cache is cold.
function ns.ItemName(itemID)
    local info = ns.GetItemInfo(itemID)
    if info then return info.name, info.link end
    ns.RequestItemData(itemID)
    local data = ns.Data and ns.Data.NAMES
    local fallback = data and data[itemID]
    if fallback then return fallback, nil end
    return ns.L("UNKNOWN_ITEM", itemID), nil
end

-- Item tooltips are optional everywhere: a missing API must never break a row.
function ns.ShowItemTooltip(owner, itemID)
    if type(GameTooltip) ~= "table" then return end
    local _, link = ns.ItemName(itemID)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    local shown = false
    if type(link) == "string" and type(GameTooltip.SetHyperlink) == "function" then
        local ok = pcall(GameTooltip.SetHyperlink, GameTooltip, link)
        shown = ok and true or false
    end
    if not shown and type(GameTooltip.SetItemByID) == "function" then
        local ok = pcall(GameTooltip.SetItemByID, GameTooltip, itemID)
        shown = ok and true or false
    end
    if not shown then
        GameTooltip:SetText((ns.ItemName(itemID)), 1, 1, 1)
    end
    GameTooltip:Show()
end

function ns.HideGameTooltip()
    if type(GameTooltip) == "table" then GameTooltip:Hide() end
end
