## Unreleased — Character level next to the sender

- New option **Level After Sender Name** (Appearance → Player Names & Icons, off by default) shows the character level after the sender's name, e.g. `[Bob:70]`, coloured by difficulty. Clicking the name works as before.
- The game does not send the level with chat messages, so it is shown for characters the client knows: your group, guild, friends, `/who` results and players you target, mouse over or see on nameplates. Other senders appear without a level.
- **Hide Maximum Level** leaves the level out for max-level characters, so only lower levels stand out.

## Unreleased — Diagnostics: faster chat filters and bug fixes

- **Several chat windows:** a line shown in more than one window is no longer hidden as a "repeat" in the second window. Spam statistics and the mention sound now count each message once, and the formatted text is reused for the other windows instead of being rebuilt (about 2.5× less Lua work per line with four windows).
- **Localized clients:** the per-channel spam toggles and mention scopes for Trade, General and LFG now work when these channels have translated names.
- **Mentions:** a highlight rule never lands inside item colour codes, another rule's colour or texture paths, so links and icons no longer break.
- **Virtual chat:** whispers and group/guild lines are recognised by the sender link instead of English template text.
- **Auto-reply:** a `%` in the queue message no longer breaks the reply. The activity check stays idle when auto-reply is off or has nothing queued.
- **Speed:** URL patterns that cannot match are skipped, plain ASCII spam text is tokenized in one pass, the secret-value build check is cached, and the history storage limit is enforced once per burst instead of on every line.

## Unreleased — Retail 12.1.7 support

- **Retail 12.1.7:** the TOC now lists Interface `120107`, so the live client no longer marks Chatify as out of date. `120105`, `120100` and `120007` stay as fallbacks.
- **Composer queue automation:** 12.1.7 made `/emote` (EMOTE) require a hardware click, like Say, Yell and channels. Automation now pauses on Emote chunks and waits for a manual **Send** instead of triggering an `ADDON_ACTION_BLOCKED` error. A new probe keeps the restricted chat-type list covered.

## Unreleased — Left side makes room next to every chat window

- Choosing **Left** for the quick chat buttons now makes room by itself for **every** chat window: the main/docked chat, each undocked window, temporary whisper windows and an undocked combat log. A window that sits too close to the left screen edge is moved right just far enough (out of combat), and its screen clamp keeps it from being dragged back under the buttons. Docked tabs move with the dock; closed windows are left alone. There is no separate option.
- Choosing **Right** or **Automatic**, or hiding the quick buttons, puts **all** moved windows back exactly where they were and restores Blizzard's clamp values. A window you moved yourself in the meantime keeps your position; a window that is docked again goes back too.
- Original positions are remembered per character and per window, so this also works after `/reload`. If something else keeps putting a window back (e.g. Edit Mode), Chatify stops after three tries for that window.

## Unreleased — Quick buttons keep the chosen side

- Choosing **Left** (or **Right**) for the quick chat buttons is now always respected. When that side has no room on screen, the buttons use a free spot in Blizzard's chat button column or stay on the chosen side just inside the screen edge, instead of jumping to the other side of the chat. Only **Automatic** may pick the other side.

## Unreleased — Bug fixes from the module audit

- **Profile export/import:** reopening the window no longer stacks another copy on top of the previous one.
- **Ukrainian:** the 13 profile backup error messages are translated; a new locale audit keeps every key used in code present in both locales.
- **Older clients (no `TransformMessages`):** toggling virtual chat no longer drops another addon's chat hook, and no longer leaves extra channel-label passes running on every line.
- **Fonts:** players who picked "Exo 2 (Chatify)" before June 2026 get Exo 2 again instead of a silent fallback to Friz Quadrata; the saved setting is migrated and the unused root `fonts/` folder is removed.

## Unreleased — Package cleanup

- Stop shipping development leftovers to players: a 2.9 MB git bundle, stale `START_HERE.txt` notes, and three Lua files no TOC loaded (`ChatMultiPost.lua`, replaced by the Composer in September; the `ChatProxy.lua` prototype; the old `locale_loader.lua`).
- Drop `Chatify_WrathLegacy.toc`: WoW does not load that suffix, and `Chatify_Wrath.toc` already covers interface 30405.
- The package validator now rejects Lua files that no TOC loads, development artifacts (`.bundle`, `.patch`, scripts) and a TOC count that differs from the generator; the TOC generator rejects flavor TOCs it does not produce.

## Unreleased — Quick Chat horizontal offset

- Add a **Quick Button Horizontal Offset** slider (`-100–100`, default `0`) next to the vertical offset. Positive moves the stack right on screen, negative moves it left, applied after the edge gap and native-button clearance.
- Lets a chat docked against the left screen edge pull left-side quick buttons back on-screen or line them up with Blizzard's chat button column. Existing positions are unchanged; **Reset Quick Button Position** also resets this offset.
- Quick buttons can no longer disappear off-screen. If the chosen side does not fit, the stack automatically moves into a free gap of Blizzard's chat button column (avoiding native buttons and Chatify's own toolbar), otherwise to the opposite chat edge, otherwise just inside the screen edge. Native controls are never moved. Covered by `tools/quick_placement_probe.lua`.

## Unreleased (DEV) — Channel change notices in Forever

