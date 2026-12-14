# V3 SPEC — AE2 Auto Stock Crafter

Status: **Approved 2026-12-13**
Source goal list: `TODO_Check_for_Tasks.txt` (untouched; this document supersedes it as the working spec).
Baseline: `autocrafterv2.txt` (1,786 lines, Lua 5.1 / CC:Tweaked, MC 1.20.1 / Monifactory, Advanced Peripherals 0.7).

---

## 1. Goals (expanded from TODO list)

1. **Refactor into multiple files, split by scope** — separate the working (ME-side/logic) parts from the GUI parts so the program scales to future features.
2. **Changelog in a separate file** — currently an embedded “Improvements in v2” comment in the v2 header (lines 12–23). Becomes `CHANGELOG.md`.
3. **Config option for font size** — CC terminals have no font size; the only real knob is the external CC monitor's text scale. `monitorScale` becomes editable in the in-game Settings menu.
4. **PgUp/PgDown → Left/Right arrows** for pagination in all terminal UI (Add / Remove / Edit item lists and the live terminal monitor).
5. **AI disclaimer in the main file header** — exact wording: `Disclaimer: This program was primarily written by AI.`
6. **(New, agreed) Advanced-Monitor touch controls** — clickable pagination with a `Slideshow` toggle (auto-rotate) on touch-capable external monitors.
7. **(New, agreed) Installer-friendly distribution layout** — the folder that gets copied to the computer contains a one-file installer that can `wget` the program's file list from pastebin if the program isn't present.

## 2. Verified baseline facts (from code survey of `autocrafterv2.txt`)

- Single flat script; entry point falls off the bottom (line 1767): splash, optional `runMonitor()` when `args[1]=="monitor"`, then `mainMenu()` (line 1786).
- Section map (lines): CONFIG consts 49–60; TERMINAL SETUP 62–73; BRIDGE 75–103; CONFIG in-memory defaults 105–116; UTILITIES 118–216; SAVE/LOAD (+v1 migration) 218–285; EXTERNAL MONITOR setup 287–328; ITEM HELPERS 330–364; ME BRIDGE QUERIES 366–418; SORT 420–431; FIND CONFIGURED ITEM 433–445; HEADER draw 447–459; `askNumber` 461–494; `configureNewItem` 496–554; **`addItem` GUI 556–759** (paging 628–700, `keys.pageUp` 691–693 / `pageDown` 695–697); **`removeItem` GUI 761–883** (pageUp 843, pageDown 847); **`editItem` GUI 885–1028** (pageUp 968, pageDown 972); **WORKING LOGIC** `getStatus`/`tryCraft` 1030–1129; MONITOR SORT/LABELS 1131–1201; `drawExternalMonitor` 1203–1344 (page footer 1339, layout consts 1257–1261); `drawMonitorDisplay` (terminal) 1346–1431 (`currentPage` 1421, footer 1426); `pollAllItems`/`runMonitor` event loop 1433–1533 (pageUp 1513–1514, pageDown 1516–1517, auto-rotate 1524–1526); Settings menu 1535–1684 (`updateStartupScript` 1538, `settingsMenu` 1561); `mainMenu` 1686–1763; START 1765–1786.
- Config file: `CONFIG_FILE = "autocrafter.cfg"` (v2 line 53) via `textutils.serialize`, one global table: `items, useMonitor, monitorName, monitorScale (default 0.5, line 113), startupEnabled`. `monitorScale` is applied at 315 (init) and 1215 (render) but **not editable** in any menu. `loadConfig` spans 235–283 (v1→v2 threshold migration loop at 259–269, default-filling at 271–282); `loadConfig()` is called at line 285.
- Page-size constants: `MENU_ITEMS_PER_PAGE` (72, recomputed 123), `TERM_MONITOR_ITEMS_PER_PAGE` (73, recomputed 124).
- External monitor auto-rotates pages each refresh cycle (1524–1526); state `extPage` (1483).
- Pagination state everywhere is a per-screen local `offset` + `pageSize`; no global paging state.
- Disclaimer: **does not exist yet** — only the title/requires header (lines 1–11).
- Changelog: embedded comment lines 12–23 only.
- `updateStartupScript` (1538) writes `/startup.lua` running this program with the `monitor` arg — the in-game “Run on Startup” feature.

