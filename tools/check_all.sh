#!/usr/bin/env bash
# Required source validation. Every missing dependency and failed check is fatal.
# Tag publishing also depends on this gate; live-client taint remains manual.
set -euo pipefail
cd "$(dirname "$0")/.."

require() {
    if ! command -v "$1" >/dev/null 2>&1; then
        printf 'FAIL required dependency unavailable: %s\n' "$1" >&2
        exit 2
    fi
}
require python3
lua_version=${CHATIFY_LUA_VERSION:-5.1}
case "$lua_version" in 5.1|5.4) ;; *) echo 'Unsupported Lua test version' >&2; exit 2 ;; esac
lua_cmd="lua$lua_version"
luac_cmd="luac$lua_version"

passed=0
optional_skips=0
run() {
    local label=$1
    shift
    printf '\n=== REQUIRED: %s ===\n' "$label"
    local logfile
    logfile=$(mktemp)
    if ! "$@" > "$logfile" 2>&1; then
        cat "$logfile"
        rm -f "$logfile"
        printf 'FAIL: %s\n' "$label" >&2
        exit 1
    fi
    cat "$logfile"
    if grep -Eq '(^|[[:space:]])FAIL([[:space:]:]|$)' "$logfile"; then
        rm -f "$logfile"
        printf 'FAIL: required test printed a failure: %s\n' "$label" >&2
        exit 1
    fi
    if grep -Eq '(^|[[:space:]])SKIP([[:space:](:]|$)' "$logfile"; then
        rm -f "$logfile"
        printf 'FAIL: required test SKIP: %s\n' "$label" >&2
        exit 1
    fi
    rm -f "$logfile"
    printf 'PASS: %s\n' "$label"
    passed=$((passed+1))
}

