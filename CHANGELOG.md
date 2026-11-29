# Changelog

All notable changes to WritCrateProfit are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/) and [Semantic Versioning](https://semver.org/).

## [0.0.1] - 2026-11-30

First public release.

### Added

- **Craftsman's Writs tab**: all 150 writs with the writ price, the price of the
  item the writ asks for and the sum of both. Every row shows the writ's rank
  (Journeyman / Expert / Artisan), the Supply reputation it pays (75 / 125 / 200),
  the turn-in NPC, zone and map coordinates (138 of 150 writs have this data), and
  the daily quest state: available, taken, ready to hand in or done today.
- **Waylaid Crates tab**: all 30 crates with every alternative fill bundle, the
  bundle price (`quantity x unit price`), the crate + bundle sum, and the cheapest
  fill bundle highlighted in green. The Trade Obligations payout is shown for the
  22 crates with a confirmed value; unknown ranks are marked `?` instead of a guess.
- **Auction-house prices** read live from Auctionator, TSM, Auctinator, Auctioneer,
  AHDB, Wowecon, the generic `GetAuctionBuyout` or a custom function. `Auto` uses
  the first source that answers; the **Addons** panel shows what is detected and how
  many prices each source returned. Nothing is cached or recalculated from stale
  scans.
- **Turn-in calculator** with three modes: the shortest route through the ready
  writs (grouped by zone, nearest turn-in first), the cheapest set of writs for a
  reputation goal, and the fewest writs for the same goal. Every Craftsman's Writ is
  its own daily quest, so a plan hands in each writ once; writs already handed in
  today are left out, and an unreachable target is reported instead of padded with
  duplicate writs.
- **Search** by typed name, Russian or English rank name, numeric item ID or a
  Shift-clicked item link from chat, bags, tooltips or the character sheet, with
  profession, rank, quest-state and crate-state filters that combine with the search.
- **Table tools**: sortable columns, live-resizable columns, a resizable window,
  remembered position, size and column layout, and row tooltips.
- **Launchers**: `/wcp` (alias `/writcrateprofit`), a LibDataBroker-1.1 launcher
  picked up by EllesmereUI, ElvUI, Titan Panel and other collectors, the built-in
  Blizzard **AddOn Compartment**, and an optional LibDBIcon minimap button.
- **Settings** (Interface → AddOns → WritCrateProfit): language (English/Russian),
  price source, master switch, refresh on open, 30-second auto-refresh, alternate
  row shading, row and column lines, row height, window scale and the LibDBIcon
  button.
- **Generated dataset** with provenance in `tools/data`: writs, required items,
  professions, ranks, reputation, turn-in places, quest IDs, crate fills and
  obligations. English fallback names are included; the addon needs no network
  access at runtime.

### Notes

- Built for World of Warcraft: Forever — client 1.60.1, TOC `## Interface: 16001`,
  Lua 5.1, Mainline API family, installed under `_forever_`.
- `tools/smoke.lua` runs the addon headlessly against a mock client API;
  `tools/validate.py` checks the TOC, the file list and Lua 5.1 hazards;
  `tools/package.py` builds the release zip.