- Fix **Hide channel notices** for completed `Changed Channel: [1. General - Moonglade]` / `Changed Channel: [3. LocalDefense - Moonglade]` lines even when the client or a translator uses different `CHAT_YOU_CHANGED_NOTICE` globals.
- Recognize fully formatted join/leave/change notices in typed system/channel messages, including Blizzard hyperlink formatting and optional `[N. Channel]` prefix; do not suppress ordinary player text or mismatched channel labels.
- Keep channel filtering independent of online/offline and sound settings. Add regression cases for native `CHAT_MSG_SYSTEM`, channel message types, and enabled/disabled options across six client fixtures. Live-client tests remain necessary.

## Unreleased (DEV) — Translated presence notices in Forever

- Fix the **Hide player online/offline messages** switch for system lines translated into Ukrainian by other addons while the client uses different GlobalStrings.
- Match the observed `тепер у мережі` / `вийшов з мережі` forms only as complete system/BNet notice lines (also in a known SYSTEM chat message type), never as ordinary guild/party/player text.
- Add isolated regression cases for client-localized messages, translated notice suppression, and message-type safety across all client fixtures.

## Unreleased — Native system notices and sound integration

- Filter native channel, friend/guild presence, party/raid roster and battleground membership notices independently using each client's localized Blizzard formats. Include legacy channel change messages delivered through `CHAT_MSG_SYSTEM` and direct-render Battle.net toast tokens.
- Add an **opt-in** Battle.net online/offline popup-and-sound switch beside the System Messages filters. Uses only native `showToastOnline` / `showToastOffline` Social CVars when available, never globally disables SFX or mutes shared sound files.
- Snapshot native Social settings in the addon-wide SavedVariables and restore on opt-out, profile change or active-addon disable; preserve both values through reloads. Unsupported clients keep the audio control disabled; no guessing of sound IDs or direct Blizzard hook overrides.
- Validate native-text filtering across Retail, Forever, Era, TBC, Mists and Titan modeled clients, sound-setting restoration, Lua parsing and package integrity. Real-game verification remains outstanding.

## Unreleased — Unified native chat button column

- Restore the original gold Blizzard-style Settings, Copy and History icons, now always stacked as **one vertical column** instead of a horizontal row.
- Place the Chatify column in an available vertical gap within the original Blizzard chat sidebar, aligned to the game's button width. Scan visible native controls; never move, resize, reparent, or hide them to create space.
- If no internal gap is large enough, keep a vertical fallback below/above the native strip or next to it rather than overlapping native controls with a row. Follow chat and button visibility/size changes through passive hooks.
- Preserve channel hotkeys, settings/profile behavior, quick-chat docking options and native UI themes. Verify geometry with the screenshot-style fixture and multi-client regressions; live in-game visuals remain to be verified.

## Unreleased — Native settings and chat UI/UX polish

- Keep the original complete Chatify settings window and Overview; all existing categories, search, profiles and option callbacks remain intact.
- Embed the complete editor into Blizzard AddOns settings at full readable scale on sufficiently large canvases. On smaller game Settings panels, use Blizzard-style navigation buttons for the full window, chat tabs, Quick Chat Buttons and appearance rather than squeezing the editor.
- Close Blizzard Settings through its normal panel action when launching the independent full editor; preserve per-profile drafts when switching hosts.
- Improve settings navigation with visible active-section highlighting and one-click search clearing. Retain text and colour validation, confirmation, category search and feature availability notices.
- Replace direct edits of Blizzard chat-button OnShow scripts with passive hooks; restore only buttons hidden by Chatify when this option is turned off. Original chat anchors and scripts remain owned by the game.
- Tested against source-driven Retail, Forever, Era, TBC, Mists and Titan fixtures; real client appearance and taint still require in-game testing.

## Unreleased — Quick Chat button docking & native UI preservation

- Added **Left / Right / Automatic** docking for the Quick Chat channel buttons. Automatic chooses the side with more usable screen space.
- Added **Top / Center / Bottom** vertical alignment and extended fine adjustment (`0–100` gap, `-100–100` vertical shift). Zero horizontal gap is now supported; existing positions are retained by default.
- Native Blizzard chat controls remain owned and positioned by the game. Chatify settings, copy and history icons use their own detached host on all supported clients, not just Classic.
- Optional native sidebar clearance prevents a left- or right-docked Quick Chat strip from overlapping default Blizzard controls. It does not move or reparent Blizzard frames.
- Panel background hugs its actual buttons; tooltips open outward from the selected side. Docking follows active chat tabs, resized chat windows and UI-layout refreshes.

## Unreleased — Forever self-message visibility (development build)

- Keep the player's own General/Trade messages out of Chatify's keyword and repeat-message spam filters, including the render fallback. Respect Forever surname identity and non-Forever realm qualifiers.
- Add an opt-in **Show local copies of my General and Trade messages** setting on Forever. If a native chat echo is observed within 1.25 seconds, do not show a second line. Otherwise show an explicitly unverified local preview in subscribed chat windows.
- Do not intercept or modify `SendChatMessage`, tamper with secure chat frames, claim delivery, or enable this feature on other WoW clients. Test with Forever's live chat event stream before shipping as a tagged release.

## 2.18.7 — Client-aware UI/UX fixes

