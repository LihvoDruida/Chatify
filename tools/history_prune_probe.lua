-- History storage budget: one coalesced prune instead of one per line.
--
--     lua5.1 tools/history_prune_probe.lua
--
-- The full prune measures every stored line of every tab. It used to run after
-- each line written to history (once per chat window showing the line). Lines
-- now only request a prune; requests made before it runs share one pass, and
-- the budget still holds once it has run.
package.path = "tools/stub/?.lua;" .. package.path
local env = require("wow_env")
env.install("classic")
local ns = {}
for line in assert(io.open("Chatify.toc")):lines() do
    line = line:gsub("^\239\187\191", ""):gsub("%s+$", "")
    if line ~= "" and not line:match("^#") and line:match("%.lua$") then
        assert(loadfile((line:gsub("\\", "/"))))("Chatify", ns)
    end
end
local addon = LibStub("AceAddon-3.0"):GetAddon("Chatify")
pcall(addon.OnInitialize, addon)
local db = addon.db.profile
ns.db = db
db.historyStorageKB = 32

local failures, checks = 0, 0
local function check(label, ok, detail)
    checks = checks + 1
    print(string.format("%-54s %s%s", label, ok and "PASS" or "FAIL", detail and ("  " .. tostring(detail)) or ""))
    if not ok then failures = failures + 1 end
end

local function storedBytes()
    local total = 0
    for _, bucket in pairs(ChatifyHistoryDB.Virtual) do
        for i = 1, #bucket do total = total + #bucket[i] + 16 end
    end
    return total
end

ChatifyHistoryDB = ChatifyHistoryDB or {}
ChatifyHistoryDB.Virtual = {}
for frameID = 1, 4 do
    local bucket = {}
    for i = 1, 200 do bucket[i] = string.rep("x", 120) .. i end
    ChatifyHistoryDB.Virtual[frameID] = bucket
end
local budget = ns.GetHistoryStorageBudgetBytes()
check("fixture starts over budget", storedBytes() > budget, storedBytes() .. " > " .. budget)

local passes = 0
local realPrune = ns.PruneChatifyHistoryStorage
ns.PruneChatifyHistoryStorage = function(...)
    passes = passes + 1
    return realPrune(...)
end

env.pendingTimers = {}
for _ = 1, 50 do ns.RequestChatifyHistoryPrune() end
check("requests do not prune synchronously", passes == 0, passes)
env.runPendingTimers()
check("fifty requests share one prune pass", passes == 1, passes)
check("the budget holds after the pass", storedBytes() <= budget, storedBytes() .. " <= " .. budget)

ns.RequestChatifyHistoryPrune()
env.runPendingTimers()
check("a later request schedules a new pass", passes == 2, passes)

print(string.format("history prune probe: %s (%d checks)", failures == 0 and "PASS" or "FAIL", checks))
os.exit(failures == 0 and 0 or 1)