## 3. Target in-game file layout (what `/` on the CC computer contains)

```
/autocrafter.lua          ← INSTALLER (the only file the user pastes/copies)
/autocraftermain.lua      ← entry point (splash, args, auto-monitor, mainMenu hand-off)
/CHANGELOG.md             ← human-readable, browsable in-game via `edit CHANGELOG.md`
/autocrafter/
    config.lua            ← constants, defaults, save/load, v1/v2 migration
    bridge.lua             ← meBridge detection + ME queries + item helpers
    logic.lua              ← getStatus, tryCraft, sorting, findConfiguredItem
    gui/
        common.lua         ← header, askNumber, shared paging helpers
        items.lua          ← add/remove/edit item flows
        monitor.lua        ← external + terminal monitor rendering, touch buttons, slideshow state
        settings.lua       ← settings menu + startup-script writer
        menu.lua           ← mainMenu + runMonitor event loop
```

Project-side (dev) layout mirrors this **plus** spec docs:

```
CCAE2Autocrafter/
    V3_SPEC.md                ← this file
    TODO_Check_for_Tasks.txt  ← untouched original
    autocrafterv1.txt          ← legacy, untouched
    autocrafterv2.txt          ← legacy, untouched (never modified from here on)
    changelog_history.md      ← verbatim copy of the v2 header changelog block (project-level archive)
    autocrafterv3/            ← deliverable; copy its contents to computer root
        autocrafter.lua
        autocraftermain.lua
        CHANGELOG.md
        autocrafter/{config,bridge,logic}.lua
        autocrafter/gui/{common,items,monitor,settings,menu}.lua
```

> **Note:** the project has no git repo today. Recommended (not part of V3 scope): `git init` + commit v1/v2/TODO before implementation, so the legacy files have a safety net — there is currently none, and §9 forbids modifying them.

**Dependency rule (one-way):** `autocrafter.lua → autocraftermain.lua → {config, bridge, logic} → gui/*`. GUI modules never `require` each other except via `gui/common`. `gui/menu.lua` owns the only long-lived loop (`runMonitor`); the item-list screens in `gui/items.lua` keep their own short-lived per-screen event loops, as in v2. No cycles. `require("autocrafter.config")`-style paths throughout.

## 4. Module responsibilities & v2→v3 line mapping

| v3 file | v2 source lines | Notes |
|---|---|---|
| `autocrafter.lua` (installer) | new | see §7 |
| `autocraftermain.lua` | 49–73, 1765–1786 | consts `require`'d from `config`; bootstrap: sizes, bridge check, splash, `args`, auto-monitor, `mainMenu` hand-off |
| `autocrafter/config.lua` | 49–60, 105–116, 218–285 | constants, defaults, `saveConfig`, `loadConfig`, v1→v2 migration retained, **v3 migration** (§5.1) |
| `autocrafter/bridge.lua` | 75–103, 330–364, 366–418 | `findBridge` (fatal screen), `makeItemFilter`, `sameItem`, `getCraftableItems`, `getItemInfo`, `hasAvailableCraftingCPU` |
| `autocrafter/logic.lua` | 420–431, 433–445, 1030–1201 | `sortItems`, `findConfiguredItem`, `getStatus`, `tryCraft`, `getSortedMonitorIndices`, `getItemStateLabel` |
| `autocrafter/gui/common.lua` | 118–216 (shared utils), 447–494 | `clear`, `flushCharEvents`, `pause`, `formatNumber`, `truncate`, `padRight`, `safeCall`, `header`, `askNumber`, **new shared pager helper** (§6.1) |
| `autocrafter/gui/items.lua` | 496–554, 556–1028 | `configureNewItem`, `addItem`, `removeItem`, `editItem` — all pagination converted to arrows |
| `autocrafter/gui/monitor.lua` | 1203–1431 | `drawExternalMonitor`, `drawMonitorDisplay`; **slide-button rendering + hit-testing** live here. (Sorting/labels it consumes come from `logic.lua`.) |
| `autocrafter/gui/settings.lua` | 1535–1684 | `updateStartupScript` (keep dynamic path, verified §8.1), `settingsMenu` (+ new monitor-scale entry) |
| `autocrafter/gui/menu.lua` | 1433–1533, 1686–1763 | `pollAllItems`, `runMonitor` (arrow keys, `monitor_touch` handling), `mainMenu` |

