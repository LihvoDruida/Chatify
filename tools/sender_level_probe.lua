-- Character level after the sender's name.
--
--     lua5.1 tools/sender_level_probe.lua
--
-- Levels come from the group, guild roster, friends, /who and seen units. The
-- level is added inside the sender link label only, the link target is left
-- alone, unknown senders and system notices stay unchanged, and nothing
-- happens while the option is off.
package.path = "tools/stub/?.lua;" .. package.path
local env = require("wow_env")
env.install("classic")

GetNormalizedRealmName = function() return "DefiasBrotherhood" end
local units = {
    player = { "Tester", nil, 60 },
    party1 = { "Alice", nil, 42 },
    target = { "Zed", "Argent Dawn", 17 },
}
UnitExists = function(unit) return units[unit] ~= nil end
UnitIsPlayer = function(unit) return units[unit] ~= nil end
UnitName = function(unit) local u = units[unit]; if u then return u[1], u[2] end end
UnitLevel = function(unit) local u = units[unit]; return u and u[3] or 0 end
IsInRaid = function() return false end
GetNumGuildMembers = function() return 2 end
GetGuildRosterInfo = function(i)
    if i == 1 then return "Bob-DefiasBrotherhood", "Officer", 1, 70 end
    return "Carol-Stormrage", "Member", 2, 33
end
GetMaxPlayerLevel = function() return 70 end
GetQuestDifficultyColor = function() return { r = 1, g = 0.5, b = 0 } end

local ns = {}
for line in assert(io.open("Chatify.toc")):lines() do
    if not line:match("^#") and line:match("%.lua%s*$") then
        assert(loadfile((line:gsub("\\", "/"))))("Chatify", ns)
    end
end
local addon = assert(LibStub("AceAddon-3.0"):GetAddon("Chatify"))
assert(pcall(addon.OnInitialize, addon))
local db = addon.db.profile
ns.db = db

local failures, checks = 0, 0
local function check(label, ok, detail)
    checks = checks + 1
    print(string.format("%-60s %s%s", label, ok and "PASS" or "FAIL", detail and ("  " .. tostring(detail)) or ""))
    if not ok then failures = failures + 1 end
end

local Levels = addon:GetModule("SenderLevels")
local line = "|Hchannel:GUILD|h[Guild]|h |Hplayer:Bob-DefiasBrotherhood:51:GUILD:|h[|cffc79c6eBob|r]|h: hi"

check("the option is off by default", db.senderLevel == false)
check("nothing changes while the option is off", ns.AddSenderLevelToText(line) == line)

db.senderLevel = true
assert(pcall(Levels.OnEnable, Levels))
Levels:OnTargetChanged()
env.runPendingTimers()

check("guild roster level is known", ns.GetKnownSenderLevel("Bob-DefiasBrotherhood") == 70, ns.GetKnownSenderLevel("Bob-DefiasBrotherhood"))
check("own-realm name without realm resolves", ns.GetKnownSenderLevel("Bob") == 70)
check("party member level is known", ns.GetKnownSenderLevel("Alice-DefiasBrotherhood") == 42)
check("cross-realm target level is known", ns.GetKnownSenderLevel("Zed-ArgentDawn") == 17)
check("other-realm guild member is not mixed up", ns.GetKnownSenderLevel("Carol") == nil and ns.GetKnownSenderLevel("Carol-Stormrage") == 33)

local out = ns.AddSenderLevelToText(line)
check("level goes inside the sender label",
    out == "|Hchannel:GUILD|h[Guild]|h |Hplayer:Bob-DefiasBrotherhood:51:GUILD:|h[|cffc79c6eBob|r:|cffff800070|r]|h: hi", out)
check("the link target is unchanged", out:find("|Hplayer:Bob-DefiasBrotherhood:51:GUILD:|h", 1, true) ~= nil)

local unknown = "|Hplayer:Nobody-DefiasBrotherhood:52:SAY:|h[Nobody]|h says: hi"
check("an unknown sender stays unchanged", ns.AddSenderLevelToText(unknown) == unknown)
local notice = "|Hplayer:Bob|h[Bob]|h has come online."
check("a system notice link is left alone", ns.AddSenderLevelToText(notice) == notice)
local said = ns.AddSenderLevelToText("|Hplayer:Zed-ArgentDawn:53:SAY:|h[Zed]|h says: yo")
check("cross-realm sender gets its level", said:find("[Zed:|cffff800017|r]|h", 1, true) ~= nil, said)

db.senderLevelHideMax = true
check("maximum level is hidden when asked", ns.AddSenderLevelToText(line) == line)
check("lower levels still show with max hidden", ns.AddSenderLevelToText(said:gsub(":|cffff800017|r", "")):find(":|cffff800017|r", 1, true) ~= nil)
db.senderLevelHideMax = false

local rendered = ns.TransformRenderedChatLine(line, "CHAT_MSG_GUILD", nil, nil)
check("the chat transform adds the level", type(rendered) == "string" and rendered:find(":|cffff800070|r]", 1, true) ~= nil, rendered)

print(string.format("sender level probe: %s (%d checks)", failures == 0 and "PASS" or "FAIL", checks))
os.exit(failures == 0 and 0 or 1)
