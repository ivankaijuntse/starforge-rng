<!-- agent-board #521, owner dispatch 2026-12-24. Public sources only;
     no game was joined and no asset, code, name, or layout was copied.
     Numbers are dated Dec 2026 snapshots from the sources at the end;
     all three games patch weekly, so counts/prices move. -->

# Genre teardown: Steal An Egg / Chop a Tree and Grow an Egg / Snipe For Animals

Research for Starforge RNG (`docs/DESIGN.md` is the balance source; this
doc proposes, it does not change numbers). Question: what do three
current Roblox simulator/tycoons do that Starforge can mimic with
original, code-first assets — and what must it refuse?

| Game | Place | Studio | Servers | One-stat gate | Collection unit |
|---|---|---|---|---|---|
| Steal An Egg | 107778070777162 | and Collect Rare Pets | 7 | Speed | hatched pets in a pen |
| Chop a Tree and Grow an Egg | 86473586185495 | CloudyHouse Studio | ~8 | Strength | hatched pets in a pen |
| Snipe For Animals | 134649509355224 | Marde Studios | 6 | Range | caught animals in a pen |

## The shared formula (all three)

1. **One visible stat gates a linear zone ladder.** Speed / Strength /
   Range is trained at your base, read off a sign or progress bar, and
   each zone farther out holds ~8 new collectibles worth far more.
2. **The collectible is the income.** Pen slots are scarce, so the game
   is "replace your weakest earner"; income is $/s, shown on the pet,
   and keeps paying offline.
3. **Two multipliers stack on rarity:** a size roll and a mutation/
   variant roll, both multiplying $/s. Rarity alone never decides value.
4. **Index completion pays.** Every new discovery grants a claimable
   lump (cash + gate stat); finishing a zone's set grants a permanent
   trail/bonus. The Index is a reward schedule, not just a gallery.
5. **Clock events + seasonal shop.** Timed windows (:00/:30 arenas,
   hourly free spin, Christmas currency/shop) give a reason to be
   online at a specific minute, and limited cosmetics to chase.
6. **Paid random items are the monetization core** (eggs, dice, luck
   passes) on top of deterministic x2 income / slot / speed passes.
   Starforge's pillars reject this half outright (DESIGN §9).

## 1. Steal An Egg

- **World:** spawn/base row at one end, a safe zone, then one long
  corridor of 15–16 biomes (Forest → Lake ~900 Speed → Desert ~10K →
  … → Alien Planet/Tundra at 100B+), each with nests, a sleeping
  guardian, and a gate sign; event side-maps hang off portals at
  spawn. No minimap — the corridor *is* the map.
- **Loop:** train Speed on your base treadmill (trails multiply gain
  per step) → grab an egg (heavier eggs slow you) → guardian wakes and
  chases; other players can bat you, trap you (~7s, max 3 traps), or
  steal the carried egg → bank it in your pen → it hatches on a timer
  (seconds to hours; bigger = slower, night phase grows ~30x faster)
  → pet pays $/s → buy treadmill/trail/pen slots (7 → 18+). Rare eggs
  respawn on a ~5-minute timer with a server-wide banner naming the
  biome. Fuse 3 matching pets into a stronger egg; sell duplicates.
- **UI:** left-side Shop (with codes panel), Index tab with CLAIM ALL,
  cash/Speed counters, growing-eggs panel with per-egg lock + Grow
  All, equip-best style pet management. Gate numbers live on in-world
  signs, not in menus.
- **Monetization:** only 2 gamepasses (x2 Money ~299 R$, x2 Growth
  ~467 R$) but ~144 developer products: random eggs/DNA (49–4,999 R$),
  instant hatch, flat Speed, a Robux-only speed-multiplier ladder
  (x2 for 3 R$ up to x4,000), treadmills/trails also buyable for Robux.
- **Seemingly used:** config-table-driven zones/pets/prices and a
  server-authoritative save (the public template clones of this genre
  advertise exactly that shape: config modules + ProfileService-style
  session-locked data + validated remotes; that is evidence about the
  genre's tooling, not about this game's internals).

## 2. Chop a Tree and Grow an Egg

- **World:** your plot (incubator pedestal, pen, training barrel) plus
  a farm hub; zones ladder outward (description said 17 zones/eggs/
  mounts at launch; by late Dec sources report 28 zones and 28 egg
  levels, Moss → Quantum). Base/Farm teleport buttons collapse travel.
- **Loop:** chop a fruit tree in the deepest zone your Strength
  handles (Auto Swing button; each swing shows damage) → fruit drops
  → RUN banner; carry it home while others bonk/trap/steal → feed the
  one incubator egg: fruit XP levels the egg, and each level's
  **odds board floats over the egg** (Moss: 80% Common … Sand: 40%
  Common, 0.0002% Celestial) → hatch in the pen on a timer (10s to
  hours) → pet pays $/s incl. offline → train Strength, buy axes
  (playtime "P" points, ~x1.2–x2.75), trails, and mounts (Strength
  multipliers up to ~x100). Mutations (14+) and GIANT fruit transfer
  through feeding, so *how* you level the egg changes what hatches.
