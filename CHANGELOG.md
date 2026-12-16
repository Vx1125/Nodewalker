# Changelog

## Unreleased

- Cooking's Leveling tab now includes the Fishing + Cooking plan, fish lookup and catch journal in its plan menu.
- Profession reagent names stay readable while Item Finder loads item data.
- Settings sidebar highlights fit inside each category row.
- The overlay sits above the character so the player marker leaves the character visible.
- Search tools and settings directly from the Nodewalker or Professions window. Results appear as you type.
- The first profession or Nodewalker window offers a short tour. Empty gathering maps explain how to record spots and offer optional import.
- Pause and resume disenchant lots while keeping queued bag gear.

- Right-click a profession recipe and choose **Farm missing materials**. Nodewalker accounts for learned components, saves farming targets and offers a way back to the recipe.
- **Gathering first** gives leveling plans a way to favor recipes with directly farmable ingredients.
- The compass points toward off-screen stops. Completed route legs fade, the next-stop label has more contrast, and the window fits smaller displays.
- Saved gathering spots can show your recent re-gather intervals after enough observations. The session panel separates measured gathering pace from estimated gold.
- Missing Recipes shows completion and recorded alt crafters. Profit keeps incomplete costs out of return-on-investment rankings.
- Use **Guild crafters** or `/nwguild` to find online guildmates who chose to share learned recipes. Use `/nwshare` for a copyable list.

- The Characters and Leveling tabs now flag incomplete costs. Vendor items use the vendor price across shopping views. Missing recipes distinguish full reagent cost from what you still need to buy.
- Hover over Pristine Leather, Pristine Hide, Fel Leather, Malleable Essence of Nature or Large Brilliant Shard in reagent lists for a Forever sourcing tip.
- Long route legs stay visible when both stops are outside the overlay. Direction arrows leave room for the player marker.

- Shopping lists flag missing prices with ? and estimates with ~ on materials and totals. Fully stocked materials no longer affect these warnings.

- The map overlay frames the player arrow, marks the next stop and active leg in gold, and reverses arrows on the return trip. The compass shares the destination.
- Map & Overlay settings now offer a Slate terrain tint and an optional next-stop distance label. Zone art retries if it was unavailable during loading.

- Keep known recipes while Forever loads incomplete profession data and avoid refreshing hidden tabs.
- Subtract mail-ready materials from alt auction searches and keep Fishing details aligned with filters.
- Preserve route progress through nearby stops and retry map sizing when the client is still loading.
- Improve ledger readability and keep Sell Materials above the auction window border.

## 1.13.0
Leveling plans now follow the WoW Forever guides at wow-professions.com, the shopping list is a buy-once list that stays put, and Enchanting gets a disenchanting ledger.

**Leveling**
- Guide plans: each crafting profession follows the wow-professions.com Forever route and its craft counts, so the shopping list matches the guide's. Options: Guide or Cheapest (the old price-based plan).
- A recipe you can't get (skipped, not on the auction house, reputation) gives way to the guide's alternative, then to the cheapest recipe for that range.
- A plan is a Draft that follows prices until you buy from it; then it locks and keeps its recipes and quantities. Lock plan locks it yourself.
- Your bags no longer change which recipes the plan picks.
- Keep N on steps whose products a later step uses; rows for the parts to make first, each with its own Create.
- Right-click a step: Skip recipe. A step you can't do shows why, with Replace.
- Create counts what you can make now, including reagents in the bank.
- The rank bar follows a new rank as soon as you train it.

**Shopping list**
- Recipes and patterns to buy are on the list and in Search AH.
- Vendor items have their own group at vendor price; totals show Auction and Vendor apart.
- Auction prices older than 2 days are not planned on.
- Recipes sold only for reputation or by limited vendors are left out unless you know them.

**Enchanting: Disenchanting ledger (Profit tab)**
- Gear bought on the auction house is tracked in lots: what you paid, what it disenchanted into, what is posted, sold and still in your bags, profit so far and expected profit.
- Disenchant: one bought item per click.
- Items: the lot's purchases, with what each cost.
- At the auction house, Sell materials puts the next dust, essence or shard on the Sell tab.

**Missing**
- Recipe names in their quality colour.

**Look**
- More of the game's own templates and fonts across the window; fixes for cut-off and overlapping text.

