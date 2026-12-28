# Starforge RNG

A Roblox RNG collection game: every roll creates a star, rare rolls create
black holes, and your best bodies orbit your plot where other players can
see them. Free core rolls always — no paid rolls, luck, or pity — with the true
base and effective odds disclosed in the Index at all times (the
odds panel is a Studio-only dev window, #633)
(pity counters are hidden; the Rare+ reveal "1 in X" is
presentation-exaggerated 10x rarer than the true base odds).

Design and balance source of truth: [`docs/DESIGN.md`](docs/DESIGN.md)
(agent-board #406). Build plan and task breakdown: agent-board #407/#408.

## Status

- **Contracts + odds math (T2/T3):** state schema, remotes contract, and
  tuning config in `src/shared`; rarity/odds math with luck/pity and
  effective odds summing to exactly 100.0000%.
- **Plots (T4):** on join the server assigns you a plot — a code-built
  64x64 base with a forge, owner nameplate, orbit rings, and a spawn pad
  on a shared grid (lowest free slot, reused when a player leaves); you
  spawn and respawn at your own plot. Chunky genre world (style pass
  2/5, #724: bright midday lighting, lime studded checker grass around
  a light stone tile floor, tan studded paths, post-rail perimeter
  fence, red-roof SELL/FUSE stalls with navy signs, glowing yellow
  forge pedestal, colour-accented crystal props; pass 4/5 #726 adds chunky primitive clouds and denser grass/path studs;
  brainrot pass 2/3 #806 adds an Atmosphere/colour-grade/SunRays
  post chain, a red carpet with gold trim from spawn to the
  forge, a rarity-topped podium display row, a SurfaceGui plot
  sign over the entrance, glossy smooth surfaces with receding
  studs, and a stronger forge glow).
  Owner-supplied Creator Store prop packs (asset pass 1/3, #784;
  pass 2/3 #785 placement/composition fixes; pass 3/3 #786 final
  polish/load-failure safety) dress the plot edges/entrance/
  stalls/pedestal when they load server-side (script- and
  function-stripped, inert, footprint- and budget-capped clear of
  paths and station pens, zone-tinted placeholders); the
  primitive dressing is the fallback if a load fails.
- **Orbit renderer (T10):** your best bodies orbit as primitives using
  the shared rarity visual params (evenly spaced per ring, outer rings
  slower, rare tiers glowing harder), with aura discs, circling orbs,
  floating titles from Rare up (brainrot pass 2/3 #806 restacks
  them as outlined Mutation/Rarity/Income/Name rows), particles,
  and floating "+N stardust" amount-only labels below Rare
  (#633). The orbit anchors to your assigned plot's centre (re-resolved
  on respawn and plot-slot reuse; spawn position is only a
  pre-assignment fallback).
- **HUD (T11):** Stardust, luck points (pity counters are hidden; the
  pity mechanic still runs server-side and feeds the effective odds),
  base -> effective -> perfect-strike true odds from the shared odds
  math (each column summing to exactly 100.0000%; the timing strike's
  conditional +0..5 luck bonus makes the effective odds a disclosed
  range, in-between strikes scaling between the ends) in the Index
  (odds panel is Studio-only, #633), a roll button with a
  tier-scaled reveal (Rare+ reveals also show "1 in X" odds,
  presentation-exaggerated 10x rarer than the true base odds), and
  chunky genre UI (style pass 1/5, #723: one-color-each left rail
  with drawn shape icon badges (pass 4/5, #726) + SHOP notify dot, charcoal panels with green
  headers/red X, rarity-tinted Index cards, green/pink/grey button
  states, bottom-left stats with no panel, top-center pill title,
  bottom-right friend-boost + version labels; pass 5/5 #727 adds
  an Index hover tooltip preview in the navy detail pane -- hover
  never selects, tap/craft unchanged -- and one shared Theme
  palette for title/forge-panel/popup/version colours; brainrot
  style pass 1/3 #805 adds thick dark strokes + gradient shading
  on rail/panels/cards/FORGE/SELL/FUSE, FredokaOne display font
  (SourceSansBold gain popups), and the spec rarity palette on
  Index cards; pass 3/3 #807 is the final consistency polish --
  FredokaOne world signs/nameplate, display-name mutation label
  rows, last unshaded surfaces shaded, effects budget pinned).
  Panel text is parented inside its panel frame and wraps/scales to fit the
  box at any aspect ratio; there is no next-upgrade HUD bar.
- **Manual rolling only (#607):** one centred FORGE button; there is
  no auto-roll toggle, unlock, Dark Matter node, or pass. Every roll
  is a player-timed forge strike (below); the server validates
  cooldown/rate and decides every outcome.
- **Timing-slider forge roll (#606):** pressing FORGE starts a slider
  whose marker oscillates up and down past a green zone; click
  anywhere (or tap/space; HUD button clicks do not strike) as close
  to the zone centre as you can. Your character steps to the anvil
  at your plot forge, hammer in hand. The
  server owns the slider (start time, speed, zone position) and
  scores the strike from its own clock — a centre strike grants the
  maximum +5 one-roll luck points, inside the zone scales down with
  distance, outside is no bonus and no penalty (PERFECT/GREAT/GOOD/
  MISS feedback shows the bonus). The displayed marker is phased from
  the server-stamped start time (replicated server time), so network
  latency does not shift it behind the phase the server scores, and a
  window timeout's granted roll is still revealed when the client's
  strike lands after the server backstop, and an immediate strike
  that hits the server's invoke rate limit is retried automatically
  (bounded) instead of dropping the roll. Your character then
  hammers the planet on the plot anvil once per tier (0.75s between
  hits, 5.25s cap), Common first, upgrading tier by tier to the
  rolled rarity, visible to other players; position/control restore
  after. Timing skill is free and never sold; the 40-point
  luck cap still applies.
- **Roll handler (T5):** the client sends only start/strike intent;
  the server validates shape, cooldown/animation lock, and invoke
  rate, scores the strike, draws rarity/mutation with the disclosed
  luck/pity odds plus the strike bonus, grants bodies or duplicate
  salvage/shards exactly once at strike time, auto-slots, and returns
  the reveal plus fresh state.
- **Economy (T6):** Stardust/sec ticks from slotted bodies
  (mutation/Forge/Dark Matter multipliers), capped offline gains (60%
  rate, 4h base cap) credited against the loaded save from server
  timestamps and shown in a Welcome Back modal, a friend boost of +15%
  Stardust income per friend in the same server (capped at +50%,
  server-counted, no boost offline), and StateSync balance
  pushes. Rolls, income, and upgrades all operate on the one
  PlayerStates registry state.
- **Persistence (T8):** session-locked DataStore saves with autosave
  and save-on-leave; no service registers a pre-load default and no
  progress is made before the save loads. In Studio an in-memory mock
  store stands in (session-only).
- **Upgrades + Index (T7/#439):** Stardust tracks (roll speed,
  Telescope luck, Forge income, orbit slots) bought over a validated,
  rate-limited remote — the client names a track only, the server
  computes every cost and effect. The Index panel shows collection
  completion (undiscovered bodies as "???" with their current effective
  odds); the shop lists each track's level, effect, and next cost.
- **Prestige (T9):** Big Bang unlocks at 100M Stardust earned in a run;
  a server preview shows the exact Dark Matter gain
  (floor of sqrt(run / 25M)) before a confirmed reset of Stardust,
  bodies, and upgrade levels, keeping the Index, pity counters, shards,
  and Dark Matter tree. Unspent Dark Matter multiplies income by 1.2
  each; the DM TREE panel spends it on the 6 permanent tree nodes
  (18 DM total) over a validated, rate-limited remote -- the client
  names a node only, and a two-click confirm shows the unspent
  multiplier given up before buying.
- **Shard crafting (#585):** Epic+ duplicates grant Star Shards;
  from the Index panel, spend them to craft a chosen missing body
  (no mutation) at the DESIGN section 5 costs (Epic 20, Legendary
  60, Mythic 200, Cosmic 800, Singularity 5,000; Event Horizon and
  Common-Rare bodies are not craftable) over a validated,
  rate-limited remote -- the client names a body only, a two-click
  confirm shows the exact cost, and the server checks ownership
  and shards before granting and auto-slotting it.
- **Sell / fuse (#634):** the SELL/FUSE plot stations work from the
  HUD rail toggles. Sell an owned body for 3 minutes of its income
  (mutation included; exact value shown first, two-step confirm for
  Rare+ or mutated bodies; Index discovery kept, credit is balance
  only, never lifetime totals). Fuse 3 distinct owned bodies of one
  tier into the next tier (exact result previewed, highest mutation
  carries; Cosmic is the highest input, so Event Horizon is never
  minted). Both are server-validated exactly-once over
  `StarforgeSell`/`StarforgeFuse` and refuse mid-forge.
- **Balance tuning (#484):** headless greedy-bot simulation in
  `tools/balance_sim.luau`; each Index milestone grants +1 luck point
  and each Forge level multiplies income by x1.12, bringing simulated
  first-prestige pacing in line with the design target. No mechanics
  changed.
- **World/art (#498/#525):** the Roblox RNG genre language in original
  code-generated primitives only — bright per-rarity accent colors,
  checker-grass plots with studs, cliff walls, fenced Sell/Fuse station
  pens whose signs name the working actions. Sign text is anchored to each sign board's
  own face, so signs stay on their boards and do not overlap from
  spawn. No BEST PULL / TOP MONEY boards (#633).
- **Animation/feedback (style pass 3/5, #725):** every forge tier
  hit bursts pooled chunky blocks + capped sparks in tier colour
  and pops the anvil planet (server, visible to everyone; client
  panel planet pops too), floating outlined gain popups (duplicate
  Stardust/shards, strike luck, sell/fuse) rise and fade from a
  fixed pool, the rarity reveal adds a big floating tier-coloured
  rarity word, panels pop open/shrink closed, and chunky buttons
  grow on hover / squash on press. Style only; slider/luck/server
  logic and tier pauses unchanged.
- **Version:** `Config.Version`, bumped with every merged change, shows
  in the bottom-right corner.

The client sends roll intent only and never decides rarity, currency,
cost, or ownership. Remaining gameplay tasks build on this.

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
                          RarityData, PlotLayout, SellFuse)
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