- **UI:** cash/Strength counters always on, big Base/Farm buttons on
  top, Shop/Index/Gift on the left rail, axe/bat/traps on the hotbar,
  low-graphics toggle, egg label = level + mutation count + XP bar.
- **Monetization:** 10 passes (Double Income 399, Quick Hatch 467,
  Double Inventory 349, Bigger Pen +5 slots 299, mount passes
  199–2,399 R$ limited stock), cash/Strength packs, Hatch Now priced
  by time left (19–249 R$), steal shields, Christmas Egg (149/379/
  1,099 R$, disclosed odds 50% → 0.5%), Lucky Wheel (49 R$/spin, free
  hourly spin, guaranteed top prize by spin 150 — a visible pity).
- **Seemingly used:** same config-driven simulator shape; notably the
  egg-steal products list mirrors the egg ladder 1:1 (Moss 9 R$ →
  Quantum 2,499 R$), i.e. the shop is generated from the same data
  table as progression.

## 3. Snipe For Animals

- **World:** plots + hub (Gun Shop stall, sell booth, free chest,
  bounty board) at the near end of one long valley/canyon; 18–19
  zones step down-range (Farm → Forest 25 Range → Savanna 750 →
  Jungle 3K → Desert 15K → Snow 50K → … → Alien Planet 2T), 8 animals
  per zone in the Index. You never walk the valley; you shoot into it.
- **Loop:** train Range on dummy stands at your plot (auto-fire in a
  circle, +Range per hit) → scope in from the firing ledge, pick a
  target whose rarity floats over its head → the shot is theatre:
  slow-motion bullet, the gun's **luck dice roll one by one** beside
  it, impact turns the animal into an egg that grows through sizes
  (Big → Titanic) with odds counting up, then hatches with a typed-in
  name/rarity/confetti → pen it for $/s (8 → 18 slots, Equip Best) →
  buy better guns (guns differ only in dice: normal → gold → rainbow)
  and better dummies. Size and mutation (Silver/Gold/Ruby/Rainbow/
  Frost) multiply income independently of rarity.
