#!/usr/bin/env python3
"""Scrape writ item tier + name + quest id from Wowhead's tooltip JSON API.

Output: tools/data/writ_items.json
Run:  python tools/scrape_items.py
"""
import json
import os
import re
import sys
import time
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "data", "writ_items.json")
UA = {"User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) WritCrateProfit-data"}
FIRST, LAST = 264011, 264160
TIERS = {"Apprentice": "apprentice", "Journeyman": "journeyman", "Expert": "expert",
         "Artisan": "artisan", "Master": "master"}


def get(url, tries=3):
    last = None
    for i in range(tries):
        try:
            req = urllib.request.Request(url, headers=UA)
            with urllib.request.urlopen(req, timeout=20) as r:
                return json.loads(r.read().decode("utf-8", "replace"))
        except Exception as e:  # noqa: BLE001
            last = e
            time.sleep(0.5 + i)
    raise last


def main():
    data = {}
    if os.path.exists(OUT):
        with open(OUT, encoding="utf-8") as fh:
            data = json.load(fh)
    for item_id in range(FIRST, LAST + 1):
        key = str(item_id)
        if key in data:
            continue
        try:
            tip = get(f"https://nether.wowhead.com/forever/tooltip/item/{item_id}")
            # The tier sits inside markup, e.g. `<br /><span style="color:
            # #F5EB2E">Journeyman</span>`, so tags become line breaks first and
            # only then is each remaining line compared with the tier names.
            plain = re.sub(r"<br\s*/?>|<[^>]+>", "\n", tip.get("tooltip", ""))
            tier = None
            for line in plain.splitlines():
                clean = re.sub(r"[*\[\]()]", "", line).strip()
                if clean in TIERS:
                    tier = TIERS[clean]
                    break
            m = re.search(r"quest=(\d+)", tip.get("tooltip", ""))
            data[key] = {"name": tip.get("name"), "tier": tier,
                         "quest": int(m.group(1)) if m else None}
        except Exception as e:  # noqa: BLE001
            print("fail", item_id, e, file=sys.stderr)
        if item_id % 10 == 0:
            print("item", item_id, file=sys.stderr)
            with open(OUT, "w", encoding="utf-8") as fh:
                json.dump(data, fh, ensure_ascii=False, indent=1, sort_keys=True)
        time.sleep(0.1)
    with open(OUT, "w", encoding="utf-8") as fh:
        json.dump(data, fh, ensure_ascii=False, indent=1, sort_keys=True)
    print("items", len(data), file=sys.stderr)


if __name__ == "__main__":
    main()
