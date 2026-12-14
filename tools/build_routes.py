#!/usr/bin/env python3
"""Builds Professions/Routes.lua (the Guide plan's routes) and tools/harness/routes_site.lua (the
guides' material totals, for the harness tests) from tools/data/wowprof-routes.json.

  python3 tools/build_routes.py            write both files
  python3 tools/build_routes.py --check    fail if either file is out of date

The JSON holds facts read from the WoW Forever leveling guides at wow-professions.com/forever
(2026-12-14): skill ranges, recipe names, craft counts, per-craft reagents and the material
totals. ROUTES below says which of a guide's paths is the default and which are alternatives.
Recipes are matched to the addon's recipe data by name here, once, and written out by created
item id (or "s" .. spell id for an enchant), so the addon never matches by name.
"""
import json, os, sys
import lupa.lua51 as lupa

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.normpath(os.path.join(HERE, ".."))
PROFS = ["alchemy", "blacksmithing", "enchanting", "engineering", "leatherworking", "tailoring", "cooking", "firstaid"]

# the addon's name for a recipe the guide spells differently
ALIAS = {"Blue Suede Shoulders": ["Blue Suede Shoulders", "Blue Suede Shoulder"],
         "Mithril Headed Trout": ["Mithril Headed Trout", "Mithril Head Trout"],
         "Double-stitched Woolen Shoulders": ["Double-stitched Woolen Shoulders", "Double-Stitched Woolen Shoulders"]}
# items on the guides' lists that no route recipe uses (the Artisan cooking quest's), by the addon's ids
EXTRA_IDS = {"Giant Egg": 12207, "Zesty Clam Meat": 7974, "Alterac Swiss": 8932}


def S(a, b, name, n="guide", of=None):
    """One step. n: "guide" = the guide's own count for exactly this range and recipe; a number =
    part of a guide step (of = that step's range) or a count the guide states in words; None =
    the guide gives no count there (the planner's skill-up model fills it)."""
    return dict(a=a, b=b, name=name, n=n, of=of)


def seg(*default, alt=()):
    return dict(steps=list(default), alt=[list(x) if isinstance(x, (list, tuple)) else [x] for x in alt])