- Fit Composer, help and Copy/History to the available UI viewport. Scroll the full Composer form and restore pooled AceGUI frame scale on release.
- Fix Composer method argument handling during reopening, preview rebuilding, import and shutdown; remove callbacks that reference released widgets.
- Measure wrapped Copy/History text with the active chat font; separate the translated History source label from its search field and preserve search focus.
- Keep Settings/Copy/History sidebar navigation available without channel routing APIs, and refresh channel controls after late API availability.
- Preserve uncommitted settings while moving between standalone and game settings hosts. Keep disabled rows hoverable for explanations and recheck profile/runtime restrictions before confirmed actions.
- Refresh popup frame levels on host changes and size confirmation panels for their text.
- Add six required UI regression runs using shipped AceGUI Lua under both Lua 5.1 and 5.4; live rendering and taint certification still require the game client.

## 2.18.6 — Forever 70532 API contracts

- Audit API references against the generated Forever 1.60.1.70532 source contracts; keep Interface 16001.
- Build proper PlayerLocation objects for C_PlayerInfo.GetName. Use Camelot NameUtil and the regional-name predicate to distinguish a surname from unitServer.
- Use C_NameUtil for surname-preserving identity keys; prevent friend, self-sound and auto-reply collisions between characters with the same first name.
- Prefer live chat edit-box getters and ParseText methods, reject protected/stale getter fallbacks, and stop cyclic frame-link traversal.
- Respect explicit rejection from Battle.net SendWhisper and SetCVar; distinguish loaded from loading addons.
- Use C_EventUtils.IsEventValid before event registration and extend /chatifycompat diagnostics.
- Add 40 targeted Forever contract checks plus source integration probes for actual Blizzard Lua implementations. CI verifies a pinned source snapshot; live security testing remains manual.

## 2.18.5 — API and validation modernization

- Prefer current ChatFrameUtil APIs, including when they load after startup; preserve complete return tuples and never retry failed operations with a different signature.
- Route composer, replies and the retained MultiPost module through guarded send adapters. Keep deprecated calls inside feature-detected compatibility adapters.
- Fix addon theme detection so a negative modern query does not call a deprecated global.
- Run source validation under Lua 5.1 and 5.4, including post-hook lifecycle, history fallback, responsive settings, asset integrity and Ukrainian font glyph checks.
- Validate embedded libraries, assets, XML references, interfaces, archive paths and exact release ZIP bytes before publishing. Release versions come exclusively from the new triggering tag.
- Repair stale smoke/history/render/persistence probes and improve Lua comment/string masking in static audits.
- Preserve the supplied game interface targets; no unverified interface bump or downgrade. Live-client taint verification remains required.

## UI/UX stage R2-01–R2-03 — 2026-10-13 (source candidate, not a tagged release)

- Commit numeric range edits on Enter or focus loss; accept comma or dot decimals, clamp to the option's min/max/step, preserve invalid drafts rather than silently reverting them.
- Add per-field pending/error feedback for numeric and textual input, with Escape restoring the last saved value and profile-aware draft isolation.
- Route Blizzard panel Defaults through an explicit confirmation and the same ResetProfile operation used by the standalone Reset Profile control; cancel leaves the profile unchanged.
- Surface client capability decisions in a dedicated Availability page and clarify protected whisper limitations. Report post-render transform capability separately from AddMessage replacement.
- Add R2 field event and reset regressions to mandatory source validation on Retail, Forever, Era, TBC and Mists fixtures.
- Versioning remains based on the triggering Git tag; these source changes do not declare an additional released version. Live WoW, Lua 5.1 and actual Blizzard Defaults behavior are not certified by TexLua.

## 2.18.4 — 2026-10-13 (validation candidate)

- Gate every tag package on a required Lua 5.1/Python source validation job; CI also runs on branches and pull requests. Missing Lua, failed required probes or unapproved SKIP block release.
- Add a negative-control CI test which deliberately breaks profile export limits and must fail.
- Add strict stub API capability tests, separate experimental Plunderstorm SKIPs, and explicitly load the dormant proxy prototype only inside its isolated test; archive probes with pre-postrender assumptions under `tools/legacy`.
- Replace profile export format with checksummed v2 and explicit entry count; reject incomplete, oversized, cyclic and unsupported content rather than silently dropping settings.
- Validate imported types, option values and dynamic maps before mutation; preserve previous profile and restore it if runtime application raises.
- Centralize `AddMessage` post-hook registration for History and ChatTransforms, recover from third-party method replacement, avoid duplicate observers when wrappers call the previous method and survive repeated refreshes.
- Add executable P0 regression probes for atomic profile transfer and hook lifecycle. Source-only archive does not include external libraries; real AceDB and live-client acceptance remain under R1-08.
- Compatibility note: legacy profile export format v1 has no integrity footer and is deliberately not auto-imported; make a fresh v2 backup from the installed profile before updating. This avoids silently importing truncated legacy text.

## 2.18.3 — 2026-10-12

- Fix custom channel labels reverting when an input loses focus and redraws
  before Apply is clicked. Valid labels also save on focus loss; Enter and Apply
  continue to work, and Escape cancels the edit.
- Keep input drafts tied to their option path and profile so pooled controls and
  refreshes cannot overwrite unfinished edits or move them to another setting.
- Retain invalid drafts for correction instead of silently replacing them with
  the old value; keep add actions on explicit submission.
- Count the 12-character channel label limit as UTF-8 characters instead of bytes.
- Add input-event regressions for built-in/custom channels, Unicode, '#' prefixes,
  validation, profile switches and backup roundtrip in both settings layouts.

## 2.18.2 — 2026-10-10

