# WritCrateProfit

Auction-house profit helper for **World of Warcraft: Forever**. It answers two
questions a trader asks before buying anything on the auction house:

1. **Craftsman's Writs** — is it cheaper to buy the writ or the item the writ
   asks for? Each row shows the writ price, the price of the item it requires,
   and the sum of both.
2. **Waylaid Crates** — a crate can be filled with any one of several
   alternative bundles (a specific item in a specific quantity). Each row shows
   the crate price, one bundle, its total price (`quantity x unit price`) and
   the crate + bundle sum. The cheapest bundle for every crate is highlighted in
   green.

Prices are **read** from an auction addon you already use — nothing is stored
and nothing is recalculated from stale data. The window never appears on login:
open it with `/wcp`, from the Blizzard **AddOn Compartment** next to the minimap,
from the addon-button flyout of EllesmereUI / ElvUI / Titan Panel, or with the
addon's own LibDBIcon button when that library is installed.

Every writ is also a **daily quest** (`Craftsman's Writ: <item>`). The writs tab
tracks each quest and marks it as available, taken, ready to hand in, or already
done today, so a writ that cannot be turned in again is visible at a glance. A
search box above the table accepts a typed item name or a **Shift-clicked item
link** — from a chat link, a bag item, an item tooltip or the character sheet
while the window is open — and narrows both tabs to matching writs, crates and
crate fill items.

