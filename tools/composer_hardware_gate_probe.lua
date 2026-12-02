-- Composer queue automation must never send a hardware-restricted chat type
-- from a timer. Retail 12.1.7 made EMOTE require a hardware event, so a timed
-- emote raises ADDON_ACTION_BLOCKED unless the gate pauses on it.
--
--     lua5.1 tools/composer_hardware_gate_probe.lua
package.path = "tools/stub/?.lua;" .. package.path
local env = require("wow_env")
env.install(os.getenv("CHATIFY_STUB_MODE") or "retail")

local ns, addonName = {}, "Chatify"
for line in assert(io.open("Chatify.toc")):lines() do
    line = line:gsub("^\239\187\191", ""):gsub("%s+$", "")
    if line ~= "" and not line:match("^#") and line:match("%.lua$") then
        assert(loadfile((line:gsub("\\", "/"))))(addonName, ns)
    end
end

local gate = ns.ComposerAutomationNeedsHardwareEvent
local failures = 0
local function check(label, ok)
    print(string.format("%-44s %s", label, ok and "PASS" or "FAIL"))
    if not ok then failures = failures + 1 end
end

check("gate exported", type(gate) == "function")
if type(gate) == "function" then
    for _, chatType in ipairs({ "SAY", "YELL", "CHANNEL", "EMOTE", "emote" }) do
        check("pauses on " .. chatType, gate(chatType) == true)
    end
    for _, chatType in ipairs({ "PARTY", "RAID", "GUILD", "OFFICER", "WHISPER", "INSTANCE_CHAT" }) do
        check("allows timed " .. chatType, gate(chatType) == false)
    end
    check("rejects non-string", gate(nil) == false and gate(5) == false)
end

if failures > 0 then
    print(("composer hardware gate: FAIL (%d)"):format(failures))
    os.exit(1)
end
print("composer hardware gate: PASS")