- Detect Forever through Camelot project constants or interface range as well as
  its TOC marker; distinguish Plunderstorm from Classic and recognize future
  Classic patch ranges without conflating game identity with API capabilities.
- Generate every flavor TOC, including Camelot and legacy Wrath, with correct
  identity metadata; restore Titan 38002 and Era 11509 packaging targets and keep
  supported generic TOC fallback interfaces together.
- Preserve LoadAddOn failure reasons and add indexed namespace friend lookup
  without whitelisting explicit realm mismatches.
- Share guarded Battle.net sends, validate protected outgoing arguments first,
  normalize modern channel targets and avoid legacy retries after send errors.
- Retry missing build/security probes and failed lockdown queries; keep delayed
  scheduling through OnUpdate when C_Timer is unavailable.
- Fall back to legacy settings registration on canvas errors, render settings
  backgrounds without backdrop methods and ignore invalid chat sidebar fields.
- Add /chatifycompat and its diagnostic settings action, plus 23 client fixtures
  and 69 native settings scenarios in the release checks.

## 2.18.1 — 2026-10-10

- Remove unused AceConfig (including Dialog and Registry), AceDBOptions,
  AceLocale and AceGUI SharedMediaWidgets from the library manifest and packager.
- Refresh native settings directly when channel lists change and use
  LibSharedMedia for font and sound choices without shared AceGUI widgets.
- Remove obsolete AceConfig registration and compartment fallbacks, and the
  optional dependency on the standalone Ace3 addon in every TOC.
- Keep AceGUI for Composer and AceHook for chat hooks, alongside the required
  AceAddon, AceEvent, AceConsole and AceDB libraries.
- Verify native settings in nine client/API combinations with removed library
  lookups explicitly blocked.

## 2.18.0 — 2026-10-10

- Replace the settings dialog with the native Max Camera-style window: sidebar,
  global search, scrollable help and lazy pooled controls.
- Embed the same window in modern game Settings and legacy InterfaceOptions.
- Regroup all 157 existing controls by function without changing profile keys
  or their get/set/action handlers; add three diagnostic report actions.
- Keep client feature gates and dynamic channel/copy-tab lists; improve dependent
  controls and combat availability for chat-tab layout actions.
- Localize new navigation and help in English and Ukrainian and keep game font
  objects for alphabet fallback support.
- Route composer and auto-reply settings shortcuts to their correct sections.
- Guard unreadable values before channel-label parsing and recheck captured
  values inside rendered-message predicates.
- Add a native settings regression probe and propagate pipeline failures in CI.

## 2.17.5 - 2026-10-07

### Filter Engine 3.0 / WoW: Forever

- Fix secure post-render keyword blocking when Forever protects `eventArgs[2]` (sender) but still renders a readable player hyperlink in the chat line.
- Recover the sender only from the already-readable rendered `|Hplayer:...|h` hyperlink instead of touching the protected raw sender value, preserving the friend whitelist without disabling all spam filtering.
- Fall back to the readable rendered line for keyword matching if the original message field itself is protected.
- Do not cache incomplete negative spam decisions, allowing another chat frame/render pass to provide the readable metadata needed for a safe decision.
- Pass the rendered line into both `RemoveMessagesByPredicate` and the guarded Forever pre-render fallback so both paths use the same protected-value-safe logic.
- Extend `/chatifytaint` with post-render transform counters (`observed`, `removedSpam`, `skipped`, `errors`) so a live Forever report shows whether the secure removal path is actually seeing and deleting lines.

## 2.17.4 - 2026-10-07

### Filter Engine 3.0 / WoW: Forever

- Fix keyword spam rules such as `SAFE GOLD` being matched internally but still reaching chat on Forever builds where protected message-event filters are disabled and `TransformMessages` exists without `RemoveMessagesByPredicate`.
- Add a guarded Forever-only pre-render fallback that suppresses readable matched lines without re-enabling the global taint-prone message-event filter path.
- Resolve stored `CHAT_MSG_*` event metadata by capability/layout instead of fixed vararg offsets, covering Forever hybrid chat-frame signatures and future metadata slot shifts.
- Keep secret/inaccessible payloads fail-closed and untouched; the fallback only evaluates readable event payloads and continues to honor channel rules, friend/group whitelists, throttle settings, and Log Only mode.

## 2.17.3 - 2026-09-23

### Fixed

- Hardened Retail/Midnight and WoW: Forever whisper handling against third-party chat taint that can make Blizzard `ChatFrameUtil.SetLastTellTarget()` receive a secret sender on an insecure execution path.
- `SetLastTellTarget` guard now prefers `securecallfunction` to re-enter Blizzard's original helper in its native security context, preserving the reply target when the client supports the secure bridge.
- On clients without the secure bridge, the fallback drops only inaccessible secret tell targets instead of allowing Blizzard's `strupper()` conversion to raise.
- The guard is no longer limited to Chatify-owned `AddMessage` wrappers: Chatify can detect an already-tainted upstream chat surface and install the compatibility guard before the first protected whisper.
- Added `ADDON_LOADED`/world/restriction-state rechecks so late-loading addons are covered without installing the guard on an otherwise clean chat stack.

### Diagnostics

- Runtime chat diagnostics now report the detected external taint owner/surface, the active tell-target guard mode, `MessageEventHandler` ownership, and `ChatFrame1.AddMessage` ownership.
- This makes reports such as `execution tainted by 'CDPulse'` distinguishable from Chatify-originated taint instead of attributing every secret-string failure to the chat addon.