ROUTES = {
    "alchemy": [
        seg(S(1, 11, "Elixir of Minor Force")),
        seg(S(11, 56, "Elixir of Minor Defense")),
        seg(S(56, 70, "Minor Mana Potion")),
        seg(S(70, 90, "Elixir of Minor Fortitude"), alt=[S(70, 90, "Rage Potion")]),
        seg(S(90, 120, "Elixir of Wisdom")),
        seg(S(120, 130, "Lesser Mana Potion")),
        seg(S(130, 150, "Fire Oil")),
        seg(S(150, 166, "Elixir of Fire Power")),
        seg(S(166, 195, "Mana Potion")),
        seg(S(195, 225, "Nature Protection Potion")),
        seg(S(225, 235, "Nature Protection Potion")),
        seg(S(235, 240, "Elixir of Greater Intellect")),
        seg(S(240, 250, "Elixir of Greater Agility")),
        seg(S(250, 260, "Stonescale Oil")),
        seg(S(260, 265, "Elixir of Greater Agility")),
        seg(S(265, 300, "Elixir of Greater Defense"),
            alt=[[S(265, 280, "Elixir of Greater Defense"), S(280, 300, "Greater Stoneshield Potion")]]),
    ],
    "blacksmithing": [
        seg(S(1, 25, "Rough Sharpening Stone")),
        seg(S(25, 75, "Rough Grinding Stone")),
        seg(S(75, 84, "Coarse Grinding Stone")),
        seg(S(84, 95, "Rough Bronze Leggings")),
        seg(S(95, 100, "Patterned Bronze Bracers")),
        seg(S(100, 115, "Heavy Grinding Stone")),
        seg(S(115, 126, "Patterned Bronze Bracers")),
        seg(S(126, 136, "Silvered Bronze Boots")),
        seg(S(136, 140, "Silvered Bronze Gauntlets")),
        # 140-175 x40: the guide's 1-150 list holds 10 of them (60 Iron Bar), its 150-210 list 30
        seg(S(140, 150, "Green Iron Bracers", 10, of=(140, 175))),
        seg(S(150, 175, "Green Iron Bracers", 30, of=(140, 175))),
        seg(S(175, 180, "Solid Grinding Stone")),
        seg(S(180, 185, "Solid Sharpening Stone")),
        seg(S(185, 195, "Golden Scale Bracers")),
        seg(S(195, 210, "Mithril Plate Pants")),
        # 210-245: the Spurs path is the default (the owner's choice, and the guide's own when the
        # plans can be had); without the plans the trainer's Heavy Mithril path takes over
        seg(S(210, 225, "Mithril Spurs"), alt=[[S(210, 215, "Heavy Mithril Axe"), S(215, 225, "Mithril Coif")]]),
        seg(S(225, 235, "Dense Sharpening Stone")),
        # 235-245 x28, in two halves so each has its own alternatives
        seg(S(235, 240, "Mithril Spurs", 14, of=(235, 245)), alt=[S(235, 240, "Big Black Mace"), S(235, 240, "Heavy Mithril Boots")]),
        seg(S(240, 245, "Mithril Spurs", 14, of=(235, 245)),
            alt=[S(240, 245, "Dazzling Mithril Rapier", None), S(240, 245, "Runed Mithril Hammer", None),
                 S(240, 245, "Thorium Bracers", None), S(240, 245, "Thorium Belt", None), S(240, 245, "Imperial Plate Belt")]),
        seg(S(245, 255, "Dazzling Mithril Rapier"),
            alt=[S(245, 255, "Runed Mithril Hammer"), S(245, 255, "Thorium Bracers"), S(245, 255, "Thorium Belt"),
                 S(245, 255, "Imperial Plate Bracers", 10, of=(245, 270))]),
        seg(S(255, 270, "Imperial Plate Bracers"), alt=[S(255, 270, "Thorium Boots"), S(255, 270, "Thorium Helm")]),
        # 270-300: the guide's "minimum" list (870 Thorium Bar, 17 Star Ruby) is nearest the Radiant pair
        seg(S(270, 290, "Radiant Boots"), S(290, 300, "Radiant Leggings"),
            alt=[[S(270, 275, "Imperial Plate Bracers"), S(275, 300, "Thorium Leggings")],
                 [S(270, 290, "Imperial Plate Boots"), S(290, 300, "Imperial Plate Leggings")]]),
    ],
    "enchanting": [
        seg(S(1, 2, "Runed Copper Rod")),
        seg(S(2, 21, "Enchant Bracer - Inferior Stamina")),
        seg(S(21, 70, "Enchant Chest - Inferior Stamina"), alt=[S(21, 70, "Enchant Bracer - Minor Deflect")]),
        seg(S(70, 85, "Enchant Chest - Inferior Stamina"), S(85, 100, "Enchant Bracer - Minor Stamina"),
            S(100, 109, "Enchant Cloak - Minor Protection"), alt=[S(70, 109, "Enchant Chest - Minor Absorption")]),
        seg(S(109, 110, "Runed Silver Rod")),
        seg(S(110, 130, "Enchant Cloak - Minor Protection"), S(130, 150, "Enchant Boots - Minor Stamina"),
            alt=[[S(110, 130, "Enchant Cloak - Minor Protection"), S(130, 150, "Enchant Bracer - Lesser Stamina")],
                 [S(110, 125, "Greater Magic Wand"), S(125, 150, "Enchant 2H Weapon - Lesser Intellect")]]),
        seg(S(150, 151, "Runed Golden Rod")),
        seg(S(151, 165, "Minor Mana Oil")),
        seg(S(165, 200, "Enchant Boots - Lesser Agility")),
        seg(S(200, 201, "Runed Truesilver Rod")),
        seg(S(201, 220, "Lesser Wizard Oil")),
        seg(S(220, 225, "Enchant Cloak - Greater Defense")),
        seg(S(225, 250, "Enchant Gloves - Agility")),
        seg(S(250, 270, "Lesser Mana Oil"), alt=[S(250, 270, "Enchant Bracer - Greater Strength")]),
        seg(S(270, 275, "Enchant Shield - Greater Stamina")),
        seg(S(275, 295, "Wizard Oil"), alt=[S(275, 295, "Enchant Shield - Greater Stamina", 23)]),
        seg(S(295, 299, "Enchant Shield - Greater Stamina")),
        seg(S(299, 300, "Runed Arcanite Rod"), alt=[S(299, 300, "Enchant Shield - Greater Stamina", 1)]),
    ],
    "engineering": [
        seg(S(1, 35, "Rough Blasting Powder")),
        seg(S(35, 55, "Handful of Copper Bolts")),
        seg(S(55, 56, "Arclight Spanner")),
        seg(S(56, 75, "Rough Copper Bomb")),
        seg(S(75, 93, "Coarse Blasting Powder")),
        seg(S(93, 97, "Coarse Dynamite")),
        seg(S(97, 105, "Silver Contact")),
        seg(S(105, 125, "Bronze Tube")),
        seg(S(125, 145, "Heavy Blasting Powder")),
        seg(S(145, 150, "Big Bronze Bomb")),
        seg(S(150, 170, "Big Bronze Bomb")),
        # (the 3 Gold Power Core crafts are the Gyrochronatoms' part, made first)
        seg(S(170, 175, "Gyrochronatom")),
        seg(S(175, 193, "Solid Blasting Powder")),
        # (the Gyromatic Micro-Adjustor is the plan's tool)
        seg(S(193, 195, "Gyrochronatom")),
        seg(S(195, 200, "Mithril Tube")),
        seg(S(200, 215, "Unstable Trigger")),
        # 215-238 x40: the guide's 150-225 list holds 12 of them (36 Mithril Bar), its 225-300 list 28
        seg(S(215, 225, "Mithril Casing", 12, of=(215, 238))),
        seg(S(225, 238, "Mithril Casing", 28, of=(215, 238))),
        seg(S(238, 250, "Hi-Explosive Bomb")),
        # 250-260: 15 powder first, then 4 shots; the powder's own colours give it 8 of the points
        seg(S(250, 258, "Dense Blasting Powder", 15, of=(250, 260)), S(258, 260, "Mithril Gyro-Shot", 4, of=(250, 260))),
        seg(S(260, 280, "Thorium Widget"),
            alt=[[S(260, 270, "Thorium Widget", 10), S(270, 280, "Thorium Grenade", 10, of=(260, 280))]]),
        seg(S(280, 285, "Thorium Widget")),
        seg(S(285, 300, "Thorium Shells"), alt=[S(285, 300, "Thorium Tube")]),
    ],
    "leatherworking": [
        seg(S(1, 30, "Light Leather")),
        seg(S(30, 40, "Cured Light Hide"), alt=[S(30, 40, "Light Armor Kit")]),
        seg(S(40, 70, "Embossed Leather Gloves")),
        seg(S(70, 80, "Embossed Leather Pants"), alt=[S(70, 80, "Embossed Leather Gloves")]),
        seg(S(80, 95, "Cured Medium Hide"), alt=[S(80, 95, "Fine Leather Belt")]),
        seg(S(95, 105, "Fine Leather Belt")),
        seg(S(105, 125, "Dark Leather Belt"),
            alt=[[S(105, 120, "Dark Leather Pants"), S(120, 125, "Hillman's Leather Gloves", 5)]]),
        seg(S(125, 130, "Heavy Leather")),
        seg(S(130, 143, "Cured Heavy Hide"), alt=[S(130, 143, "Hillman's Leather Gloves")]),
        seg(S(143, 150, "Hillman's Leather Gloves")),
        seg(S(150, 165, "Barbaric Shoulders"), alt=[S(150, 165, "Barbaric Leggings")]),
        seg(S(165, 175, "Guardian Gloves")),
        seg(S(175, 185, "Barbaric Harness"), alt=[S(175, 185, "Thick Armor Kit")]),
        seg(S(185, 205, "Nightscape Headband")),
        # 205-235 x36: the guide's 150-225 list holds 20 of them (280 Thick Leather), its 225-265 list 16
        seg(S(205, 225, "Nightscape Pants", 20, of=(205, 235))),
        seg(S(225, 235, "Nightscape Pants", 16, of=(205, 235))),
        seg(S(235, 265, "Blue Suede Shoes"), alt=[S(235, 265, "Wicked Leather Gauntlets")]),
        seg(S(265, 300, "Runic Leather Headband"),
            alt=[[S(265, 270, "Runic Leather Headband", 5), S(270, 300, "Tooled Leather Bracers")],
                 [S(265, 275, "Runic Leather Headband", 10), S(275, 300, "Blue Suede Bracers")],
                 [S(265, 290, "Blue Suede Shoulders"), S(290, 300, "Runic Leather Headband", 27)],
                 [S(265, 280, "Runic Leather Headband", 15), S(280, 300, "Blue Suede Hat")],
                 [S(265, 300, "Chimeric Vest")]]),
    ],
    "tailoring": [
        seg(S(1, 30, "Bolt of Linen Cloth")),
        seg(S(30, 55, "Linen Belt")),
        seg(S(55, 80, "Bolt of Woolen Cloth")),
        seg(S(80, 95, "Woolen Cape")),
        seg(S(95, 100, "Double-stitched Woolen Shoulders")),
        seg(S(100, 120, "Bolt of Silk Cloth")),
        seg(S(120, 125, "Azure Silk Hood")),
        seg(S(125, 140, "Small Silk Pack")),
        seg(S(140, 150, "Bolt of Mageweave")),
        seg(S(150, 171, "Crimson Silk Vest"), alt=[S(150, 171, "Azure Silk Cloak")]),
        seg(S(171, 185, "Crimson Silk Pantaloons")),
        seg(S(185, 200, "Black Mageweave Leggings")),
        seg(S(200, 205, "Black Mageweave Shoulders")),
        seg(S(205, 215, "Bolt of Runecloth")),
        seg(S(215, 225, "Red Mageweave Bag"), alt=[S(215, 225, "Runecloth Belt")]),
        seg(S(225, 240, "Runecloth Belt")),
        seg(S(240, 250, "Runecloth Gloves"), alt=[S(240, 250, "Brightcloth Cloak")]),
        seg(S(250, 280, "Runecloth Cuffs"), alt=[[S(250, 260, "Runecloth Gloves"), S(260, 280, "Runecloth Shoulders")]]),
        seg(S(280, 300, "Runecloth Shoulders"),
            alt=[[S(280, 300, "Wizardweave Turban")],
                 [S(285, 290, "Swarmtender's Gloves"), S(290, 295, "Swarmtender's Cord"), S(295, 300, "Swarmtender's Footpads")]]),
    ],
    "cooking": [
        seg(S(1, 50, "Brilliant Smallfish"), alt=[S(1, 50, "Slitherskin Mackerel")]),
        seg(S(50, 100, "Longjaw Mud Snapper"), alt=[S(50, 100, "Rainbow Fin Albacore")]),
        seg(S(100, 150, "Bristle Whisker Catfish")),
        seg(S(150, 175, "Goblin Deviled Clams")),
        seg(S(175, 225, "Roast Raptor"), alt=[S(175, 225, "Mithril Headed Trout")]),
        seg(S(225, 285, "Spotted Yellowtail"), alt=[S(225, 285, "Filet of Redgill")]),
        seg(S(285, 300, "Nightfin Soup"), alt=[S(285, 300, "Filet of Redgill", 69)]),
    ],
    "firstaid": [
        seg(S(1, 40, "Linen Bandage"), S(40, 75, "Heavy Linen Bandage"), alt=[S(1, 75, "Minor Healing Potion")]),
        seg(S(75, 80, "Heavy Linen Bandage")),
        seg(S(80, 90, "Wool Bandage")),
        seg(S(90, 115, "Wool Bandage"), S(115, 150, "Heavy Wool Bandage"),
            alt=[[S(90, 125, "Simple Poultice"), S(125, 150, "Healing Potion")]]),
        seg(S(150, 180, "Silk Bandage")),
        seg(S(180, 210, "Heavy Silk Bandage")),
        seg(S(210, 225, "Mageweave Bandage")),
        seg(S(225, 240, "Mageweave Bandage")),
        seg(S(240, 260, "Heavy Mageweave Bandage")),
        seg(S(260, 290, "Runecloth Bandage"), S(290, 300, "Heavy Runecloth Bandage"),
            alt=[[S(260, 275, "Runecloth Bandage", None), S(275, 300, "Major Healing Potion")]]),
    ],
}

