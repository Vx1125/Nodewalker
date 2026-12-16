# Handoff from Claude to Codex — 2026-12-15

Branch `combined-1215` = `dev/professions` at b8f89df + two changes. Austin's AddOns folder
now runs this branch (toc version `1.13.0-dev-b6d4315`). Nothing is merged to `main` or
released; CurseForge is still v1.13.0.

## Please merge `combined-1215` into `dev/professions`

1. **Guild features removed (owner's decision).** Austin: "scrap this whole guild profession
   thing ... this is a compact and focused addon." Removed `Professions/GuildDirectory.lua`,
   `Professions/RecipeShare.lua`, `/nwguild`, `/nwshare`, the Guild crafters button on Find a
   Craft, the tool-search entry, their tests and docs. Do not rebuild guild lookup, crafter
   directories or anything that messages other players. The Missing tab's own-alts note stays.
2. **Recipe names match regardless of letter case.** A player who knew
   "Double-stitched Woolen Shoulders" was shown "Learn at trainer": the data spells it
   "Double-Stitched". `NW.CanonRecipeName(key, name)` in `Professions/Engine.lua` maps the
   game's name to the data's in the scan and in the live lookup. Regression case added to
   `tools/harness/tests/08_regressions.lua` (fails without the fix). Cause inferred from the
   Warcraft Wiki's spelling, not confirmed in the reporter's client.

## Test results on this branch

- `NODEWALKER_LUA=lupa` with `NODEWALKER_BLIZZARD_ROOT` and `NODEWALKER_TEMPLATES_FILE` set to
  the 1.60.1 export: 247 cases, 0 failures.
- Not run in the game.

## Open problems in the harness

- `tools/harness/run.py --all` and `--shots` are broken since the `suite.py` rewrite
  (`run()` has no `strict`; `load_allowlist` is gone). Wireframes can't be regenerated.
- With the export present at the default path in `wow_blizz.lua` but no
  `NODEWALKER_TEMPLATES_FILE`, 113 cases fail: the export's Lua loads without its templates.
  Either require both or neither.

## Owner direction

- Keep the addon compact. Don't add feature areas without asking him.
- He is unsure about the Item Finder tab and how it functions; expect that to be reviewed
  before more is built on it.
- In-game checks first when he tests: the disenchant ledger (buy, disenchant, Disenchant
  button, Sell materials), since it worked in his client on 14 Dec and has changed since.
- Released v1.13.0 still has: Sell materials hidden behind the auction window border,
  see-through Items window, "1 days ago", and the letter-case bug. All are fixed here.