# Python audits intentionally run outside the Lua fixture loop.
run "Lua audit lexer controls" python3 tools/lua_source_probe.py
run "asset integrity and Ukrainian fonts" python3 tools/assets_audit.py
run "Forever documented API inventory" python3 tools/forever_schema_audit.py
run "Forever schema negative controls" python3 tools/forever_schema_probe.py
run "symbols" python3 tools/check_symbols.py
run "static audit" python3 tools/audit.py
run "legacy API audit negative controls" python3 tools/api_audit_probe.py
run "secret guard audit" python3 tools/secret_guard_audit.py
run "luacheck static analysis" bash tools/luacheck_gate.sh
run "locale coverage" python3 tools/locale_audit.py
run "locale coverage negative controls" python3 tools/locale_audit.py --self-test
run "TOC consistency (release versions set by tag)" python3 tools/generate_tocs.py --check --ignore-version
run "tag-driven release TOC metadata" python3 tools/tag_version_probe.py
run "R1-08 package validator negative controls" python3 tools/package_validation_probe.py
run "Guarded tag release workflow contract" python3 tools/release_workflow_probe.py
run "R1-08 real AceDB staging control" python3 tools/stage_acedb_probe.py
# Python audits above run even when Lua is unavailable. Missing Lua is then
# a hard failure (never a green partial suite).
require "$luac_cmd"
require "$lua_cmd"
run "Lua $lua_version parser" "$luac_cmd" -p ./*.lua locale/*.lua

run "TOC-driven smoke test" "$lua_cmd" tools/smoketest.lua
run "modern namespace signatures and no retries" "$lua_cmd" tools/chat_api_probe.lua
run "Forever API call and identity contracts" "$lua_cmd" tools/forever_api_probe.lua
for mode in classic retail; do
    run "load/$mode" env CHATIFY_STUB_MODE="$mode" "$lua_cmd" tools/stub/load_test.lua
    run "history fallback/$mode" env CHATIFY_STUB_MODE="$mode" "$lua_cmd" tools/history_probe.lua
    run "post-render security contracts/$mode" env CHATIFY_STUB_MODE="$mode" "$lua_cmd" tools/render_taint_probe.lua
    run "mentions/$mode" env CHATIFY_STUB_MODE="$mode" "$lua_cmd" tools/mention_probe.lua
    run "commands/$mode" env CHATIFY_STUB_MODE="$mode" "$lua_cmd" tools/command_probe.lua
done
run "quick chat button placement" "$lua_cmd" tools/quick_placement_probe.lua
run "chat screen reserve (clamp insets)" "$lua_cmd" tools/chat_screen_reserve_probe.lua
run "composer hardware-event gate (12.1.7 EMOTE)" "$lua_cmd" tools/composer_hardware_gate_probe.lua
run "copy" "$lua_cmd" tools/copy_probe.lua
run "public hooks" "$lua_cmd" tools/hook_probe.lua
run "SavedVariables serialization" "$lua_cmd" tools/savedvars_test.lua
run "strict API capabilities" "$lua_cmd" tools/strict_api_probe.lua
run "R1-01 atomic profile backups" "$lua_cmd" tools/profile_integrity_probe.lua
run "R1-02 post-hook lifecycle" "$lua_cmd" tools/frame_hook_lifecycle_probe.lua
run "legacy AddMessage wrapper chain" "$lua_cmd" tools/addmessage_chain_probe.lua
run "virtual chat never throttles group and whisper lines" "$lua_cmd" tools/router_group_probe.lua
run "character level after the sender name" "$lua_cmd" tools/sender_level_probe.lua
run "font resolution and retired font migration" "$lua_cmd" tools/font_migration_probe.lua
run "R1-04 history/render/buffer parity" "$lua_cmd" tools/history_pipeline_probe.lua
run "history storage budget is pruned once per burst" "$lua_cmd" tools/history_prune_probe.lua
run "R1-05/06 friend identity and Unicode keywords" "$lua_cmd" tools/filter_identity_unicode_probe.lua
run "spam decision and mention sound once per chat line" "$lua_cmd" tools/filter_dispatch_probe.lua
run "R1-07 PvP/BG/LFG queues and pending returns" "$lua_cmd" tools/auto_reply_queue_probe.lua
# The UI/UX probe runs the real AceGUI Lua, a packager external that a source
# checkout does not contain. Point ACE3_PATH at an Ace3 checkout (or populate
# libs/) to run it; CHATIFY_REQUIRE_REAL_ACEGUI=1 makes its absence fatal.
acegui_available=0
if "$lua_cmd" -e "package.path='tools/stub/?.lua;'..package.path; os.exit(require('acegui_env').locate() and 0 or 1)"; then
    acegui_available=1
elif [ "${CHATIFY_REQUIRE_REAL_ACEGUI:-0}" = "1" ]; then
    echo 'FAIL: real AceGUI-3.0 required (CHATIFY_REQUIRE_REAL_ACEGUI=1) but not found; set ACE3_PATH or populate libs/' >&2
    exit 1
fi
# R2-04/05/06 viewport, inline hex/picker and keyboard search contracts.
for config in "retail modern" "forever modern" "era legacy" "tbc legacy" "mists modern" "titan modern"; do
    read -r client api <<< "$config"
    run "R2 responsive/colour/keyboard / $client" env CHATIFY_SETTINGS_CLIENT="$client" CHATIFY_SETTINGS_API="$api" "$lua_cmd" tools/settings_responsive_probe.lua
    if [ "$acegui_available" = "1" ]; then
        run "UI/UX viewport and interaction / $client" env CHATIFY_SETTINGS_CLIENT="$client" CHATIFY_SETTINGS_API="$api" "$lua_cmd" tools/uiux_probe.lua
    else
        echo "OPTIONAL SKIP UI/UX viewport and interaction / $client: AceGUI-3.0 not found (set ACE3_PATH)"
        optional_skips=$((optional_skips+1))
    fi
    run "localized system notice filters / $client" env CHATIFY_SETTINGS_CLIENT="$client" "$lua_cmd" tools/system_notice_probe.lua
done
run "R2 native editor/defaults / Retail" env CHATIFY_SETTINGS_CLIENT=retail CHATIFY_SETTINGS_API=modern "$lua_cmd" tools/settings_edit_probe.lua
run "R2 native editor/defaults / Forever" env CHATIFY_SETTINGS_CLIENT=forever CHATIFY_SETTINGS_API=modern "$lua_cmd" tools/settings_edit_probe.lua
run "R2 native editor/defaults / Era legacy" env CHATIFY_SETTINGS_CLIENT=era CHATIFY_SETTINGS_API=legacy "$lua_cmd" tools/settings_edit_probe.lua
run "R2 native editor/defaults / TBC legacy" env CHATIFY_SETTINGS_CLIENT=tbc CHATIFY_SETTINGS_API=legacy "$lua_cmd" tools/settings_edit_probe.lua
run "R2 native editor/defaults / Mists" env CHATIFY_SETTINGS_CLIENT=mists CHATIFY_SETTINGS_API=modern "$lua_cmd" tools/settings_edit_probe.lua

clients=$("$lua_cmd" tools/stub/client_fixtures.lua) || { echo 'FAIL: fixture generation' >&2; exit 1; }
if [ -z "$clients" ]; then echo 'FAIL: fixture list is empty' >&2; exit 1; fi
for client in $clients; do
    run "identity/$client" env CHATIFY_COMPAT_CLIENT="$client" "$lua_cmd" tools/compatibility_probe.lua
    for view in standalone embedded; do
        if [ "$client" = "plunderstorm" ]; then
            # Experimental fixture intentionally has no channel API. Not a pass.
            echo "OPTIONAL SKIP labels/plunderstorm/$view: API deliberately absent in synthetic fixture"
            optional_skips=$((optional_skips+1))
        else
            run "labels/$client/$view" env CHATIFY_LABEL_CLIENT="$client" CHATIFY_LABEL_VIEW="$view" "$lua_cmd" tools/channel_label_probe.lua
        fi
    done
    for api in modern legacy late; do
        run "settings/$client/$api" env CHATIFY_SETTINGS_CLIENT="$client" CHATIFY_SETTINGS_API="$api" "$lua_cmd" tools/settings_probe.lua
    done
done

printf '\nPASS: %d required checks; OPTIONAL SKIP: %d (Plunderstorm channel-label fixtures; UI/UX only when AceGUI is missing).\n' "$passed" "$optional_skips"
printf 'NOT RUN IN SOURCE GATE: real AceDB persistence, packaged libs, live-client taint. See R1-08.\n'
