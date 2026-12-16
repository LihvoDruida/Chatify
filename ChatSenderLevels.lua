local _, ns = ...
local Chatify = ns.Chatify or LibStub("AceAddon-3.0"):GetAddon("Chatify")
local Module = Chatify:NewModule("SenderLevels", "AceEvent-3.0")

-- Character level next to the sender's name.
--
-- Chat events do not carry the sender's level, and no client API returns the
-- level for an arbitrary GUID. Levels are therefore collected from what the
-- client already knows: the group, the guild roster, the friends list, /who
-- results and units the player sees (target, mouseover, focus, nameplates).
-- A sender with no known level is shown unchanged.

local levels = {}
local levelCount = 0
local MAX_ENTRIES = 4000
local SCAN_DELAY = 1
local scanPending = {}

local function DB()
    if Chatify and Chatify.db and Chatify.db.profile then return Chatify.db.profile end
    return ns.db
end

local function Enabled()
    local db = DB()
    return db and db.senderLevel == true
end

local function Readable(value)
    if type(ns.IsProtectedChatValue) == "function" and ns.IsProtectedChatValue(value) then return false end
    if type(ns.CanAccessChatValue) == "function" and not ns.CanAccessChatValue(value) then return false end
    return true
end

local function SafeString(value)
    if not Readable(value) or type(value) ~= "string" or value == "" then return nil end
    return value
end

local function SafeLevel(value)
    if not Readable(value) or type(value) ~= "number" then return nil end
    if value < 1 or value > 1000 or value % 1 ~= 0 then return nil end
    return value
end

local myRealm
local function MyRealm()
    if myRealm then return myRealm end
    local realm
    if type(GetNormalizedRealmName) == "function" then
        local ok, value = pcall(GetNormalizedRealmName)
        realm = ok and SafeString(value) or nil
    end
    if not realm and type(GetRealmName) == "function" then
        local ok, value = pcall(GetRealmName)
        realm = ok and SafeString(value) or nil
        realm = realm and realm:gsub("[%s%-]", "") or nil
    end
    myRealm = realm and realm:lower() or nil
    return myRealm or ""
end

local function IsForever()
    return type(ns.IsForeverClient) == "function" and ns.IsForeverClient()
end

-- One key per character: "name-realm" in lower case, with the realm written the
-- way player links write it (no spaces or dashes). Forever has no realms; its
-- names go through the same normaliser player links use.
local function LevelKey(name, realm)
    name = SafeString(name)
    if not name then return nil end
    if IsForever() then
        local normalized = type(ns.NormalizePlayerNameCompat) == "function" and ns.NormalizePlayerNameCompat(name) or name
        normalized = SafeString(normalized)
        return normalized and normalized:gsub("%s+", ""):lower() or nil
    end
    local base, linkedRealm = name:match("^([^%-]+)%-(.+)$")
    if base then name, realm = base, linkedRealm end
    realm = SafeString(realm)
    realm = realm and realm:gsub("[%s%-]", ""):lower() or MyRealm()
    return name:lower() .. "-" .. realm
end

local function Remember(name, realm, level)
    level = SafeLevel(level)
    local key = level and LevelKey(name, realm)
    if not key then return end
    if levels[key] == nil then
        if levelCount >= MAX_ENTRIES then
            levels = {}
            levelCount = 0
        end
        levelCount = levelCount + 1
    end
    levels[key] = level
end

function ns.GetKnownSenderLevel(name)
    local key = LevelKey(name)
    return key and levels[key] or nil
end

local function RememberUnit(unit)
    if type(UnitExists) ~= "function" or type(UnitName) ~= "function" or type(UnitLevel) ~= "function" then return end
    local ok, exists = pcall(UnitExists, unit)
    if not ok or not Readable(exists) or not exists then return end
    if type(UnitIsPlayer) == "function" then
        local okPlayer, isPlayer = pcall(UnitIsPlayer, unit)
        if not okPlayer or not Readable(isPlayer) or not isPlayer then return end
    end
    local okName, name, realm = pcall(UnitName, unit)
    local okLevel, level = pcall(UnitLevel, unit)
    if okName and okLevel then Remember(name, realm, level) end