- **UI:** Range counter with a **NEXT bar** ("496 / 750, NEXT:
  SAVANNA"), scope overlay with SHOOT banner, Animal Index grouped by
  zone (finish 8/8 → permanent trail, +2%…+18%), 3 daily bounties
  with a free reroll, codes for timed x2 boosts.
- **Monetization:** x2 Money / x2 Range 149 R$ each (giftable),
  x5 Mystery 399, **x10 Luck 499**, money/range packs, random eggs
  (79–599 R$), paid dice with floored rolls (Rainbow 3–6, Void 4–6,
  Glitch 5–6), Super Lucky Snipe guaranteeing a floor outcome.
- **Seemingly used:** a public template clone of this exact game
  advertises one config file driving zones/animals/guns/odds/prices,
  server-clock animal positions (every client sees the same animal,
  only near-camera ones render), and menus/shop/index/rebirth/admin
  pre-wired — again, genre tooling evidence, not this game's source.

## Mapping to Starforge RNG

Starforge already has the collection half (30 bodies, mutations,
Index, orbit display = pen, prestige = rebirth). What it lacks vs.
these three is **a visible next goal, staged reveal theatre, and
clock-driven reasons to return** — all addable without PvP, paid
randomness, or non-primitive assets.

### Adopt (fits pillars as-is)

| Pattern | Starforge version |
|---|---|
| NEXT bar + gate signs (Snipe/Chop) | HUD "next goal" bar: nearest of next orbit slot / Telescope level / Index milestone / Big Bang unlock, with exact cost and progress. One bar, always visible, no new currency. |
| Odds board over the egg (Chop) | Odds panel already exists; put the same effective odds on the forge itself (BillboardGui over the plot forge) so visitors see your current odds/luck. Original text/primitives only. |
| Dice-roll reveal theatre (Snipe) | Staged reveal beats: body condenses → mutation beat → name/odds type-in, skippable by next roll, no flashing. Extends the #498 reveal ring; rarity decides how many beats play. |
| Index set rewards (all three) | Per-tier set completion (all 4 bodies of a tier) → cosmetic orbit trail/forge skin + deterministic shard grant, claimable with CLAIM ALL. Sits beside the existing 25/50/75/100% luck milestones. |
| Equip Best / Sell All / Claim All | "Equip Best" orbit button + claim-all for Index rewards. Pure friction removal; server still validates the slot set. |
| Daily bounties (Snipe) | 3 deterministic daily quests (roll N, salvage N duplicates, discover/upgrade) paying shards/Stardust, one free reroll, no paid reroll. Complements DESIGN §10 daily/weekly. |
| Clock events (all three) | Align Supernova (§10) to the clock (:00/:30) with a HUD countdown and 1-minute banner, so "be online at :30" is legible. Event currency, if any, is earned-only and buys cosmetics. |
| Rare-spawn server banner (Steal) | Server-wide announcement when a player rolls Mythic+ (name + body), with a settings opt-out. Social flex without stealing. |
| Welcome-back math (Chop) | Already designed (§10 offline panel); keep the exact-math presentation these games use ("50% for up to 8h" style), never a paid double-offline button. |

### Adapt (same job, Starforge-safe form)

- **Zone ladder → sector cosmetics, not roll gating.** Rolls stay
  free and ungated. Instead, Index/prestige milestones unlock visual
  sectors around the plot (ring colors, skybox tint, signpost
  monoliths built from primitives) so progress is *seen* from other
  plots, the way a deeper biome is seen in the corridor games.
- **Feeding the incubator → visible shard vessel.** Duplicates
  already convert to shards (§5); show a forge vessel that fills
  toward the next deterministic craft, so duplicates feel like
  feeding something instead of vanishing into a counter.
- **Training stat → keep Telescope passive.** The treadmill/dummy is
  AFK time-gating; Starforge's verb is the roll. If an active verb is
  wanted later, make it optional and deterministic (e.g. attune
  mini-targets for Stardust), never a luck source.
- **Size roll → already covered** by mutation + body income spread;
  do not add a third multiplier axis without a balance sim re-run.

### Reject (conflicts with DESIGN pillars)

- **Paid random eggs/dice/luck** (all three games' core revenue):
  never sell rolls, luck, pity, shards, or DM (§9). Price anchors
  worth copying are only the deterministic ones: x2 income
  149–399 R$, +slots ~299–399 R$, x2 speed-of-progress ~467 R$ —
  Starforge's §9 table is already in this band.
- **PvP stealing/bonking/traps:** grief surface, scam/dupe risk, and
  it makes showing off your best bodies a liability — the opposite
  of the orbit-display hook. Tension comes from events, not theft.
- **Hatch/grow timers as a paid skip:** Starforge reveals are instant;
  adding timers only to sell skips is the pattern §9 exists to refuse.
- **Template kits / bought UI / asset packs:** license and originality
  risk, and they fight the code-first, Rojo-filesystem rules. Copy
  the *shape* instead: one Config table driving bodies/upgrades/
  quests/events (already true), server-authoritative validated
  remotes (already true), session-locked saves (already true).

### Suggested order (each is its own board task)

1. NEXT-goal bar + Equip Best + Claim All (HUD only, no economy change).
2. Staged reveal beats + Mythic+ server banner (client + one event).
3. Per-tier Index set rewards + shard vessel (deterministic grants;
   balance-sim check for shard inflow).
4. Daily bounties + clock-aligned Supernova countdown (needs §10
   events work; quests/events as Config data tables).
5. Sector cosmetics per milestone (plot visuals, primitives only).

### Open owner decisions

- #497 hid the pity counters and exaggerates reveal odds 10x; all
  three games do the opposite (floating odds boards, disclosed egg
  odds, guaranteed-by-spin-150). Keep #497 as a deliberate
  anti-genre choice, or restore visible pity as the differentiator
  DESIGN §4 describes? This doc takes no side; flagging the tension.
- Any PvP/social layer at all (visiting plots, banner opt-out
  default), or stay purely parallel-collection?
- Codes/free-boost marketing (like+group rewards) — free cosmetics
  only, or none?

## Sources (public, checked 2026-12-24)

- Steal An Egg: <https://thegametake.com/guides/steal-an-egg>,
  <https://bobuxbot.com/guides/steal-an-egg/>,
  <https://stealegggame.wiki/guides/world-map/>,
  <https://stealegggame.wiki/guides/gamepasses-shop/>
- Chop a Tree and Grow an Egg:
  <https://games.gg/roblox/guides/chop-a-tree-and-grow-an-egg-best-trees-all-eggs-and-the-divine-tree/>,
  <https://chopatreeandgrowegg.wiki/guides/robux-shop/>,
  <https://chopatreeandgrowaneggmutations.wiki/guides/christmas-egg-and-lucky-wheel/>,
  <https://allthings.how/how-to-play-chop-a-tree-and-feed-an-egg-in-roblox-beginner-guide/>
- Snipe For Animals: <https://snipeforanimals.org/how-to-play/>,
  <https://snipeforanimalscodes.com/snipe-for-animals-map/>,
  <https://snipeforanimalsindex.wiki/guides/game-passes-and-gifting/>,
  <https://snipeforanimals.app/?__pvhp=1>
- Genre templates (tooling shape only, not the games' source):
  <https://builtbybit.com/resources/snipe-for-animals-game-template.143172/?ref=discover>,
  <https://www.fumora.net/resources/steal-an-egg-template>
