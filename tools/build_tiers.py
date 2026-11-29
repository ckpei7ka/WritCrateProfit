#!/usr/bin/env python3
"""Build tools/data/tierrep.json: writ item -> (tier, reputation).

Two independent facts are joined here:

* the reputation granted by the writ's turn-in quest, scraped from
  legacyofwarcraft.com (Blizzard Game Data API),
* the writ tier, which the RU client hides inside the item name but the EN
  tooltip prints on its own line (Journeyman / Expert / Artisan).

The reputation amount is itself tier-bound (75 / 125 / 200), so the join is
also a consistency check: a tier must belong to exactly one amount and the
amount must never go down as item ids grow (the 150 writs are packed in tier
blocks). Any mismatch fails the run instead of emitting wrong data.

Usage: python tools/build_tiers.py   (from the addon root)
"""

import io
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DATA = os.path.join(ROOT, "tools", "data")
OUT = os.path.join(DATA, "tierrep.json")

# Reputation -> tier, verified against Wowhead tooltips at both ends of every
# block (264055 Journeyman, 264056 Expert, 264116 Artisan, 264160 Artisan).
TIER_BY_REP = {75: "journeyman", 125: "expert", 200: "artisan"}
TIER_ORDER = ["journeyman", "expert", "artisan"]


def load(name):
    with io.open(os.path.join(DATA, name), encoding="utf-8") as handle:
        return json.load(handle)


def main():
    questids = load("questids.json")["questids"]
    meta = load("writs_meta.json")["quests"]
    items = load("writ_items.json")

    result = {}
    problems = []
    for writ_key in sorted(questids, key=int):
        writ = int(writ_key)
        quest = int(questids[writ_key])
        entry = meta.get(str(quest)) or meta.get(quest)
        if not entry:
            problems.append("writ %d: quest %d not scraped" % (writ, quest))
            continue
        rep = entry.get("rep") or {}
        amounts = sorted(set(rep.values()))
        if len(amounts) != 1:
            problems.append("writ %d: factions disagree %r" % (writ, rep))
            continue
        amount = amounts[0]
        tier = TIER_BY_REP.get(amount)
        if not tier:
            problems.append("writ %d: unknown reputation %r" % (writ, amount))
            continue

        item = items.get(str(writ)) or {}
        name = item.get("name") or ""
        title = (entry.get("title") or "").replace("&#x27;", "'")
        if title and name and title != name:
            problems.append("writ %d: item name %r != quest title %r" % (writ, name, title))

        # An independent third witness: the tier printed in the EN tooltip.
        item_tier = item.get("tier")
        if item_tier and item_tier != tier:
            problems.append("writ %d: tooltip tier %r != reputation tier %r"
                            % (writ, item_tier, tier))

        result[writ] = {"tier": tier, "rep": amount}

    if len(result) != 150:
        problems.append("only %d of 150 writs mapped" % len(result))

    # The 150 writs are packed in tier blocks, so a lower id must never carry a
    # higher tier. This is what makes the 3-tier model trustworthy.
    previous = -1
    boundaries = []
    for writ in sorted(result):
        rank = TIER_ORDER.index(result[writ]["tier"])
        if rank < previous:
            problems.append("writ %d: tier %s after a higher tier" % (writ, result[writ]["tier"]))
        if rank != previous:
            boundaries.append({"firstItem": writ, "tier": result[writ]["tier"],
                               "rep": result[writ]["rep"]})
        previous = rank

    counts = {}
    for value in result.values():
        counts[value["tier"]] = counts.get(value["tier"], 0) + 1

    payload = {
        "source": {
            "reputation": "https://legacyofwarcraft.com/db/forever/quest/<id>.html",
            "tier": "https://nether.wowhead.com/forever/tooltip/item/<id>",
        },
        "generated": "2026-11-30",
        "tierOrder": TIER_ORDER,
        "counts": counts,
        "boundaries": boundaries,
        "map": {str(k): v for k, v in sorted(result.items())},
    }

    if problems:
        for line in problems:
            print("FAIL", line)
        return 1

    with io.open(OUT, "w", encoding="utf-8") as handle:
        json.dump(payload, handle, ensure_ascii=False, indent=2, sort_keys=True)
        handle.write("\n")

    print("wrote %s: %d writs, %s" % (OUT, len(result), counts))
    for row in boundaries:
        print("  %d -> %s (+%d)" % (row["firstItem"], row["tier"], row["rep"]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
