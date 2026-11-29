#!/usr/bin/env python3
"""Scrape writ quest metadata (tier, reputation, quest text) from public databases.

Sources:
  * legacyofwarcraft.com  /db/forever/quest/<id>.html  -> reputation rewards, required items
  * nether.wowhead.com    /forever/tooltip/item/<id>   -> item name + tier line + quest link

Output: tools/data/writs_meta.json  (consumed by gen_data.cjs)
Run:  python tools/scrape_writs.py
"""
import json
import os
import re
import sys
import time
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(HERE, "data")
UA = {"User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) WritCrateProfit-data"}
LIST_URL = "https://legacyofwarcraft.com/db/forever/quests/crafting.html"


def get(url, tries=3):
    last = None
    for i in range(tries):
        try:
            req = urllib.request.Request(url, headers=UA)
            with urllib.request.urlopen(req, timeout=25) as r:
                return r.read().decode("utf-8", "replace")
        except Exception as e:  # noqa: BLE001
            last = e
            time.sleep(0.6 + i)
    raise last


def quest_list():
    html = get(LIST_URL)
    rows = re.findall(r'<a href="\.\./quest/(\d+)\.html">([^<]+)</a>', html)
    seen = {}
    for qid, name in rows:
        seen.setdefault(int(qid), name.strip())
    return seen


TIERS = {"Apprentice": "apprentice", "Journeyman": "journeyman", "Expert": "expert",
         "Artisan": "artisan", "Master": "master"}
RU_TIERS = {"apprentice": "Ученик", "journeyman": "Подмастерье", "expert": "Умелец",
            "artisan": "Искусник", "master": "Мастер"}


def parse_quest(qid):
    html = get(f"https://legacyofwarcraft.com/db/forever/quest/{qid}.html")
    rep = {}
    for faction, amount in re.findall(r"Reputation with ([^:<]+):\s*\+(\d+)", html):
        rep[faction.strip()] = int(amount)
    req = re.findall(r"<h2[^>]*>\s*(?:Required|Objectives?)[^<]*</h2>(.*?)</", html, re.S)
    requires = []
    for block in re.findall(r"([A-Za-z'’ \-]+?) × (\d+)", html):
        requires.append(block)
    level = re.search(r"Requires level (\d+)", html, re.I)
    return {"rep": rep, "requires": requires[:4], "level": int(level.group(1)) if level else None}


def parse_item(item_id):
    raw = get(f"https://nether.wowhead.com/forever/tooltip/item/{item_id}")
    data = json.loads(raw)
    tip = data.get("tooltip", "")
    lines = [l.strip() for l in re.split(r"<br\s*/?>", tip)]
    tier = None
    for line in lines[:4]:
        clean = re.sub(r"[*\[\]()]", "", line).strip()
        if clean in TIERS:
            tier = TIERS[clean]
            break
    m = re.search(r"quest=(\d+)", tip)
    quest = int(m.group(1)) if m else None
    return {"name": data.get("name"), "tier": tier, "quest": quest}


def main():
    quests = quest_list()
    out = {"source": {"quests": LIST_URL,
                      "items": "https://nether.wowhead.com/forever/tooltip/item/<id>",
                      "reputation": "https://legacyofwarcraft.com/db/forever/quest/<id>.html"},
           "generated": time.strftime("%Y-%m-%d"), "quests": {}, "items": {}}
    os.makedirs(DATA, exist_ok=True)
    cache_path = os.path.join(DATA, "writs_meta.json")
    if os.path.exists(cache_path):
        with open(cache_path, encoding="utf-8") as fh:
            try:
                old = json.load(fh)
                out["quests"] = old.get("quests", {})
                out["items"] = old.get("items", {})
            except ValueError:
                pass
    todo = [q for q in quests if str(q) not in out["quests"]]
    for i, qid in enumerate(todo):
        try:
            out["quests"][str(qid)] = dict(parse_quest(qid), title=quests[qid])
        except Exception as e:  # noqa: BLE001
            print("quest fail", qid, e, file=sys.stderr)
        if i % 10 == 0:
            print("quest", i, "/", len(todo), file=sys.stderr)
            with open(cache_path, "w", encoding="utf-8") as fh:
                json.dump(out, fh, ensure_ascii=False, indent=1)
        time.sleep(0.15)
    with open(cache_path, "w", encoding="utf-8") as fh:
        json.dump(out, fh, ensure_ascii=False, indent=1)
    print("quests", len(out["quests"]), file=sys.stderr)


if __name__ == "__main__":
    main()