# Chatify Changelog

## 2.17.2 - 2026-09-23

### WoW: Forever

- Add native-aware first-name/surname mention matching for Forever's required two-part character names.
- Prefer `UnitNameUnmodified("player")` for the local identity, then fall back to `C_PlayerInfo.GetName({ unit = "player" })`, `UnitFullName`, and `UnitName`.
- Probe Forever-only `C_PlayerInfo.ShouldDisplaySurname` for diagnostics without depending on it for matching; the public API exposes a display predicate, not separate first-name/surname getters.
- Split only on the Forever flavor and accept both visible `First Surname` and canonical `First-Surname` forms.
- Upgrade existing player-name mention rules in-place so one rule reacts to the first name, surname, and both full-name forms.
- Keep manually edited non-player mention rules independent; editing a player rule away from the current identity disables automatic identity alias expansion.
- Show the resolved Forever first name, surname, API source, and surname-display probe directly in Mention Manager.
- Keep Retail and Classic mention behavior unchanged.

### Mention Manager

- Rework mention matching to choose the earliest/longest alias match, preventing nested highlights when a full name and its first-name/surname aliases overlap.
- Apply whole-word boundaries to ASCII full-name phrases as well as single-word mention rules.

## 2.17.1 - 2026-09-23

### Fixed

- Fix **Raid Warning** short/custom/hidden channel labels on Retail/Midnight when the rendered line is prefixed by a Blizzard/Chatify timestamp.
- Pass the originating `CHAT_MSG_*` event into the render-time channel label transformer so the non-hyperlink `CHAT_RAID_WARNING_GET` fallback can be scoped to `CHAT_MSG_RAID_WARNING` instead of matching unrelated text.
- Preserve any leading timestamp and inline markup while replacing `[Raid Warning]` with the configured value such as `[RW]`.
- Keep the existing hyperlink rewrite for Raid Leader/Raid/Party and the anchored no-event fallback for legacy clients.

## 2.17.0 - 2026-09-23

### Filter Engine 3.0

- Add a protected-client post-render blocking path using the chat frame's stored event metadata and `RemoveMessagesByPredicate`, so readable keyword matches can be removed on WoW: Forever even when message-event filters are intentionally disabled for taint safety.
- Keep legacy `ChatFrame_AddMessageEventFilter` filtering on clients where it is safe; never run both paths for the same message.
- Normalize WoW hyperlink/color/texture/atlas/Kstring markup while preserving readable hyperlink labels.
- Fold zero-width, bidi, combining, full-width, accented Latin, and common Cyrillic/Greek lookalike characters before keyword matching.
- Add conservative leetspeak matching for alphabetic blocklist terms of four or more characters, catching variants such as `b00st` without applying aggressive substitutions to short keywords.
- Cache one spam decision per Blizzard `eventArgs` table so the same message shown in several chat windows is evaluated and logged only once.
- Apply keyword additions/removals immediately without `/reload` and keep the protected-chat mode selector runtime-live.
- Normalize missing/corrupt `spamKeywords` profile data to an empty table during profile setup.
- Let Hide Join/Leave Messages use the same post-render removal path when protected-client event filters are detached.

### WoW: Forever

- Correct `/chatifydb` diagnostics for the current Forever beta SavedVariables restore bug: the client may write SavedVariables successfully but fail to restore them after `/reload`, relog, or restart.
- Stop telling Forever users that an unrestored database necessarily means the file was never written.
- Keep Chatify's AceDB lifecycle unchanged and compatible with external SavedVariables restore workarounds instead of replacing the global database table after AceDB has attached it.

## 2.16.4 - 2026-09-22

### Fixed

- Fix Forever live-tab rendering by routing automatic channel selection through Blizzard's complete `FCF_Tab_OnClick` path when available, including selected-frame, edit-box, fade, and repaint bookkeeping.
- Pass `frame.editBox` rather than the `ChatFrame` itself to `ChatFrameUtil.SetLastActiveWindow` / `ChatEdit_SetLastActiveWindow`.
- Listen to `ChatFrame.OnEditBoxPreSendText` on modern clients so `/p`, `/raid`, `/g`, and related chat types reveal the receiving docked tab after Blizzard resolves the final chat type but before the outgoing line is sent.
- Prefer the dock manager's actual selected window over potentially stale `SELECTED_CHAT_FRAME` / `SELECTED_DOCK_FRAME` globals on hybrid clients.
- Refresh fade/display state after fallback dock selection so a newly selected Forever tab consumes already queued lines immediately.

### Changed

- Default Chatify tab setup now selects configured tabs through the same Blizzard tab-click path used by a real user click, with guarded legacy fallbacks.
- Keep `UpdateHeader` routing as an immediate UI response while using the pre-send callback as the authoritative final routing check on modern/Forever clients.

## 2.16.3 - 2026-09-22

### Fixed

- Route channel membership checks through the current `ChatFrameMixin:ContainsChannel()` API with `ChatFrame_ContainsChannel` retained only as a legacy fallback.
- Route `RemoveAllMessageGroups`, `RemoveAllChannels`, and `AddMessageGroup` through one frame-method compatibility helper instead of assuming equivalent `ChatFrameUtil` functions exist.
- Accept numeric channel targets in the central send wrapper and preserve Blizzard's valid empty-message behavior for AFK/DND clearing.
- Fail closed when protected-client message filters initialize before the saved profile is attached.
- Add the two missing English/Ukrainian localization entries used by Settings.

