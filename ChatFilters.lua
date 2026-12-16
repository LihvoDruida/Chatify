local addonName, ns = ...
local Chatify = ns.Chatify
local Filters = Chatify:NewModule("Filters", "AceEvent-3.0", "AceHook-3.0")

local ipairs = ipairs
local pairs = pairs
local tinsert = table.insert
local string_find = string.find
local string_gsub = string.gsub
local string_upper = string.upper
local strlower = string.lower
local table_concat = table.concat
local unpackValues = unpack or table.unpack
local UnitName = UnitName

local PLAYER_NAME = UnitName("player")
local CachedKeywords = {}
local NormalizeCache = {}
local NormalizeCacheOrder = {}
local NORMALIZE_CACHE_LIMIT = 256
local NormalizeCacheCursor = 0
local FriendCache = {}
local repeatCacheLastPrune = 0
-- Set while a later chat frame re-formats a line the first frame already
-- handled: the highlight is needed in every window, the sound only once.
local suppressMentionSound = false

-- Filter Engine 3.0
-- Normalizes rendered WoW markup and common Unicode obfuscation before matching.
-- The actual render/removal fallback for protected clients lives in ChatTransforms.lua.
ns.FILTER_ENGINE_VERSION = "3.0"


local function IsSecretValue(value)
    return type(ns.IsSecretValue) == "function" and ns.IsSecretValue(value)
end

local filtersInstalled = false
local registeredFilters = {}
local communitiesHooked = false

local function RegisterMessageFilter(eventName, callback)
    if type(eventName) ~= "string" or type(callback) ~= "function" then
        return false
    end

    if registeredFilters[eventName] and registeredFilters[eventName][callback] then
        return true
    end

    -- ns.CanUseMessageEventFilters() is false while chat messaging lockdown is
    -- active on 12.0+, so no filter closure sits on Blizzard's chat dispatch during
    -- encounters. They are reinstalled by RefreshFilterState once lockdown ends.
    if type(ns.CanUseMessageEventFilters) == "function" and not ns.CanUseMessageEventFilters() then
        return false
    end

    local ok = false
    if type(ns.AddMessageEventFilterIfSupported) == "function" then
        ok = ns.AddMessageEventFilterIfSupported(eventName, callback)
    end

    if ok then
        registeredFilters[eventName] = registeredFilters[eventName] or {}
        registeredFilters[eventName][callback] = true
    end

    return ok
end

local function UnregisterMessageFilters()
    for eventName, callbacks in pairs(registeredFilters) do
        for callback in pairs(callbacks) do
            if type(ns.RemoveMessageEventFilterIfSupported) == "function" then
                ns.RemoveMessageEventFilterIfSupported(eventName, callback)
            end
        end
    end

    registeredFilters = {}
    filtersInstalled = false
end

local BaseEvents = {
    "CHAT_MSG_CHANNEL",
    "CHAT_MSG_SAY",
    "CHAT_MSG_YELL",
    "CHAT_MSG_WHISPER",
    "CHAT_MSG_WHISPER_INFORM",
    "CHAT_MSG_BN_WHISPER",
    "CHAT_MSG_BN_WHISPER_INFORM",
    "CHAT_MSG_BN_CONVERSATION",
    "CHAT_MSG_GUILD",
    "CHAT_MSG_OFFICER",
    "CHAT_MSG_PARTY",
    "CHAT_MSG_PARTY_LEADER",
    "CHAT_MSG_RAID",
    "CHAT_MSG_RAID_LEADER",
    "CHAT_MSG_RAID_WARNING",
    "CHAT_MSG_INSTANCE_CHAT",
    "CHAT_MSG_INSTANCE_CHAT_LEADER",
    "CHAT_MSG_SYSTEM",
    "CHAT_MSG_AFK",
    "CHAT_MSG_DND",
    "CHAT_MSG_COMMUNITIES_CHANNEL",
    "CHAT_MSG_LOOT",
}

-- Modern Retail (12.0+ secret values): filter only public/group chat through
-- Blizzard's secure message-event path. Whisper/BNet and boss/monster events are
-- intentionally NOT registered: their payloads route through protected tabs and,
-- during chat messaging lockdown, carry secret senders that must never be laundered
-- back through addon code. RetailRestrictedProcessor's pass-through branches return
-- nothing so Blizzard keeps its original, untainted varargs.
local RetailRestrictedEvents = {
    "CHAT_MSG_CHANNEL",
    "CHAT_MSG_SAY",
    "CHAT_MSG_YELL",
    "CHAT_MSG_GUILD",
    "CHAT_MSG_OFFICER",
    "CHAT_MSG_PARTY",
    "CHAT_MSG_PARTY_LEADER",
    "CHAT_MSG_INSTANCE_CHAT",
    "CHAT_MSG_INSTANCE_CHAT_LEADER",
    "CHAT_MSG_COMMUNITIES_CHANNEL",
    "CHAT_MSG_LOOT",
}

-- `gate` is a cheap necessary condition for the rule: a rule whose gate is not
-- in the text cannot match, so its full pattern scan is skipped. Most chat
-- lines (a sentence ending in ".") used to run all nineteen scans.
local LinkRegexRules = {
    { exp = "^(%a[%w+.-]+://%S+)", verifyDomain = false, gate = "://", plainGate = true },
    { exp = "%f[%S](%a[%w+.-]+://%S+)", verifyDomain = false, gate = "://", plainGate = true },
    { exp = '^(%"[^%"]+%"@[%w_.-%%]+%.(%a%a+))', verifyDomain = true, gate = "@", plainGate = true },
    { exp = '%f[%S](%"[^%"]+%"@[%w_.-%%]+%.(%a%a+))', verifyDomain = true, gate = "@", plainGate = true },
    { exp = "(%S+@[%w_.-%%]+%.(%a%a+))", verifyDomain = true, gate = "@", plainGate = true },
    { exp = "^([0-2]?%d?%d%.[0-2]?%d?%d%.[0-2]?%d?%d%.[0-2]?%d?%d[:/]%S+)", verifyDomain = false, gate = "%d%.%d", plainGate = false },
    { exp = "%f[%S]([0-2]?%d?%d%.[0-2]?%d?%d%.[0-2]?%d?%d%.[0-2]?%d?%d[:/]%S+)", verifyDomain = false, gate = "%d%.%d", plainGate = false },
    { exp = "^([0-2]?%d?%d%.[0-2]?%d?%d%.[0-2]?%d?%d%.[0-2]?%d?%d)%f[%D]", verifyDomain = false, gate = "%d%.%d", plainGate = false },
    { exp = "%f[%S]([0-2]?%d?%d%.[0-2]?%d?%d%.[0-2]?%d?%d%.[0-2]?%d?%d)%f[%D]", verifyDomain = false, gate = "%d%.%d", plainGate = false },
    { exp = "^(www%.[-%w_%%]+%.(%a%a+))", verifyDomain = true, gate = "www.", plainGate = true },
    { exp = "%f[%S](www%.[-%w_%%]+%.(%a%a+))", verifyDomain = true, gate = "www.", plainGate = true },
    { exp = "^([%w_.-%%]+[%w_-%%]%.(%a%a+):%d+)", verifyDomain = true, gate = "%.%a%a", plainGate = false },
    { exp = "%f[%S]([%w_.-%%]+[%w_-%%]%.(%a%a+):%d+)", verifyDomain = true, gate = "%.%a%a", plainGate = false },
    { exp = "^([%w_.-%%]+[%w_-%%]%.(%a%a+)/%S+)", verifyDomain = true, gate = "%.%a%a", plainGate = false },
    { exp = "%f[%S]([%w_.-%%]+[%w_-%%]%.(%a%a+)/%S+)", verifyDomain = true, gate = "%.%a%a", plainGate = false },
    { exp = "^([-%w_%%]+%.[-%w_%%]+%.(%a%a+))", verifyDomain = true, gate = "%.%a%a", plainGate = false },
    { exp = "%f[%S]([-%w_%%]+%.[-%w_%%]+%.(%a%a+))", verifyDomain = true, gate = "%.%a%a", plainGate = false },
    { exp = "^([-%w_%%]+%.(%a%a+))", verifyDomain = true, gate = "%.%a%a", plainGate = false },
    { exp = "%f[%S]([-%w_%%]+%.(%a%a+))", verifyDomain = true, gate = "%.%a%a", plainGate = false },
}

local ValidTopLevelDomains = {}
local TLD_STRING = [[
ONION COM NET ORG EDU GOV MIL UA RU UK DE FR PL US CA IO CO ME EU TV INFO BIZ
AC AD AE AERO AF AG AI AL AM AR AS ASIA AT AU AW AX AZ BA BB BE BG BH BI BJ BM BN
BO BR BS BT BY BZ CC CD CH CI CL CN CR CU CX CY CZ DK DM DO DZ EC EE EG ES ET FI
FJ FM FO GA GD GE GF GG GH GI GL GM GN GR GS GT GU HK HN HR HT HU ID IE IL IM IN
INT IQ IR IS IT JE JM JO JP KG KH KR KW KZ LA LB LI LK LT LU LV LY MA MC MD MG MK
ML MM MN MO MOBI MP MQ MR MS MT MU MV MW MX MY MZ NA NAME NC NE NG NI NL NO NP NR NU
NZ OM PA PE PF PG PH PK PM PN PR PRO PS PT PW PY QA RE RO RS RW SA SB SC SD SE SG
SH SI SJ SK SL SM SN SO SR ST SU SV SY SZ TC TD TEL TG TH TJ TK TL TM TN TO TR TRAVEL
TT TW TZ UG UY UZ VA VC VE VG VI VN VU WS ZA ZM ZW PP KR JP CN ID
]]
for tld in TLD_STRING:gmatch("%S+") do
    ValidTopLevelDomains[tld] = true
end

local function DB()
    if Chatify and Chatify.db and Chatify.db.profile then
        return Chatify.db.profile
    end
    return ns.db
end

local function IsVirtualMode()
    local db = DB()
    if not db or not db.useVirtualChat then
        return false
    end

    if type(ns.IsRetailSecretValueBuild) == "function" and ns.IsRetailSecretValueBuild() then
        return false
    end

    return true
end