Repository: [github.com/ckpei7ka/WritCrateProfit](https://github.com/ckpei7ka/WritCrateProfit) —
release downloads: [Releases](https://github.com/ckpei7ka/WritCrateProfit/releases).

## Writ ranks and reputation

The 150 writs in the snapshot are not one rank. The Russian client prints every
one of them as "Задание мастера", so the addon takes the rank from the quest
reward data and shows it next to the writ name:

| Rank | Item IDs | Reputation per hand-in |
| --- | --- | --- |
| Подмастерье / Journeyman | 264011–264055 | +75 |
| Умелец / Expert | 264056–264115 | +125 |
| Искусник / Artisan | 264116–264160 | +200 |

Both supply factions (Azeroth Commerce Authority for the Alliance, Durotar
Supply and Logistics for the Horde) pay the same amount, so one number
describes every hand-in. The rank cell is colour-coded and explains the reward
in a tooltip; the Rank column sorts and filters like any other.

## Turn-in calculator

The **Калькулятор / Calculator** button under the table plans writ hand-ins from
the prices the addon already reads:

| Mode | What it answers |
| --- | --- |
| Shortest route | In which order to hand in the ready writs so the route is short — grouped by zone, nearest turn-in first, with NPC and coordinates |
| Cheapest set | Which writs to buy for a given amount of reputation, paying as little gold as possible |
| Fewest writs | Which writs to buy for the same reputation target using as few writs as possible |

Type the reputation target (default 1000), pick the mode and press **Plan**. The
summary shows the total reputation, gold and writ count, and a note says whether
the target is reachable at the current prices. Every Craftsman's Writ is its own
daily quest, so a set hands in each writ once — the calculator never repeats a
writ to fill a goal — and writs already turned in today are left out of every
plan.

Built for **World of Warcraft: Forever** — client `1.60.1`, TOC
`## Interface: 16001`, Lua 5.1, Mainline API family.

## Install

1. Close the game.
2. Copy the `WritCrateProfit` folder into:

   ```
   World of Warcraft\_forever_\Interface\AddOns\WritCrateProfit
   ```

3. Start the game and enable the addon in the AddOns list.

The CurseForge/App installer uses the same `_forever_` folder. Do not install a
Retail build into `_retail_`.

## Commands

| Command | What it does |
| --- | --- |
| `/wcp` | Open or close the window |
| `/wcp refresh` | Re-read every price |
| `/wcp config` | Open the addon settings |
| `/wcp debug` | Toggle debug output |
| `/wcp reset` | Reset saved settings |

`/writcrateprofit` is an alias of `/wcp`. Escape closes the window.

The same window opens from the minimap: the addon registers a
**LibDataBroker-1.1** launcher, so any collector that reads that library
(MinimapButtonButton, EllesmereUI, ElvUI, Titan Panel, Bazooka, …) picks it up
without configuration, including its addon-button flyout. With LibDBIcon
installed, an own minimap button can be switched on in the settings instead. The
addon also registers in the built-in **AddOn Compartment**, which needs no
library at all. All of them are optional: the slash command always works.

## Using the window

- **Craftsman's Writs** tab: `writ name | writ price | item price | writ + item |
  quest state | turn-in`. A dash means the selected price source has no data for
  that item yet.
- **Quest state column** shows the daily state of the writ's quest: `Available`
  (can be taken today), `Taken` (already in the quest log), `Ready` (objectives
  complete, can be handed in), `Done` (handed in today) or `?` when the client
  cannot report it. Colored labels and a tooltip explain each state; the column
  is sortable.
- **Turn-in column** shows the NPC who accepts the writ on the first line and the
  zone with map coordinates on the second line (`NPC` / `Zone 48.4, 55.8`). 138 of
  the 150 writs have this data; the rest say `no data` instead of guessing.
- **Waylaid Crates** tab: `crate | crate price | fill bundle | bundle price |
  crate + bundle | obligations`. A crate with several fill alternatives occupies
  several rows; the cheapest one is painted green.
- **Obligations column** shows how many Trade Obligations the filled crate pays
  when it is handed in to the Durotar Supply and Logistics or Azeroth Commerce
  Authority quartermaster. The value belongs to the crate, so it is written once
  on the group's first row. A `?` means no confirmed number for that rank yet;
  hovering the cell explains the source. The one-time Craftsman's Favor bonus is
  not included.
- **Row and column lines** separate the columns visually; both the shading and the
  lines can be switched off in the settings, and the row height and window scale
  are adjustable there too.
- **Resizable table**: drag a divider in the header to change the width of the
  column on its left. Headers, cells and column lines follow live, and each tab
  remembers its own column layout.
- **Resizable window**: drag the grip in the bottom-right corner. The table,
  header and footer reflow and the size is remembered between sessions.
- **Sorting**: click any column header to sort by it; click again to reverse.
  The sorted column is highlighted and marked with `^` or `v`. **Reset sort**
  returns the tab to name order and clears the search box and the filters of both
  tabs (profession, quest state and crate state).
- **Profession and crate filters**: the **Filters** button shows only the writs
  of one profession (Alchemy, Blacksmithing, Engineering, Leatherworking,
  Tailoring) and can also restrict the list to one quest state (`Available`,
  `Taken`, `Ready`, `Done`). On the crates tab the same button filters crates by
  its own state instead: all crates, best bundle only, prices known or missing,
  obligations known or unknown. Everything combines with the search box, and the
  status line shows how many rows are on screen.
- **Search**: type an item name into the box at the top right, or Shift-click an
  item in the game and drop it there. The box matches writ names, the items writs
  ask for, crate names and every crate fill item; a numeric item ID typed by hand
  also works. `X` clears it.
- **Addons** button: opens a list of every supported auction addon with whether it
  is detected in this client and how many prices it answered in the last scan.
  That makes it obvious why a column is all dashes.
- **Refresh** at the bottom re-reads every price from the selected auction addon.
  Use it after an auction house scan if the numbers look old.
- Hovering a row shows the item tooltip.
- The window is movable; its position is remembered.

## Settings (Interface → AddOns → WritCrateProfit)

| Setting | Meaning |
| --- | --- |
| Language | English or Russian. English is the base language; on the first run the addon copies the client locale and remembers it, after that the choice here wins. Item names always come from the game client. |
| Price source | `Auto` or a specific addon: Auctionator, TSM, Auctinator, Auctioneer, AHDB, Wowecon, the generic `GetAuctionBuyout`, or your own function. `Auto` uses the first source that answers. |
| Enable WritCrateProfit | Master switch. When off, the window stays shut and price commands are ignored; settings keep working. |
| Refresh prices when the window opens | Re-read prices on every open. |
| Refresh every 30 seconds | Re-read prices while the window is open. |
| Alternate row shading | Lighter background on every second row. |
| Row and column lines | Thin lines between rows and columns of the table. |
| Row height | `Compact`, `Normal` or `Spacious`; changes the height of every row. |
| Window scale | `90%`, `100%`, `110%` or `120%`; scales the whole window. |
| Own minimap icon (LibDBIcon) | Registers the addon with LibDBIcon and keeps its button in the collector's addon-button flyout (EllesmereUI, ElvUI, Titan Panel). LibDataBroker collectors do not need it, the built-in AddOn Compartment always lists the addon, and the option is skipped with a note when LibDBIcon is missing. |

Only sources that are actually installed are listed as available; picking one
that is missing yields the "no auction addon detected" message instead of
silently showing zeros.

## Data

`Data.lua` is generated, not hand-written. It contains the 150 Craftsman's Writ
items, the 30 Waylaid Crates with their alternative fill bundles, the profession
of every writ, the turn-in NPC/zone/coordinates, the Trade Obligations payout of
every crate that has a confirmed value, the quest ID of every writ, and English
fallback names.
Items are keyed by **item ID** so the client localizes names and the dataset
works on any locale.

- Snapshot source: `theforeverera.com/ru/merchants-favor` (2026-11-29), professions
  and Russian writ names from the same page.
- Quest IDs: all 150 `Craftsman's Writ` daily quests were matched on
  `warcraft-forever.ru/quests` (2026-11-29) and stored as
  `writItemID -> questID` in `tools/data/questids.json`; the generator emits
  `Data.QUEST_IDS`. Tracking uses the quest log, `IsQuestFlaggedCompleted` when
  the client has it, and a saved per-character turn-in date as the last fallback.
- Turn-in data: quest pages on `warcraftmaps.com` (NPC, zone, coordinates), with
  Russian NPC and zone names from `warcraft-forever.ru` where that database has
  the NPC. 138 of 150 writs are covered; 12 have no published turn-in data.
- Obligations payout: player reports on `wowcamp.fun/guides/merchants-favor`
  (updated 2026-11-25). 22 of the 30 crates have a confirmed number; the Artisan
  rank is still reported as unknown, so those crates show `?` instead of a guess.
- Raw snapshot and builders: `tools/data/dataset.json`, `tools/data/turnin.json`,
  `tools/data/payout.json` and `tools/gen_data.cjs`.
- Regenerate after the server adds writs or crates:

  ```bash
  node tools/gen_data.cjs
  ```

The addon itself needs no network access and no server data at runtime.

## Development

Requirements: Lua 5.1, Node.js (data generation only), Python 3.11+ (optional
packaging tools), Git.

```bash
node tools/gen_data.cjs      # regenerate Data.lua from tools/data/dataset.json
python tools/validate.py     # TOC + file + Lua 5.1 sanity checks
python tools/package.py      # build dist/WritCrateProfit-<version>.zip
lua tools/smoke.lua          # headless checks: mock WoW API, opens the window
```

`tools/smoke.lua` loads every shipped file into a small mock of the client API,
fires the login events, sorts the tables, flips every look setting and checks the
minimap launcher and the slash command without the game running.

The pipeline that generated this repository lives in `wow-addon-factory`; it
also runs an independent audit before release.

## Release

Every release is a Git tag pushed to `main`:

```bash
git tag 0.0.1
git push origin 0.0.1
```

Every push to `main` also runs CI (`.github/workflows/ci.yml`): `tools/validate.py`
plus a packaging smoke test, and an advisory luacheck job.

`.github/workflows/release.yml` runs `BigWigsMods/packager` with `-g 1.60.1`,
which builds the zip from the tag, creates the GitHub release, and uploads to
CurseForge/Wago when the matching tokens and TOC IDs are configured.

**The first CurseForge upload must be done manually** in the CurseForge
dashboard: a project only becomes visible after its first file is uploaded.

## Forever-specific notes

- Lua is **5.1** — no `goto`, no `//`, no bitwise operators.
- Combat values can be **secret**: never compare or do arithmetic on them; use
  `issecretvalue()`.
- Realm functions can return an empty string on Forever; use a fallback key.
- The addon targets the Mainline API family, not the Classic Era 1.12 API.

See [`docs/FOREVER.md`](docs/FOREVER.md) for the platform checklist.

## License

MIT — see [LICENSE](LICENSE).