# The guides' material lists by bracket, as the tests read them: the list's key in the JSON ->
# the skill range it covers. Lists for paths that are not the default route are left out.
BRACKETS = {
    "alchemy": {"1-150": (1, 150), "150-225": (150, 225), "225-300": (225, 300)},
    "blacksmithing": {"1-150": (1, 150), "150-210": (150, 210), "210-245 Mithril Spurs path": (210, 245), "240-300 minimum": (240, 300)},
    "enchanting": {"1-150": (1, 150), "150-225": (150, 225), "225-300": (225, 300)},
    "engineering": {"1-150": (1, 150), "150-225": (150, 225), "225-300": (225, 300)},
    "leatherworking": {"1-150": (1, 150), "150-225": (150, 225), "225-265": (225, 265)},
    "tailoring": {"1-150": (1, 150), "150-225": (150, 225), "225-280": (225, 280)},
    "cooking": {"1-225": (1, 225), "225-300": (225, 300)},
    "firstaid": {"1-225": (1, 225), "225-300": (225, 300)},
}


def addon_recipes():
    lua = lupa.LuaRuntime(unpack_returned_tuples=True)
    g = lua.globals()
    g.SRC = SRC + "/"
    for f in ("mock.lua", "lib.lua"):
        lua.execute('dofile("%s")' % os.path.join(HERE, "enginetests", f))
    lua.execute("M.boot()")
    out = {}
    for key in PROFS:
        t = g.NW.RECIPES[key]
        out[key] = [dict(name=r.name, orange=r.orange, yellow=r.yellow, green=r.green, grey=r.grey, item=r.item, spell=r.spell,
                         y=r["yield"] or 1, reagents=[(r.reagents[j][1], r.reagents[j][2]) for j in range(1, len(r.reagents) + 1)])
                    for r in (t[i] for i in range(1, len(t) + 1))]
    return out