local function Trim(value)
    if type(value) ~= "string" then
        return ""
    end

    return (value:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function EscapePattern(value)
    return (value:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1"))
end

local UnicodeSpamFold = {
    [" "] = " ",
    ["ª"] = "a",
    ["­"] = "",
    ["º"] = "o",
    ["À"] = "A",
    ["Á"] = "A",
    ["Â"] = "A",
    ["Ã"] = "A",
    ["Ä"] = "A",
    ["Å"] = "A",
    ["Ç"] = "C",
    ["È"] = "E",
    ["É"] = "E",
    ["Ê"] = "E",
    ["Ë"] = "E",
    ["Ì"] = "I",
    ["Í"] = "I",
    ["Î"] = "I",
    ["Ï"] = "I",
    ["Ñ"] = "N",
    ["Ò"] = "O",
    ["Ó"] = "O",
    ["Ô"] = "O",
    ["Õ"] = "O",
    ["Ö"] = "O",
    ["Ù"] = "U",
    ["Ú"] = "U",
    ["Û"] = "U",
    ["Ü"] = "U",
    ["Ý"] = "Y",
    ["à"] = "a",
    ["á"] = "a",
    ["â"] = "a",
    ["ã"] = "a",
    ["ä"] = "a",
    ["å"] = "a",
    ["ç"] = "c",
    ["è"] = "e",
    ["é"] = "e",
    ["ê"] = "e",
    ["ë"] = "e",
    ["ì"] = "i",
    ["í"] = "i",
    ["î"] = "i",
    ["ï"] = "i",
    ["ñ"] = "n",
    ["ò"] = "o",
    ["ó"] = "o",
    ["ô"] = "o",
    ["õ"] = "o",
    ["ö"] = "o",
    ["ù"] = "u",
    ["ú"] = "u",
    ["û"] = "u",
    ["ü"] = "u",
    ["ý"] = "y",
    ["ÿ"] = "y",
    ["Ā"] = "A",
    ["ā"] = "a",
    ["Ă"] = "A",
    ["ă"] = "a",
    ["Ą"] = "A",
    ["ą"] = "a",
    ["Ć"] = "C",
    ["ć"] = "c",
    ["Ĉ"] = "C",
    ["ĉ"] = "c",
    ["Ċ"] = "C",
    ["ċ"] = "c",
    ["Č"] = "C",
    ["č"] = "c",
    ["Ď"] = "D",
    ["ď"] = "d",
    ["Ē"] = "E",
    ["ē"] = "e",
    ["Ĕ"] = "E",
    ["ĕ"] = "e",
    ["Ė"] = "E",
    ["ė"] = "e",
    ["Ę"] = "E",
    ["ę"] = "e",
    ["Ě"] = "E",
    ["ě"] = "e",
    ["Ĝ"] = "G",
    ["ĝ"] = "g",
    ["Ğ"] = "G",
    ["ğ"] = "g",
    ["Ġ"] = "G",
    ["ġ"] = "g",
    ["Ģ"] = "G",
    ["ģ"] = "g",
    ["Ĥ"] = "H",
    ["ĥ"] = "h",
    ["Ĩ"] = "I",
    ["ĩ"] = "i",
    ["Ī"] = "I",
    ["ī"] = "i",
    ["Ĭ"] = "I",
    ["ĭ"] = "i",
    ["Į"] = "I",
    ["į"] = "i",
    ["İ"] = "I",
    ["Ĵ"] = "J",
    ["ĵ"] = "j",
    ["Ķ"] = "K",
    ["ķ"] = "k",
    ["Ĺ"] = "L",
    ["ĺ"] = "l",
    ["Ļ"] = "L",
    ["ļ"] = "l",
    ["Ľ"] = "L",
    ["ľ"] = "l",
    ["Ŀ"] = "L",
    ["ŀ"] = "l",
    ["Ń"] = "N",
    ["ń"] = "n",
    ["Ņ"] = "N",
    ["ņ"] = "n",
    ["Ň"] = "N",
    ["ň"] = "n",
    ["ŉ"] = "n",
    ["Ō"] = "O",
    ["ō"] = "o",
    ["Ŏ"] = "O",
    ["ŏ"] = "o",
    ["Ő"] = "O",
    ["ő"] = "o",
    ["Ŕ"] = "R",
    ["ŕ"] = "r",
    ["Ŗ"] = "R",
    ["ŗ"] = "r",
    ["Ř"] = "R",
    ["ř"] = "r",
    ["Ś"] = "S",
    ["ś"] = "s",
    ["Ŝ"] = "S",
    ["ŝ"] = "s",
    ["Ş"] = "S",
    ["ş"] = "s",
    ["Š"] = "S",
    ["š"] = "s",
    ["Ţ"] = "T",
    ["ţ"] = "t",
    ["Ť"] = "T",
    ["ť"] = "t",
    ["Ũ"] = "U",
    ["ũ"] = "u",
    ["Ū"] = "U",
    ["ū"] = "u",
    ["Ŭ"] = "U",
    ["ŭ"] = "u",
    ["Ů"] = "U",
    ["ů"] = "u",
    ["Ű"] = "U",
    ["ű"] = "u",
    ["Ų"] = "U",
    ["ų"] = "u",
    ["Ŵ"] = "W",
    ["ŵ"] = "w",
    ["Ŷ"] = "Y",
    ["ŷ"] = "y",
    ["Ÿ"] = "Y",
    ["Ź"] = "Z",
    ["ź"] = "z",
    ["Ż"] = "Z",
    ["ż"] = "z",
    ["Ž"] = "Z",
    ["ž"] = "z",
    ["ſ"] = "s",
    ["Ơ"] = "O",
    ["ơ"] = "o",
    ["Ư"] = "U",
    ["ư"] = "u",
    ["Ǎ"] = "A",
    ["ǎ"] = "a",
    ["Ǐ"] = "I",
    ["ǐ"] = "i",
    ["Ǒ"] = "O",
    ["ǒ"] = "o",
    ["Ǔ"] = "U",
    ["ǔ"] = "u",
    ["Ǖ"] = "U",
    ["ǖ"] = "u",
    ["Ǘ"] = "U",
    ["ǘ"] = "u",
    ["Ǚ"] = "U",
    ["ǚ"] = "u",
    ["Ǜ"] = "U",
    ["ǜ"] = "u",
    ["Ǟ"] = "A",
    ["ǟ"] = "a",
    ["Ǡ"] = "A",
    ["ǡ"] = "a",
    ["Ǧ"] = "G",
    ["ǧ"] = "g",
    ["Ǩ"] = "K",
    ["ǩ"] = "k",
    ["Ǫ"] = "O",
    ["ǫ"] = "o",
    ["Ǭ"] = "O",
    ["ǭ"] = "o",
    ["ǰ"] = "j",
    ["Ǵ"] = "G",
    ["ǵ"] = "g",
    ["Ǹ"] = "N",
    ["ǹ"] = "n",
    ["Ǻ"] = "A",
    ["ǻ"] = "a",
    ["Ȁ"] = "A",
    ["ȁ"] = "a",
    ["Ȃ"] = "A",
    ["ȃ"] = "a",
    ["Ȅ"] = "E",
    ["ȅ"] = "e",
    ["Ȇ"] = "E",
    ["ȇ"] = "e",
    ["Ȉ"] = "I",
    ["ȉ"] = "i",
    ["Ȋ"] = "I",
    ["ȋ"] = "i",
    ["Ȍ"] = "O",
    ["ȍ"] = "o",
    ["Ȏ"] = "O",
    ["ȏ"] = "o",
    ["Ȑ"] = "R",
    ["ȑ"] = "r",
    ["Ȓ"] = "R",
    ["ȓ"] = "r",
    ["Ȕ"] = "U",
    ["ȕ"] = "u",
    ["Ȗ"] = "U",
    ["ȗ"] = "u",
    ["Ș"] = "S",
    ["ș"] = "s",
    ["Ț"] = "T",
    ["ț"] = "t",
    ["Ȟ"] = "H",
    ["ȟ"] = "h",
    ["Ȧ"] = "A",
    ["ȧ"] = "a",
    ["Ȩ"] = "E",
    ["ȩ"] = "e",
    ["Ȫ"] = "O",
    ["ȫ"] = "o",
    ["Ȭ"] = "O",
    ["ȭ"] = "o",
    ["Ȯ"] = "O",
    ["ȯ"] = "o",
    ["Ȱ"] = "O",
    ["ȱ"] = "o",
    ["Ȳ"] = "Y",
    ["ȳ"] = "y",
    ["̀"] = "",
    ["́"] = "",
    ["̂"] = "",
    ["̃"] = "",
    ["̄"] = "",
    ["̅"] = "",
    ["̆"] = "",
    ["̇"] = "",
    ["̈"] = "",
    ["̉"] = "",
    ["̊"] = "",
    ["̋"] = "",
    ["̌"] = "",
    ["̍"] = "",
    ["̎"] = "",
    ["̏"] = "",
    ["̐"] = "",
    ["̑"] = "",
    ["̒"] = "",
    ["̓"] = "",
    ["̔"] = "",
    ["̕"] = "",
    ["̖"] = "",
    ["̗"] = "",
    ["̘"] = "",
    ["̙"] = "",
    ["̚"] = "",
    ["̛"] = "",
    ["̜"] = "",
    ["̝"] = "",
    ["̞"] = "",
    ["̟"] = "",
    ["̠"] = "",
    ["̡"] = "",
    ["̢"] = "",
    ["̣"] = "",
    ["̤"] = "",
    ["̥"] = "",
    ["̦"] = "",
    ["̧"] = "",
    ["̨"] = "",
    ["̩"] = "",
    ["̪"] = "",
    ["̫"] = "",
    ["̬"] = "",
    ["̭"] = "",
    ["̮"] = "",
    ["̯"] = "",
    ["̰"] = "",
    ["̱"] = "",
    ["̲"] = "",
    ["̳"] = "",
    ["̴"] = "",
    ["̵"] = "",
    ["̶"] = "",
    ["̷"] = "",
    ["̸"] = "",
    ["̹"] = "",
    ["̺"] = "",
    ["̻"] = "",
    ["̼"] = "",
    ["̽"] = "",
    ["̾"] = "",
    ["̿"] = "",
    ["̀"] = "",
    ["́"] = "",
    ["͂"] = "",
    ["̓"] = "",
    ["̈́"] = "",
    ["ͅ"] = "",
    ["͆"] = "",
    ["͇"] = "",
    ["͈"] = "",
    ["͉"] = "",
    ["͊"] = "",
    ["͋"] = "",
    ["͌"] = "",
    ["͍"] = "",
    ["͎"] = "",
    ["͏"] = "",
    ["͐"] = "",
    ["͑"] = "",
    ["͒"] = "",
    ["͓"] = "",
    ["͔"] = "",
    ["͕"] = "",
    ["͖"] = "",
    ["͗"] = "",
    ["͘"] = "",
    ["͙"] = "",
    ["͚"] = "",
    ["͛"] = "",
    ["͜"] = "",
    ["͝"] = "",
    ["͞"] = "",
    ["͟"] = "",
    ["͠"] = "",
    ["͡"] = "",
    ["͢"] = "",
    ["ͣ"] = "",
    ["ͤ"] = "",
    ["ͥ"] = "",
    ["ͦ"] = "",
    ["ͧ"] = "",
    ["ͨ"] = "",
    ["ͩ"] = "",
    ["ͪ"] = "",
    ["ͫ"] = "",
    ["ͬ"] = "",
    ["ͭ"] = "",
    ["ͮ"] = "",
    ["ͯ"] = "",
    ["Α"] = "A",
    ["Β"] = "B",
    ["Ε"] = "E",
    ["Ζ"] = "Z",
    ["Η"] = "H",
    ["Ι"] = "I",
    ["Κ"] = "K",
    ["Μ"] = "M",
    ["Ν"] = "N",
    ["Ο"] = "O",
    ["Ρ"] = "P",
    ["Τ"] = "T",
    ["Υ"] = "Y",
    ["Χ"] = "X",
    ["α"] = "a",
    ["β"] = "b",
    ["ε"] = "e",
    ["ι"] = "i",
    ["κ"] = "k",
    ["ν"] = "v",
    ["ο"] = "o",
    ["ρ"] = "p",
    ["τ"] = "t",
    ["υ"] = "y",
    ["χ"] = "x",
    ["І"] = "I",
    ["Ј"] = "J",
    ["А"] = "A",
    ["В"] = "B",
    ["Е"] = "E",
    ["К"] = "K",
    ["М"] = "M",
    ["Н"] = "H",
    ["О"] = "O",
    ["Р"] = "P",
    ["С"] = "C",
    ["Т"] = "T",
    ["У"] = "Y",
    ["Х"] = "X",
    ["а"] = "a",
    ["в"] = "b",
    ["е"] = "e",
    ["к"] = "k",
    ["м"] = "m",
    ["н"] = "h",
    ["о"] = "o",
    ["р"] = "p",
    ["с"] = "c",
    ["т"] = "t",
    ["у"] = "y",
    ["х"] = "x",
    ["і"] = "i",
    ["ј"] = "j",
    ["؜"] = "",
    [" "] = " ",
    ["᠎"] = "",
    [" "] = " ",
    [" "] = " ",
    [" "] = " ",
    [" "] = " ",
    [" "] = " ",
    [" "] = " ",
    [" "] = " ",
    [" "] = " ",
    [" "] = " ",
    [" "] = " ",
    [" "] = " ",
    ["​"] = "",
    ["‌"] = "",
    ["‍"] = "",
    ["‎"] = "",
    ["‏"] = "",
    ["‪"] = "",
    ["‫"] = "",
    ["‬"] = "",
    ["‭"] = "",
    ["‮"] = "",
    [" "] = " ",
    [" "] = " ",
    ["⁠"] = "",
    ["⁡"] = "",
    ["⁢"] = "",
    ["⁣"] = "",
    ["⁤"] = "",
    ["⁦"] = "",
    ["⁧"] = "",
    ["⁨"] = "",
    ["⁩"] = "",
    ["　"] = " ",
    ["︀"] = "",
    ["︁"] = "",
    ["︂"] = "",
    ["︃"] = "",
    ["︄"] = "",
    ["︅"] = "",
    ["︆"] = "",
    ["︇"] = "",
    ["︈"] = "",
    ["︉"] = "",
    ["︊"] = "",
    ["︋"] = "",
    ["︌"] = "",
    ["︍"] = "",
    ["︎"] = "",
    ["️"] = "",
    ["﻿"] = "",
    ["０"] = "0",
    ["１"] = "1",
    ["２"] = "2",
    ["３"] = "3",
    ["４"] = "4",
    ["５"] = "5",
    ["６"] = "6",
    ["７"] = "7",
    ["８"] = "8",
    ["９"] = "9",
    ["Ａ"] = "A",
    ["Ｂ"] = "B",
    ["Ｃ"] = "C",
    ["Ｄ"] = "D",
    ["Ｅ"] = "E",
    ["Ｆ"] = "F",
    ["Ｇ"] = "G",
    ["Ｈ"] = "H",
    ["Ｉ"] = "I",
    ["Ｊ"] = "J",
    ["Ｋ"] = "K",
    ["Ｌ"] = "L",
    ["Ｍ"] = "M",
    ["Ｎ"] = "N",
    ["Ｏ"] = "O",
    ["Ｐ"] = "P",
    ["Ｑ"] = "Q",
    ["Ｒ"] = "R",
    ["Ｓ"] = "S",
    ["Ｔ"] = "T",
    ["Ｕ"] = "U",
    ["Ｖ"] = "V",
    ["Ｗ"] = "W",
    ["Ｘ"] = "X",
    ["Ｙ"] = "Y",
    ["Ｚ"] = "Z",
    ["ａ"] = "a",
    ["ｂ"] = "b",
    ["ｃ"] = "c",
    ["ｄ"] = "d",
    ["ｅ"] = "e",
    ["ｆ"] = "f",
    ["ｇ"] = "g",
    ["ｈ"] = "h",
    ["ｉ"] = "i",
    ["ｊ"] = "j",
    ["ｋ"] = "k",
    ["ｌ"] = "l",
    ["ｍ"] = "m",
    ["ｎ"] = "n",
    ["ｏ"] = "o",
    ["ｐ"] = "p",
    ["ｑ"] = "q",
    ["ｒ"] = "r",
    ["ｓ"] = "s",
    ["ｔ"] = "t",
    ["ｕ"] = "u",
    ["ｖ"] = "v",
    ["ｗ"] = "w",
    ["ｘ"] = "x",
    ["ｙ"] = "y",
    ["ｚ"] = "z",
}

-- Lua 5.1 string.upper is ASCII-only. Fold common Cyrillic case pairs
-- byte-safely without changing arbitrary bytes or revealing secret values.
local CyrillicUpper = {}
do
    local lower = "абвгґдеєжзиіїйклмнопрстуфхцчшщъыьэюяё"
    local upper = "АБВГҐДЕЄЖЗИІЇЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯЁ"
    local lowerChars, upperChars = {}, {}
    for ch in lower:gmatch("[\194-\244][\128-\191]+") do lowerChars[#lowerChars + 1] = ch end
    for ch in upper:gmatch("[\194-\244][\128-\191]+") do upperChars[#upperChars + 1] = ch end
    for i = 1, #lowerChars do CyrillicUpper[lowerChars[i]] = upperChars[i] end
end
local CyrillicLower = {}
for lowerChar, upperChar in pairs(CyrillicUpper) do CyrillicLower[upperChar] = lowerChar end

-- Case folding for mention matching. Every Cyrillic pair has the same UTF-8
-- byte length, so match offsets found in the folded copy stay valid for the
-- original segment that gets highlighted.
local function MentionLower(value)
    return (string_gsub(strlower(value), "[\194-\244][\128-\191]+", function(character)
        return CyrillicLower[character] or character
    end))
end

-- A conservative Unicode letter/ideograph tokenizer. Non-ASCII punctuation,
-- emojis and zero-width controls are not keywords. We deliberately keep words
-- in Cyrillic and East Asian scripts that an ASCII %w would erase entirely.
local function UTF8Codepoint(char)
    local a, b, c, d = char:byte(1, 4)
    if not a then return nil end
    if a < 128 then return a end
    if a < 224 and b then return (a - 192) * 64 + (b - 128) end
    if a < 240 and b and c then return (a - 224) * 4096 + (b - 128) * 64 + (c - 128) end
    if a < 245 and b and c and d then return (a - 240) * 262144 + (b - 128) * 4096 + (c - 128) * 64 + (d - 128) end
    return nil
end

local function IsUnicodeWord(cp)
    if not cp then return false end
    if cp < 128 then return (cp >= 48 and cp <= 57) or (cp >= 65 and cp <= 90) or (cp >= 97 and cp <= 122) end
    return (cp >= 0x00C0 and cp <= 0x02FF)
        or (cp >= 0x0370 and cp <= 0x052F)
        or (cp >= 0x1E00 and cp <= 0x1EFF)
        or (cp >= 0x2E80 and cp <= 0x2FFF)
        or (cp >= 0x3040 and cp <= 0xA4CF)
        or (cp >= 0xAC00 and cp <= 0xD7AF)
        or (cp >= 0xF900 and cp <= 0xFAFF)
end

local function HasCJK(text)
    for char in text:gmatch("[\194-\244][\128-\191]+") do
        local cp = UTF8Codepoint(char)
        if cp and ((cp >= 0x2E80 and cp <= 0x2FFF) or (cp >= 0x3040 and cp <= 0xA4CF) or (cp >= 0xAC00 and cp <= 0xD7AF) or (cp >= 0xF900 and cp <= 0xFAFF)) then
            return true
        end
    end
    return false
end

local function TokenizeSpamTextSlow(text)
    local tokens = {}
    local word = {}
    local function finish()
        if #word > 0 then tokens[#tokens + 1] = table_concat(word); word = {} end
    end
    local index = 1
    while index <= #text do
        local b = text:byte(index)
        local bytes = b >= 240 and 4 or (b >= 224 and 3 or (b >= 192 and 2 or 1))
        local char = text:sub(index, index + bytes - 1)
        if #char == bytes and IsUnicodeWord(UTF8Codepoint(char)) then
            word[#word + 1] = char
        else
            finish()
        end
        index = index + bytes
    end
    finish()
    return " " .. table_concat(tokens, " ") .. " " , table_concat(tokens, "")
end

-- Most chat is plain ASCII, where a word is exactly a run of [0-9A-Za-z]
-- (IsUnicodeWord's ASCII range). Walking those lines byte by byte with a
-- substring and a table insert per character was the most expensive step of
-- every filtered message; one gmatch gives the same tokens.
local function TokenizeSpamText(text)
    if string_find(text, "[\128-\255]") then
        return TokenizeSpamTextSlow(text)
    end
    local tokens = {}
    for word in string.gmatch(text, "[%w]+") do
        tokens[#tokens + 1] = word
    end
    return " " .. table_concat(tokens, " ") .. " " , table_concat(tokens, "")
end

local function FoldSpamUnicode(value)
    if type(value) ~= "string" or value == "" then
        return value or ""
    end

    -- Match one UTF-8 sequence at a time. ASCII is left untouched, while known
    -- lookalikes/formatting characters are folded through the lookup table.
    return (string_gsub(value, "[\194-\244][\128-\191]+", function(character)
        local replacement = UnicodeSpamFold[character]
        if replacement ~= nil then
            return replacement
        end
        return CyrillicUpper[character] or character
    end))
end

local function StripWoWMarkup(text)
    local value = text

    -- Kstrings may represent protected names. Their internal payload is not a
    -- readable substitute for the rendered name, and C_StringUtil.StripHyperlinks
    -- deliberately refuses strings containing them. Remove the opaque block while
    -- continuing to inspect the rest of the message.
    value = string_gsub(value, "|[Kk].-|[Kk]", " ")

    -- Current Retail/Forever exposes Blizzard's own quoted-code parser. Prefer it
    -- because it understands hyperlinks, atlases, textures and newlines without
    -- teaching Chatify every link type. It preserves the visible hyperlink label.
    local strippedByClient = false
    if type(C_StringUtil) == "table" and type(C_StringUtil.StripHyperlinks) == "function" then
        local ok, stripped = pcall(C_StringUtil.StripHyperlinks, value, false, false, true, false, false)
        if ok and type(stripped) == "string" then
            value = stripped
            strippedByClient = true
        end
    end

    if not strippedByClient then
        -- Legacy fallback: keep only the visible label of hyperlinks.
        local guard = 0
        while guard < 8 do
            local changed
            value, changed = string_gsub(value, "|[Hh].-|[Hh](.-)|[Hh]", "%1")
            if changed == 0 then break end
            guard = guard + 1
        end
    end

    -- Strip any quoted codes left by a legacy client or malformed spam message.
    value = ns.StripColorCodes(value)
    value = string_gsub(value, "|[Tt].-|[Tt]", " ")
    value = string_gsub(value, "|[Aa].-|[Aa]", " ")
    value = string_gsub(value, "|[Hh].-|[Hh](.-)|[Hh]", "%1")
    value = string_gsub(value, "|[Nn]", " ")
    value = string_gsub(value, "{.-}", " ")

    return FoldSpamUnicode(value)
end

local function BuildSpamSkeleton(clean)
    if type(clean) ~= "string" or clean == "" then return "" end
    local value = clean
    -- Conservative leetspeak folding is used only for alphabetic blocklist words
    -- of four or more characters, limiting false positives for short chat tokens.
    value = string_gsub(value, "0", "O")
    value = string_gsub(value, "1", "I")
    value = string_gsub(value, "3", "E")
    value = string_gsub(value, "4", "A")
    value = string_gsub(value, "5", "S")
    value = string_gsub(value, "7", "T")
    value = string_gsub(value, "8", "B")
    value = string_gsub(value, "9", "G")
    value = string_gsub(value, "@", "A")
    value = string_gsub(value, "%$", "S")
    value = string_gsub(value, "!", "I")
    return (string_gsub(value, "[^%w]+", ""))
end

function ns.NormalizeSpamText(text)
    if IsSecretValue(text) then
        return { compact = "", tokens = " ", clean = "", skeleton = "" }
    end

    local safe = type(ns.TryMakeSafeText) == "function" and ns.TryMakeSafeText(text) or text
    if type(safe) == "number" then safe = tostring(safe) end
    if type(safe) ~= "string" then
        return { compact = "", tokens = " ", clean = "", skeleton = "" }
    end

    if #safe <= 512 then
        local cached = NormalizeCache[safe]
        if cached then return cached end
    end

    local ok, forms = pcall(function()
        local clean = string_upper(StripWoWMarkup(safe))
        local tokens, compact = TokenizeSpamText(clean)

        return {
            compact = compact,
            tokens = tokens,
            clean = clean,
            skeleton = BuildSpamSkeleton(clean),
        }
    end)

    if ok and type(forms) == "table" then
        if #safe <= 512 then
            NormalizeCache[safe] = forms
            NormalizeCacheCursor = NormalizeCacheCursor + 1
            if NormalizeCacheCursor > NORMALIZE_CACHE_LIMIT then NormalizeCacheCursor = 1 end
            local evicted = NormalizeCacheOrder[NormalizeCacheCursor]
            if evicted ~= nil and evicted ~= safe then NormalizeCache[evicted] = nil end
            NormalizeCacheOrder[NormalizeCacheCursor] = safe
        end
        return forms
    end

    return { compact = "", tokens = " ", clean = "", skeleton = "" }
end

local function NormalizeText(text)
    local forms = ns.NormalizeSpamText(text)
    return forms.compact or ""
end

local function BuildFuzzyWordPattern(compactKeyword)
    if type(compactKeyword) ~= "string" or compactKeyword == "" then
        return nil
    end
    if not compactKeyword:match("^[%w]+$") then
        return nil
    end

    local parts = {}
    for index = 1, #compactKeyword do
        parts[#parts + 1] = EscapePattern(compactKeyword:sub(index, index))
    end

    -- Letter-frontier boundaries keep short keywords like VIP from matching VIPER,
    -- but still catch VIP 9/9, VIP9/9 and obfuscated forms such as V.I.P or V-I-P.
    local startBoundary = compactKeyword:match("^[%a]+$") and "%f[%a]" or "%f[%w]"
    local endBoundary = compactKeyword:match("^[%a]+$") and "%f[%A]" or "%f[%W]"
    return startBoundary .. table_concat(parts, "[%s%p%c]*") .. endBoundary
end

function ns.UpdateSpamCache()
    local db = DB()
    CachedKeywords = {}
    NormalizeCache = {}
    NormalizeCacheOrder = {}
    NormalizeCacheCursor = 0

    if not db or type(db.spamKeywords) ~= "table" then
        return
    end

    local seen = {}
    for i = 1, #db.spamKeywords do
        local raw = Trim(tostring(db.spamKeywords[i] or ""))
        if raw ~= "" then
            local forms = ns.NormalizeSpamText(raw)
            local compact = forms.compact or ""
            if compact ~= "" and not seen[compact] then
                seen[compact] = true
                tinsert(CachedKeywords, {
                    raw = raw,
                    compact = compact,
                    token = " " .. compact .. " ",
                    fuzzyPattern = BuildFuzzyWordPattern(compact),
                    allowCompactSubstring = #compact >= 4 and (compact:match("^[%w]+$") ~= nil or HasCJK(compact)),
                    skeleton = compact:match("^[%a]+$") and #compact >= 4 and forms.skeleton or nil,
                })
            end
        end
    end
end

function ns.GetSpamMatch(messageText)
    local forms
    if type(messageText) == "table" then
        forms = messageText
    else
        forms = ns.NormalizeSpamText(messageText)
    end

    local compactMessage = forms.compact or ""
    local tokenMessage = forms.tokens or " "
    local cleanMessage = forms.clean or ""
    local skeletonMessage = forms.skeleton or ""

    if compactMessage == "" then
        return nil
    end

    for i = 1, #CachedKeywords do
        local keyword = CachedKeywords[i]
        if keyword and keyword.compact and keyword.compact ~= "" then
            if keyword.token and string_find(tokenMessage, keyword.token, 1, true) then
                return keyword.raw or keyword.compact
            end

            if keyword.fuzzyPattern and string_find(cleanMessage, keyword.fuzzyPattern) then
                return keyword.raw or keyword.compact
            end

            if keyword.allowCompactSubstring and string_find(compactMessage, keyword.compact, 1, true) then
                return keyword.raw or keyword.compact
            end

            if keyword.skeleton and skeletonMessage ~= "" and string_find(skeletonMessage, keyword.skeleton, 1, true) then
                return keyword.raw or keyword.compact
            end
        end
    end

    return nil
end

function ns.IsSpamMessage(messageText)
    return ns.GetSpamMatch(messageText) ~= nil
end


local function GetSafeString(value)
    if type(ns.TryMakeSafeText) == "function" then
        return ns.TryMakeSafeText(value)
    end
    if type(value) == "number" then
        return tostring(value)
    end
    if type(value) == "string" then
        return value
    end
    return nil
end

local function Upper(value)
    local safe = GetSafeString(value)
    if type(safe) ~= "string" then
        return ""
    end
    return string_upper(safe)
end

local function ContainsAny(value, ...)
    local upper = Upper(value)
    if upper == "" then
        return false
    end

    for i = 1, select("#", ...) do
        local needle = select(i, ...)
        if type(needle) == "string" and needle ~= "" and string_find(upper, needle, 1, true) then
            return true
        end
    end
    return false
end

-- Blizzard's language-independent zone channel IDs (CHAT_MSG_CHANNEL arg7).
local ZONE_CHANNEL_KEYS = {
    [1] = "GENERAL",
    [2] = "TRADE",
    [26] = "LFG",
}

local function GetEventCategory(eventName, ...)
    if eventName == "CHAT_MSG_GUILD" then return "GUILD", "GUILD" end
    if eventName == "CHAT_MSG_OFFICER" then return "GUILD", "OFFICER" end
    if eventName == "CHAT_MSG_PARTY" or eventName == "CHAT_MSG_PARTY_LEADER" then return "PARTY", "PARTY" end
    if eventName == "CHAT_MSG_RAID" or eventName == "CHAT_MSG_RAID_LEADER" or eventName == "CHAT_MSG_RAID_WARNING" then return "RAID", "RAID" end
    if eventName == "CHAT_MSG_INSTANCE_CHAT" or eventName == "CHAT_MSG_INSTANCE_CHAT_LEADER" then return "RAID", "INSTANCE" end
    if eventName == "CHAT_MSG_WHISPER" or eventName == "CHAT_MSG_WHISPER_INFORM" or eventName == "CHAT_MSG_BN_WHISPER" or eventName == "CHAT_MSG_BN_WHISPER_INFORM" or eventName == "CHAT_MSG_BN_CONVERSATION" then return "WHISPER", "WHISPER" end
    if eventName == "CHAT_MSG_COMMUNITIES_CHANNEL" then return "COMMUNITY", "COMMUNITY" end
    if eventName == "CHAT_MSG_SAY" then return "SAY", "SAY" end
    if eventName == "CHAT_MSG_YELL" then return "YELL", "YELL" end
    if eventName == "CHAT_MSG_LOOT" then return "LOOT", "LOOT" end
    if eventName == "CHAT_MSG_CHANNEL" then
        for i = 1, select("#", ...) do
            local value = select(i, ...)
            if ContainsAny(value, "SERVICES") then return "CHANNEL", "SERVICES" end
            if ContainsAny(value, "TRADE") then return "CHANNEL", "TRADE" end
            if ContainsAny(value, "GENERAL") then return "CHANNEL", "GENERAL" end
            if ContainsAny(value, "LOOKINGFORGROUP", "LOOKING FOR GROUP", "LFG") then return "CHANNEL", "LFG" end
        end
        -- Localized clients name these channels in their own language
        -- ("Торговля", "Allgemein"), so fall back to the zone channel ID (arg7).
        local zoneChannelID = select(5, ...)
        if type(zoneChannelID) == "number" and not IsSecretValue(zoneChannelID) then
            local key = ZONE_CHANNEL_KEYS[zoneChannelID]
            if key then return "CHANNEL", key end
        end
        return "CHANNEL", "CHANNEL"
    end

    return "OTHER", "OTHER"
end

ns.GetChatifyEventCategory = GetEventCategory

local function IsSelfAuthorForMention(author)
    local safeAuthor = GetSafeString(author)
    if type(safeAuthor) ~= "string" or safeAuthor == "" or type(PLAYER_NAME) ~= "string" or PLAYER_NAME == "" then
        return false
    end

    if ns.IsForeverClient() then
        local identity = ns.GetPlayerMentionIdentity()
        local authorKey = ns.NormalizePlayerNameCompat(safeAuthor)
        local playerKey = identity and ns.NormalizePlayerNameCompat(identity.full or identity.first)
        return authorKey ~= nil and playerKey ~= nil and strlower(authorKey) == strlower(playerKey)
    end

    -- A foreign-realm player can have the same short name. Never whitelist
    -- that player by stripping the realm; chat filters must remain effective.
    local shortName, authorRealm = safeAuthor:match("^([^%-]+)%-(.+)$")
    if authorRealm then
        local localRealm = type(GetRealmName) == "function" and GetRealmName() or nil
        if type(localRealm) ~= "string" or localRealm == "" then return false end
        local function realmKey(value)
            return strlower((value:gsub("[%s%-]", "")))
        end
        if realmKey(authorRealm) ~= realmKey(localRealm) then return false end
    else
        shortName = safeAuthor
    end

    return strlower(shortName) == strlower(PLAYER_NAME)
end

local function QueueMentionRuleSound(rule, index, eventName, author, ...)
    if not rule or eventName == "CHAT_MSG_WHISPER_INFORM" or eventName == "CHAT_MSG_BN_WHISPER_INFORM" then
        return
    end
    if suppressMentionSound then
        return
    end

    if IsSelfAuthorForMention(author) then
        return
    end

    local soundName = rule.sound
    if type(soundName) ~= "string" or soundName == "" or soundName == "None" then
        return
    end

    if type(ns.CanPlayMentionRuleSound) == "function" then
        local ok, canPlay = pcall(ns.CanPlayMentionRuleSound, rule, index)
        if not ok or not canPlay then
            return
        end
    end

    local function play()
        if type(ns.PlayMentionSound) == "function" then
            ns.PlayMentionSound(soundName)
        end
    end

    if type(ns.SafeAfter) == "function" then
        ns.SafeAfter(0, play)
    elseif C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(0, play)
    else
        play()
    end
end

local function ClearFriendCache()
    FriendCache = {}
end

function Filters:FRIENDLIST_UPDATE()
    ClearFriendCache()
end

function Filters:BN_FRIEND_LIST_SIZE_CHANGED()
    ClearFriendCache()
end

function Filters:BN_FRIEND_INFO_CHANGED()
    ClearFriendCache()
end

local function IsFriendAuthor(author)
    local safeAuthor = GetSafeString(author)
    if type(safeAuthor) ~= "string" or safeAuthor == "" then
        return false
    end

    local shortName = safeAuthor
    if type(Ambiguate) == "function" then
        local ok, result = pcall(Ambiguate, safeAuthor, "none")
        if ok and type(result) == "string" and result ~= "" then
            -- Even if a client unexpectedly abbreviates "none", preserve a
            -- realm-qualified sender rather than broadening the whitelist.
            if not safeAuthor:find("-", 1, true) or result:find("-", 1, true) then
                shortName = result
            end
        end
    end
    -- Keep the realm and Forever's two-part names. A same-named player on a
    -- different realm must never inherit a friend's whitelist entry.
    if shortName == "" then
        return false
    end

    local now = GetTime and GetTime() or 0
    local cacheKey = strlower(shortName)
    local cached = FriendCache[cacheKey]
    if cached and (now - cached.time) < 30 then
        return cached.value
    end

    local result = false
    if type(ns.IsFriendCompat) == "function" then
        local ok, isFriend = pcall(ns.IsFriendCompat, shortName)
        result = ok and isFriend and true or false
    end

    FriendCache[cacheKey] = { value = result, time = now }
    return result
end


local function GetSpamWhitelist(db)
    db.spamWhitelist = db.spamWhitelist or {}
    return db.spamWhitelist
end

local function IsSpamWhitelisted(db, category, author)
    local whitelist = GetSpamWhitelist(db)
    if category == "GUILD" and whitelist.guild then return true end
    if category == "PARTY" and whitelist.party then return true end
    if category == "RAID" and whitelist.raid then return true end
    if whitelist.friends and IsFriendAuthor(author) then return true end
    return false
end

local function GetSpamChannelRules(db)
    db.spamChannelRules = db.spamChannelRules or {}
    return db.spamChannelRules
end

local function IsSpamChannelEnabled(db, category, channelKey)
    local rules = GetSpamChannelRules(db)
    if rules[channelKey] ~= nil then
        return rules[channelKey] and true or false
    end
    if rules[category] ~= nil then
        return rules[category] and true or false
    end
    if category == "CHANNEL" then
        return rules.CHANNEL ~= false
    end
    if category == "GUILD" or category == "PARTY" or category == "RAID" or category == "LOOT" or category == "WHISPER" then
        return false
    end
    return true
end

local SpamRuntime = ns.SpamRuntime or { blocked = 0, logged = 0, log = {} }
ns.SpamRuntime = SpamRuntime
local RepeatCache = {}

local function PruneRepeatCache(now, maxAge)
    for key, entry in pairs(RepeatCache) do
        if type(entry) ~= "table" or not entry.time or (now - entry.time) > maxAge then
            RepeatCache[key] = nil
        end
    end
end

local function Shorten(value, limit)
    value = GetSafeString(value) or ""
    limit = tonumber(limit) or 160
    if #value > limit then
        return value:sub(1, limit - 3) .. "..."
    end
    return value
end

local function AddSpamDebugLog(action, eventName, author, reason, messageText, channelKey)
    local limit = 20
    local db = DB()
    if db and tonumber(db.spamLogLimit) then
        limit = math.max(1, math.min(50, tonumber(db.spamLogLimit)))
    end

    local entry = {
        time = date and date("%H:%M:%S") or tostring(math.floor(GetTime and GetTime() or 0)),
        action = action or "block",
        event = eventName or "?",
        channel = channelKey or "?",
        author = Shorten(author, 64),
        reason = Shorten(reason, 80),
        text = Shorten(messageText, 180),
    }

    table.insert(SpamRuntime.log, 1, entry)
    while #SpamRuntime.log > limit do
        table.remove(SpamRuntime.log)
    end

    if action == "log" then
        SpamRuntime.logged = (SpamRuntime.logged or 0) + 1
    else
        SpamRuntime.blocked = (SpamRuntime.blocked or 0) + 1
    end
end

function ns.GetSpamFilterStats()
    return SpamRuntime
end

function ns.ResetSpamFilterStats()
    SpamRuntime.blocked = 0
    SpamRuntime.logged = 0
    SpamRuntime.log = {}
    RepeatCache = {}
    repeatCacheLastPrune = 0
    NormalizeCache = {}
    NormalizeCacheOrder = {}
    NormalizeCacheCursor = 0
    ClearFriendCache()
end

function ns.GetSpamDebugText()
    local stats = ns.GetSpamFilterStats and ns.GetSpamFilterStats() or SpamRuntime
    local lines = {}
    local path = "unavailable"
    if type(ns.AreMessageFiltersInstalled) == "function" and ns.AreMessageFiltersInstalled() then
        path = "message-event"
    elseif type(ns.HasSecureSpamRemovalAPI) == "function" then
        local ok, available = pcall(ns.HasSecureSpamRemovalAPI)
        if ok and available then path = "post-render" end
    end
    lines[#lines + 1] = "Filter Engine " .. tostring(ns.FILTER_ENGINE_VERSION or "3.0") .. "   Path: " .. path
    lines[#lines + 1] = string.format("Blocked: %d   Logged: %d", tonumber(stats.blocked) or 0, tonumber(stats.logged) or 0)
    if not stats.log or #stats.log == 0 then
        lines[#lines + 1] = "|cff888888No spam events logged this session.|r"
        return table_concat(lines, "\n")
    end

    for i = 1, math.min(#stats.log, 20) do
        local entry = stats.log[i]
        lines[#lines + 1] = string.format("%02d. [%s] %s %s/%s: %s — %s", i, entry.time or "?", entry.action or "?", entry.event or "?", entry.channel or "?", entry.reason or "?", entry.text or "")
    end
    return table_concat(lines, "\n")
end

local function GetRepeatReason(db, forms, author, eventName, channelKey)
    if not db.enableThrottle then
        return nil
    end

    local compact = forms and forms.compact or ""
    local minLength = tonumber(db.throttleMinLength) or 20
    if compact == "" or #compact < minLength then
        return nil
    end

    local timeout = tonumber(db.throttleTime) or 60
    if timeout <= 0 then
        return nil
    end

    local now = GetTime and GetTime() or 0
    if (now - repeatCacheLastPrune) > 5 then
        PruneRepeatCache(now, timeout * 2)
        repeatCacheLastPrune = now
    end

    local authorKey = NormalizeText(author or "unknown")
    if authorKey == "" then authorKey = "unknown" end
    local key = tostring(eventName or "?") .. "|" .. tostring(channelKey or "?") .. "|" .. authorKey .. "|" .. compact
    local previous = RepeatCache[key]
    RepeatCache[key] = { time = now }

    if previous and previous.time and (now - previous.time) <= timeout then
        return string.format("repeat within %ds", timeout)
    end

    return nil
end

-- Blizzard runs message-event filters once per chat frame registered for the
-- event, so one message reaches these filters once for every window that shows
-- it. The repeat throttle stored the message on the first call and therefore
-- reported the very same message as a repeat in the second window: a channel
-- shown in two tabs (General plus a Trade tab, say) only ever appeared in one,
-- and every such line was counted and logged as blocked spam. The keyword and
-- repeat decision belongs to the message, not to the window, so it is made
-- once per lineID (arg11, shared by every frame) and reused for the others.
-- Events without a usable lineID (system lines use 0) are decided every time.
local LINE_DECISION_LIMIT = 64
local lineDecisions = {}
local lineDecisionOrder = {}
local lineDecisionCursor = 0

local function GetChatLineID(...)
    -- `...` starts at arg3 (after msg and author); lineID is arg11.
    local lineID = select(9, ...)
    if type(lineID) == "number" and lineID > 0 and not IsSecretValue(lineID) then
        return lineID
    end
    return nil
end
ns.GetChatLineID = GetChatLineID

local function GetLineDecision(lineID, eventName)
    local entry = lineID and lineDecisions[lineID]
    if entry and entry.event == eventName then
        return entry
    end
    return nil
end

local function RememberLineDecision(lineID, eventName, blocked)
    if not lineID then
        return
    end
    lineDecisionCursor = lineDecisionCursor % LINE_DECISION_LIMIT + 1
    local evicted = lineDecisionOrder[lineDecisionCursor]
    if evicted ~= nil and evicted ~= lineID then
        lineDecisions[evicted] = nil
    end
    lineDecisionOrder[lineDecisionCursor] = lineID
    lineDecisions[lineID] = { event = eventName, blocked = blocked and true or false }
end

function ns.ProcessSpamMessage(eventName, msg, author, ...)
    local db = DB()
    if not db then
        return false
    end

    if not db.enableSpamFilter and not db.enableThrottle then
        return false
    end

    -- Never suppress the player's own channel messages. Forever can render a
    -- readable self echo via CHAT_MSG_CHANNEL even when the message contains a
    -- spam keyword (e.g. WTS) or repeats within the throttle window. If the
    -- client emits the event, it should remain visible regardless of filter
    -- rules. Reuse the surname-aware identity check to avoid mistaking a
    -- different Forever character with the same first name for the player.
    if IsSelfAuthorForMention(author) then
        return false
    end

    local category, channelKey = GetEventCategory(eventName, ...)
    if IsSpamWhitelisted(db, category, author) then
        return false
    end

    if not IsSpamChannelEnabled(db, category, channelKey) then
        return false
    end

    local forms = ns.NormalizeSpamText(msg)
    local reason = nil

    if db.enableSpamFilter then
        local matched = ns.GetSpamMatch(forms)
        if matched then
            reason = "keyword: " .. tostring(matched)
        end
    end

    if not reason then
        reason = GetRepeatReason(db, forms, author, eventName, channelKey)
    end

    if not reason then
        return false
    end

    local action = db.spamFilterMode == "log" and "log" or "block"
    AddSpamDebugLog(action, eventName, author, reason, msg, channelKey)
    return action ~= "log"
end

local function DecorateLink(url)
    if IsSecretValue(url) then
        return url
    end

    local db = DB()
    if not db then
        return url
    end

    local cleanUrl, trailing = url:match("^(.-)([%.,:;!'\"%)%]]*)$")
    cleanUrl = cleanUrl or url
    trailing = trailing or ""

    if cleanUrl == "" then
        return url
    end

    local color = db.urlColor or "0099FF"
    return string.format("|cff%s|Hurl:%s|h[%s]|h|r%s", color, cleanUrl, cleanUrl, trailing)
end

local function TransformPlainTextSegments(text, transformer)
    if type(text) ~= "string" then
        return text
    end
    if type(transformer) ~= "function" then
        return text
    end
    if not text:find("|H", 1, true) then
        return transformer(text)
    end

    local out = {}
    local index = 1
    local length = #text

    while index <= length do
        local hs = text:find("|H", index, true)
        if not hs then
            out[#out + 1] = transformer(text:sub(index))
            break
        end

        if hs > index then
            out[#out + 1] = transformer(text:sub(index, hs - 1))
        end

        local firstClose = text:find("|h", hs + 2, true)
        if not firstClose then
            out[#out + 1] = transformer(text:sub(hs))
            break
        end

        local secondClose = text:find("|h", firstClose + 2, true)
        if not secondClose then
            out[#out + 1] = transformer(text:sub(hs))
            break
        end

        out[#out + 1] = text:sub(hs, secondClose + 1)
        index = secondClose + 2
    end

    return table_concat(out)
end

local function DecorateLinksInSegment(segment)
    if type(segment) ~= "string" or segment == "" then
        return segment
    end

    local output = segment
    for i = 1, #LinkRegexRules do
        local rule = LinkRegexRules[i]
        local startIdx = 1

        -- Checked against the current output, which earlier rules may have
        -- extended, so the skip never hides a match.
        while not rule.gate or string_find(output, rule.gate, 1, rule.plainGate) do
            local s, e, cap1, cap2 = output:find(rule.exp, startIdx)
            if not s then
                break
            end

            local url = cap1
            local tld = cap2
            local isValid = true

            if rule.verifyDomain and tld and not ValidTopLevelDomains[tld:upper()] then
                isValid = false
            end

            if isValid then
                local newLink = DecorateLink(url)
                output = output:sub(1, s - 1) .. newLink .. output:sub(e + 1)
                startIdx = s + #newLink
            else
                startIdx = e + 1
            end
        end
    end

    return output
end

local function DecorateLinksInText(text)
    if type(text) ~= "string" or IsSecretValue(text) then
        return text
    end

    if text:find("|Hurl:", 1, true) then
        return text
    end

    if not text:find("://", 1, true) and not text:find("www.", 1, true) and not text:find("@", 1, true) and not text:find("%.") then
        return text
    end

    return TransformPlainTextSegments(text, DecorateLinksInSegment)
end

ns.DecorateLinksInText = DecorateLinksInText

local MentionCooldowns = {}

local function NormalizeColor(value, fallback)
    value = type(value) == "string" and value:gsub("#", "") or ""
    if value:match("^%x%x%x%x%x%x$") then
        return value
    end
    if value:match("^%x%x%x%x%x%x%x%x$") then
        return value:sub(3)
    end
    return fallback or "ffd700"
end

local function ParseChannelSet(value)
    if type(value) == "table" then
        return value
    end

    local set = {}
    if type(value) ~= "string" or value == "" then
        set.ALL = true
        return set
    end

    for token in value:gmatch("[^,%s]+") do
        token = string_upper(token)
        if token ~= "" then
            set[token] = true
        end
    end

    if next(set) == nil then
        set.ALL = true
    end
    return set
end

local function MentionRuleAppliesToEvent(rule, eventName, ...)
    local channels = ParseChannelSet(rule.channels)
    if channels.ALL then
        return true
    end

    local category, channelKey = GetEventCategory(eventName, ...)
    return channels[category] or channels[channelKey] or false
end

local function GetMentionRules(db)
    if not db or db.enableMentionManager == false or type(db.mentionRules) ~= "table" then
        return nil
    end
    return db.mentionRules
end

local function RuleText(rule)
    local text = rule and (rule.text or rule.word or rule.keyword)
    if type(text) ~= "string" then
        return nil
    end
    text = Trim(text)
    if text == "" then
        return nil
    end
    return text
end

local function GetMentionRuleTerms(rule)
    local text = RuleText(rule)
    if not text then
        return nil
    end

    local terms = { text }
    local isForever = type(ns.IsForeverClient) == "function" and ns.IsForeverClient()
    if not isForever then
        return terms
    end

    local isPlayerIdentity = rule.matchPlayerIdentity == true
    if not isPlayerIdentity and type(ns.IsPlayerMentionIdentityText) == "function" then
        local ok, matchesIdentity = pcall(ns.IsPlayerMentionIdentityText, text)
        isPlayerIdentity = ok and matchesIdentity and true or false
    end
    if not isPlayerIdentity or type(ns.GetPlayerMentionAliases) ~= "function" then
        return terms
    end

    local ok, aliases = pcall(ns.GetPlayerMentionAliases)
    if not ok or type(aliases) ~= "table" then
        return terms
    end

    local seen = {}
    local function keyFor(value)
        if type(value) ~= "string" then
            return nil
        end
        local key = value:gsub("^%s+", ""):gsub("%s+$", "")
        key = key:gsub("%s+", " ")
        if rule.ignoreCase ~= false then
            key = MentionLower(key)
        end
        return key ~= "" and key or nil
    end

    local baseKey = keyFor(text)
    if baseKey then
        seen[baseKey] = true
    end

    for i = 1, #aliases do
        local alias = aliases[i]
        local key = keyFor(alias)
        if key and not seen[key] then
            seen[key] = true
            terms[#terms + 1] = alias
        end
    end

    -- Prefer the full name over its individual components when both begin at
    -- the same byte offset. This keeps "Sebas Moonbloom" as one highlighted
    -- span instead of highlighting only "Sebas".
    table.sort(terms, function(a, b)
        return #a > #b
    end)

    return terms
end

local function CanUseAsciiWordBoundaries(text)
    return type(text) == "string"
        and text:match("^[%w_]")
        and text:match("[%w_]$")
end

local function FindMentionTerm(haystack, term, rule, startIndex)
    local needle = term
    if rule.ignoreCase ~= false then
        needle = MentionLower(needle)
    end

    local escaped = EscapePattern(needle)
    local pattern = escaped
    if rule.wholeWord and CanUseAsciiWordBoundaries(needle) then
        pattern = "%f[%w]" .. escaped .. "%f[%W]"
    end

    return string_find(haystack, pattern, startIndex or 1)
end

local function FindRuleMatch(segment, rule, startIndex)
    local terms = GetMentionRuleTerms(rule)
    if not terms or type(segment) ~= "string" or segment == "" then
        return nil
    end

    local haystack = rule.ignoreCase ~= false and MentionLower(segment) or segment
    local bestStart, bestEnd

    for i = 1, #terms do
        local s, e = FindMentionTerm(haystack, terms[i], rule, startIndex or 1)
        if s and (not bestStart or s < bestStart or (s == bestStart and e > bestEnd)) then
            bestStart, bestEnd = s, e
        end
    end

    return bestStart, bestEnd
end

-- Length of the UI escape sequence starting at `index` (a "|"), or nil when
-- the "|" starts none. Colour codes, texture/atlas/Kstring blocks and the
-- other quoted codes are markup, not chat text: a rule must never match
-- inside them. A short rule such as "70" used to land inside the colour of a
-- rare item ("|cff0070dd"), and a rule inside a texture path broke the icon.
local function EscapeSequenceLength(text, index)
    local code = text:sub(index + 1, index + 1)
    if code == "c" then
        if text:find("^|c%x%x%x%x%x%x%x%x", index) then return 10 end
        local named = text:match("^|cn[^:|]*:", index)
        if named then return #named end
        return nil
    end
    if code == "r" or code == "n" or code == "|" then
        return 2
    end
    local closer = (code == "T" and "|t") or (code == "A" and "|a") or (code == "K" and "|k") or nil
    if closer then
        local finish = text:find(closer, index + 2, true)
        return finish and (finish + 1 - index + 1) or (#text - index + 1)
    end
    return nil
end

-- Applies `transform` to every run of plain text in `segment` and copies the
-- escape sequences between them through untouched.
local function TransformPlainRuns(segment, transform)
    if not string_find(segment, "|", 1, true) then
        return transform(segment)
    end
    local out = {}
    local runStart, index, length = 1, 1, #segment
    while index <= length do
        local bar = string_find(segment, "|", index, true)
        if not bar then break end
        local escapeLength = EscapeSequenceLength(segment, bar)
        if escapeLength then
            if bar > runStart then
                out[#out + 1] = transform(segment:sub(runStart, bar - 1))
            end
            out[#out + 1] = segment:sub(bar, bar + escapeLength - 1)
            index = bar + escapeLength
            runStart = index
        else
            index = bar + 1
        end
    end
    if runStart <= length then
        out[#out + 1] = transform(segment:sub(runStart))
    end
    return table_concat(out)
end

local function SegmentContainsRule(segment, rule)
    local found = false
    TransformPlainRuns(segment, function(run)
        if not found and FindRuleMatch(run, rule, 1) ~= nil then
            found = true
        end
        return run
    end)
    return found
end

local HighlightMentionRuleInRun

local function HighlightMentionRuleInSegment(segment, rule)
    if not RuleText(rule) or type(segment) ~= "string" or segment == "" then
        return segment
    end
    return TransformPlainRuns(segment, function(run)
        return HighlightMentionRuleInRun(run, rule)
    end)
end

HighlightMentionRuleInRun = function(segment, rule)
    if segment == "" then
        return segment
    end

    local color = NormalizeColor(rule.color, "ffd700")
    local ok, output = pcall(function()
        local result = {}
        local index = 1

        while index <= #segment do
            local s, e = FindRuleMatch(segment, rule, index)
            if not s then
                result[#result + 1] = segment:sub(index)
                break
            end

            if s > index then
                result[#result + 1] = segment:sub(index, s - 1)
            end
            result[#result + 1] = "|cff" .. color .. segment:sub(s, e) .. "|r"
            index = e + 1
        end

        return table_concat(result)
    end)

    if ok and type(output) == "string" then
        return output
    end
    return segment
end

function ns.GetMentionRuleMatch(messageText, eventName, ...)
    local db = DB()
    local rules = GetMentionRules(db)
    if not rules or type(messageText) ~= "string" or IsSecretValue(messageText) then
        return nil
    end

    for i = 1, #rules do
        local rule = rules[i]
        if type(rule) == "table" and rule.enabled ~= false and RuleText(rule) and MentionRuleAppliesToEvent(rule, eventName, ...) then
            local matched = false
            TransformPlainTextSegments(messageText, function(segment)
                if not matched and SegmentContainsRule(segment, rule) then
                    matched = true
                end
                return segment
            end)
            if matched then
                return rule, i
            end
        end
    end
    return nil
end

function ns.CanPlayMentionRuleSound(rule, index)
    if not rule then
        return false
    end
    local sound = rule.sound
    if type(sound) ~= "string" or sound == "" or sound == "None" then
        return false
    end

    local cooldown = tonumber(rule.cooldown) or 2
    if cooldown < 0 then cooldown = 0 end
    local now = GetTime and GetTime() or 0
    local key = tostring(index or RuleText(rule) or "mention")
    local last = MentionCooldowns[key]
    if last and cooldown > 0 and (now - last) < cooldown then
        return false
    end
    MentionCooldowns[key] = now
    return true
end

function ns.ApplyMentionRules(text, eventName, author, ...)
    local db = DB()
    local rules = GetMentionRules(db)
    if not rules or type(text) ~= "string" or IsSecretValue(text) then
        return text
    end

    local output = text
    local soundQueued = false
    for i = 1, #rules do
        local rule = rules[i]
        if type(rule) == "table" and rule.enabled ~= false and RuleText(rule) and MentionRuleAppliesToEvent(rule, eventName, ...) then
            local matchedRule = false
            output = TransformPlainTextSegments(output, function(segment)
                if not matchedRule and SegmentContainsRule(segment, rule) then
                    matchedRule = true
                end
                return HighlightMentionRuleInSegment(segment, rule)
            end)

            if matchedRule and not soundQueued then
                QueueMentionRuleSound(rule, i, eventName, author, ...)
                soundQueued = true
            end
        end
    end
    return output
end

-- === Render-time mention highlighting (12.0+ fallback) ===
--
-- ns.ApplyMentionRules only ever runs from inside a chat message-event filter. On
-- 12.0+ Chatify does not install those filters by default, because a filter closure
-- on Blizzard's chat dispatch is what silences chat inside encounters. So the
-- highlight has to be applied where the line is drawn: in the AddMessage wrapper.
--
-- The first three attempts at this parked the coloured message on a chat event and
-- swapped it into the rendered line afterwards. That design cannot work, and the
-- reason is dispatch order: Blizzard's chat frames register for CHAT_MSG_* while the
-- default UI loads, long before any addon, so they receive the event and draw the
-- line *before* Chatify's own frame is called. The parked entry always arrived one
-- line too late. It was then found by the *next* message with identical text, which
-- is exactly what was reported - the first "hi" plain, the second "hi" highlighted,
-- and "Hi" starting the count again because the queue was keyed on the exact string.
--
-- The two corruption bugs before that (a colour code inserted into the sender link,
-- and a short rule colouring three letters of a longer word) were the same design
-- failing in other ways: a substring swap has no idea which part of a rendered line
-- it is looking at.
--
-- So nothing is parked. The rules are matched against the line itself, and the
-- channel is read out of the sender hyperlink Blizzard already put there:
--
--     |Hplayer:Malivil-DefiasBrotherhood:9:SAY:|h[Malivil]|h says: hi
--                                        ^^^^ chat type
--
-- TransformPlainTextSegments copies hyperlink blocks through untouched, so the
-- sender name inside the link is never a candidate and the markup cannot be broken.
--
-- The mention *sound* stays on ChatSounds' event frame, where arriving late does not
-- matter and the real event context is available.
local RENDER_LINK_CHAT_TYPES = {
    SAY = "CHAT_MSG_SAY",
    YELL = "CHAT_MSG_YELL",
    GUILD = "CHAT_MSG_GUILD",
    OFFICER = "CHAT_MSG_OFFICER",
    PARTY = "CHAT_MSG_PARTY",
    PARTY_LEADER = "CHAT_MSG_PARTY_LEADER",
    RAID = "CHAT_MSG_RAID",
    RAID_LEADER = "CHAT_MSG_RAID_LEADER",
    RAID_WARNING = "CHAT_MSG_RAID_WARNING",
    INSTANCE_CHAT = "CHAT_MSG_INSTANCE_CHAT",
    INSTANCE_CHAT_LEADER = "CHAT_MSG_INSTANCE_CHAT_LEADER",
    WHISPER = "CHAT_MSG_WHISPER",
    WHISPER_INFORM = "CHAT_MSG_WHISPER_INFORM",
    BN_WHISPER = "CHAT_MSG_BN_WHISPER",
    BN_WHISPER_INFORM = "CHAT_MSG_BN_WHISPER_INFORM",
    BN_CONVERSATION = "CHAT_MSG_BN_CONVERSATION",
    CHANNEL = "CHAT_MSG_CHANNEL",
    COMMUNITIES_CHANNEL = "CHAT_MSG_COMMUNITIES_CHANNEL",
}

-- The mention route that cannot be broken by taint.
--
-- Every other way of showing a mention needs Chatify to rewrite the line Blizzard
-- built, which means either a message-event filter or owning frame.AddMessage. Both
-- put Chatify on Blizzard's chat dispatch; this is the taint-sensitive path the
-- protected-chat diagnostics are designed to isolate.
--
-- This one does not rewrite anything. It builds a second line of Chatify's own and
-- calls AddMessage on the frame. Calling is not writing: no field on any Blizzard
-- frame is touched, so there is nothing to taint and nothing that can raise inside
-- Blizzard's handler afterwards. It is driven from Chatify's own event frame in
-- ChatSounds, which is a separate dispatch from the chat frame's OnEvent entirely.
--
-- The cost is honest and visible: the message appears twice, once as Blizzard drew it
-- and once as Chatify's alert. That is the trade for a route with no failure mode.
--
-- What it cannot do: a message whose payload is secret cannot be matched against a
-- rule, because matching means reading it. Blizzard withholds those from addon
-- filters for the same reason. Mentions inside instanced content will therefore stay
-- silent on 12.0+ no matter which route is used, and no amount of work here changes
-- that.
local ALERT_PREFIX = "|cffffd700<>|r "

function ns.BuildMentionAlertLine(text, eventName, author, ...)
    if type(text) ~= "string" or text == "" or IsSecretValue(text) then
        return nil
    end

    -- Reuses the same highlighter the in-line path uses, so the keyword is coloured
    -- identically whichever route announced it.
    local okHighlight, highlighted = pcall(ns.ApplyMentionRules, text, eventName, author, ...)
    if not okHighlight or type(highlighted) ~= "string" then
        highlighted = text
    end

    local name
    if type(author) == "string" and author ~= "" and not IsSecretValue(author) then
        local okShort, short = pcall(function() return author:match("([^%-]+)") or author end)
        name = okShort and type(short) == "string" and short or nil
    end

    if name then
        return ALERT_PREFIX .. string.format("|cffffd700[%s]|r %s", name, highlighted)
    end

    return ALERT_PREFIX .. highlighted
end

-- True when nothing else is going to colour the line, so the alert is the only route
-- left. Checked rather than assumed, because announcing a mention twice is its own
-- bug and the two in-line routes come and go with the client and the filter mode.
function ns.ShouldAnnounceMentionAlert()
    local db = DB()
    if not db or db.mentionEcho == false then
        return false
    end

    if filtersInstalled then
        return false
    end

    local ok, onRender = pcall(ns.ShouldHighlightMentionsOnRender)
    if ok and onRender then
        return false
    end

    return true
end

-- Prints the alert. Returns whether anything was shown, so the caller can tell an
-- alert that was suppressed from one that failed.
function ns.AnnounceMentionAlert(text, eventName, author, ...)
    if not ns.ShouldAnnounceMentionAlert() then
        return false
    end

    local line = ns.BuildMentionAlertLine(text, eventName, author, ...)
    if not line then
        return false
    end

    local frame = _G.DEFAULT_CHAT_FRAME
    if not frame or type(frame.AddMessage) ~= "function" then
        return false
    end

    local ok = pcall(frame.AddMessage, frame, line)
    return ok and true or false
end

function ns.AreMessageFiltersInstalled()
    return filtersInstalled and true or false
end

local function HasActiveMentionRules(db)
    local rules = GetMentionRules(db)
    if not rules then
        return false
    end

    for i = 1, #rules do
        local rule = rules[i]
        if type(rule) == "table" and rule.enabled ~= false and RuleText(rule) then
            return true
        end
    end

    return false
end

-- The render path and the filter path are mutually exclusive by construction: this
-- is keyed on whether the filters are *actually installed*, not on whether they are
-- currently allowed, so there is neither a gap nor an overlap when the lockdown gate
-- flips mid-session.
--
-- The render path also needs somewhere to run. It only ever executes inside the
-- AddMessage wrapper in ChatVisuals, and on a 12.0+ client that wrapper is refused
-- unless the user picked "Maximum features" (ns.CanReplaceChatFrameAddMessage).
-- Reporting true where the wrapper cannot exist would leave the two halves
-- disagreeing about who owns the highlight, and every caller of
-- ns.HighlightMentionsInRenderedLine would be told to expect a colour that nothing
-- is going to apply.
function ns.ShouldHighlightMentionsOnRender()
    if filtersInstalled then
        return false
    end

    local hasPostRender = false
    if type(ns.HasSecurePostRenderAPI) == "function" then
        local okPost, available = pcall(ns.HasSecurePostRenderAPI)
        hasPostRender = okPost and available and true or false
    end

    if not hasPostRender and type(ns.CanReplaceChatFrameAddMessage) == "function" then
        local ok, allowed = pcall(ns.CanReplaceChatFrameAddMessage)
        if ok and not allowed then
            return false
        end
    end

    return HasActiveMentionRules(DB())
end

-- The synthetic event name a rule should be scoped against, read out of the sender
-- hyperlink. Returns nil when the line has no sender link at all - a system message,
-- an addon print, or a line whose sender was withheld - and in that case no rule is
-- applied, because guessing at the channel is worse than not highlighting.
local function GetRenderedLineEvent(text)
    local chatType = text:match("|H[Bb][Nn]player:[^|]-:%d+:([A-Z_]+)")
        or text:match("|Hplayer:[^|]-:%d+:([A-Z_]+)")
    if chatType then
        return RENDER_LINK_CHAT_TYPES[chatType]
    end

    -- Community streams render without a player chat-type field.
    if string_find(text, "|Hchannel:community:", 1, true)
        or string_find(text, "|Hchannel:Community:", 1, true) then
        return "CHAT_MSG_COMMUNITIES_CHANNEL"
    end

    return nil
end

-- Extra arguments GetEventCategory expects for numbered channels, recovered from the
-- channel hyperlink so that a rule scoped to a specific channel still resolves.
local function GetRenderedChannelName(text)
    local name = text:match("|Hchannel:channel:%d+|h%[([^%]]*)%]")
    if name then
        -- Blizzard renders "2. General"; the category matcher wants the name.
        return name:match("^%d+%.%s*(.+)$") or name
    end
    return nil
end

function ns.HighlightMentionsInRenderedLine(text)
    if type(text) ~= "string" or text == "" then
        return text
    end

    if not ns.ShouldHighlightMentionsOnRender() then
        return text
    end

    local event = GetRenderedLineEvent(text)
    if not event then
        return text
    end

    local rules = GetMentionRules(DB())
    if not rules then
        return text
    end

    local channelName = event == "CHAT_MSG_CHANNEL" and GetRenderedChannelName(text) or nil

    local output = text
    for i = 1, #rules do
        local rule = rules[i]
        if type(rule) == "table" and rule.enabled ~= false and RuleText(rule)
            and MentionRuleAppliesToEvent(rule, event, channelName) then
            output = TransformPlainTextSegments(output, function(segment)
                return HighlightMentionRuleInSegment(segment, rule)
            end)
        end
    end

    return output
end

-- Kept as the single "mention configuration changed" entry point. The capture frame
-- it used to manage is gone; all that remains is re-resolving the AddMessage
-- wrapper, which is what actually applies the highlight now.
function ns.RefreshMentionRuntime()
    if type(ns.RefreshChannelLabelHook) == "function" then
        pcall(ns.RefreshChannelLabelHook)
    end
end

function ns.RefreshMentionRenderCapture()
    return ns.ShouldHighlightMentionsOnRender()
end

function ns.StopMentionRenderCapture()
end

function ns.FormatLinksOnly(msg)
    if type(msg) ~= "string" then
        return msg
    end

    local safeMsg = type(ns.TryMakeSafeText) == "function" and ns.TryMakeSafeText(msg) or msg
    if type(safeMsg) ~= "string" then
        return msg
    end

    local ok, result = pcall(function()
        return DecorateLinksInText(safeMsg)
    end)

    if ok and type(result) == "string" then
        return result
    end

    return msg
end

function ns.FormatMessageSilently(msg, eventName, author, ...)
    suppressMentionSound = true
    local ok, result = pcall(ns.FormatMessage, msg, eventName, author, ...)
    suppressMentionSound = false
    if ok then
        return result
    end
    return msg
end

function ns.FormatMessage(msg, eventName, author, ...)
    local db = DB()
    if type(msg) ~= "string" or not db then
        return msg
    end

    local argCount = select("#", ...)
    local args = { ... }

    local safeMsg = type(ns.TryMakeSafeText) == "function" and ns.TryMakeSafeText(msg) or msg
    if type(safeMsg) ~= "string" then
        return msg
    end

    local ok, result = pcall(function()
        local output = safeMsg

        if type(ns.ApplyMentionRules) == "function" then
            output = ns.ApplyMentionRules(output, eventName, author, unpackValues(args, 1, argCount))
        end

        output = DecorateLinksInText(output)

        return output
    end)

    if ok and type(result) == "string" then
        return result
    end

    return msg
end

-- Spam decision plus formatting for one readable line, shared by both filter
-- processors. The first chat frame of a line decides and formats it (and may
-- play the mention sound); the other frames showing the same line reuse that
-- result instead of normalising, matching and re-formatting it again.
local function ProcessReadableLine(event, safeMsg, author, ...)
    local lineID = GetChatLineID(...)
    local entry = GetLineDecision(lineID, event)
    if entry then
        if entry.blocked then
            return true
        end
        if entry.input == safeMsg and entry.output ~= nil then
            return false, entry.output
        end
        local output = ns.FormatMessageSilently(safeMsg, event, author, ...)
        entry.input, entry.output = safeMsg, output
        return false, output
    end

    if ns.ProcessSpamMessage(event, safeMsg, author, ...) then
        RememberLineDecision(lineID, event, true)
        return true
    end

    local output = ns.FormatMessage(safeMsg, event, author, ...)
    RememberLineDecision(lineID, event, false)
    entry = GetLineDecision(lineID, event)
    if entry then
        entry.input, entry.output = safeMsg, output
    end
    return false, output
end

local function SystemOnlyFilter(self, event, msg, author, ...)
    if ns.ShouldHideSystemChatEvent(event, msg) then return true end
    -- Returning nothing preserves Blizzard's original, potentially secret args.
end

local function LegacyMessageProcessor(self, event, msg, author, ...)
    local db = DB()
    if not db then
        return false, msg, author, ...
    end

    if ns.ShouldHideSystemChatEvent(event, msg) then
        return true
    end

    if type(ns.CanMutateChatPayload) == "function" then
        if not ns.CanMutateChatPayload(event, msg, author, ...) then
            return false, msg, author, ...
        end
    else
        if IsSecretValue(msg) or IsSecretValue(author) then
            return false, msg, author, ...
        end

        if type(ns.CanAccessChatValue) == "function" and not ns.CanAccessChatValue(msg, author, ...) then
            return false, msg, author, ...
        end

        if type(msg) ~= "string" then
            return false, msg, author, ...
        end
    end

    local blocked, output = ProcessReadableLine(event, msg, author, ...)
    if blocked then
        return true
    end
    return false, output, author, ...
end

local function RetailRestrictedProcessor(self, event, msg, author, ...)
    -- Never touch whisper/BNet payloads on modern Retail: protected tab routing plus
    -- secret senders during chat lockdown. Returning nothing keeps Blizzard's original,
    -- untainted varargs.
    if type(ns.IsWhisperSensitiveEvent) == "function" and ns.IsWhisperSensitiveEvent(event) then
        return
    end

    local db = DB()
    if not db then
        return
    end

    if ns.ShouldHideSystemChatEvent(event, msg) then
        return true
    end

    -- Taint safety: when the payload cannot be safely read/mutated (secret value or
    -- inaccessible during lockdown), return NOTHING. Re-emitting `false, msg, author,
    -- ...` would launder the secret sender through addon code and taint Blizzard's
    -- history token conversion on this and subsequent chat events.
    if type(ns.CanMutateChatPayload) == "function" then
        if not ns.CanMutateChatPayload(event, msg, author, ...) then
            return
        end
    else
        if IsSecretValue(msg) or IsSecretValue(author) then
            return
        end

        if type(ns.CanAccessChatValue) == "function" and not ns.CanAccessChatValue(msg, author, ...) then
            return
        end

        if type(msg) ~= "string" then
            return
        end
    end

    local blocked, output = ProcessReadableLine(event, msg, author, ...)
    if blocked then
        return true
    end
    return false, output, author, ...
end

-- Installs the message-event filters appropriate for the current client.
--
-- On 12.0+ this is deliberately re-entrant: ns.CanUseMessageEventFilters() returns
-- false while chat messaging lockdown is active, so RegisterMessageFilter becomes a
-- no-op and nothing is attached to Blizzard's chat dispatch for the duration of the
-- encounter. ns.RefreshMessageFilters (driven by ADDON_RESTRICTION_STATE_CHANGED and
-- the encounter/challenge fallbacks) calls back into RefreshFilterState below when
-- the lockdown flips, which reinstalls or withdraws the filters accordingly.
local function InstallMessageFilters()
    if filtersInstalled then
        return
    end

    local spamAvailable = not (type(ns.IsFeatureAvailable) == "function" and not ns.IsFeatureAvailable("spamFilters"))
    local mentionsAvailable = not (type(ns.IsFeatureAvailable) == "function" and not ns.IsFeatureAvailable("mentions"))
    if not spamAvailable and not mentionsAvailable then
        return
    end

    if type(ns.CanUseMessageEventFilters) == "function" and not ns.CanUseMessageEventFilters() then
        return
    end

    local retailRestricted = type(ns.IsRetailSecretValueBuild) == "function"
        and ns.IsRetailSecretValueBuild()

    local installedAny = false
    if retailRestricted then
        for i = 1, #RetailRestrictedEvents do
            if RegisterMessageFilter(RetailRestrictedEvents[i], RetailRestrictedProcessor) then
                installedAny = true
            end
        end
        if RegisterMessageFilter("CHAT_MSG_SYSTEM", SystemOnlyFilter) then installedAny = true end
    else
        for i = 1, #BaseEvents do
            if RegisterMessageFilter(BaseEvents[i], LegacyMessageProcessor) then
                installedAny = true
            end
        end
    end

    for _, event in ipairs({ "CHAT_MSG_CHANNEL_JOIN", "CHAT_MSG_CHANNEL_LEAVE",
        "CHAT_MSG_CHANNEL_NOTICE", "CHAT_MSG_CHANNEL_NOTICE_USER", "CHAT_MSG_BN_INLINE_TOAST_ALERT" }) do
        if RegisterMessageFilter(event, SystemOnlyFilter) then installedAny = true end
    end

    filtersInstalled = installedAny
end

-- Called by ns.RefreshMessageFilters whenever the lockdown gate flips.
local function RefreshFilterState(allowed)
    if allowed then
        InstallMessageFilters()
    else
        UnregisterMessageFilters()
    end

    -- ns.ShouldHighlightMentionsOnRender is keyed on filtersInstalled, which was
    -- just changed, so the render fallback has to be re-resolved here or the
    -- Mention Manager stays dead for the rest of the session.
    if type(ns.RefreshMentionRuntime) == "function" then
        ns.RefreshMentionRuntime()
    end
end

if type(ns.RegisterFilterRefreshHandler) == "function" then
    ns.RegisterFilterRefreshHandler(RefreshFilterState)
end

function Filters:HookCommunities()
    if type(ns.IsFeatureAvailable) == "function" and not ns.IsFeatureAvailable("communities") then
        return
    end
    if communitiesHooked or IsVirtualMode() then
        return
    end

    if CommunitiesChatLineMixin and CommunitiesChatLineMixin.SetMessage then
        local function callback(frame, messageInfo)
            if type(messageInfo) ~= "table" or not frame or not frame.Message then
                return
            end

            -- Follow the same rule Prat uses on modern chat data: check the value
            -- before any string operation, comparison, or formatting.
            local sourceText = type(ns.TryMakeSafeText) == "function" and ns.TryMakeSafeText(messageInfo.text) or nil
            if type(sourceText) ~= "string" then
                return
            end

            local author
            if type(ns.TryMakeSafeText) == "function" then
                author = ns.TryMakeSafeText(messageInfo.author)
                if not author then author = ns.TryMakeSafeText(messageInfo.sender) end
                if not author then author = ns.TryMakeSafeText(messageInfo.displayName) end
            end

            local formatter = ns.FormatMessage
            local ok, formatted = pcall(formatter, sourceText, "CHAT_MSG_COMMUNITIES_CHANNEL", author)
            local finalText = ok and formatted or sourceText
            if type(finalText) == "string" then
                pcall(frame.Message.SetText, frame.Message, finalText)
            end

            if ns.db and ns.Lists and ns.Lists.Fonts then
                local fontId = ns.db.fontID
                local fontPath = nil
                if type(ns.ResolveFontPath) == "function" then
                    fontPath = ns.ResolveFontPath(fontId)
                elseif fontId then
                    local LSM = LibStub and LibStub("LibSharedMedia-3.0", true) or nil
                    fontPath = LSM and LSM.Fetch and LSM:Fetch("font", fontId, true) or nil
                end
                if fontPath then
                    local _, size, flags = frame.Message:GetFont()
                    if type(ns.SafeSetFont) == "function" then
                        ns.SafeSetFont(frame.Message, fontPath, size, flags)
                    else
                        pcall(frame.Message.SetFont, frame.Message, fontPath, size, flags)
                    end
                end
            end
        end

        local hooked = false
        if type(ns.SafeSecureHook) == "function" then
            hooked = ns.SafeSecureHook(self, CommunitiesChatLineMixin, "SetMessage", callback)
        elseif type(self.SecureHook) == "function" then
            hooked = pcall(self.SecureHook, self, CommunitiesChatLineMixin, "SetMessage", callback) and true or false
        end
        communitiesHooked = hooked or communitiesHooked
    end
end

function Filters:ADDON_LOADED(_, name)
    if name == "Blizzard_Communities" then
        self:HookCommunities()
        self:UnregisterEvent("ADDON_LOADED")
    end
end

function Filters:OnEnable()
    ns.UpdateSpamCache()

    if Chatify and Chatify.db and Chatify.db.profile then
        ns.EnforceRetailSafeMode(Chatify.db.profile)
    end

    if type(ns.RegisterEventIfSupported) == "function" then
        ns.RegisterEventIfSupported(self, "FRIENDLIST_UPDATE", "FRIENDLIST_UPDATE")
        ns.RegisterEventIfSupported(self, "BN_FRIEND_LIST_SIZE_CHANGED", "BN_FRIEND_LIST_SIZE_CHANGED")
        ns.RegisterEventIfSupported(self, "BN_FRIEND_INFO_CHANGED", "BN_FRIEND_INFO_CHANGED")
    else
        pcall(self.RegisterEvent, self, "FRIENDLIST_UPDATE", "FRIENDLIST_UPDATE")
        pcall(self.RegisterEvent, self, "BN_FRIEND_LIST_SIZE_CHANGED", "BN_FRIEND_LIST_SIZE_CHANGED")
        pcall(self.RegisterEvent, self, "BN_FRIEND_INFO_CHANGED", "BN_FRIEND_INFO_CHANGED")
    end

    InstallMessageFilters()

    -- Runs unconditionally: on clients where the filters did install this is a
    -- cheap no-op, and where they did not it is the only thing that makes mention
    -- highlighting work at all.
    if type(ns.RefreshMentionRuntime) == "function" then
        ns.RefreshMentionRuntime()
    end

    if type(ns.IsAddOnLoadedCompat) == "function" and ns.IsAddOnLoadedCompat("Blizzard_Communities") then
        self:HookCommunities()
    elseif C_AddOns and C_AddOns.IsAddOnLoaded then
        local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, "Blizzard_Communities")
        if ok and loaded then
            self:HookCommunities()
        elseif type(ns.RegisterEventIfSupported) == "function" then
            ns.RegisterEventIfSupported(self, "ADDON_LOADED", "ADDON_LOADED")
        else
            pcall(self.RegisterEvent, self, "ADDON_LOADED")
        end
    elseif type(ns.RegisterEventIfSupported) == "function" then
        ns.RegisterEventIfSupported(self, "ADDON_LOADED", "ADDON_LOADED")
    else
        pcall(self.RegisterEvent, self, "ADDON_LOADED")
    end
end


function Filters:OnDisable()
    UnregisterMessageFilters()
    -- Not RefreshMentionRenderCapture: UnregisterMessageFilters has just cleared
    -- filtersInstalled, so a refresh would read "filters absent" and switch the
    -- fallback ON while the module is being switched off.
    if type(ns.StopMentionRenderCapture) == "function" then
        ns.StopMentionRenderCapture()
    end
    self:UnregisterAllEvents()
    if type(self.UnhookAll) == "function" then
        self:UnhookAll()
    end
    communitiesHooked = false
end