### Changed

- Remove the unfinished `ChatProxy.lua` prototype from the production package; manifests loaded it, but no runtime path consumed it and its own integration plan was never started.
- Remove the orphaned legacy `locale_loader.lua`; current localization is exclusively handled by `Locales.lua` and `Locale:RegisterLocale`.
- Remove the obsolete `C_BattleNet.SendAccountMessage` fallback; current clients use `C_BattleNet.SendWhisper`, with `BNSendWhisper` retained for legacy clients.
- Re-verify current packaging targets without changing their interface numbers.

## 2.16.2 - 2026-09-21

### Fixed

- Stop stacking secure `AddMessage` history hooks when chat-window refresh events fire.
- Add an eventArgs identity guard so one Blizzard message cannot be stored several times by duplicate post-hook callbacks.
- Migrate 2.16.1 frame history to schema v4 and collapse adjacent duplicate rows created by the old hook stacking bug.
- Keep History Search bound to the currently open chat frame and replace its source even when that frame is empty.
- Use the current frame's own `GetMessageInfo` buffer as the only search fallback; never reuse a previous tab's results.
- Automatically select the docked Blizzard chat tab that receives Guild, Party, Raid, Raid Warning, Instance, Say, or Yell when Chatify changes chat type.
- Apply the same receiving-tab selection to native slash chat type changes through `ChatEdit_UpdateHeader`, preventing Party/Raid messages from remaining hidden until the tab is clicked.


## 2.16.1 - 2026-09-21

### Per-tab history isolation

- Replace CHAT_MSG event-registration routing as the primary History capture path with exact per-ChatFrame `AddMessage` post-hooks.
- Store a line only in the Blizzard chat frame that actually received it, preventing General, Guild, Raid, Whisper, and other tabs from bleeding into each other.
- Keep the old event router only as a fallback when `hooksecurefunc` is unavailable; never run both capture paths at once.
- Persist the new history schema as version 3 with `captureMode = frame-addmessage`.
- Drop legacy frame buckets once when upgrading because already-merged version 2 history cannot be separated reliably after the fact; virtual history is preserved.
- Keep protected-line placeholders scoped to the exact frame that received the protected message.
- Reattach the History post-hook if another addon replaces a chat frame's `AddMessage` implementation after Chatify initialized.

### Tab-scoped history search

- Bind History Search to the exact current chat-frame key instead of a shared popup entry list.
- Refuse to render stale search results if the selected History tab changes before its source is refreshed.
- Show the active search scope directly in the label, for example `Search in Guild`.
- Keep the same query when switching tabs, but re-run it only against the newly opened tab.
- Refresh the current frame history before each search so an open History window can see newly captured lines without borrowing data from another tab.
- Add explicit Ukrainian/Cyrillic case folding for literal search because Lua byte-based `string.lower` does not case-fold UTF-8 Cyrillic.

## 2.16.0 - 2026-09-21

### Secure post-render chat pipeline

- Add `ChatTransforms.lua` and prefer Blizzard `ScrollingMessageFrame:TransformMessages()` for readable chat entries when the API is available.
- Observe `AddMessage` with `hooksecurefunc` instead of replacing it on modern protected-chat clients.
- Match the exact rendered entry by message, event, and event-argument identity before transforming it.
- Route channel labels, mention highlighting, URL decoration, short visible player names, and sender icons through one post-render formatter.
- Stop taking ownership of `frame.AddMessage` when the secure post-render API is available; keep the existing legacy wrapper only as a fallback for older clients.
- Preserve Blizzard message colors and metadata when a line is transformed.

### Sender formatting

- Add Short Player Names while preserving the full `Name-Realm` player-link routing target.
- Add optional race and class atlas icons before readable player senders.
- Add sender icon scale and baseline offset controls.
- Skip sender decoration when GUID, sender, class, race, sex, atlas metadata, or event arguments are protected or unavailable.

### History safety and search

- Add a persistent history byte budget with a 128 KiB default and a configurable 32-512 KiB UI range.
- Reject individual history lines larger than 4096 bytes and prune the oldest lines before SavedVariables becomes dangerously large.
- Include virtual-chat history in the storage estimate and proactive pruning path.
- Add literal, case-insensitive search directly inside Chatify History for the currently selected chat tab.
- Keep search local to the selected history tab and preserve normal Copy mode without an extra search row.

### Profile backup

- Add `/chatifyexport` and `/chatifyimport`.
- Add Export Settings and Import Settings controls in Chatify settings.
- Export only Chatify profile settings; persistent chat history is intentionally excluded.
- Parse imports as a bounded typed data format instead of executing pasted Lua.
- Reject unknown top-level settings, excessive nesting, oversized values, invalid keys, invalid numbers, and oversized exports.

## 2.15.1 - 2026-09-21

### AceGUI text safety

- Update the bundled AceGUI Label widget surface to the current upstream Label revision and register Chatify's protected-text hardening as the next widget revision.
- Prevent secret, inaccessible, table, function, boolean, and other invalid values from reaching `FontString:SetText` through shared AceGUI Label instances.
- Keep the hardening effective when multiple addons embed AceGUI and LibStub selects widgets from different addon copies.
- Guard joined channel names before normalization or use in the settings UI.
- Sanitize dynamic Chatify AceConfig names and descriptions before they reach AceGUI.
- Keep normal strings and numeric labels unchanged.

