-- Arrange the existing option objects by task. Profile keys and runtime handlers
-- stay with their original objects; no SavedVariables migration is needed.
local _, ns = ...
local Layout = {}
ns.OptionsLayout = Layout
local function T(text) return ns.Locale:Get(text) end
local unpack = unpack or table.unpack

function Layout:Apply(options)
    local old = options.args
    local general, tools, setup = old.tabGeneral.args, old.tabTools.args, old.tabSetup.args
    local root = { headerInfo = old.headerInfo, groupLanguage = general.groupLanguage }
    options.args, options.childGroups = root, "tree"
    local function page(key, name, order, node)
        node = node or { type = "group", args = {} }
        node.name, node.order, node.inline = T(name), order, false
        root[key] = node
        return node.args
    end
    local function group(parent, key, name, order)
        local node = { type = "group", inline = true, name = T(name), order = order, args = {} }
        parent[key] = node
        return node.args
    end
    local function move(source, target, keys)
        for i, key in ipairs(keys) do
            local node = source[key]
            if node then target[key], source[key], node.order = node, nil, i end
        end
    end
    root.settingsHelp = { type = "description", order = 1,
        name = T("Pick a section on the left or type in the search box. Text fields save with Enter or Apply, Esc cancels an edit. Hover any setting to read its help. Shift + mouse wheel adjusts a slider.") }
    root.groupLanguage.order = 30
    root.groupLanguage.args.languageOverride.sorting = ns.Locale.order

    local appearance = page("appearance", "Appearance", 10)
    appearance.groupText, appearance.groupTimestamps = general.groupText, general.groupTimestamps
    appearance.groupText.order, appearance.groupTimestamps.order = 1, 4
    local text = appearance.groupText.args
    move(text, group(appearance, "senders", "Player Names & Icons", 2),
        { "shortPlayerNames", "senderLevel", "senderLevelHideMax", "senderRaceIcon", "senderClassIcon", "senderIconScale", "senderIconOffset" })
    move(text, group(appearance, "links", "Links & Tooltips", 3), { "urlColor", "hoverHyperlinkTooltips" })
    local stamp = appearance.groupTimestamps.args
    for _, key in ipairs({ "timestampID", "useServerTime", "timestampPost" }) do
        local original = stamp[key].disabled
        stamp[key].disabled = function(info)
            return not ns.Chatify.db.profile.enableTimestamps
                or (type(original) == "function" and original(info)) or original == true
        end
    end

    local windows = page("windows", "Chat Windows & Tabs", 20)
    windows.groupWindow, windows.groupTabSetup = general.groupWindow, setup.groupTabSetup
    windows.groupOwnChannelEcho = general.groupOwnChannelEcho
    windows.groupWindow.order, windows.groupTabSetup.order = 1, 4
    if windows.groupOwnChannelEcho then windows.groupOwnChannelEcho.order = 5 end
    for _, key in ipairs({ "btnSetup", "btnRestoreDefaultTabs" }) do
        windows.groupTabSetup.args[key].disabled = function()
            return type(InCombatLockdown) == "function" and InCombatLockdown()
        end
    end
    move(windows.groupWindow.args, group(windows, "fading", "Message Fading", 2), { "disableChatFade", "chatFadeTime" })
    move(windows.groupWindow.args, group(windows, "buttons", "Blizzard Chat Buttons", 3), { "hideBlizzardChatButtons" })

    page("quickButtons", "Quick Chat Buttons", 30, general.groupQuickButtons)
    local quick = root.quickButtons.args
    move(quick, group(quick, "quickAppearance", "Button Appearance", 20),
        { "quickChatButtonTheme", "quickChatPanelAlpha", "quickChatButtonAlpha", "quickChatButtonSize", "quickChatButtonFontScale" })
    move(quick, group(quick, "quickPosition", "Button Position & Spacing", 30),
        { "quickChatButtonSide", "quickChatButtonAlign", "quickChatButtonAvoidNative", "quickChatButtonGap", "quickChatButtonXOffset", "quickChatButtonYOffset", "quickChatButtonSpacing", "quickChatResetPlacement" })

    page("channels", "Channel Names", 40, old.tabChannels)
    page("composer", "Message Composer", 90, old.tabComposer)
    local composer = root.composer.args.groupComposer.args
    move(composer, group(root.composer.args, "composerFormat", "Message Format", 2),
        { "chunkLimit", "continuation", "showCounter", "spellcheckIntegration", "perLineHelp" })
    move(composer, group(root.composer.args, "composerFlow", "Sending & Drafts", 3),
        { "defaultChannel", "importCurrentDraft", "autoPreview", "autoAdvance", "lockFinalChunk", "rememberWhisperTarget" })
    root.composer.args.groupComposerAutomation.order = 4

    page("filters", "Spam & System Filters", 50, tools.groupSpam)
    local spam = root.filters.args
    spam.spamCore.order, spam.spamKeywordList.order, spam.spamThrottle.order = 1, 2, 3
    spam.spamWhitelist.order, spam.spamChannels.order = 4, 5
    local system = group(spam, "systemMessages", "System Messages", 6)
    move(spam.spamCore.args, system, { "hideSystemSpam" })
    system.hideSystemSpam.name = T("Hide Channel Notices")
    system.hideSystemSpam.desc = T("Hide channel changes and channel join/leave notices. Player chat stays visible.")
    local function setNotice(key, value)
        ns.Chatify.db.profile[key] = value
        if type(ns.SyncNativeStatusToastControl) == "function" then ns.SyncNativeStatusToastControl() end
        if type(ns.RefreshChannelLabelHook) == "function" then ns.RefreshChannelLabelHook() end
    end
    local function noticeToggle(key, name, desc, order)
        system[key] = { type = "toggle", order = order, name = T(name), desc = T(desc),
            get = function() return ns.Chatify.db.profile[key] end,
            set = function(_, value) setNotice(key, value) end }
    end
    noticeToggle("hidePlayerStatusMessages", "Hide Online/Offline Notices",
        "Hide friend, Battle.net and guild login/logout notices. Other system messages stay visible.", 2)
    noticeToggle("hideGroupRosterMessages", "Hide Group Join/Leave Notices",
        "Hide party and raid membership notices. Party, raid and instance player messages stay visible.", 3)
    noticeToggle("hideBattleRosterMessages", "Hide Battle Join/Leave Notices",
        "Hide battleground and arena player join/leave notices, including joined the battle summaries. Protected messages may remain visible.", 4)
    system.nativeAudioHelp = { type = "description", order = 5,
        name = T("Channel, group and battleground notices normally have no separate Blizzard sound. Battle.net online/offline toasts can play a sound independent of chat messages.") }
    noticeToggle("mutePlayerStatusSounds", "Silence Battle.net Online/Offline Alerts",
        "Also disable Blizzard's online/offline Battle.net popups and their sounds via the game's Social settings. Friend requests, whispers, and other sounds stay enabled. Original settings are restored when unchecked.", 6)
    system.mutePlayerStatusSounds.disabled = function()
        return not ns.Chatify.db.profile.hidePlayerStatusMessages
            or not (type(ns.NativeStatusToastControlAvailable) == "function"
                and ns.NativeStatusToastControlAvailable())
    end
    spam.spamCore.args.spamFilterMode.disabled = function() return not ns.Chatify.db.profile.enableSpamFilter end
    -- Scan choices remain editable before enabling the filter. Guild scanning,
    -- however, is bypassed by the whitelist and must not look active then.
    spam.spamChannels.args.scanGuild.disabled = function()
        return ns.Chatify.db.profile.spamWhitelist.guild ~= false
    end
    spam.spamChannels.args.scanGuild.desc = T("Disable the Guild / Officer whitelist to filter guild messages.")

    page("mentions", "Mention Manager", 60, old.tabMentions)
    local edit = root.mentions.args.groupMentionEdit
    edit.disabled = function()
        local rules = ns.Chatify.db.profile.mentionRules
        return type(rules) ~= "table" or #rules == 0
    end
    for _, key in ipairs({ "selectedMentionRule", "removeMentionRule" }) do
        root.mentions.args.groupMentionRules.args[key].disabled = edit.disabled
    end
    page("sounds", "Sounds", 70, old.tabSounds)
    for _, option in pairs(root.sounds.args.groupSoundChannels.args) do
        if option.type == "select" then option.chatifySound = true end
    end
    edit.args.mentionSound.chatifySound = true
    page("autoReply", "Auto Reply", 80, old.tabAutoReply)
    local reply = root.autoReply.args.groupReplyBehaviour.args
    move(reply, group(root.autoReply.args, "replyDelivery", "Recipients & Cooldown", 2),
        { "onlyFriends", "guildReplyEnabled", "autoNotify", "cooldown" })
    root.autoReply.args.groupReplyMessages.order = 3

    page("copy", "Copy Chat", 100, tools.groupCopy)
    local copy = root.copy.args
    move(copy, group(copy, "copyTabs", "Copy Window Tabs", 20),
        { "copyTabsHeader", "copyTabMode", "copyTabFrames", "resetCopyTabFrames" })
    -- The group heading already identifies the tab selection controls.
    copy.copyTabs.args.copyTabsHeader.hidden = true
    page("history", "Chat History", 110, tools.groupHistory)
    local profiles = page("profiles", "Profiles & Backup", 120)
    profiles.groupProfileBackup = tools.groupProfileBackup
    profiles.groupProfileBackup.order = 1
    move(setup.groupMaintenance.args, group(profiles, "resetProfile", "Reset Profile", 2), { "btnReset" })

    -- Explain unavailable controls using the very same capability result that
    -- powers runtime diagnostics and protected-client shortcut routing.
    local maintenance = page("maintenance", "Compatibility & Diagnostics", 130)
    local availability = group(maintenance, "availability", "Feature Availability", 0)
    local features = {
        { "autoReplyWhisper", "Whisper Auto Reply" },
        { "autoReplyBNet", "Battle.net Auto Reply" },
        { "autoReplyGuild", "Guild Auto Reply" },
        { "virtualChat", "Virtual Chat" },
        { "nativeCopy", "Native Copy" },
        { "mentions", "Mentions" },
        { "composer", "Message Composer" },
    }
    availability.capabilities = {
        type = "description", order = 1,
        name = function()
            local lines = { T("Unavailable features are listed here rather than silently disappearing from Settings.") }
            for _, entry in ipairs(features) do
                local support = type(ns.GetFeatureSupport) == "function" and ns.GetFeatureSupport(entry[1]) or "unavailable"
                local status = support == "supported" and T("Available")
                    or (support == "warning" and T("Limited") or T("Unavailable"))
                lines[#lines + 1] = "• " .. T(entry[2]) .. ": " .. status
                if support == "warning" and type(ns.GetFeatureWarningText) == "function" then
                    local warning = ns.GetFeatureWarningText(entry[1])
                    if type(warning) == "string" and warning ~= "" then
                        lines[#lines + 1] = "   " .. T(warning)
                    end
                elseif support == "unavailable" then
                    if type(ns.IsRetailSecretValueBuild) == "function" and ns.IsRetailSecretValueBuild()
                        and (entry[1] == "autoReplyWhisper" or entry[1] == "autoReplyBNet" or entry[1] == "virtualChat") then
                        lines[#lines + 1] = "   " .. T("Disabled to respect protected chat values.")
                    else
                        lines[#lines + 1] = "   " .. T("Required client capability is unavailable.")
                    end
                end
            end
            return table.concat(lines, "\n")
        end,
    }

    maintenance.groupSafety, maintenance.groupMaintenance = general.groupSafety, setup.groupMaintenance
    maintenance.groupSafety.order, maintenance.groupMaintenance.order = 1, 3
    maintenance.availability.order = 0.5
    maintenance.spamDebug = spam.spamDebug
    spam.spamDebug = nil
    maintenance.spamDebug.order = 2
    -- Preserve the feature gate when moving this group outside the filters page.
    maintenance.spamDebug.hidden = root.filters.hidden
    local reports = group(maintenance, "reports", "Diagnostic Reports", 4)
    for i, entry in ipairs({ { "PrintClientCompatibilityReport", "Print Client Compatibility Report" },
        { "PrintChatTaintReport", "Print Chat Compatibility Report" },
        { "PrintSavedVariablesReport", "Print Saved Settings Report" },
        { "PrintChatEntryTrace", "Print Chat Entry Trace" } }) do
        reports[entry[1]] = { type = "execute", order = i, name = T(entry[2]), func = entry[1] }
    end

    -- Each channel type is one row: its name, mode and live preview together
    -- instead of a section header, a "Mode" dropdown and a separate preview.
    for _, sectionKey in ipairs({ "groupChannelBuiltin", "groupChannelNamed" }) do
        local section = root.channels.args[sectionKey]
        for _, rowGroup in pairs(section and section.args or {}) do
            local mode = type(rowGroup) == "table" and rowGroup.args and rowGroup.args.mode
            local preview = mode and rowGroup.args.preview
            if rowGroup.type == "group" and mode and preview and preview.hidden == nil then
                local title, describe = rowGroup.name, preview.name
                rowGroup.chatifyFlat = true
                preview.hidden = true
                local function rowTitle(info)
                    local name = type(title) == "function" and title(info) or title
                    return tostring(name or "")
                end
                mode.name = function(info)
                    local shown = type(describe) == "function" and describe(info) or describe
                    return rowTitle(info) .. "  —  " .. tostring(shown or "")
                end
                local labelInput = rowGroup.args.label
                if labelInput and type(labelInput.name) == "string" then
                    local caption = labelInput.name
                    labelInput.name = function(info) return rowTitle(info) .. ": " .. caption end
                end
            end
        end
    end

    -- Navigation categories, in page order.
    local categories = {
        { "Look & Feel", { "appearance", "windows", "quickButtons", "channels" } },
        { "Messages & Alerts", { "filters", "mentions", "sounds", "autoReply" } },
        { "Tools", { "composer", "copy", "history" } },
        { "Profiles & System", { "profiles", "maintenance" } },
    }
    for _, entry in ipairs(categories) do
        for _, key in ipairs(entry[2]) do
            if root[key] then root[key].chatifyCategory = T(entry[1]) end
        end
    end

    -- A page's on/off switch drives the navigation status dot, the notice at
    -- the top of the page and the Overview quick switches. The original
    -- option object stays the single source of truth.
    local function find(node, key, path)
        for childKey, child in pairs(node.args or {}) do
            local childPath = { unpack(path) }
            childPath[#childPath + 1] = childKey
            if childKey == key then return child, childPath end
            if child.type == "group" then
                local found, foundPath = find(child, key, childPath)
                if found then return found, foundPath end
            end
        end
    end
    local masters = {
        { "quickButtons", "quickChatButtons" },
        { "channels", "shortChannels" },
        -- System notice filters on this page work on their own, so keyword
        -- blocking gets a quick switch but does not mark the page as off.
        { "filters", "enableSpamFilter", true },
        { "mentions", "enableMentionManager" },
        { "sounds", "enable" },
        { "autoReply", "enableAutoReply" },
        { "composer", "composerEnabled" },
        { "history", "enableHistory" },
    }
    local quickSwitches = group(root, "features", "Features", 10)
    local function call(option, field, info, ...)
        local fn = option[field]
        if type(fn) ~= "function" then return fn end
        return fn(info, ...)
    end
    for i, entry in ipairs(masters) do
        local pageKey, optionKey, partial = entry[1], entry[2], entry[3]
        local pageNode = root[pageKey]
        local option, path = nil, nil
        if pageNode then option, path = find(pageNode, optionKey, { pageKey }) end
        if option and option.type == "toggle" then
            local function info()
                local result = { unpack(path) }
                result.option = option
                return result
            end
            if not partial then
                pageNode.chatifyMaster = function() return call(option, "get", info()) and true or false end
            end
            quickSwitches[pageKey] = {
                type = "toggle", order = i, name = option.name, desc = option.desc,
                chatifyPage = pageKey, chatifyNoSearch = true,
                hidden = function()
                    return call(pageNode, "hidden", { pageKey }) == true or call(option, "hidden", info()) == true
                end,
                disabled = function() return call(option, "disabled", info()) == true end,
                get = function() return call(option, "get", info()) end,
                set = function(_, value) return call(option, "set", info(), value) end,
            }
        end
    end

    -- Descendants form sections in one scrollable page, including dynamic
    -- per-channel rows previously hidden behind another level of tabs.
    local function inline(node)
        for _, child in pairs(node.args or {}) do
            if child.type == "group" then child.inline = true; inline(child) end
        end
    end
    for _, node in pairs(root) do inline(node) end
end
