# Nodewalker headless harness

Loads the whole addon (every file in `Nodewalker.toc`, with its real data) into a mock of the
WoW client, outside the game, so the planner and the pages inside the Professions window can be
driven and checked by script. Lua 5.1 through Python `lupa.lua51`; nothing else to install
(Pillow is only needed for `--shots`).

**It is an approximation of the client.** A passing check here means "the addon did this
against the mock". Read [What the mock does not model](#what-the-mock-does-not-model) before
trusting a result about layout, templates or anything secure.

## Running it

```
python3 tools/harness/run.py                   # load the addon, log in, report (exit 1 on any Lua error)
python3 tools/harness/run.py --no-templates    # the same with every game template and atlas missing (flat look)
python3 tools/harness/run.py --strict          # unmodelled methods and unknown globals are errors
python3 tools/harness/run.py --all             # the test suite: tools/harness/tests/*.lua
python3 tools/harness/run.py tools/harness/tests/04_actions.lua   # some test files
python3 tools/harness/run.py --shots /tmp/shots # one wireframe PNG per page (--labels: atlas names on the art)
```

`--all` runs each case in a fresh mock (its own character and addon load), two at a time
(`NW_HARNESS_JOBS=1` for one), prints one line per case, then a summary: cases passed/failed,
distinct layout findings, and the unmocked APIs the run hit most. Full results go to
`/home/claude/reports/harness-last-run.json` (`NW_HARNESS_REPORTS` to move it; `NW_HARNESS_CACHE` moves the
template cache from `/tmp/nw_harness_cache`, for two checkouts running at once). The exit status is
non-zero when a case fails (a failed check, any Lua error, or an "error in EVENT" line the addon
printed) **or when any layout finding is not on the allowlist**.

### The allowlist (`allowlist.json`)

Accepted layout findings, each with a written reason: `{ "id", "kind", "path" (a regex on the
finding's frame path), "text" (optional regex on its text), "reason" }`. A finding that matches
no entry fails the run and is listed under `UNLISTED`; an entry with no reason is refused; with
the whole suite run, entries that matched nothing are printed as stale. Put a finding here only
when it is how the game itself does it or it cannot be fixed, never to make a run pass, and back
the reason with a check where one is possible (e.g. `list-row-name`: every cut row name is asserted
to show whole in its tooltip by `tests/02_professions.lua`). In the pictures, allowlisted
findings are outlined amber with "(allowed)", the rest bright red.

The load report lists:
- **Lua errors**, each with its origin: `addon`, `blizzard` (Blizzard code the mock runs: a mock
  gap, not an addon bug), `mock`, `harness`.