(`?` = exact internal split decided during implementation; functional boundary is fixed by the table.)

**Header/banner/version-splash strings** move with their modules; the literal version string `v3` is set once in `config.lua` (`VERSION = "3"`) and referenced elsewhere.

## 4.5 Item-List Filter (owner request, clarified 2026-12-13)

**Verified baseline (autocrafterv2.txt lines 576–758):** `addItem` already implements a client-side filter — pressing **S** opens a modal *"SEARCH CRAFTABLE ITEMS"* prompt (`flushCharEvents()` + `read()`); the input is matched **case-insensitive, plain substring** against `displayName` AND registry `name`; empty = show all; **C** clears; header shows `Search: '<term>' | Found: n`. The craftable list is fetched **once per screen open** (single `getCraftableItems()` call) — never per keystroke. `removeItem` has **no search today** (only pagination + confirm).

**Deliverable for V3 (agreed: feature parity):**
- Keep `addItem`'s S-search behavior unchanged (mechanics verified, working).
- **Port the identical S/C search to `removeItem`** — same prompt, same keybinds, same match semantics (case-insensitive substring on `displayName` + registry `name`), filtering the configured-item list client-side, list always in memory.
- Extract one shared filter helper (grep-style `matchesSearch(entry, term)` + shared S/C prompt loop) into `gui/common.lua` so `addItem` and `removeItem` use the identical code path. No new input modes: the filter stays the modal **S** prompt — no per-keystroke/live filtering was requested.


## 5. Behavior changes

### 5.1 Config schema (v3)
Global cfg table gains nothing required; v2 fields stay valid, so **no forced migration** — but:
- `monitorScale` default remains `0.5` (line-113 equivalent), now **editable in Settings** (§5.3).
- New optional field: `slideshowEnabled` (bool, **default `true`**), persisted in the same cfg. (Owner-confirmed 2026-12-13: **persist**.)
- Migration code keeps the v1 `item.threshold` → `minThreshold/maxThreshold` path as-is (v2 lines 259–269).

### 5.2 Pagination keys (terminal)
- `keys.pageUp`/`keys.pageDown` replaced by `keys.left`/`keys.right` in: `addItem` (691–697), `removeItem` (843/847), `editItem` (968/972), `runMonitor` (1513–1517).
- **No PgUp/PgDown fallback** (owner decision: arrows only).
- No conflicts: the `addItem` search box consumes plain `char` events, not arrows.
- Controls documentation in the header comment updated accordingly (e.g. “Arrows: previous/next page in lists and the live monitor”).

### 5.3 Font size (monitor text scale) in Settings menu
- New Settings entry: **Monitor Scale** (only relevant when External Monitor is enabled; greyed/disabled otherwise — or simply hidden; implementation detail).
- Interaction: Left/Right (or +/-) cycles the **valid CC:Tweaked values only**: `0.5 → 1.0 → 1.5 → … → 5.0` then wraps (10 steps, all multiples of 0.5 in the legal 0.5–5.0 range). Current value shown. Default stays `0.5` (finest resolution).
- ⚠️ **API constraint (verified in CC:Tweaked docs):** `setTextScale(scale)` "must be a multiple of 0.5 between 0.5 and 5" and **throws** for any other value. The V3 implementation must never pass 0.25/0.75/out-of-range — the earlier draft's 0.25–1.00 range was invalid and would have crashed the menu. Values are `pcall`-wrapped at the call site (v2 already uses `pcall(extMonitor.setTextScale, …)` at lines 315/1215) so a future API change degrades gracefully instead of aborting the program.
- On change: save cfg + call `extMonitor.setTextScale(scale)` immediately so it re-renders (reuse the v2 `monitor_resize` handling at the existing init/render sites — lines 315 / 1215 equivalents).
- Plain CC terminals are unaffected (no font size exists there).

### 5.4 Advanced monitor touch controls (external monitor only)
Gating: a monitor counts as touch-capable **iff `isColor()` returns true** (owner-specified simple check). Non-color monitors keep today's behavior exactly (auto-rotate, no buttons).

