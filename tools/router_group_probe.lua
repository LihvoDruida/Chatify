-- Virtual-chat router: group and whisper lines are never throttled.
--
--     lua5.1 tools/router_group_probe.lua
--
-- The router sees rendered lines without an event name. Party, raid, guild
-- and whisper lines must never be eaten by its duplicate throttle or keyword
-- filter ("go", "kick", "pull" repeat constantly). Whispers carry no channel
-- link and used to be recognised by the text before "%s" in the localized
-- templates: "%s whispers:" has none, so whispers were throttled, and
-- "To %s: " exempted any public line that merely contained "To ".
package.path = "tools/stub/?.lua;" .. package.path
local env = require("wow_env")
env.install("classic")
local ns = {}
for line in assert(io.open("Chatify.toc")):lines() do
    if not line:match("^#") and line:match("%.lua%s*$") then
        assert(loadfile((line:gsub("\\", "/"))))("Chatify", ns)
    end
end
local addon = assert(LibStub("AceAddon-3.0"):GetAddon("Chatify"))
assert(pcall(addon.OnInitialize, addon))
ns.HasSecurePostRenderAPI = function() return false end

local db = addon.db.profile
db.enableTimestamps = false
db.enableHistory = false
db.enableSpamFilter = false
db.enableThrottle = true
db.throttleTime = 60
db.useVirtualChat = true
local Router = addon:GetModule("Router")
local frame = ChatFrame1
local delivered = {}
frame.AddMessage = function(_, text) delivered[#delivered + 1] = text end
Router:ApplyToAllFrames()

local failures, checks = 0, 0
local function check(label, ok, detail)
    checks = checks + 1
    print(string.format("%-56s %s%s", label, ok and "PASS" or "FAIL", detail and ("  " .. tostring(detail)) or ""))
    if not ok then failures = failures + 1 end
end
local clock = 1000
GetTime = function() return clock end
local function sendTwice(line)
    delivered = {}
    frame:AddMessage(line)
    clock = clock + 2
    frame:AddMessage(line)
    clock = clock + 2
    return #delivered
end

check("router wraps AddMessage", frame.AddMessage ~= nil)
check("a repeated whisper is shown both times",
    sendTwice("|Hplayer:Alice-Realm:41:WHISPER:ALICE|h[Alice]|h whispers: go") == 2)
check("a repeated outgoing whisper is shown both times",
    sendTwice("To |Hplayer:Alice-Realm:42:WHISPER:ALICE|h[Alice]|h: ok") == 2)
check("a repeated party line is shown both times",
    sendTwice("|Hchannel:PARTY|h[Party]|h |Hplayer:Bob-Realm:43:PARTY:|h[Bob]|h: kick") == 2)
check("a repeated guild line is shown both times",
    sendTwice("|Hchannel:GUILD|h[Guild]|h |Hplayer:Cat-Realm:44:GUILD:|h[Cat]|h: pull") == 2)
check("a repeated public line containing \"To \" is throttled",
    sendTwice("|Hchannel:channel:2|h[2. Trade]|h |Hplayer:Dan-Realm:45:CHANNEL:2|h[Dan]|h: Welcome To the market") == 1)
check("a repeated say line is throttled",
    sendTwice("|Hplayer:Eve-Realm:46:SAY:|h[Eve]|h says: Selling stuff here") == 1)

print(string.format("router group probe: %s (%d checks)", failures == 0 and "PASS" or "FAIL", checks))
os.exit(failures == 0 and 0 or 1)
