# Starforge RNG

A Roblox RNG collection game: every roll creates a star, rare rolls create
black holes, and your best bodies orbit your plot where other players can
see them. Free core rolls always — no paid rolls, luck, or pity — with odds
disclosed in-game at all times.

Design and balance source of truth: [`docs/DESIGN.md`](docs/DESIGN.md)
(agent-board #406). Build plan and task breakdown: agent-board #407/#408.

## Status

Scaffold (T1) plus shared contracts (T2: state schema, remotes contract,
tuning config) and rarity/odds math (T3: body/tier data with visual
params, luck/pity/effective odds summing to exactly 100.0000%). On join
the server assigns you a plot (T4): a code-built 64x64 base with a forge,
owner nameplate, orbit rings, and a spawn pad, placed on a shared grid
(lowest free slot, reused when a player leaves); you spawn and respawn at
your own plot. The orbit renderer (T10) draws your best bodies as
primitives orbiting your plot, using the shared rarity visual params
(evenly spaced per ring, outer rings orbiting slower, rare tiers
glowing harder), and the HUD (T11) shows Stardust, luck points (pity counters are hidden;
the pity mechanic still runs server-side), base -> effective odds (from
the shared odds math, summing to exactly 100.0000%), and a roll button with a
tier-scaled reveal (rare rolls pop bigger, hold longer, and fade; Rare+
reveals also show "1 in X" odds). Auto-Roll (agent-board #496) is a toggle beside the roll button: it unlocks free at 250 lifetime rolls (or from roll 1 with the AutoRollStart Dark Matter node), shows lifetime progress while locked, and while on repeats the same empty roll intent at the server-returned cooldown, stopping on any failed roll; the server still validates cooldown/rate and decides every outcome.
The server roll handler (T5) creates the roll remote and
get-or-creates the shared state remotes: the roll button sends empty
intent, the server validates cooldown and invoke rate, draws
rarity/mutation with the disclosed luck/pity odds, grants bodies or
duplicate salvage/shards, auto-slots, and returns the reveal plus
fresh state. The server economy (T6) ticks Stardust/sec from slotted
bodies (mutation/Forge/Dark Matter multipliers), credits capped
offline gains (60% rate, 4h base cap) against the loaded save from
server timestamps and shows them in a Welcome Back modal with the
exact math on join, adds a friend boost of +15% Stardust income per
friend in the same server (server-counted, shown bottom-right above
the version label), and
pushes balance updates over StateSync; rolls, income, and upgrades
all operate on the one PlayerStates registry state. Player state
persists server-side (T8): session-locked DataStore saves with
autosave and save-on-leave, no service registers a pre-load default,
and no progress is made before the save loads; in Studio an
in-memory mock store stands in (session-only). Upgrades (T7) are
purchasable with Stardust over a validated, rate-limited remote
(roll speed, Telescope luck, Forge income, orbit slots); the server
computes every cost and effect from its own state. The Index panel
shows collection completion (undiscovered bodies as "???" with their
current effective odds) and the upgrade shop lists each track's
level, effect, and next Stardust cost; buying sends the track name
only. Prestige (T9, Big Bang) unlocks at 100M Stardust earned in a
run: a server preview shows the exact Dark Matter gain (floor of
sqrt(run / 25M)) before a confirmed reset of Stardust, bodies, and
upgrade levels, keeping the Index, pity counters, shards, and Dark
Matter tree; unspent Dark Matter multiplies income by 1.2 each. The
Balance tuning (headless greedy-bot simulation in
`tools/balance_sim.luau`, agent-board #484): each Index milestone
grants +1 luck point (was +2) and each Forge level multiplies income
by x1.12 (was x1.15), bringing simulated first-prestige pacing in line
with the design target; no mechanics changed. The
orbit centre is still a first-spawn fixture until wired to the
assigned plot. The client sends roll intent only and never decides
rarity, currency, cost, or ownership. Bodies/HUD/plot use the Roblox RNG genre language in original code-generated
primitives only (agent-board #498): bright per-rarity accent colors, floating
name/tier titles from Rare up, neon aura discs and circling orbs scaling with
rarity, rising particles, an expanding rarity-colored reveal ring from Epic
up, and forge aura discs/sparks with neon-capped corner pillars on each plot.
A NEXT-goal bar under the luck line always shows the nearest goal
(next upgrade level, Index milestone, Big Bang or Auto-Roll unlock)
with exact progress. The UI/world wear the chunky genre
language (agent-board #525): big outlined text, left-rail green
Shop / blue Index buttons opening centered purple/green-header
modals (Index is a silhouette grid with 1-in-N detail), bottom-left
currency/stat counters, bottom-right friend-boost slot, a Welcome
Back modal reporting offline earnings the server already credited,
checker-grass plots with studs, cliff walls, fenced Sell/Fuse
station pens (coming soon), BEST PULL / TOP MONEY owner boards, and
floating +$/s labels over orbiting bodies. The game version (`Config.Version`, bumped with every
merged change) shows in the bottom-right corner. Remaining gameplay
tasks build on this.

## Layout

Filesystem is the source of truth for code; Roblox Studio is the
build/playtest/publish target only. This is a partially-managed Rojo
project: Rojo syncs code trees only, while map/art/Lighting live in the
Studio place and are never committed as binary place files.

```
default.project.json   Rojo tree (see below)
rokit.toml             pinned toolchain
src/server/            -> ServerScriptService/Server (authoritative logic)
src/client/            -> StarterPlayerScripts/Client (input + code-generated HUD, untrusted)
src/shared/            -> ReplicatedStorage (Config, Remotes, Types, Odds,
                          RarityData, PlotLayout)
tests/                 pure-logic specs, headless via Lune
docs/DESIGN.md         game design + balance numbers
```

## Develop

Requires [Rokit](https://github.com/rojo-rbx/rokit) 1.2.0.

```sh
rokit install          # installs the pinned tools from rokit.toml
rojo serve             # then Connect from the Rojo plugin in Studio
```

Never edit synced scripts in Studio — Rojo overwrites them. Code edits
happen in files; map/art edits happen in Studio.

## Checks (same as CI)

```sh
stylua --check src/ tests/
selene src/ tests/
rojo sourcemap default.project.json -o sourcemap.json
luau-lsp analyze --definitions=@roblox=globalTypes.d.luau --sourcemap=sourcemap.json --base-luaurc=.luaurc src/
lune run tests/run.luau
rojo build default.project.json -o build/starforge-rng.rbxl
```

CI never publishes and holds no Roblox credentials. Publishing is an
owner-only Studio step.