Footer becomes a control bar drawn in the monitor's footer line (replacing/augmenting the current “Page x/y” text):

```
 Slideshow | < | >
```

- ` Slideshow ` — the toggle button. **Green when ON, red when OFF**.
- `<` / `>` — previous / next page.
- Touch event: `monitor_touch` — CC:Tweaked's **own** event (not an Advanced Peripherals API), queued when an **Advanced Monitor** is right-clicked; args are the side or network name of the monitor, then `x, y` in character cells. Works for adjacent *and* networked advanced monitors.
- Hit-testing: `monitor.lua` exposes `slideButtons(mw, mh) -> list of {label, x, y, w, action}` matching the drawn layout; `runMonitor` (gui/menu.lua) resolves the `x,y` to a button on `monitor_touch` and dispatches. Single point of layout truth — drawn by `drawExternalMonitor`, hit-tested by the same function.
- Behavior:
  - Default: slideshow (auto-rotate) **ON**.
  - Clicking `>`/`<`: steps a page **and turns the slideshow OFF** (state change is visible: label goes red).
  - Clicking ` Slideshow `: toggles ON/OFF (green/red). Re-enabling resumes rotation from the current page.
  - State = `config.slideshowEnabled` (§5.1), saved on change; monitor redraw happens next refresh.
  - Auto-rotate keeps its existing cadence (one page per refresh, as at v2 line 1524–1526) while ON.
- The terminal (non-monitor) live display keeps keys-only pagination (§5.2).

### 5.5 Changelog separation
- `autocrafterv3/CHANGELOG.md` — newest-first, sections `## v3`, `## v2`, `## v1`. v2 content ported verbatim from autocrafterv2.txt lines 12–23 (plus 1–2 lines of prose added for v3: refactor, arrows, monitor-scale setting, touch controls, disclaimer, installer); the v1 entry is written from the survey (v1 lacked: external monitor, min/max thresholds, pagination, crafting-failure detection, startup installer, add-menu search — so the v1 entry describes what v1 *had* relative to v2).
- `changelog_history.md` at project root — **verbatim** copy of the old embedded v2 comment block (v2 lines 12–23) plus a one-paragraph v1 summary written from the survey; the project-level history artifact (§8.2). Note: v1 has no changelog of its own in the source, so this file cannot "preserve" one — the v1 text is new prose, the v2 text is verbatim.
- `autocraftermain.lua` header keeps only: title, MC/mod versions, Controls, `Disclaimer:` line, and one pointer line: `-- Changelog: see /CHANGELOG.md`. **No feature lists embedded in code anymore.**
- The disclaimer line (exact): `Disclaimer: This program was primarily written by AI.`

### 5.6 Controls documentation (header of entrypoint)
Updated to reflect: arrows for paging, monitor touch controls, settings for monitor scale.

## 6. New/changed shared code

### 6.1 `gui/common.lua` — shared pager helper
Extract the pattern repeated 4× in v2 (local `offset`, `pageSize`, clamp, key branch) into a reusable helper used by `addItem`, `removeItem`, `editItem`, `runMonitor`. Example shape (implementation detail, fixed boundary):
`openPaged(items, pageSize, {onSelect, onBack, filter...})` — or at minimum `readPagingKey(event, state) -> newState`. Exact API decided during implementation; the 4 call sites must all go through it.

### 6.2 `gui/monitor.lua` — slide button layout/hit-test
`slideButtons(mw, mh)` (name may be refined) returns concrete cell rectangles for the three footer elements, accounting for the v2 layout constants (`linesPerItem`, `headerLines=2`, `footerLines=1`, v2 1257–1259). Must handle narrow monitors: if footer can't fit all three elements on one line, buttons wrap to the last available line(s); if nothing fits, no buttons (auto-rotate only, same as today). **Edge case, decided here:** at minimum the ` Slideshow ` label must always fit or this feature silently no-ops — flags none; documented behavior.

### 6.3 `runMonitor` event loop extensions (gui/menu.lua)
New events handled: `monitor_touch` (dispatch to slide buttons when slideshow drawing is active for that monitor). Existing events unchanged (`char`, `key`, `monitor_resize`, `terminate`).

## 7. Installer design (`autocrafter.lua`, single small file)