- **errors the addon caught with pcall** (the addon's own `pcall` is wrapped to record them); the
  ones the mock raised on purpose (a template missing in `--no-templates`) are counted separately.
- **unmocked**, by kind, with the call sites: `global` (a global read that isn't there),
  `method` (a real widget method the mock doesn't model: a recorded no-op, an error with
  `--strict`), `template`/`mixin`/`scriptMethod` (template parts the export or the mock lacks),
  `atlasUnverified` (an atlas the addon asks for that Blizzard's exported code never names),
  `font` (a font object the mock doesn't list), `fontNotSet` (SetText on text with no font),
  `script` (a script name the mock thinks the widget type lacks), `key` (a capitalised field read
  that wasn't there: optional template parts, mostly).

## Files

| file | what |
|---|---|
| `wow.lua` | the core: recorder, widgets, anchors and rects, fonts and text layout, templates, clock, events |
| `wow_api.lua` | game APIs: character, items and bags, professions and `C_TradeSkillUI`, crafting, spells, reputation, maps, CVars, popups, Auctionator |
| `wow_blizz.lua` | SharedXMLBase shims, atlases, hand-written templates, the Menu API and dropdown mixins, `ScrollUtil`, the Blizzard Lua the mock runs, the Professions window, global frames, the global-table recorder |
| `templates.py` | reads the Blizzard XML export into template skeletons (cached in `/tmp/nw_harness_cache`) |
| `load.lua` | loads the toc in order, then the login events |
| `scenario.lua` | `SC`: characters, UI driving, the planner as tables |
| `layout.lua` | `LAYOUT`: checks over every visible region |
| `t.lua`, `suite.py` | the test API and runner |
| `dump.lua`, `render.py`, `shots.py` | the scene as JSON, the wireframe renderer, `--shots` |
| `allowlist.json` | accepted layout findings, each with its reason (see above) |
| `tests/` | `00_mock` (the mock checks itself), `01_load`, `02_professions` (every profession, three skills, both template modes), `03_overview`, `04_actions`, `05_picker` (every profession in two clicks from every tab and state), `06_controls` (each row kind shows only its own controls, whatever was selected before), `07_window` (the Nodewalker window's pages, Routes, the route editor), `08_regressions` (what the owner reported in game, one case each), `09_plan_states` (draft/locked and every lock trigger, waiting texts, blocked steps and Replace, Shopping list totals vs `NW.PlanCosts` for every profession at 1/150/250 in both spares modes, Search AH, Spares, every plan consumer fed blocked/No recipe/draft plans), `10_playthrough` (per crafting profession: skill 1, buy exactly the list, craft 1-300 through Create with seeded luck; `NW_PLAY=key` runs one, `NW_SEED=n` another luck), `11_guide_routes` (Guide plans: each profession's 1-300 shopping list against the guide's material lists by bracket (`routes_site.lua`, written with `Professions/Routes.lua` by `tools/build_routes.py`), Blacksmithing 1-150 on the page, part of a step, the fallbacks on Skip and on a recipe that can't be had, Guide / Cheapest in Options, plans locked before guide plans, and the Shopping list's Auction house / Vendor groups) |

## Writing a scenario

A test file registers cases; each runs in a fresh mock:

```lua
T.case("tailoring 120: Leveling, then craft", function()
  SC.character{
    profs = { tailoring = 120, fishing = { rank = 50, max = 150 } },
    known = { tailoring = "trainer" },          -- "all" | "none" | "trainer" | n | { names }
    bags = { [2589] = 40 }, bank = { [2592] = 10 },
    ah = { [2589] = { price = 120, age = 0 } }, -- or "default" (every reagent priced) or false (no Auctionator)
    reps = { [270] = 5 }, money = 100000, faction = "Horde",
    uncached = { 2592 },                         -- GetItemInfo returns nil until GET_ITEM_INFO_RECEIVED
  }
  SC.load()                                      -- the addon, logged in
  SC.open("tailoring")                           -- the Professions window on Tailoring
  SC.tab("Leveling")                             -- a bottom tab, by its text
  for i, r in ipairs(SC.rows()) do SC.select(i) end
  local m = SC.menu("Level to")                  -- a dropdown on the page, by its text
  SC.pick(m, "225")                              -- an entry, by its text (SC.entries(m) lists them)
  SC.type("potion")                              -- the search box (Missing, Profit)
  local up = SC.craft("tailoring", "Bolt of Silk Cloth", 5)  -- skill gained
  SC.learn("tailoring", "Azure Silk Hood")
  SC.advance(60)                                 -- time passes (timers, OnUpdate)
  T.layout("after crafting")                     -- layout checks; findings are collected
  local p = SC.plan("tailoring", 120, 225)       -- steps, shopping, prep (make first), tools
  T.ok(#p.steps > 0, "a plan"); T.eq(#T.errorsSince(), 0, "no Lua errors")
end)
```

Errands and the page as text: `SC.detail()` (the detail panel: name, sub, note, stats, `money[label]` in copper, items with have/need, buttons by text), `SC.selected()`, `SC.selectWhere(fn(row))` (by Native's row table), `SC.coins(text)`, `SC.buy(id, n)`, `SC.useRecipe(key, itemID, name)`, `SC.trainRecipe(key, name, fee)`, `SC.trainRank(key)` (fee, quest items, new cap), `SC.luck(seed)` (seeded skill-ups at the engine's chance; `nil`: the deterministic share), `WOW.stopCraft()` (queued crafts stop), `WOW.ahListings({ [id] = { {unit, count} } })` (Auctionator's ScanResultsUpdate).

Also: `SC.picker()` (the profession picker shown: the rank bar's arrow or the dropdown at the top
right), `SC.browse(name)` (pick a profession through it, returns the clicks it took: 0 if shown, else 2),
`SC.shown()` (the profession key the pages show), `SC.openMenu(button)` (a dropdown's menu as a click
opens it, also the flat look's plain menu buttons), `SC.overview()` (the Professions window with no profession open), `SC.close()`,
`SC.page()`, `SC.tabs()`, `SC.headers()`, `SC.dropdowns()`, `SC.button(text)`,
`SC.give(id, n, "bank")`, `SC.skill(key)`, and the mock itself: `WOW.fire(event, ...)`,
`WOW.advance(sec)`, `WOW.setCombat(true)`, `WOW.openMenu(button)`, `WOW.acceptPopup(name)`,
`WOW.slash("/nw prof")`, `WOW.items[id] = {...}`, `WOW.ah[id] = {...}`, `WOW.char`,
`WOW.trade.numAvailable[recipeID] = n` (the count the game reports, whatever the bags say),
`WOW.trade.cooldowns[recipeID] = seconds` (`C_TradeSkillUI.GetRecipeCooldown`).
The addon's page state for assertions: `SC.NW.Native.Debug()` returns `{ W, rows, view, sel, key,
browse, onBook, trade }` (W: the page's pieces: create, map, search, alt, alt2, altCheck, note, cd,
stats, bar, barText, picker, reagents, grows ...). Read it; don't drive the UI through it.
`SC.plan` returns plain tables: `steps = { {recipe, from, to, crafts, spare, cost, mats = {{id, name, n}}, rankUp} }`,
`shopping = { {id, name, need, have, buy, price, src, cost} }`, `prep = { {step, recipe, crafts} }`,
`tools = { {item, name, recipe, step, have} }`.

## What the mock models

- Widgets and regions: parent, shown/visible (follows parents), frame level and strata, scripts
  (`SetScript`/`HookScript`/`GetScript`; OnShow/OnHide on visibility changes; `Click()` with
  PreClick/OnClick/PostClick, disabled buttons don't click, check buttons toggle; OnSizeChanged
  when a resolved size changes, at the next "frame"), events (`WOW.fire`), OnUpdate and
  `C_Timer` on a manual clock (`WOW.advance`). Errors in scripts and timers are reported and the
  caller goes on, as in the client. A failed `CreateFrame` leaves no frame.
- Geometry: all nine anchor points, relative frames by object or name, `SetAllPoints`, two edges
  fixing a size, `SetScale`, anchors to self or to a dependent region are errors. Rects in
  UIParent units; UIParent is 1365.3 x 768 (1920 x 1080 at the default UI scale, effective scale
  1.40625; `WOW.setScreen(w, h, scale)` to change it).
- Layout checks (`layout.lua`): a check box's label beside the box (CheckboxWithLabelTemplate's
  `.Text` at the box's RIGHT +3) is not "text wider than its button"; it is checked against the
  box's panel instead (overflow) and counts as that panel's text for overlaps.
- Text: `|c`/`|r`, `|H`/`|h` stripped for measurement; `|T`/`|A` icons count as their size;
  word wrap, max lines, fixed heights, `IsTruncated`, `GetStringWidth` (the widest drawn line),
  `GetUnboundedStringWidth`, `GetNumLines`.
- Templates: 280 definitions read from the export's XML (Camelot over shared over Mainline):
  regions, child frames, key values, parentKey/parentArray (also on the template's root), sizes,
  anchors (relativeKey/relativeTo), fonts, button textures, animation groups, scripts. Behaviour
  comes from the real Blizzard Lua the mock runs (SharedUIPanelTemplates, PortraitFrame,
  ListTemplates, NineSlice, InputBox/ThreeSlice/UIButton/MinimalTab/MinimalSlider templates,
  Blizzard_Professions.lua with its Camelot override, ProfessionsRankBar) and from hand-written
  mixins (dropdowns and menus, scroll bars, backdrops, the Professions window). With
  `--no-templates`, every game template and atlas is missing except BackdropTemplate,
  SecureActionButtonTemplate, GameTooltipTemplate and CooldownFrameTemplate (the addon uses those
  without a fallback).
- The Professions window: `ProfessionsFrame` built from the Camelot XML (CraftingPage, BookPage,
  side tabs), loaded on demand (`ADDON_LOADED` "Blizzard_Professions"), `SelectBookPage` as the
  Camelot code does it, `GetButtonTemplate()` = SharedButtonSmallTemplate, closing it closes the
  trade skill.
- `C_TradeSkillUI`: an open profession with recipe IDs, info (learned, difficulty, craftable
  count), schematics, categories, source text, `OpenTradeSkill`, `CraftRecipe` (one craft per
  `WOW.trade.castTime` = 1.5 s; reagents out, product in, skill up; UNIT_SPELLCAST_SUCCEEDED,
  BAG_UPDATE, BAG_UPDATE_DELAYED, CHAT_MSG_SKILL, SKILL_LINES_CHANGED, TRADE_SKILL_LIST_UPDATE),
  learning a recipe (NEW_RECIPE_LEARNED). `Professions.*` from Blizzard's Lua.
- Menus: `SetupMenu`, element descriptions (buttons, checkboxes, radios, titles, dividers,
  submenus), `MenuUtil`, `MenuResponse`, the dropdown's text from its selection or `OverrideText`.
- Items: a scriptable DB (name, quality, icon, stack), "not cached yet" then
  GET_ITEM_INFO_RECEIVED, `Item:CreateFromItemID`, bags vs bags + bank, container slots.
- Money, skills (`GetProfessions`/`GetProfessionInfo` and `GetNumSkillLines`/`GetSkillLineInfo`),
  `GetTime`/`time`, `C_Map` (Classic zone IDs), `InCombatLockdown`, reputation, quests,
  SavedVariables (`NodewalkerDB` before load; `WOW.savedVariables()` after), static popups,
  tooltips (lines kept), CVars, bindings, Auctionator's API v1 (price, age, history, searches).

## What the mock does not model

Each of these is a place where a passing check could still be wrong in the game:

1. **Font metrics.** Text widths come from a per-character table for Friz Quadrata (Arial Narrow
   0.82 of it), not from the font: expect **about +-15% per string**. A truncation or overflow
   within ~15% of its room is a maybe, both ways. Line height is the font size. Kerning,
   outlines, shadows and `SetTextScale` are ignored.
2. **Anchor rules (assumption).** When an axis has an edge and a centre anchor (TOPLEFT + RIGHT),
   the mock lets the edges win and keeps the region's own height. If the client combines them
   (height from top to the vertical centre) the mock is wrong for every such region. A centre
   with no edge places the region.
3. **Template internals.** Only the export's XML and the Blizzard Lua listed above are real.
   Templates the export lacks (UIPanelButtonNoTooltipTemplate, which UIPanelButtonTemplate
   inherits; ScrollBarBaseTemplate; GameTooltipTemplate; UIPanelScrollFrameTemplate; ...) are
   hand-written guesses or empty. Atlas sizes are guessed (16 x 16 unless listed in
   `wow_blizz.lua` ATLAS_SIZES). Every atlas "exists" unless `--no-templates`; atlases Blizzard's
   exported code never names are recorded as `atlasUnverified`. The real Menu, ScrollBox and
   scroll bar code doesn't run: menus are data (no drawn menu, no menu layout checks) and scroll
   bars only show/hide.
4. **The Professions window is a skeleton.** Built from XML, its own scripts mostly don't run
   (only mixin methods the mock has); its recipe list, schematic form and side tabs are empty
   frames. Blizzard's own regions aren't layout-checked. Event order on opening (DATA_SOURCE
   _CHANGING, ShowUIPanel, TRADE_SKILL_SHOW, DATA_SOURCE_CHANGED, LIST_UPDATE) is the mock's
   guess. `OnShow` is not fired for a frame created visible.
5. **Recipes are the addon's own data.** The mock's trade skill lists `NW.RECIPES` and
   `NW.CATALOG` as the game's recipes (IDs = the data's spell IDs or 900000+). A recipe the real
   game lists, names or prices differently isn't caught. `GetRecipeSourceText` text is made up
   from the data in the game's style. Crafting is instant per cast time, never interrupted;
   skill-ups are deterministic ((grey - skill) / (grey - yellow) as a running share).
6. **Item names** come from the addon's material data and recipe outputs, plus a short list of real
   names for common ores, herbs, leather and fish (`REAL_NAMES` in `wow_api.lua`); any other item
   reads "Item <id>" (its length is not the real name's). Icons, qualities and stack sizes are
   defaults unless a test sets them.
7. **Secure and protected behaviour is not modelled.** No taint, no protected functions, no
   restrictions in combat beyond `InCombatLockdown()` returning `WOW.inCombat`; secure templates
   are empty; `issecretvalue` is absent, so "secret values" never happen.
8. **Input.** No mouse: hover (OnEnter/OnLeave) runs only if a test calls the script; no
   keyboard focus rules, no drag, no mouse wheel unless called.
9. **Animations never run** (`Play` marks them playing); flipbooks, fades and the rank bar's
   interpolation are instant.
10. **Unknown globals read as nil** (recorded). An API the real client has but the mock doesn't
    know makes the addon take its "not available" branch here. The `global` list in the report
    is the place to look.
11. **The world.** Maps, positions, minimap, nodes, loot, merchants, trainers and mail are
    stubs: mostly "nothing open, nothing there". The overlay, routes and fishing HUD load but are
    not exercised.
12. **One session.** No /reload, no logout writing SavedVariables to disk (a test can pass
    `WOW.savedVariables()` into a new runtime's `SC.load{ savedVariables = ... }`).

## The pictures (`--shots`)

`run.py --shots DIR` walks every profession at skill 150 (crafting ones and Fishing open, Mining and
Herbalism browsed from the overview): each tab with its second row selected, and Leveling's
Shopping list; the overview; every page of the Nodewalker window, Routes and the route editor, in
game-template mode; and Tailoring in the flat mode. One PNG per page (about 15 s).

Each picture is a **wireframe styled to read like the game, not game art** (stamped so): the window
near-black, panels dark brown, 1 px muted-bronze outlines; list headers lighter bars; the selected
row a soft gold highlight; push buttons rounded boxes, dark red when enabled and grey when disabled,
with their text; dropdowns dark boxes with a small arrow; check boxes small squares (gold tick when
checked); the bottom tabs dark tabs (the selected one lighter); skill-up icons small diamonds in
their colour; coins small discs in gold, silver and copper on the text's line; other icons small
neutral squares; the rank bar's fill blue. Text is drawn glyph by glyph where the mock's metric
placed it, in its real colour; cut text ends in "..." with a thin red underline. Layout offenders
are outlined bright red with a caption saying what is wrong; allowlisted ones amber with
"(allowed)". Atlas and file names are off; `--labels` writes them on the art.

What a picture can show: where every region is, what overlaps, what is cut or runs out of its
panel, which text is where, in what colour, at what size, under the mock's rules. What it cannot
show: the game's art, fonts, glyph shapes, real text widths (+-15%), anything the mock doesn't
lay out (menus, tooltips, Blizzard's recipe list), hover states, animations.

`dump.lua` gives the same scene as JSON (`WOW.dumpJSON(root, LAYOUT.check(root))`, with each
frame's role: row, header, tab, dropdown, check, icon, button) and `render.py scene.json out.png
[--labels]` draws one.
