# Nodewalker review build

Target client is WoW Forever, Interface 16001. The review ZIP installs under `Interface/AddOns/Nodewalker`. Keep the existing `NodewalkerDB` when testing an upgrade, or use a separate client profile to test a first login.

| Phase | Available in the review build |
| --- | --- |
| Stability and accuracy | Lua 5.1 syntax and behavioral checks, a private-asset-free mock harness, pinned material source verification, and a reproducible package check |
| Overlay and settings | Preview and visibility status at the top, a high-contrast next stop, faded completed legs, and automatic window fit |
| Recipe to farming | Recipe menu targets account for stock, learned subcrafts, and batch yields. Item Finder can return to the recipe after route review. |
| Leveling | Gathering first alongside the existing strategies |
| Characters and economy | Alt recipe snapshot dates, price uncertainty, and return estimates after the auction cut |
| Recipe completion | Progress totals independent of search and filters |
| Personal farming | Measured gathering pace, price coverage, and recent re-gather intervals where enough observations exist |
| Sharing | Manual export and live guild lookup with per-login consent |

## Client acceptance

1. Open native professions, select a recipe, right-click it, and choose **Farm missing materials**. Pick a source, start a route, and return to the recipe. Confirm the actual reagents and craft result.
2. Follow a route outdoors and in a city. Test display scaling, minimap behavior, and preview interruption in combat.
3. Compare Cheapest and Gathering first for the same profession. Check that a missing auction price leaves ROI incomplete. Verify alt recipe and inventory snapshots across two logins.
4. Scan a profession, open Missing, and verify the total stays steady as filters change.
5. Farm for more than a minute. Check observed gathering pace and estimated gold separately. Re-gather a saved spot enough times to verify the observation tooltip.
6. With two online Forever clients in the same guild, enable sharing on one and search on the other. Turn sharing off and confirm that subsequent searches get no reply from that character. Test the manual export with `/nwshare tailoring`.

## Validation commands

- `python3 tools/harness/suite.py` exercises the mock. It uses `lua5.1` when available and falls back to the Lua 5.1 runtime in an installed Lupa wheel. Set `NODEWALKER_LUA=lupa` to select that fallback explicitly. Set `NODEWALKER_BLIZZARD_ROOT` and `NODEWALKER_TEMPLATES_FILE` to test against a matching local UI export.
- `python3 tools/verify_source_rebuild.py --cmangos PATH --pfquest PATH` reproduces the material database from pinned checkouts and checks each rejected row.
- `python3 tools/package_review.py` builds an installable ZIP from tracked files and validates the TOC, assets, and archive.

Live client acceptance remains open. Guild matching depends on the Forever server's addon-message transport. Gathering intervals are measurements between your successful gathers, and actual node availability is unknown.
