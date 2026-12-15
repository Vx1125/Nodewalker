# Nodewalker development status

Target client is WoW Forever, Interface 16001. Development changes are reviewed on `dev/professions`.

| Phase | Implemented in this pass | Remaining verification or design work |
| --- | --- | --- |
| Stability and accuracy | Lua 5.1 behavior checks in CI, source summary and report checks | Test a fresh profile and upgrade an existing profile on the Forever client |
| Overlay and settings | Preview and status at the top of Map & Overlay, compass guidance and distance | Inspect city and outdoor contrast, small UI scales, and transitions into combat |
| Recipe to farming | Recipe row menu opens Item Finder and sets missing reagent targets | Confirm the full recipe-to-route-to-craft journey on the client |
| Leveling | Gathering first alongside existing strategies | Compare representative Forever routes and performance with real inventories |
| Characters and economy | Alt recipe snapshot dates and stricter profit estimates | Verify alt scans, inventory, and Auctionator interaction on the client |
| Recipe completion | Unfiltered completion and clearer empty filter states | Compare recorded coverage against actual Forever profession books |
| Personal farming | Separate observed gathering pace from projected gold and expose missing prices | Test a full gathering session and review logged data before considering respawn estimates |
| Sharing | Manual recipe list export with optional recipe filter | Test copy and Escape behavior in the Forever client. A synchronized directory is a separate feature. |

## Client review order

1. Open native professions, select a recipe, right-click it, and choose **Farm missing materials**.
2. Start a route from Item Finder and check the compass in a city and outdoors. Open Map & Overlay and try Preview before entering combat.
3. Compare Cheapest and Gathering first on the same profession. Check that an unpriced reagent does not produce a precise ROI.
4. Open Missing after scanning recipes and verify the total stays steady as filters change. Hover an alt-known recipe and check its scan date.
5. Farm for more than a minute and check the session panel with known, estimated, and missing prices.
6. Use `/nwshare tailoring` and verify the list copies and closes as expected.

Release readiness requires a client session. The automated checks use Lua 5.1 and mocks.

The local mock run lacked the Forever UI export. One Blacksmithing guide scenario could not find the Level to dropdown in both the original and updated branch under that fallback. The focused regression tests use self-contained mocks. The strict rejected-source CSV audit requires regenerating the upstream reports.