## 2.15.0 - 2026-09-21

### Composer queue automation

- Restore timed queue automation as an optional Composer workflow.
- Add Start Auto Send, Resume Auto Send, and Stop Auto Send controls directly in the Composer.
- Add configurable automation delay from 0.8 to 10 seconds.
- Add optional auto-start immediately after a manual Split / Refresh Preview action.
- Add optional resume after a hardware-restricted chunk is sent manually.
- Add optional wait-and-resume behavior when Blizzard temporarily enables chat messaging lockdown.
- Pause automation instead of attempting timer sends for Say, Yell, Channel, or any other route treated as hardware-event restricted.
- Stop active automation when the draft, channel, whisper target, navigation state, or split configuration changes.
- Keep manual Send available when automation pauses for a required player click.
- Add a timer fallback for clients without `C_Timer.After`, using a lightweight frame OnUpdate scheduler.
- Keep outgoing messages behind the existing channel permission, protected-value, client capability, and chat-lockdown checks.
- Expose automation settings both in Chatify Settings and inside the Composer window.
- Add automation capability diagnostics and compatibility documentation.

## 2.14.0 - 2026-09-21

### Long Message Composer parity and automation

- Restore the full long-message editing workflow instead of keeping Composer as a minimal splitter.
- Keep the Composer window, draft, preview, selected chunk, and send state alive when the window is closed and reopened during the session.
- Add Composer-local controls for chunk byte limit, chunk counters, continuation markers, current-chat import, auto preview, auto advance, final-chunk protection, remembered whisper target, and optional spell-check integration.
- Keep Composer-local settings synchronized with the main Chatify settings profile.
- Automatically rebuild an already-loaded preview when splitter settings change.
- Automatically build a preview after importing the current chat draft or opening Composer with command text when Auto-build Preview is enabled.
- Preserve the last whisper target when configured, and keep it when Clear resets the message.
- Restore manual one-message-at-a-time send state with last-sent tracking and final-chunk duplicate protection.
- Restore automatic advance to the next chunk after a successful send, with an option to disable it.
- Allow normal channel selection to change between already-split chunks without rebuilding; Per Line routing remains fixed until the preview is rebuilt.
- Add Previous Chunk / Next Chunk navigation state and disable invalid actions automatically.
- Add an in-Composer Help window and a shortcut to Chatify settings.
- Add optional Misspelled integration after Composer edit-box setup and strip visual spell-check markup before splitting or sending.
- Refresh available channels automatically when group, guild, or world state changes.
- Add `/chatlong` as an additional Composer command.
- Keep all outgoing messages on the existing capability, protected-value, channel-permission, and chat-lockdown checks.

## 2.13.2 - 2026-09-21

- Integrated the existing quick-chat draft preservation path with Long Message Composer.
- LM now imports the currently typed visible chat draft, active supported chat type and whisper target when available.
- Added a Use Current Chat button for refreshing the Composer from the active Blizzard chat input without clearing the original draft.
- Added an option to disable automatic current-draft import while keeping manual import available.
- Kept protected/secret chat values fail-closed during draft and target import.
- Preserved the selected Composer channel when the active Blizzard chat type is unsupported by Composer.

## 2.13.1

- Added an opt-in Long Message Mode toggle.
- Added an `LM` quick-access button below the Guild/Raid/Party/Instance/Say button stack when Long Message Mode is enabled.
- The new button uses the active quick-button theme and opens the Long Message Composer directly.
- Long Message Mode can be toggled at runtime without `/reload`; the quick-button layout refreshes immediately.
- Composer settings and direct opening are disabled while the mode is off, while the settings tab remains available so it can be enabled again.

## [2.13.0] - 2026-09-21

### Long Message Composer
- Add a dedicated long-message editor with manual one-chunk-at-a-time sending.
- Split messages by WoW's byte limit without cutting UTF-8 characters in the middle.
- Prefer word boundaries and reserve space for chunk counters and continuation markers before splitting.
- Add per-line channel routing for `/s`, `/e`, `/y`, `/p`, `/raid`, `/rw`, `/i`, `/g`, `/o`, and `/w Name`.
- Add raid target marker insertion for `{rt1}` through `{rt8}`.
- Add chunk preview, previous/next navigation, byte usage, and safe runtime channel checks.
- Add configurable chunk limit, counters, continuation markers, and default channel.
- Add `/chatcompose` and `/chatcomposer` commands.

### Chat API hardening
- Add a shared modern-first outgoing chat wrapper used by the composer and auto-reply paths.
- Re-check chat messaging lockdown immediately before every composer send.
- Reject protected message/target values before calling the outgoing chat API.
- Hide the composer settings and commands when no supported outgoing chat API exists.

## [2.12.1] - 2026-09-20

### Forever hardening
- Treat Forever as a hybrid Camelot/Mainline/VanillaStyle client and route behavior by API capability instead of project identity.
- Keep client build numbers diagnostic-only; no Forever behavior depends on an exact executable build.
- Remove the remaining secret-restriction fallback based on `WOW_PROJECT_ID`.
- Expand secret-value API detection to scalar, batch, and accessibility inspectors and fail closed when the scalar inspector is unavailable.
- Preserve protected values before any Chatify string processing.
- Store and validate the numeric Blizzard Settings category ID returned by AceConfigDialog before calling modern Settings APIs.
- Keep legacy settings opening isolated to `InterfaceOptionsFrame_OpenToCategory`.
- Remove a duplicate chat-edit capability declaration found during the compatibility audit.