end

local function ScanGroup()
    RememberUnit("player")
    for i = 1, 4 do RememberUnit("party" .. i) end
    local inRaid = type(IsInRaid) == "function" and IsInRaid()
        or type(GetNumRaidMembers) == "function" and (GetNumRaidMembers() or 0) > 0
    if inRaid then
        for i = 1, 40 do RememberUnit("raid" .. i) end
    end
end

local function ScanGuild()
    if type(GetNumGuildMembers) ~= "function" or type(GetGuildRosterInfo) ~= "function" then return end
    local ok, count = pcall(GetNumGuildMembers)
    if not ok or type(count) ~= "number" then return end
    for i = 1, math.min(count, 2000) do
        local okInfo, name, _, _, level = pcall(GetGuildRosterInfo, i)
        if okInfo then Remember(name, nil, level) end
    end
end

local function ScanFriends()
    local list = _G.C_FriendList
    if type(list) == "table" and type(list.GetNumFriends) == "function" and type(list.GetFriendInfoByIndex) == "function" then
        local ok, count = pcall(list.GetNumFriends)
        if not ok or type(count) ~= "number" then return end
        for i = 1, count do
            local okInfo, info = pcall(list.GetFriendInfoByIndex, i)
            if okInfo and type(info) == "table" then Remember(info.name, nil, info.level) end
        end
    elseif type(GetNumFriends) == "function" and type(GetFriendInfo) == "function" then
        local ok, count = pcall(GetNumFriends)
        if not ok or type(count) ~= "number" then return end
        for i = 1, count do
            local okInfo, name, level = pcall(GetFriendInfo, i)
            if okInfo then Remember(name, nil, level) end
        end
    end
end

local function ScanWho()
    local list = _G.C_FriendList
    if type(list) == "table" and type(list.GetNumWhoResults) == "function" and type(list.GetWhoInfo) == "function" then
        local ok, count = pcall(list.GetNumWhoResults)
        if not ok or type(count) ~= "number" then return end
        for i = 1, count do
            local okInfo, info = pcall(list.GetWhoInfo, i)
            if okInfo and type(info) == "table" then Remember(info.fullName, nil, info.level) end
        end
    elseif type(GetNumWhoResults) == "function" and type(GetWhoInfo) == "function" then
        local ok, count = pcall(GetNumWhoResults)
        if not ok or type(count) ~= "number" then return end
        for i = 1, count do
            local okInfo, name, _, level = pcall(GetWhoInfo, i)
            if okInfo then Remember(name, nil, level) end
        end
    end
end

local scanners = { group = ScanGroup, guild = ScanGuild, friends = ScanFriends, who = ScanWho }

-- Roster events arrive in bursts (a big guild fires GUILD_ROSTER_UPDATE often);
-- scan each source at most once per second.
local function RequestScan(source)
    if not Enabled() or scanPending[source] then return end
    local scan = scanners[source]
    if type(ns.SafeAfter) ~= "function" then
        pcall(scan)
        return
    end
    scanPending[source] = true
    if not ns.SafeAfter(SCAN_DELAY, function()
        scanPending[source] = nil
        if Enabled() then pcall(scan) end
    end) then
        scanPending[source] = nil
        pcall(scan)
    end
end

local RequestGuildRoster

function ns.RefreshSenderLevels()
    if not Enabled() then return end
    if RequestGuildRoster then RequestGuildRoster() end
    for source, scan in pairs(scanners) do
        if not scanPending[source] then pcall(scan) end
    end
end

