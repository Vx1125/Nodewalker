#!/usr/bin/env python3
"""Reads recipe reagent hotfixes from the game client's own hotfix cache.

  python tools/read_hotfix_reagents.py <WoW>/_forever_/Cache/ADB/enUS/DBCache.bin > hotfix_reagents.json

DBCache.bin (XFTH, version 9): a 44-byte header (magic, version, build, sha256), then entries of
  magic 'XFTH', region, push id, unique id, table hash, record id, data size, status (uint32 each), data.
SpellReagents is table hash 0xAB66C99F; a valid record (status 1) is 76 bytes:
  SpellID int32, Reagent[8] int32, ReagentCount[8] int16, ReagentRecraftCount[8] int16, ReagentSource[8] uint8.
The latest push wins for a record. Output: { spell id: { push, reagents: [[item, count], ...] } }.
Checked on build 1.60.1.71346 (2026-12-13) against three published changes (Enriched Thorium Helm,
Runecloth Bag, Flask of the Titans) and 26 Alchemy rows another addon already had: all matched.
Reviewed rows go into tools/recipe_overrides.json ("reagents"); nothing here writes addon data.
"""
import json, struct, sys

SPELL_REAGENTS = 0xAB66C99F

def read(path):
    d = open(path, "rb").read()
    magic, version, build = struct.unpack_from("<4sII", d, 0)
    if magic != b"XFTH" or version != 9:
        sys.exit("not an XFTH version 9 file (got %r, version %d): check the layout before trusting it" % (magic, version))
    pos, rows = 44, {}
    while pos + 32 <= len(d):
        m, _region, push, _uniq, table, rec, size, status = struct.unpack_from("<4sIIIIIII", d, pos)
        if m != b"XFTH":
            sys.exit("lost sync at byte %d" % pos)
        data = d[pos + 32:pos + 32 + size]
        pos += 32 + size
        if table != SPELL_REAGENTS or (status & 0xFF) != 1:
            continue
        if size != 76:
            sys.exit("SpellReagents record of %d bytes: the layout changed" % size)
        spell = struct.unpack_from("<i", data, 0)[0]
        items = struct.unpack_from("<8i", data, 4)
        counts = struct.unpack_from("<8h", data, 36)
        if rec not in rows or push >= rows[rec][0]:
            rows[rec] = (push, spell, [[i, c] for i, c in zip(items, counts) if i and c > 0]  # a count of 0: the reagent is gone)
    return build, {str(spell): {"push": push, "reagents": re} for push, spell, re in rows.values()}

if __name__ == "__main__":
    build, out = read(sys.argv[1])
    json.dump({"build": build, "spells": out}, sys.stdout, indent=1, sort_keys=True)