## 1.12.0
Professions now live inside the game's own Professions window. Open any profession and Nodewalker's pages are tabs along the bottom, built from the game's own frames, buttons and art, so they read and behave like the rest of the window. Item Finder, Consumes, Routes and Settings stay in the Nodewalker window, now in the game's own window frame.

**In the Professions window**
- Tabs under the window: Recipes (the game's page), Leveling, Missing, Profit, Cooldowns, Characters. Fishing adds Fish, Journal and Fish + Cook.
- A profession menu at the top right opens any profession you know and shows the plan, recipes and profit for ones you don't.
- The tabs are on the overview page too, with no profession open.
- Mining, Herbalism and Skinning have their plans here: skill brackets, what to gather, zones, Build route and Item Finder.
- The whole fishing guide is in the Fishing window.

**Leveling**
- Recipes you can craft now show [how many], as in the game's list. Create, Search AH and Show recipe sit where the game's Create button is.
- Level to: any rank, or a custom skill.
- A step whose recipe you don't know says where it comes from, with Show vendor, Show trainer or Search recipe.
- Rows for what to make first: a tool you don't have (Blacksmith Hammer, rods) and parts the plan crafts rather than buys (Cured Light Hide).
- Shopping list: Save for alts keeps it in Characters, where another character sees what's still needed and can prepare the mail.

**Plans that stay put**
- A shopping list is bought once: buying for a step no longer makes that step longer, and an update never re-plans a list on its own. Only your options or Re-plan do.
- The plan doesn't return to a recipe it has moved on from.
- Centaur quartermaster recipes (Gelkis and Magram reputation, paid in Carved Centaur Totems) stay out of plans until your standing can buy them. Missing shows what they require.

**Missing and Profit**
- Missing: what one craft costs in materials and what you'd still buy, the recipe's price, Show vendor or trainer on the map, and Search recipe. A search finds recipes you know too.
- Profit: sort, minimum profit and filters in one Filter menu.

**Fixes**
- Item Finder no longer flickers or hangs while item names load.
- Switching professions quickly no longer loses the tabs or mixes up cooldowns.
- The Fishing guide re-plans at most every 15 seconds while you fish.
- Route planner: the back button and route picker no longer overlap.
- /nw check lists any text that doesn't fit in the profession pages.

## 1.11.2
- Reagents match the December 9 and 11 hotfixes: 217 recipes need fewer (Tailoring 101, Leatherworking 35, Blacksmithing 32, Alchemy 26, Enchanting 18, Engineering 5), read from the game's own hotfix data. Enriched Thorium Helm: 10 Heavy Thorium Bars; Flask of the Titans: 20 Gromsblood, 6 Stonescale Oil.
- Recipe data updated to One For All 6.15.0: 317 more recipes have a known source (drops, vendors, quests, objects, items); 125 still have none (was 440).
- Item Finder: recipes show their WoW Forever source where Classic data has none (Formula: Enchant Boots - Speed: Beneris, The Barrens; Alynsia, Redridge Mountains), and the Recipes list holds every recipe with a source.
- Reagent fixes: Pincer Bites and Skywall Souffle (Mild Spices), SAF-T Tabs and SAF-T Copper Bomb (Linen Cloth).
- Fishing: Raw Sagefish is fished in Hillsbrad Foothills, Loch Modan and Stonetalon Mountains (Wowhead, WoW Forever).

## 1.11.1
- Item Finder: searches find every recipe item, including WoW Forever's new ones with no known source yet (Formula: Enchant Boots - Speed).
- Leveling: a reagent is only made from a recipe you know or can learn on a visit the plan makes; otherwise it's bought (Stonescale Oil past 250 without the recipe).
- Leveling: a new trainer recipe that would need its own trip to a trainer (not on a rank-up visit) is avoided unless it saves real money; recipes you know carry you instead.
- Leveling: a recipe just learned no longer reads "You don't know it yet"; the Next panel says to open the profession to craft it.
- Professions: a recipe learned at a trainer counts as known right away, without opening the profession window.
- Leveling: the step you're on no longer repeats the Craft button; it's in the Next panel.
- Alchemy Leveling: the Discolored Healing Potion line is no longer planned (its trainer needs the quest Wild Eyes first) unless you already know the recipe.
- Fixed a Lua error when talking to some NPCs (secret GUID).
- Item Finder: click Price to sort most gold first, again for least first, again for the normal order.
- Cooldowns: no more ~51d readings after a PC restart; times are kept in server time and a reading longer than the cooldown is ignored.
- Cooldowns: the profession window's reading wins while it's open.

## 1.11.0
- Fishing: Raw Whimsyfin (Redridge Mountains, School of Whimsyfin pools), community-observed.
- Fishing: Raw Sagefish (Loch Modan, Silverpine Forest) and Raw Greater Sagefish (Alterac Mountains, Stranglethorn Vale) now have waters, from Classic data; not yet confirmed in Forever.
- Item Finder: a fish after a hunting item no longer leaves the creature table showing below the window.
- Item Finder: the materials line fits 8 reagents a row and grows downward, so a long recipe's icons no longer cover the row above. Reagent counts have a heavier outline so they read on any icon.
- Item Finder: enchant formulas show what one application costs under Teaches (Materials, To buy, or Mats ready; missing prices flagged) with Search missing for the reagents your bags lack. A formula with no auction price shows its rough estimate as one, matching the list's dim ~. New prices refresh the Item Finder.
- Leveling: at your rank's cap, Train leads (the plan's Train row and the next rank's "now" go quiet: "after training"); the red Craft is only on the step you're on (other rows keep a quiet Craft, greyed when your bags can't make it); the step tab reads "For your next craft" while training comes first; partial stock shows "18 more" (owned / needed on hover).
- Enchanting: a later rod in your bags covers the earlier ones (a Runed Silver Rod does the copper rod's job), so the plan no longer asks for a copper rod you don't need.
- Craft buttons use the game's red button (hover, pressed and a grey disabled look when your bags can't make one); everything else stays bronze. The window's close button is the game's framed X.
- The cooldown box under profession windows moves below the Next: line when both don't fit side by side.
- Item Finder: ways read on one line (Buy ready-made · ~2g 74s · Search AH); Materials opens compact rows inside the crafting section (icon, name, 0 / 24 or a check, the row opens it) instead of a table; the price basis is in the tooltips.
- Saved lists: each item shows live progress, e.g. Briarthorn 2 / 14 ready to send (your mailable bag stock against what the alt still needs), and a check with Ready to send when it's all there. It follows your bags as you loot, spend, trade or mail. Your own list shows what you own against what it needs.
- Item Finder: less on the sheet. No generic subtitle; prices with silver (~1g 38s); a craft you can't make yet reads "Crafting requires Leatherworking 220" under the materials; when you can, Craft replaces Have it crafted. Recipe details start at the skill-up chart; no Used in when nothing uses it.
- Item Finder: the line under the name says what it is (Plate · Head, Formula · Enchanting 300); prices only on the sheet. Track opens Target and mode; an active target stays in view.
- Item Finder: Have it crafted reads "~247g + fee" (missing materials, before the crafter's fee) with Search materials; Cheapest only when two complete totals compare; a blocked craft shows "Requires Blacksmithing 300" once instead of a row. Ways keep a readable width.
- Item Finder: one item sheet. Ways to get it first, with each item's materials as icons under the row that uses them (List opens names, needs and what's missing); Recipe details and Used in fold below. Requirements read "Requires Blacksmithing 300".
- Item Finder: no source tabs when there's only one; the list shows one detail per item (its price); the top Search AH gives way to the sheet's own auction row.
- Item Finder: recipes, patterns and formulas use the Ways to get it layout: drop (creature · place · chance, Classic), vendor and auction house, each with its action; no empty instance maps. Teaches · Materials shows what the recipe needs.
- Item Finder: Have it crafted shows the reagents to buy, plus the crafter's fee, and is never marked Cheapest.
- Leveling: when the plan has you make a tool (Runed Copper Rod), the next step says Make Runed Copper Rod with what's missing, and both shopping lists count its materials (shared ones once) instead of the rod.
- Fishing + Cooking: the recipe and supplies a cook step needs sit under it.
- Leveling tips: Enchanting notes disenchanting skill-ups (less often past 20, none past 60); Alchemy says to keep a Philosopher's Stone for transmutes.
- Fishing + Cooking: the step panel leads with where to go (Fish in Durotar, Fishing 7 ▸ 75) and Show on map; other spots fold away; your skill and the lure share one row (+25 on, or in your bags).
- Fishing + Cooking: steps read as actions (Catch, Cook, Train Journeyman Fishing with Requires Fishing 50, Buy 3 Mild Spices); the current step is marked in gold; cooking progress sits on the phases where Cooking rises; the cap shows where training is needed.
- Fishing + Cooking: one Target label, plan options together, and To pay / Catch worth beside them (hover for the details).
- Missing recipes: Trainer only names trainers who teach the recipe, with their rank; Available now needs one who takes you at your skill (Doctor Herbert Halsey from 125). Opening a trainer, or being turned away, updates this.
- Missing recipes: recipes with no known source are under Source › Unknown and not counted as missing.
- Discolored healing potions: Apothecary Renferrel (Silverpine) or Odd Child (Westfall), not the Undercity trainers.
- Item Finder replaces Material Finder and Find a craft: one search for materials, finished items and recipe scrolls (Filters can hide items or recipes), and Compare crafts shows every craft the search finds with its materials, what's left to buy and the ready-made price.
- Item Finder: a crafted item opens on Ways to get it (Buy ready-made, Craft, Have it crafted, Vendor, Farm or loot), each with its price and action; Cheapest only among complete prices you can use; No price when there's none. Materials and recipe details fold away.
- Item Finder: a reagent opens in place with the amount still missing, and Back returns to the item with your search.
- Item Finder: Skinning and creature loot open on the zone, its creatures and Build hunting route; Preview map shows the map and keeps your zone and creature. "Only what I can skin" hides until you learn Skinning.
- Leveling: when something comes first (learn, train, a tool, a recipe) the Next panel leads with it and shows the craft after it in one line; profession tabs use the main tabs' underline; short shopping lists fit their rows; vendor supplies say Vendor; the search names the item when there's one.
- New Nodewalker icon, also on the tab beside the game's profession windows.
- Professions › Leveling: a Next panel above the plan shows the step you're on, your progress, each reagent against what the step needs, and the one thing to do now (learn, train, get the tool or recipe, get materials, or craft), with why when it can't.
- Leveling: the shopping pane has Needed for this step and Full shopping list; a search from the step view says which items it looks for.
- Leveling: Target skill sits beside your skill; Strategy, crafted items and options are under Plan options; Track is now Save for alts.

## 1.10.0
- Profession cooldowns: each transmute, Mooncloth and Salt Shaker for every character (once used), under the profession list, with a chat alert when one is ready (Settings › General) and /nw cd. A small box under the profession window and the Professions book shows them too.
- Flask recipes: Pix Xizzix (Booty Bay, 50 Tarnished Undermine Real) added as a vendor beside the boss drops.
- Material Finder: Recipes. Search any recipe (or a boss or instance) to see who drops it, where and the chance; vendor recipes too.
- Missing recipes: a dropped recipe names its instance and chance, and opens it in the Material Finder.
- Consumes: Holy Paladin list updated: Elixir of the Whale, Major Healing Potion, utility potions, protection potions and Heavy Runecloth Bandage.
- Consumes: My items. Add any item (Add item button, or drop one on it), at the top of every list and on the consume tracker; right-click to remove.
- Find a craft: hovering a result shows the item it makes, or the enchant's spell.
- Professions: the profession name and the skill line under it stop short of the cost figures and take a second line when needed (they ran under Estimated cost).

## 1.9.1
- Fishing: Raw Whitescale Salmon (for Baked Salmon) added, with its zones from Wowhead's WoW Forever data.

## 1.9.0
- Leveling plans leave out Merchant's Favor recipes (Waylaid Crates) and recipes that need Friendly or better until you have the standing (Options › Merchant's Favor recipes to include them).
- Leveling plans include recipes from vendors and the auction house by default (Options › Include purchasable recipes to turn it off).
- A step that needs a vendor recipe names your faction's vendor; click it to show the vendor on the map. Missing recipes' Show on map goes to the vendor too.
- Smart Tooltips: recipe items show the profession and skill, whether you know the recipe (or need more skill), and its skill-up colours.
- Fishing: Feralas is marked best for 225-300, and Raw Redgill now lists Feralas (lakes and rivers, not Jademir Lake), from the current WoW Forever guides.

## 1.8.0
- Material Finder: hover "Used in N recipes" to see which recipes, their profession and how many each needs.
- Professions: the search box moved above the profession list, the same place for every profession and view (it ran under Cooking's Profit and Characters tabs).

## 1.7.0
- Characters: only professions you Track (button on the Leveling shopping list) are saved and listed; looking at other professions no longer adds them.
- Smart Tooltips: Wool, Silk, Mageweave and Runecloth show what each capital still needs to Exalted in cloth turn-ins, and what the Runecloth costs.

## 1.6.0
- Smart Tooltips: herbs and veins in the world show the Herbalism or Mining skill needed and the price of what they give.
- Faster leveling plans, Material Finder hunting grounds and route building in big zones; the GatherMate2 import runs over a few seconds instead of at once (fixes "script ran too long").
- Skinning tooltips for dungeon, raid and city creatures too, except Blackwing Lair, Zul'Gurub and Ahn'Qiraj (Classic data; not added as farming sources).
- Disenchant tooltip: the advice reads Best available option: Auction, Disenchant or Vendor; a gear price Auctionator has seen on under 3 days shows as listed and isn't used for it.

## 1.5.0
- Smart Tooltips: gear shows what it disenchants into, the Enchanting skill, its value and whether to vendor, disenchant or auction it; creatures show the Skinning skill and what they give; materials show which saved character lists still need them (Settings › Tooltips, /nw tips).
- Disenchanting now uses cMaNGOS's per-item tables: exact chances and counts, shields and off-hands right, and items Classic can't disenchant left out of Profit.
- Consume Tracker: Elixir of Greater Intellect isn't missing while Arcane Intellect or Brilliance is on you.
- Consume Tracker: another player's buff is no longer mistaken for your food's.
- Material Finder: reagent names the game hadn't sent yet ("item 248819") now fill in.

## 1.4.1
- Quick start and FAQ updated for Consumes, Characters and the tracker.
- Material Finder: "All herbs" (or ore) is the first row: one route past everything you can gather in a zone, with what your filters hide.

## 1.4.0
- New consumable tracker (Settings › Consumes, /nw buffs): reminds you what's missing or expiring from your loadout; click to use.
- Consumes: pick Activity and Strategy, save Loadouts, choose exactly what you bring, set targets and stock sessions.
- Consumes: Core, Optional and Situational rows; healers level with their solo list; Budget stays near your level.
- Consumes: true restock cost, exact Craft and Buy prices, and searches only when they can run.
- Profit: clear columns, the top recipe opened with a batch calculator, and Craft with reasons.
- Profit: unpriced materials and cooldown recipes no longer overstate profit.
- Settings: a sidebar with pages, key bindings, Reset this page, Preview overlay and add-on status.
- Presets keep your changes and no longer zoom out when mounted.
- Fishing: zone guide with map, catches, dishes, lure and Base, Bonus and Effective skill.
- Fishing + Cooking: compact steps, catches under their dish, Cooking no longer waits for Fishing.
- Gathering: ranges with resource icons, trainer rows, zones and routes; Mining Smelting view.
- Leveling: material icons, parts and tools under their step, unpriced recipes marked, cheaper plans.
- Routes: a Back button to where the route came from.
- Recipes and smelting rebuilt from licensed data; specialization and unlisted recipes are planned once you know them.
- Recipes that need a reputation show it, and plans skip them until your standing is high enough.
- Plans weigh recipes to buy against costly trainer recipes, and skip recipes you can't buy on your side.
- Professions: a Characters tab shows the last shopping list each of your characters saved.
- Material Finder: Power Crystals (red, yellow, green, blue), with crystal spots in Un'Goro Crater.
- Fixed stutter: closed pages no longer redraw on bag, skill and price updates.

## 1.3.0

- Route tab merged into Material Finder: Routes button, saved routes picker, the same editor and Expand.
- Material Finder: Expand on a zone's route opens the full-size route editor; Edit route opens its saved route.
- GatherMate2 import moved to Settings › Routes.
- Routes: clicking the Material Finder tab goes back to materials.
- Material Finder: clearer wording for the ways to get a crafted item.
- Leveling: step ranges stay as planned instead of moving up with your skill.
- Shopping list: enough spare materials for bad luck, so one trip covers the plan.
- Re-plan moved to Options: Re-plan at today's prices.
- Leveling: a recipe is made until it turns green, then the plan moves to one that's still orange or yellow.
- Routes: Start keeps the overlay as you have it.
- Material Finder: smoother scrolling; recipe view wider, without repeated material lines.
- Leveling: tools get their own row when first needed (Blacksmith Hammer, Arclight Spanner, Gyromatic Micro-Adjustor, enchanting rods) and go on the shopping list.
- Leveling: a recipe that comes back after other steps does the points between when it costs about the same; plans are chosen again once.
- Leveling: parts you make first (Handful of Copper Bolts, blasting powder) get their own row before the step.
- Material Finder route buttons open a proposal in Routes; nothing is replaced until Start.
- Hunting grounds list every creature with spawn points (Heavy Leather: 204 skinnable, was 80).
- Spawn points 10× more precise; dense camps no longer merged.
- Drop chances under 1% shown (e.g. 0.2%); calculated chances say so.
- Material Finder reads the full recipe catalog: more vendor and crafted materials.
- Light Leather and Rugged Leather show Crafting as a source.
- Stonescale Eel added to the fishing data.
- Memory: hunting grounds kept for the 4 most recent views.
- `/nw perf`: memory, caches and timings (developer).

## 1.2.0

- Material Finder: one search for every material (herbs, ore, leather, fish, cloth, meat, reagents, vendor goods, crafted parts).
- Material Finder: category and filters (in bags, priced, can gather), sort by name, price or owned.
- Material Finder: larger map with known spots, your history, heatmap and routes; zone list beside it.
- Hunting grounds for skins and creature drops: click a ground or creature, farm one area, edit the route.
- Targets: track how many of a material you want; the session panel shows progress.
- Gathering log: what you skinned, looted and gathered, and where.
- Fish Finder is now the Fish category of the Material Finder.
- Leveling kits: each profession keeps one 1-300 plan; Re-plan picks new recipes at today's prices.
- Leveling: plans make their own bolts and bars when cheaper, and stop hopping between recipes.
- Leveling: shopping lists count bolts already in your bags and bolts made along the way.
- Leveling: no more riding a recipe to grey; cooldown materials only as a last resort.
- Leveling: recipe colours and trainer recipes are learned from your profession and trainer windows.
- Recipe data checked against WoW Forever sources for every profession.
- Tabs: Professions, Material Finder, Route, Find a craft, Consumes, Settings.

## 1.1.25

- Settings tabs no longer overlap the main tabs.
- Window size: drag the grip in the bottom-right corner, or the slider in Appearance.
- Dropdowns: the hovered option no longer goes blank.

## 1.1.24

- Smart Fishing can be bound to a controller button (Settings › Fishing or Key Bindings).

## 1.1.23

- Recipe materials show how many one craft takes and how many you have.
- Merchant's Favor recipes show the reputation they need and your standing.
- Leveling plans skip Favor recipes your reputation can't buy yet.

## 1.1.22

- Overlay: removed the green "confirmed up" look; known spots all look the same, and your minimap's own dots show what's up.
- Removed the "Confirmed nodes only" setting.

## 1.1.21

- Fishing has its own page: Leveling, Fish Finder, Fishing + Cooking, Journal.
- Fishing Leveling: where to fish at each skill, what's caught there, when to train (WoW Forever ranks).
- Fish Finder: every fish, where it's caught, what it cooks, and where you caught it.
- Fishing + Cooking: one plan for both from the fish you catch, with fish counts and blocked steps explained.
- Cooking: ingredients menu (all, fish recipes, no fish); fish get their own shopping list group.
- Smart Fishing key (Key Bindings › AddOns): equip gear, apply a lure, cast, reel in on the splash.
- Fishing gear set, and a HUD button that swaps between fishing and normal gear.
- Lures: preferred or strongest; alerts for running out.
- Fishing Journal: catches by fish, zone (with your catch spots) and session.
- Fishing HUD: skill, lure, catch, value, next action, plan target; × when you're done.
- Quiet while fishing: music and ambience off, sound effects up; volumes restored after.

## 1.1.20

- Consumes, My level: skips food whose recipe only comes from zones above your level or the other faction.
- Recipe sources: recipes with several drop sources show "World Drop or AH".

## 1.1.19

- Settings: Quest area ring, how strongly your minimap's checkered quest-area ring shows through the overlay (15% by default).
- Appearance: terrain opacity and map style are greyed out while Terrain colour is Off, with a note why.

## 1.1.18

- Route and Farm Guide: a warning with the GatherMate2 steps and an Import button while hardly any spots are known (/nw import help shows it).
- Session panel: drag to move; it stays where you leave it.

## 1.1.17

- New look: warm charcoal and bronze, tick checkboxes, window scale setting.
- Tabs reordered; Settings split into General, Appearance, Gathering, Routes and Herbs & Ore.
- Nodewalker is listed in the game's AddOns menu; its minimap button shows only while the overlay is up.
- Consumes: list, details and status bar; categories fold; craft and buy compared side by side.
- Consumes and profession choices saved per character.
- Leveling: cost, resale and net up top; the plan grouped by rank with trainer stops; strategies (cheapest, fewest crafts, known recipes).
- Leveling: shopping list grouped into recipes, materials, vendor supplies and what you have; 75/150/225/300 targets.
- Missing recipes: short sources, a collection overview with source filters, your faction's trainers and Favor vendor.
- Selected recipes show where to get them, with Show on map and Search the recipe.
- Profit: sort and filters, return, how many you can make now, and price age.
- Recipe card: money at a glance, materials sized to the recipe, grouped searches.
- Farm Guide: zone table with sorting, one Build route, the zone's numbers under the map, herb and ore search.
- Overlay: zone banner says why spots are hidden; session panel shows what you gathered; distant route legs fade.
- Settings: Show gathered spots; Controls & commands moved into a help button.
- Fewer instructions on screen; explanations moved into tooltips.

## 1.1.16

- Find a craft: a new tab to look up any recipe in any profession, with materials, what's left to buy and its AH price.
- Recipe cards count what's in your bags and show what's left to buy.
- Recipes from Molten Core, Ahn'Qiraj and Naxxramas, and recipes needing their materials, hidden until they open.
- Missing recipes: sections fold while searching too.
- Profit card labels its profit.

## 1.1.15

- Route page: a large full-colour map, fully explored, with an Expand view.
- Routes pass within sight of every node instead of through each one: fewer stops, straighter lines.
- Routes go round avoid zones, and become there and back when the loop can't close.
- Avoid zones show as you drag; right-click one to remove it.
- Farm Guide preview drawn like the Route map.
- The next stop is no longer highlighted on the overlay.
- Herbs inside the ring keep their mouseover glow: live-dot tooltips now need Alt.
- Profit: At least filter hides crafts that earn too little.
- Missing recipes: click a section heading to fold it.
- Zul'Gurub reputation recipes and consumables hidden until it opens.
- Prices: a higher price with plenty listed is used as is; silver shown under 10g.

## 1.1.14

- Consumes: My level rebuilt from the game's own item data, with each row's real effect.
- Consumes: bandages, a Situational section and a Camp section; next upgrade shown on the detail panel.
- Consumes: level 55 raid foods, healer teas, Rumsey Rum, rogue poisons by level, mage familiars.
- Consumes: prices under 10g show silver; corrected raid effect numbers.
- Fixed a stocked alternative showing 0 in green.

## 1.1.13

- Consumes: My level list shows the best food, elixirs, potions, scrolls and weapon buffs you can use at your level.
- Consumes: List dropdown (My level, Raid best, Raid budget) replaces the Budget box.
- Prices use the game's coin icons.
- Fixed one-hour elixirs being miscounted for Stock.

## 1.1.12

- Fixed the shopping list asking for huge amounts of Light Leather when Thick, Heavy and Medium had no auction price.
- Leveling cost header keeps to three rows and no longer runs into the search box.
- Fixed cut-off text beside the skill and on the next-rank line.
- Key explains the red ~ (guessed price).

## 1.1.11

- Leveling cost reads as a short ledger: Spend, what comes back, Net.

## 1.1.10

- Fixed Cured Rugged Hide priced at silver: Refined Deeprock Salt is a cooldown, not a vendor item.
- Cooldown recipes (Transmutes, Mooncloth) never count as cheaper to make.
- Shorter tips, tooltips and notes across the Professions tab.
- Fixed overlapping text in the Missing recipes header.

## 1.1.9

- Prices now use Auctionator's history: plans are costed at the usual price when today's listing is a stray.
- After a search, the shopping list is priced from the live listings, cheapest first.
- Yellow ! on materials with an odd price or too few listed; hover for the detail.
- Leveling header shows Spend, what selling or disenchanting returns, and the net.
- Leveling cost includes recipes you have to buy.
- Disenchant values come from Auctionator when it has them.

## 1.1.8

- Fixed the shopping list asking for huge amounts of raw materials (154,000 Light Leather): it no longer chains conversions.
- Action bar button (Overlay tab): a macro that opens Nodewalker. `/nw window`.
- Fixed overlapping text in the profession header and list.
- Fixed "vv" in the version.

## 1.1.7

- Craft button on Leveling and Profit rows and on recipe cards: makes as many as your bags allow. The first click opens the profession.
- Profit: Have materials filter.
- Professions: labelled cost and columns, plainer option names, a key under the shopping list.
- "Recipes" is now "Missing recipes"; a profession at 300 opens on Profit.
- Consumes: alternatives show as "or" and are stocked once (Winterfall or Distilled Firewater, flasks, food, oils).
- Consumes: runes, rogue poisons, Lobster Stew, Smoked Desert Dumplings; corrected effect numbers.
- Fixed shift-click on a recipe linking to chat with the auction house open.

## 1.1.6

- Consumes: lists for every class and spec, with a Budget list of cheaper tiers.
- Consumes: Stock for a 2, 3 or 4 hour raid, Make and Buy columns, recipe known or where to get it.
- Consumes: one search for everything you're short of; Farm button; right-click to hide a row.
- Farm Guide (was Herb Guide): ore list, a Both view for Herbalism + Mining, and gold per hour.
- Profit counts disenchant value when it pays more than selling.
- Shift-click always searches at the auction house.
- Fixed overlapping text in the profession header and the Herbs & Ore list.
- `/nw consumes`.

## 1.1.5

- New Consumes tab: raid consumables for Holy Paladin and Warlock, with stock, prices and materials.
- Leveling: Crafts dropdown (Keep, Sell, Disenchant) plans around what you do with the items.
- Leveling cost is what you pay; sale or disenchant value is shown beside it.
- Recipes view: click a recipe for its materials; Alt-click searches the recipe.
- Shift-click a recipe at the auction house searches what it makes.

## 1.1.4

- Profit view: click a recipe to see its materials and what each costs.
- Material tooltips show auction, vendor and crafting prices.
- Click a craftable material to see how to make it.
- Alt-click a recipe to search the auction house for what it makes.

## 1.1.3

- Professions: Leveling, Recipes and Profit are tabs under the profession's name.
- Profit view: what each craft earns at today's prices, best first.
- Recipes view grouped by the game's categories (Stamina Food, Attack Power Food...).

## 1.1.2

- Overlay: spots that overlap share one icon with a count.
- Overlay: route line has a dark edge, fades with distance and shows direction arrows.
- Overlay: picked stops shrink to a small dot; quieter dashed range ring.
- Overlay: Muted and Silhouette terrain colours.
- Route page: loop coloured gold to blue from your next stop, finer on busy routes, hover a stop for details.
- Professions: Shift-click a recipe or shopping item to link it in chat.
- Fixed: errors every frame with Hide in combat off.
- Fixed: quest objective tooltips popping up over the overlay.

## 1.1.1

- Minimap button: click for the overlay, right-click for the window.
- Session panel: value gathered and gold per hour.
- Overlay presets: Farming, Questing, Minimal.
- Zoom out when mounted; fading eases and lifts near a node.
- Lighter overlay: icons and route glide with the map.
- Train Artisan (Cooking) lists the quest items; the shopping list includes them.
- Plans count the cost of buying a recipe before choosing it.
- Fixed: Count sale value made the plan pick dozens of recipes.
- Fixed: other professions' recipes showing in the Recipes view.
- Fixed: wrong skill on a few recipes (Goblin Mortar and others).
- Gather and tracking spells recognised in any game language.

## 1.1.0

- Recipes: every recipe in the game, with vendors, drops and quests. Search by recipe, material, mob or zone.
- Level to slider: stop the plan and shopping list at any skill.
- Train rows: where to learn Expert and Artisan, with a map pin on click.
- Plans count trainer fees and add a few spare crafts per step.
- Plans use recipes from the skill they're learned at, not from yellow.
- Shopping list: recipes to buy or find are listed and priced.
- Shopping list: click an item to search Auctionator for what you still need.
- Profession window button matches the game's own tabs.
- Known recipes are kept per character.
- Lighter overlay with many saved spots.
- Fewer chat messages.
- Fixed errors on the Fishing page and with nameplates.
- Licence: GPL-3.0-or-later. Recipe data derived from One For All.

## 1.0.0

- First release.
- Map overlay: live minimap terrain, herb and ore icons, live dots, range ring.
- Routes: optimized loops, avoid zones, herb routes, auto-routes in new zones.
- Herb Guide: best zones per herb, ranked from your own node data.
- Professions: leveling plans for every profession, priced from Auctionator.
- Shopping list, missing recipes with sources, profession window button.
- GatherMate2 import.
