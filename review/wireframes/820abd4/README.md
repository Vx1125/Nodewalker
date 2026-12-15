# Wireframes of dev/professions at 820abd4

Made by Claude on 2026-12-15 by loading the addon in the mock client (`tools/harness`) with the
WoW Forever 1.60.1 interface export and rendering each profession page.

- 122 images: `game-*` use the game's templates, `flat-*` the fallback look, `state-*` are plan
  states, `*-ledger-*` the disenchanting ledger in each state.
- Wireframes, not game art: grey boxes are icons. Layout, text and numbers are the addon's own.
  "Item 5956" / "Spell 13262" are names the mock doesn't know.
- The map overlay, Guild crafters and Farm missing materials are not drawn by the harness.

Results on this commit:
- Full suite with the client export and templates file supplied: 236 cases, 0 failures.
- Without `NODEWALKER_TEMPLATES_FILE` while the export is present at the default path
  (`wow_blizz.lua` line 12), 111 cases fail: the export's Lua loads but its templates don't.
- `tools/harness/run.py --all` and `--shots` are broken by the `suite.py` rewrite
  (`run()` has no `strict`; `load_allowlist` is gone). These images were made with the
  previous `suite.py` from `integrate` in a scratch copy; this branch's code is unchanged.
