# Nodewalker: where things stand — 2026-12-16 (written by Claude)

**`main` is the single source of truth.** It is v1.14.0, released to CurseForge on 2026-12-15.
`dev/professions` has been fast-forwarded to the same commit. Start all new work from here.

## What v1.14.0 contains

- Everything from `dev/professions` up to 107ff7f (tool search, quick tour, Farm missing
  materials, Gathering first, overlay changes, price flags, bag gear queue, pause/resume lots,
  fishing tools inside Cooking).
- Guild features removed on the owner's decision (GuildDirectory, RecipeShare, `/nwguild`,
  `/nwshare`). Do not rebuild them or anything that messages other players.
- Fixes: recipe names match regardless of letter case (`NW.CanonRecipeName`); header search
  field and Sell materials button at frame level 510 on PortraitFrameTemplate windows (the
  NineSlice at 500 covers the title bar); no rank-bar Flare over the bar's arrow near full;
  solid Items window; "1 day ago".
- Enchanting's Profit tab shows the disenchanting ledger alone (owner: the craft-profit rows
  there are "useless information").

## Test status

- Full suite with the 1.60.1 client export and templates file: 251 cases, 0 failures.
- In game, confirmed by the owner: windows load, header search shows, ledger tracking and
  Sell materials (14 Dec build).
- Not exercised in game: Farm missing materials, bag gear queue, pause/resume lots, overlay
  changes, quick tour, the rank-bar glow fix, the letter-case fix.

## Known problems

- `tools/harness/run.py --all` and `--shots` are broken since the `suite.py` rewrite
  (`run()` has no `strict`; `load_allowlist` is gone). Wireframes can't be regenerated.
- With the client export at the default path in `wow_blizz.lua` but no
  `NODEWALKER_TEMPLATES_FILE`, 113 cases fail. Require both or neither.
- `CURSEFORGE.md` / the CurseForge page still describe 1.13.
- On Enchanting's Profit tab the Search box and Filter button have nothing to act on.

## Owner direction

- Compact and focused. Do not add feature areas without asking him first.
- He is unsure about the Item Finder tab and how it functions; expect a review before more is
  built on it.
- No release without his word. A VERSION change on `main` releases to CurseForge.

## Branches

- Live: `main`, `dev/professions` (same commit).
- Superseded, safe to delete once the owner agrees: `combined-1215`, `scrap-guild`,
  `integrate`, `guide-routes`, `de-ledger`, `engine-fix`, `ui-polish`, `harness`, `blizzlike`,
  `ui-redesign`, `review/wireframes-820abd4` (images only).
