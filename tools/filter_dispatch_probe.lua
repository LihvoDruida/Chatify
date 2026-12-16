-- Message-event filters across several chat windows.
--
--     lua5.1 tools/filter_dispatch_probe.lua
--
-- Blizzard calls every message-event filter once per chat frame that shows the
-- event, with the same lineID (arg11) each time. The spam/repeat decision, the
-- statistics and the mention sound belong to the message, not to the window:
--
--   * a line shown in two windows must appear in both (the repeat throttle used
--     to see the second window's call as a repeat and hide the line there);
--   * a real repeat or a keyword hit is blocked in every window and counted once;
--   * the mention sound is queued once per line, even with a zero cooldown;
--   * every window gets the same formatted text.

package.path = "tools/stub/?.lua;" .. package.path
local env = require("wow_env")
env.install("classic")

local filters = {}
_G.ChatFrame_AddMessageEventFilter = function(event, fn)
    filters[event] = filters[event] or {}
    filters[event][#filters[event] + 1] = fn
    return true
end

local ns = {}
for line in assert(io.open("Chatify.toc")):lines() do
    line = line:gsub("^\239\187\191", ""):gsub("%s+$", "")
    if line ~= "" and not line:match("^#") and line:match("%.lua$") then
        assert(loadfile((line:gsub("\\", "/"))))("Chatify", ns)
    end
end
local addon = LibStub("AceAddon-3.0"):GetAddon("Chatify")
pcall(addon.OnInitialize, addon)
pcall(addon.OnEnable, addon)
for _, mod in pairs(addon.modules or {}) do
    pcall(mod.OnInitialize, mod)
    pcall(mod.OnEnable, mod)
end

local db = addon.db.profile
ns.db = db
db.enableTimestamps = false
db.enableSpamFilter = true
db.enableThrottle = true
db.throttleTime = 60
db.throttleMinLength = 5
db.spamKeywords = { "WTS" }
db.enableMentionManager = true
db.mentionRules = { {
    text = "Malivil", color = "ffd700", sound = "Ding", cooldown = 0,
    channels = "ALL", ignoreCase = true, wholeWord = true, enabled = true,
} }
ns.UpdateSpamCache()

local sounds = 0
ns.PlayMentionSound = function() sounds = sounds + 1 end

local failures, checks = 0, 0
local function check(label, ok, detail)
    checks = checks + 1
    print(string.format("%-58s %s%s", label, ok and "PASS" or "FAIL", detail and ("  " .. tostring(detail)) or ""))
    if not ok then failures = failures + 1 end
end

-- Mirrors ChatFrame_MessageEventHandler: filters run in order, each one sees
-- the previous one's arguments; a true first return drops the line.
local function dispatch(frame, event, ...)
    local args, n = { ... }, select("#", ...)
    for _, fn in ipairs(filters[event] or {}) do
        local result = { fn(frame, event, unpack(args, 1, n)) }
        if result[1] then return nil end
        if result[2] ~= nil then
            for i = 2, n + 1 do args[i - 1] = result[i] end
        end
    end
    return args[1]
end

local frames = { {}, {}, {} }
local lineCounter = 5000
local function deliver(msg, author)
    lineCounter = lineCounter + 1
    local shown = {}
    for i, frame in ipairs(frames) do
        shown[i] = dispatch(frame, "CHAT_MSG_CHANNEL", msg, author, "", "2. Trade - City", "", "", 2, 2,
            "Trade - City", 0, lineCounter, "Player-1-0001")
        env.runPendingTimers()
    end
    return shown
end

check("filters installed on CHAT_MSG_CHANNEL", #(filters.CHAT_MSG_CHANNEL or {}) > 0)

local stats = ns.GetSpamFilterStats()
local blockedBefore = stats.blocked or 0

local shown = deliver("Looking for a group for the Onyxia attunement", "Alice-Realm")
check("a line reaches every window", shown[1] ~= nil and shown[2] ~= nil and shown[3] ~= nil,
    tostring(shown[1]) .. " / " .. tostring(shown[2]) .. " / " .. tostring(shown[3]))
check("no window counted as blocked spam", (stats.blocked or 0) == blockedBefore, stats.blocked)

shown = deliver("Looking for a group for the Onyxia attunement", "Alice-Realm")
check("a real repeat is blocked in every window", shown[1] == nil and shown[2] == nil and shown[3] == nil)
check("the repeat is counted once", (stats.blocked or 0) == blockedBefore + 1, stats.blocked)

shown = deliver("WTS shiny sword cheap", "Bob-Realm")
check("a keyword hit is blocked in every window", shown[1] == nil and shown[2] == nil and shown[3] == nil)
check("the keyword hit is counted once", (stats.blocked or 0) == blockedBefore + 2, stats.blocked)

sounds = 0
shown = deliver("Does anyone know where Malivil went?", "Carol-Realm")
check("a mention is highlighted in every window",
    type(shown[1]) == "string" and shown[1]:find("|cffffd700Malivil|r", 1, true) ~= nil
    and shown[1] == shown[2] and shown[2] == shown[3], shown[1])
check("the mention sound plays once per line", sounds == 1, sounds)

shown = deliver("Malivil, are you there?", "Dave-Realm")
check("the next mentioning line plays its own sound", sounds == 2, sounds)

-- Mention highlighting must only touch visible text, never UI escape codes.
local function highlight(rules, text)
    db.mentionRules = rules
    return ns.ApplyMentionRules(text, "CHAT_MSG_GUILD", "Erin-Realm")
end
local function rule(text, color)
    return { text = text, color = color, sound = "None", channels = "ALL", ignoreCase = true, wholeWord = false, enabled = true }
end
local rare = "|cff0070dd|Hitem:19019::::::::60:::::|h[Thunderfury]|h|r"
check("a rule never lands inside an item colour code",
    highlight({ rule("70", "ff0000") }, "lvl 70 with " .. rare) == "lvl |cffff000070|r with " .. rare,
    highlight({ rule("70", "ff0000") }, "lvl 70 with " .. rare))
check("a second rule never lands inside the first rule's colour",
    highlight({ rule("tank", "00ff00"), rule("ff", "ff0000") }, "need tank") == "need |cff00ff00tank|r",
    highlight({ rule("tank", "00ff00"), rule("ff", "ff0000") }, "need tank"))
check("a rule never lands inside a texture path",
    highlight({ rule("tex", "ff0000") }, "look |TInterface\\Icons\\tex.blp:0|t here") == "look |TInterface\\Icons\\tex.blp:0|t here")

-- Localized clients name the numbered channels in their own language; the
-- zone channel ID (arg7) still tells Trade, General and LFG apart.
local function category(channelName, zoneChannelID)
    local _, key = ns.GetChatifyEventCategory("CHAT_MSG_CHANNEL", "", channelName, "", "", zoneChannelID, 2, "", 0, 1)
    return key
end
check("a localized Trade channel is recognised by its zone ID", category("2. Торговля - Город", 2) == "TRADE", category("2. Торговля - Город", 2))
check("a localized General channel is recognised by its zone ID", category("1. Allgemein - Sturmwind", 1) == "GENERAL", category("1. Allgemein - Sturmwind", 1))
check("a custom channel stays a plain channel", category("5. MeineGilde", 0) == "CHANNEL", category("5. MeineGilde", 0))

db.spamChannelRules = { TRADE = false }
lineCounter = lineCounter + 1
local localized = dispatch(frames[1], "CHAT_MSG_CHANNEL", "WTS another shiny sword", "Fred-Realm", "", "2. Торговля - Город", "", "", 2, 2,
    "Торговля - Город", 0, lineCounter, "Player-1-0002")
check("turning Trade off also spares the localized Trade channel", localized ~= nil, localized)
db.spamChannelRules = {}

print(string.format("filter dispatch probe: %s (%d checks)", failures == 0 and "PASS" or "FAIL", checks))
os.exit(failures == 0 and 0 or 1)