## [2.12.0] - 2026-09-20

### Compatibility
- Review current chat-handling patterns and adopt safer modern API routes where they improve reliability.
- Rebuild joined-channel caches when Communities channels are added/removed and when numbered channels are swapped.
- Prefer `ChatFrameUtil.GetOutMessageFormatKey()` for built-in chat formatting, with `CHAT_*_GET` fallback for older clients.
- Keep Forever isolated through the Camelot TOC while adding explicit modern-chat capability hints for diagnostics and beta regressions.
- Keep secret-value checks before string operations and retain per-feature runtime guards.

### Text and UI
- Remove emoji from Chatify UI text and changelog headings.
- Replace symbol separators with plain text separators that render reliably in WoW fonts.
- Shorten protected-chat and compatibility warnings so the settings panel explains the result instead of internal implementation details.

## [2.11.1] - 2026-09-20

### Bug Fixes

- Fix Raid Warning short/custom/hidden channel labels on Retail/Midnight when Blizzard renders `CHAT_RAID_WARNING_GET` without a `|Hchannel:...|h` hyperlink.
- Keep the existing hyperlink rewrite for clients that expose Raid Warning as a channel link and add a locale-safe GlobalString template fallback only for the Raid Warning path.
- Preserve per-client behavior without writing to Blizzard `CHAT_*_GET` globals or bypassing protected-chat guards.

## [2.11] - 2026-09-18

### Per-client capability model

- Replace the old Retail-vs-Classic assumption with runtime capability states: `supported`, `warning`, and `unavailable`.
- Hide unsupported settings, groups, and tabs completely instead of leaving controls that can call missing APIs.
- Re-check capability again when the module/action executes so stale SavedVariables cannot force an unsupported path.
- Add muted orange (`#D69A5B`) compatibility warnings for features that remain usable but can be limited by protected chat or legacy APIs.
- Add client identity, Interface number, support tier, and per-feature capability states to diagnostics.

### WoW API modernization

- Prefer `C_ChatInfo.SendChatMessage` and `C_BattleNet.SendWhisper`, retaining guarded legacy fallbacks for old clients.
- Route name-based friend checks through `C_FriendList.GetFriendInfo(name)` with a safe indexed legacy fallback; do not misuse GUID-only `C_FriendList.IsFriend()` with chat sender names.
- Route moved chat helpers through `ChatFrameUtil` / modern chat edit-box mixins with legacy fallback names where required.
- Use `C_Secrets.HasSecretRestrictions()` and `C_ChatInfo.InChatMessagingLockdown()` as capability signals instead of assuming restrictions from expansion names.
- Guard LFG/battleground activity reads and outgoing auto-reply paths with API presence checks and `pcall`.

### Feature isolation

- Hide Quick Buttons, Channels, Sounds, native text selection, chat-tab setup, auto-reply paths, and other controls when their required API is unavailable.
- Split Auto Reply capability into normal whisper, Battle.net whisper, and guild reply so one unsupported channel no longer disables or risks the others.
- Disable Communities integration when `C_Club` is unavailable.
- Keep History and Copy readable-line-only on protected clients and clearly warn that secret payloads are skipped.
- Prevent spam/mention filters from attaching when the current client cannot provide a safe filter/render path.

### Client targets

- Update Classic Era to Interface `11509`.
- Update Burning Crusade Classic Anniversary to Interface `20506`.
- Update Mists of Pandaria Classic to Interface `50504`.
- Move the current Wrath-progression package to Titan Reforged Interface `38002`.
- Preserve Wrath Classic `30405` as a separate `Chatify_WrathLegacy.toc` compatibility target.
- Preserve Cataclysm Classic `40402` as an explicitly marked legacy target.
- Keep WoW: Forever / Camelot `16001` isolated through its dedicated TOC marker.
- Ensure every TOC starts with `## Interface` before any single-`#` comment.
- Add `COMPATIBILITY.md` with the supported-client matrix, capability rules, and validation limits.

## [2.10] - 2026-09-18

### New Features

- Add dedicated World of Warcraft: Forever / Camelot target (`Chatify_Camelot.toc`, Interface 16001)
- Detect Forever at load time instead of collapsing it into Retail or Classic
- Add separate `forever` client flavor plus `UsesMainlineUI()` capability helper

### Compatibility & Safety

- Treat Forever as a modern Mainline-UI client with Midnight-style secret-value chat restrictions
- Prefer `C_Secrets.HasSecretRestrictions()` over numeric TOC guesses when available
- Keep Forever out of Classic-only chat/sidebar layout paths
- Extend chat taint diagnostics with flavor, interface, Forever marker, and `C_Secrets` state
- Prefer modern `C_ChatInfo.SendChatMessage` and `C_BattleNet.SendWhisper` on Retail/Forever, with legacy fallbacks for older Classic clients
- Update protected-chat settings text for both Retail and Forever

## [2.9] - 2026-09-07

### Bug Fixes

- Add taint-safe visual mention notification route

- Preserve unreadable messages in chat history

- Make filter isolation diagnostics reproducible

- Skip AddMessage wrapping for combat log frames

- Decouple AddMessage taint protection from chat filters


### New Features

- Add isolated ChatProxy foundation for taint-safe rendering