def build():
    data = json.load(open(os.path.join(HERE, "data", "wowprof-routes.json")))
    recipes = addon_recipes()
    problems, notes = [], []
    lua_routes, lua_site = [], []
    for key in PROFS:
        by_name = {}
        for r in recipes[key]:
            by_name.setdefault(r["name"], r)
        guide = {(s["from"], s["to"], s["recipe"]): s for s in data[key]["steps"]}

        def find(name):
            for n in ALIAS.get(name, [name]):
                if n in by_name:
                    return by_name[n]
            return None

        # item names -> ids, from the guide's per-craft reagents against the addon's
        ids = dict(EXTRA_IDS)
        for lst in data[key]["materials"].values():
            for m in lst:
                m["item"] = m["item"].split(" (or ")[0] # (the default route's item)
        for s in data[key]["steps"]:
            r = find(s["recipe"])
            if not r:
                continue
            left = dict(r["reagents"])
            unnamed = []
            for x in s["reagents"]:
                if x.get("id"):
                    ids[x["item"]] = x["id"]; left.pop(x["id"], None)
                else:
                    unnamed.append(x)
            for x in unnamed:
                if x["item"] in ids:
                    left.pop(ids[x["item"]], None)
            for x in unnamed:
                if x["item"] not in ids:
                    fit = [i for i, n in left.items() if n == x["n"]]
                    if len(fit) >= 1 and len(unnamed) == 1 or len(fit) == 1:
                        ids[x["item"]] = fit[0]; left.pop(fit[0])
            # the guide's reagents against the addon's
            want = sorted((ids.get(x["item"]), x["n"]) for x in s["reagents"])
            if s["reagents"] and want != sorted(r["reagents"]):
                problems.append("%s %s: guide reagents %s, addon %s" % (key, s["recipe"], want, sorted(r["reagents"])))

        made_by = {}
        for r in recipes[key]:
            if r["item"]:
                made_by.setdefault(r["item"], r)
        listed = set()
        for lst in data[key]["materials"].values():
            for m in lst:
                if m["item"] in ids:
                    listed.add(ids[m["item"]])

        def rid(r):
            if r["item"]:
                same = [x for x in recipes[key] if x["item"] == r["item"]]
                if same[0] is not r:
                    problems.append("%s %s: another recipe makes item %d first (%s)" % (key, r["name"], r["item"], same[0]["name"]))
                return str(r["item"])
            return '"s%d"' % r["spell"]

        def step(s, default):
            r = find(s["name"])
            if not r:
                problems.append("%s: no addon recipe named %s" % (key, s["name"])); return None
            n = s["n"]
            if n == "guide":
                gs = guide.get((s["a"], s["b"], s["name"]))
                if not gs:
                    problems.append("%s: the guide has no step %d-%d %s" % (key, s["a"], s["b"], s["name"])); return None
                n = gs["crafts"]
            elif s["of"]:
                if (s["of"][0], s["of"][1], s["name"]) not in guide:
                    problems.append("%s: the guide has no step %d-%d %s" % (key, s["of"][0], s["of"][1], s["name"]))
            req = r["orange"] or r["yellow"]
            if req > s["a"]:
                (problems if default else notes).append("%s %d-%d %s: the addon's learn level is %d" % (key, s["a"], s["b"], s["name"], req))
            if r["grey"] < s["b"]:
                notes.append("%s %d-%d %s: grey at %d in the addon" % (key, s["a"], s["b"], s["name"], r["grey"]))
            return dict(a=s["a"], b=s["b"], r=r, n=n)

        lines, used = [], []
        at = 1
        for sg in ROUTES[key]:
            st = [step(s, True) for s in sg["steps"]]
            if None in st:
                continue
            if st[0]["a"] != at:
                problems.append("%s: the route jumps from %d to %d" % (key, at, st[0]["a"]))
            for a, b in zip(st, st[1:]):
                if a["b"] != b["a"]:
                    problems.append("%s: gap inside the segment at %d" % (key, a["b"]))
            at = st[-1]["b"]
            used += st
            alts = []
            for al in sg["alt"]:
                x = [step(s, False) for s in al]
                if None not in x:
                    alts.append(x)

            def fmt(x):
                return "{ %d, %d, %s%s }" % (x["a"], x["b"], rid(x["r"]), ", %d" % x["n"] if x["n"] else "")

            def names(xs):
                return ", ".join(dict.fromkeys(x["r"]["name"] for x in xs))

            for i, x in enumerate(st):
                last = i == len(st) - 1
                body = fmt(x)[2:-2]
                more = ""
                if i == 0 and len(st) > 1:
                    more += ", with = %d" % (len(st) - 1)
                if i == 0 and alts:
                    more += ", alt = { %s }" % ", ".join("{ %s }" % ", ".join(fmt(y) for y in al) for al in alts)
                note = x["r"]["name"]
                if i == 0 and alts:
                    note += "  |  " + "  |  ".join(names(al) for al in alts)
                lines.append("    { %s%s }, -- %s" % (body, more, note))
        if at != 300:
            problems.append("%s: the route ends at %d" % (key, at))

        # parts the route makes itself rather than buys: made by this profession, used by a route
        # step, and not on any of the guide's material lists
        make = []
        seen = set()
        def parts(r, depth):
            for i, _ in r["reagents"]:
                if i in made_by and i not in listed and i not in seen and made_by[i] is not r and depth < 3:
                    seen.add(i); make.append(i); parts(made_by[i], depth + 1)
        for x in used:
            parts(x["r"], 0)
        make.sort()
        lua_routes.append("  %s = {\n    make = { %s },%s\n%s\n  }," % (key, ", ".join("[%d] = true" % i for i in make),
            " -- " + ", ".join(made_by[i]["name"] for i in make) if make else "", "\n".join(lines)))

        # the guide's lists, by item id
        br = []
        for label, (a, b) in BRACKETS[key].items():
            tot = {}
            for m in data[key]["materials"][label]:
                if m["item"].startswith("Plans:"): continue  # (a recipe, not a material: the Recipes line has it)
                if m["item"] not in ids:
                    problems.append("%s %s: no id for %s" % (key, label, m["item"])); continue
                tot[ids[m["item"]]] = tot.get(ids[m["item"]], 0) + m["n"]
            names_ = {ids[m["item"]]: m["item"] for m in data[key]["materials"][label] if m["item"] in ids}
            br.append("    { %d, %d, { %s } }, -- %s" % (a, b, ", ".join("[%d] = %d" % (i, tot[i]) for i in sorted(tot)),
                                                         ", ".join("%d %s" % (tot[i], names_[i]) for i in sorted(tot))))
        lua_site.append("  %s = {\n%s\n  }," % (key, "\n".join(br)))

    head = ("-- Generated by tools/build_routes.py from tools/data/wowprof-routes.json. Do not edit by hand.\n")
    routes = head + """local ADDON, NW = ...
------------------------------------------------------------------------
-- The Guide plan's routes: for each crafting profession, the recipes the WoW Forever leveling
-- guides at wow-professions.com/forever level with (read 2026-12-14), as skill ranges, recipe
-- ids and craft counts.
--   { from, to, id, crafts, with = n, alt = { { { from, to, id, crafts }, ... }, ... } }
--   id: the item the recipe makes, or "s" .. spell id for an enchant
--   crafts: the guide's own count for the range; none: the guide gives no count there
--   with: the next n entries belong with this one (one choice of the guide, in several steps)
--   alt: what the guide offers instead of this entry (and those "with" it), in its order
--   make: parts the route makes rather than buys (they are on none of the guide's material lists)
------------------------------------------------------------------------
NW.ROUTES = {
%s
}
""" % "\n".join(lua_routes)
    site = head + """-- The guides' material lists by skill bracket, for tools/harness/tests/11_guide_routes.lua:
-- [profession] = { { from, to, { [itemID] = pieces } } }
return {
%s
}
""" % "\n".join(lua_site)
    return routes, site, problems, notes


def main():
    routes, site, problems, notes = build()
    for n in notes:
        print("note: " + n)
    for p in problems:
        print("PROBLEM: " + p)
    outs = [(os.path.join(SRC, "Professions", "Routes.lua"), routes), (os.path.join(HERE, "harness", "routes_site.lua"), site)]
    if "--check" in sys.argv:
        stale = [p for p, text in outs if not os.path.exists(p) or open(p).read() != text]
        for p in stale:
            print("out of date: " + p)
        sys.exit(1 if stale or problems else 0)
    for p, text in outs:
        open(p, "w").write(text)
        print("wrote " + os.path.relpath(p, SRC))
    sys.exit(1 if problems else 0)


if __name__ == "__main__":
    main()