local function LevelColor(level)
    local getter = _G.GetQuestDifficultyColor or _G.GetDifficultyColor
    if type(getter) ~= "function" then return nil end
    local ok, color = pcall(getter, level)
    if not ok or type(color) ~= "table" then return nil end
    local r, g, b = tonumber(color.r), tonumber(color.g), tonumber(color.b)
    if not r or not g or not b then return nil end
    return string.format("%02x%02x%02x", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
end

local function MaxLevel()
    if type(GetMaxLevelForPlayerExpansion) == "function" then
        local ok, value = pcall(GetMaxLevelForPlayerExpansion)
        if ok and type(value) == "number" then return value end
    end
    if type(GetMaxPlayerLevel) == "function" then
        local ok, value = pcall(GetMaxPlayerLevel)
        if ok and type(value) == "number" then return value end
    end
    return tonumber(_G.MAX_PLAYER_LEVEL)
end

local function LevelMarkup(level)
    local db = DB()
    if db and db.senderLevelHideMax then
        local maxLevel = MaxLevel()
        if maxLevel and level >= maxLevel then return nil end
    end
    local color = LevelColor(level)
    return color and ("|cff" .. color .. level .. "|r") or tostring(level)
end

-- Adds ":60" after the name of the line's sender. Only the first player link
-- that carries a chat line ID is the sender (system notices link names without
-- one); the link target and click behaviour stay unchanged.
function ns.AddSenderLevelToText(text)
    if not Enabled() or type(text) ~= "string" then return text end
    local startPos, endPos, open, target, label = text:find("(|Hplayer:([^:|]+):%d+[^|]*|h)(.-)|h")
    if not startPos then return text end
    local level = ns.GetKnownSenderLevel(target)
    local markup = level and LevelMarkup(level)
    if not markup then return text end
    local newLabel
    if label:sub(-1) == "]" then
        newLabel = label:sub(1, -2) .. ":" .. markup .. "]"
    else
        newLabel = label .. ":" .. markup
    end
    return text:sub(1, startPos - 1) .. open .. newLabel .. "|h" .. text:sub(endPos + 1)
end

function Module:OnEnable()
    local function register(eventName, method)
        if type(ns.RegisterEventIfSupported) == "function" then
            ns.RegisterEventIfSupported(self, eventName, method)
        else
            pcall(self.RegisterEvent, self, eventName, method)
        end
    end
    register("PLAYER_ENTERING_WORLD", "OnRosterChanged")
    register("GROUP_ROSTER_UPDATE", "OnRosterChanged")
    register("PARTY_MEMBERS_CHANGED", "OnRosterChanged")
    register("RAID_ROSTER_UPDATE", "OnRosterChanged")
    register("PLAYER_LEVEL_UP", "OnRosterChanged")
    register("UNIT_LEVEL", "OnUnitChanged")
    register("PLAYER_TARGET_CHANGED", "OnTargetChanged")
    register("PLAYER_FOCUS_CHANGED", "OnFocusChanged")
    register("UPDATE_MOUSEOVER_UNIT", "OnMouseoverChanged")
    register("NAME_PLATE_UNIT_ADDED", "OnUnitChanged")
    register("GUILD_ROSTER_UPDATE", "OnGuildChanged")
    register("FRIENDLIST_UPDATE", "OnFriendsChanged")
    register("WHO_LIST_UPDATE", "OnWhoChanged")
    ns.RefreshSenderLevels()
end

-- The guild roster stays empty until something asks the server for it.
function RequestGuildRoster()
    local guildInfo = _G.C_GuildInfo
    if type(guildInfo) == "table" and type(guildInfo.GuildRoster) == "function" then
        pcall(guildInfo.GuildRoster)
    elseif type(_G.GuildRoster) == "function" then
        pcall(_G.GuildRoster)
    end
end

function Module:OnRosterChanged() RequestScan("group") end
function Module:OnGuildChanged() RequestScan("guild") end
function Module:OnFriendsChanged() RequestScan("friends") end
function Module:OnWhoChanged() RequestScan("who") end
function Module:OnTargetChanged() if Enabled() then RememberUnit("target") end end
function Module:OnFocusChanged() if Enabled() then RememberUnit("focus") end end
function Module:OnMouseoverChanged() if Enabled() then RememberUnit("mouseover") end end
function Module:OnUnitChanged(_, unit)
    if Enabled() and SafeString(unit) then RememberUnit(unit) end
end
