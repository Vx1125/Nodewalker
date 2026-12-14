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
python3 tools/harness/run.py --shots /tmp/shots # one wireframe PNG per page
```

`--all` runs each case in a fresh mock (its own character and addon load), two at a time
(`NW_HARNESS_JOBS=1` for one), prints one line per case, then a summary: cases passed/failed,
distinct layout findings, and the unmocked APIs the run hit most. Full results go to
`/home/claude/reports/harness-last-run.json` (`NW_HARNESS_REPORTS` to move it). The exit status is
non-zero when a case fails; a case fails on a failed check, any Lua error, or an "error in EVENT"
line the addon printed. Layout findings are reported, not failures (the text metric is
approximate).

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
| `tests/` | `00_mock` (the mock checks itself), `01_load`, `02_professions`, `03_overview`, `04_actions` |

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

Also: `SC.overview()` (the Professions window with no profession open), `SC.close()`,
`SC.page()`, `SC.tabs()`, `SC.headers()`, `SC.dropdowns()`, `SC.button(text)`,
`SC.give(id, n, "bank")`, `SC.skill(key)`, and the mock itself: `WOW.fire(event, ...)`,
`WOW.advance(sec)`, `WOW.setCombat(true)`, `WOW.openMenu(button)`, `WOW.acceptPopup(name)`,
`WOW.slash("/nw prof")`, `WOW.items[id] = {...}`, `WOW.ah[id] = {...}`, `WOW.char`.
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
6. **Item names** come from the addon's material data and recipe outputs; any other item reads
   "Item <id>" (its length is not the real name's). Icons, qualities and stack sizes are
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

`run.py --shots DIR` walks Tailoring, Fishing and Mining at skill 150 (each tab, with the second
row selected), the overview, and every page of the Nodewalker window, in game-template mode, plus
Tailoring in the flat mode, and writes one PNG per page (about 4 s). Each picture is a
**labelled wireframe, not game art** (stamped so): frames and textures are outlined or tinted
boxes with a short atlas or file name, text is drawn glyph by glyph where the mock's metric
placed it (in its `|c` colours; `|T` icons as small boxes), disabled buttons are greyed,
truncated text is clipped with a red underline, and layout-check offenders are outlined in red
with their kind.

What a picture can show: where every region is, what overlaps, what is cut or runs out of its
panel, which text is where, in what colour, at what size, under the mock's rules. What it cannot
show: the game's art, fonts, glyph shapes, real text widths (+-15%), anything the mock doesn't
lay out (menus, tooltips, Blizzard's recipe list), hover and highlight states, animations.

`dump.lua` gives the same scene as JSON (`WOW.dumpJSON(root, LAYOUT.check(root))`) and
`render.py scene.json out.png` draws one.