1. `cfg` presence check shortcut: if **all** program files exist (see §7.5 — the full `.lua` tree, not just `autocraftermain.lua`) → program present → `shell.run("autocraftermain", ...args)` (forward all args, keeps the startup path working). Note: `autocrafter.cfg` is **not** guaranteed to exist on a first run — v2 only calls `saveConfig()` when something changes (adding an item at v2 line 540, enabling a monitor at 304, settings at 1549/1556/…). The installer therefore must **not** use cfg existence as its installed-check (it doesn't — see §7.5).
2. Else: install mode.
   a. **URL table (DUMMY)**:
      ```lua
      local URLs = {
          "https://pastebin.com/raw/XXXXXX", -- autocraftermain.lua
          "https://pastebin.com/raw/XXXXXX", -- autocrafter/config.lua
          "https://pastebin.com/raw/XXXXXX", -- autocrafter/bridge.lua
          "https://pastebin.com/raw/XXXXXX", -- autocrafter/logic.lua
          "https://pastebin.com/raw/XXXXXX", -- autocrafter/gui/common.lua
          "https://pastebin.com/raw/XXXXXX", -- autocrafter/gui/items.lua
          "https://pastebin.com/raw/XXXXXX", -- autocrafter/gui/monitor.lua
          "https://pastebin.com/raw/XXXXXX", -- autocrafter/gui/settings.lua
          "https://pastebin.com/raw/XXXXXX", -- autocrafter/gui/menu.lua
          "https://pastebin.com/raw/XXXXXX", -- CHANGELOG.md
      }
      local FILES = { "autocraftermain.lua",
          "autocrafter/config.lua", "autocrafter/bridge.lua", "autocrafter/logic.lua",
          "autocrafter/gui/common.lua", "autocrafter/gui/items.lua",
          "autocrafter/gui/monitor.lua", "autocrafter/gui/settings.lua",
          "autocrafter/gui/menu.lua", "CHANGELOG.md" }
      ```
      **Owner fills the 10 raw pastebin links after v3 is finished** (dummy up to then).
   b. **Atomic install (do NOT write files in place):** `mkdir` `autocrafter/` and `autocrafter/gui/`; for each file `http.get(url)` → write to a temp name (e.g. `autocraftermain.lua.tmp`); collect failures. If **every** file fetched successfully, rename temps into place; otherwise **abort before touching the real files** and report which URLs failed. This prevents the bricking case: a half-finished download must never leave `autocraftermain.lua` present while `autocrafter/gui/*.lua` are missing — the presence check in step 1 would then take the "installed" branch and `require()` would fail unrecoverably without manual in-game file deletion.
   c. If any fetch failed: show which, `pause()` for a key, exit non-cleanly (message: check URLs/internet). Nothing was installed; re-running the installer retries cleanly.
   d. After success: if `args[1] == "monitor"` → `shell.run("autocraftermain", "monitor")`, else hand off to `shell.run("autocraftermain")` (fresh main menu).
3. Constraints: no shared-state requires into the program (installer stands alone, pre-install the modules don't exist) — pure CC builtins (`fs, http, shell, term, colors, os`).
4. **Never** overwrites `autocrafter.cfg`. Installer checks presence before fetching, so a second run is a no-op hand-off.
5. **Presence check must cover the whole tree**, not just `autocraftermain.lua` (see 2b): treat the program as installed only if `autocraftermain.lua` **and** `autocrafter/config.lua`, `bridge.lua`, `logic.lua`, `gui/common.lua`, `gui/items.lua`, `gui/monitor.lua`, `gui/settings.lua`, `gui/menu.lua` all exist. `CHANGELOG.md` is optional (missing changelog degrades to a notice, never blocks launch).
6. Re-install path is out of scope (owner: manual wipe `autocrafter*` on the computer if an update is needed).

## 8. Invariants & edge cases

1. **`startup.lua` generation (verified, v2 lines 1538–1560):** v2 does **not** hard-code an old filename. `updateStartupScript(true)` writes `/startup.lua` containing:
   ```
     -- AE2 Auto Stock Crafter v2 Startup
     shell.run("/<shell.getRunningProgram()>", "monitor")
   ```
   i.e. an **absolute dynamic path** to whatever program is currently running. V3 keeps this exact mechanism (dynamic `shell.getRunningProgram()`, absolute path, literal `"monitor"` second arg). Consequences: when launched from the in-game Settings menu, the running program is `autocraftermain` (installer has already handed off), so the generated line becomes `shell.run("/autocraftermain", "monitor")` — correct without code change. **Acceptance check:** after toggling Run-on-Startup in-game, `startup.lua` must contain a line that boots directly into monitoring. The banner comment in the file should be updated to the v3 name.
2. **Changelog preservation:** create `changelog_history.md` **at the project root**, beside `V3_SPEC.md` (not inside `autocrafterv3/`): the old v2 header changelog block (lines 12–23 of `autocrafterv2.txt`) copied **verbatim**, plus a clearly-separated v1 summary derived from the survey (v1 contains no changelog, so that part is newly written prose, not a copy). The `autocrafterv2.txt` file itself is **never modified**. (Live in-game changelog stays in `autocrafterv3/CHANGELOG.md` per §5.5.)
3. **cfg forward/back compat:** v3 cfg is a superset of v2 (one added bool, `slideshowEnabled`). A computer upgrading from v2 in place keeps its cfg unmodified — the installer never touches an existing cfg; `slideshowEnabled` defaults `true` when absent, so existing v2 cfgs work as-is. Downgrading back to v2 is out of scope (v2 simply ignores unknown keys).
4. **`monitor_touch` scope:** dispatch slide buttons only when the touch peripheral is the currently selected external monitor **and** the external monitor is enabled. Touches on other sides/network names are ignored.
5. **Empty-list states:** every list (add/remove/monitor) keeps its v2 empty-state rendering; the filter's "Found: 0" state reuses v2's empty branch in addItem, ported to removeItem.
6. **`terminate` event:** still exits cleanly in `runMonitor` (no partial writes; cfg save is atomic read-modify-write on the file, same as v2).
7. **Width/height recompute:** v2 recomputes page-size constants on resize events (lines 123–124); V3 must recompute in the SAME places (shared constant holders in `gui/common.lua` expose the same values) so arrow paging and monitor layout survive a computer resize mid-session.

## 9. Scope / non-goals
- No changes to ME/crafting **logic** (`getStatus`, `tryCraft`, thresholds, CPU checks) beyond what the feature set requires; V3 is a refactor + the agreed feature list, not a rework of crafting behavior.
- No Windows/desktop version; CC:Tweaked Lua only.
- No plugin/extension API in V3 (the split is to make that *possible* later, not to build it).
- No automated test harness; acceptance is a manual in-game pass on a real 1.20.1 + AE2 + AP 0.7 machine.
- The installer's pastebin URLs are intentionally placeholder (`XXXXXX`) and **must not** be treated as final; they are filled by the owner after V3 is complete (see §7.2a).
- `autocrafterv1.txt` and `autocrafterv2.txt` are immutable legacy refs; 
## 10. Acceptance checklist (definition of done)

**Structure**
- [ ] `autocrafterv3/` tree matches §3 exactly: 9 `.lua` files (entry + 3 core + 5 GUI) **plus** `CHANGELOG.md` = 10 deliverable files.
- [ ] Dependency rule holds: one-way `installer → main → {config, bridge, logic} → gui/*`; no cycles; GUI modules only cross-require via `gui/common`.
- [ ] `VERSION = "3"` defined once in `config.lua`; splash/header strings reference it.

**Behavior parity (regression)**
- [ ] All v2 features work identically except the intended changes (§5): add/edit/remove items, thresholds, live monitor (terminal + external), failed-craft detection, startup toggle, settings persistence.
- [ ] `autocrafter.cfg` from a v2 install loads unchanged; new `slideshowEnabled` defaults `true`.
- [ ] v1→v2 threshold migration still works.

**New behavior**
- [ ] Left/Right arrows page all four terminal list/monitor screens; PgUp/PgDown no longer bound (grep: no `keys.pageUp`/`keys.pageDown` remain).
- [ ] `removeItem` has S-search identical to `addItem` (§4.5).
- [ ] Settings menu: Monitor Scale entry cycles only valid values (0.5–5.0 in 0.5 steps; never 0.25/0.75), saves cfg, applies live via `setTextScale` wrapped in `pcall`.
- [ ] External monitor (color): footer ` Slideshow | < | > `; Slideshow green=on/red=off; click `<`/`>` flips page AND turns slideshow off; click ` Slideshow ` toggles; state persisted.
- [ ] External monitor (non-color): v2 behavior unchanged (auto-rotate, no buttons).
- [ ] `monitor_touch` only honored for the selected external monitor.

**Distribution**
- [ ] Installer `autocrafter.lua`: presence check (full tree, §7.5) → hand-off; else 10-URL dummy table (XXXXXX placeholders), `mkdir` both dirs, fetch all files to temp names, verify all succeeded, **then** rename into place (atomic; §7.2b), clear failure report, hand off (forwarding `monitor` arg). Never touches `autocrafter.cfg`.
- [ ] In-game Run-on-Startup toggle produces a `startup.lua` that boots straight into monitoring (§8.1 acceptance check).

**Hygiene**
- [ ] No `Improvements in v2` text anywhere in v3 code; `CHANGELOG.md` has v3/v2/v1 sections; `changelog_history.md` exists at project root.
- [ ] Header of `autocraftermain.lua` contains exact line: `Disclaimer: This program was primarily written by AI.`
- [ ] Controls doc updated (arrows, touch, scale setting).
- [ ] `autocrafterv1.txt` / `autocrafterv2.txt` untouched (byte-identical).
- [ ] All files pass `luac -p` (Lua 5.1) syntax check; no Lua 5.2+ syntax (no `goto`, no integer division `//`, no bitwise ops).

## 11. Implementation order (subagent work plan)

1. **Core (non-GUI):** `config.lua` → `bridge.lua` → `logic.lua` → `autocraftermain.lua` (entry) — pure moves from v2 lines 49–1201, plus §5.1 cfg field, §8.1 startup handling.
2. **GUI:** `gui/common.lua` (utils + shared pager + shared filter helper) → `gui/items.lua` (arrows + port S-search to removeItem) → `gui/monitor.lua` (rendering + slide buttons + slideshow state) → `gui/settings.lua` (scale entry) → `gui/menu.lua` (mainMenu + runMonitor with arrows + touch dispatch).
3. **Installer:** `autocrafter.lua` per §7.
4. **Docs:** `CHANGELOG.md` (v3/v2/v1), `changelog_history.md` at project root.
5. **Verify:** `luac -p` all files; grep for forbidden patterns (`keys.pageUp`, `Improvements in v2`); cross-check module exports vs imports (no missing/unused requires); final owner in-game test pass.

## 12. Revision history
- 2026-12-13: v1 spec written from TODO_Check_for_Tasks.txt + owner Q&A (layout, scale setting, arrows-only, touch controls + Slideshow toggle, installer, CHANGELOG.md placement, disclaimer wording).
- 2026-12-13: §4.5 clarified after v2 code verification (S-search already exists in addItem; deliverable = port to removeItem). §8.1 corrected (v2 startup path is dynamic via `shell.getRunningProgram()`, not a bug). §8 tail, §9–§12 added.
- 2026-12-13: All facts cross-checked against `autocrafterv2.txt` (changelog lines 12–23, six key-binding sites, `isColor` at line 1229). `slideshowEnabled` persistence confirmed by owner. **Spec is final — all decisions are locked.**
- 2026-12-13: **Final error review.** Fixed: (a) §5.3 proposed invalid `setTextScale` values (CC:Tweaked requires multiples of 0.5 in 0.5–5.0 and throws otherwise) → now cycles 0.5–5.0, pcall-wrapped; (b) §7 installer could brick the computer on a partial download → now atomic temp-file + rename, presence check covers the whole tree; (c) config constant name corrected (`CONFIG_FILE`, not `AUTOCRAFTER_CFG`); (d) `loadConfig` line ranges corrected (235–283, migration 259–269, defaults 271–282, call at 285); (e) duplicate line-range assignment between `logic.lua` and `gui/monitor.lua` resolved; (f) "only menu owns the event loop" softened to match v2's per-screen loops; (g) `monitor_touch` attribution corrected to CC:Tweaked; (h) file count in §10 corrected to 9 `.lua` + `CHANGELOG.md`; (i) §7.1 note corrected — cfg is not guaranteed to exist on first run, so the installer must not depend on it.
