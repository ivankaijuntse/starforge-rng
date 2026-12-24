<!-- Committed from agent-board issue #406 (design doc comment, 2026-12-23). Balance source of truth; update via PR. -->

# STARFORGE RNG — full game design doc (#406)

Per #404 idea 1 (recommended), mechanics menu #405, constraints #401, repo plan #402.
Owner dispatch 2026-12-23 "starforge rng". Repo not yet created; this doc is the
balance source of truth for the first build tasks. All numbers below are explicit
starting values, tuned by the simulation in the appendix — not placeholders.

**Hook:** every roll creates a star. Rare rolls create black holes. Your best
bodies permanently orbit your plot where other players can see them.

**Design pillars**
1. Free core rolls, always. No paid rolls, no paid luck, no paid pity (§9).
2. Odds disclosed in-game at all times: base *and* current effective odds,
   summing to exactly 100%, plus visible pity counters (§3–4).
3. Code-first primitives only: spheres/cylinders, Neon/Glass materials,
   ParticleEmitters, PointLights (capped), tweens, code-generated UI. No custom
   meshes, textures, or audio needed for v1.
4. Collection is the base: slotted bodies are both income and display.
5. Server-authoritative everything: client sends "roll", server decides.

---

## 1. Core loop

Roll (free, cooldown §6) → celestial body revealed over your forge (0.6s burst
animation, skippable by next roll) → if new/better mutation, it joins your
collection and auto-slots if a slot is free or it beats your weakest slotted
body (player can re-slot manually anytime, free) → slotted bodies generate
Stardust/sec → duplicates convert to Stardust + Star Shards (§5) → buy upgrades
(§6) → fill the Index (§7) → Big Bang prestige for Dark Matter (§8) → repeat
faster, chase Singularity/Event Horizon + Void-touched mutations.

Session shape: instant roll feedback (seconds), upgrade/index goals (minutes),
offline + daily + supernova return hooks (hours), prestige/index completion
(weeks). Target first session: first Epic <1 min, first Legendary ~5 min,
first prestige offered at ~45–90 min of active play (appendix).

## 2. Rarity table (base odds)

Weights are per 1,000,000 and sum to exactly 1,000,000. Within a tier, each
body is equally likely. Income is Stardust/sec while slotted, before
mutation/Forge/Dark Matter multipliers; the four bodies in a tier use
0.8× / 1.0× / 1.25× / 1.5× of the tier base (Cosmic 0.8/1.0/1.25, Singularity
0.8/1.25, Event Horizon 1.0).

| Tier | Weight | Base odds | ~1-in | Base income/s | Bodies (30 total) |
|---|---:|---:|---:|---:|---|
| Common | 550,000 | 55.0000% | 2 | 1 | Pebble Asteroid, Dust Comet, Ice Chunk, Rusty Meteoroid |
| Uncommon | 270,000 | 27.0000% | 4 | 3 | Amber Moonlet, Verdant Planetoid, Twin Pebbles, Crystal Asteroid |
| Rare | 120,000 | 12.0000% | 8 | 10 | Ocean World, Ember World, Ringed Giant, Aurora Planet |
| Epic | 42,000 | 4.2000% | 24 | 35 | Solar Flare Star, Frost Giant, Magnetar Pup, Golden Dwarf |
| Legendary | 14,000 | 1.4000% | 71 | 120 | Crimson Supergiant, Azure Hypergiant, Pulsar, Quasar Seed |
| Mythic | 3,200 | 0.3200% | 312 | 450 | Neutron Star, White Dwarf Heart, Dark Star, Phoenix Star |
| Cosmic | 700 | 0.0700% | 1,429 | 1,800 | Galaxy Core, Nebula Mother, Void Leviathan |
| Singularity | 99 | 0.0099% | 10,101 | 12,000 | Micro Black Hole, Kerr Singularity |
| Event Horizon | 1 | 0.0001% | 1,000,000 | 150,000 | Event Horizon |

Epic-or-better base chance = 6.00%. Legendary-or-better = 1.80%.
Mythic-or-better = 0.40%.

**Visuals (all code):** body = Ball part, diameter by tier (Common 1.2 studs →
Event Horizon 6 studs), tier color palette, Neon for Epic+, Glass+transparency
for Ice/Aurora/Void variants; Ringed Giant / Ringed mutation = flat Cylinder
ring; coronas = ParticleEmitter (rate capped by tier, max 40/s/body, quality
toggle halves it); PointLight only on the player's best 4 slotted bodies.
Plot: 64×64 studs, forge at center, bodies orbit on 2 rings (radius 10/16
studs, slow tween rotation). Max 14 rendered bodies per plot (12 free slots +
2 paid, §9); unslotted bodies are Index-only.

## 3. Luck scaling (disclosed, capped, never sold)

Luck is measured in **Luck Points**. Luck Multiplier = `2^(points/10)`, hard
cap **40 points = 16×**. A tier's weight is multiplied by
`LuckMultiplier^((tierIndex-2)/4)` for Epic (index 3) and above; Common–Rare
weights are never multiplied. Weights are then renormalized; the odds UI
shows the resulting effective % per tier (4 decimal places, adjusted to sum
to exactly 100.0000%) and updates live whenever luck changes.

Effective odds at key luck levels (simulated, appendix):

| Luck points | Multiplier | Epic+ | Mythic+ | Event Horizon |
|---:|---:|---:|---:|---:|
| 0 | 1× | 6.00% | 0.400% | 1-in-1,000,000 |
| 10 | 2× | 7.55% | 0.690% | 1-in-359,481 |
| 20 | 4× | 9.60% | 1.194% | 1-in-129,977 |
| 40 (cap) | 16× | 16.07% | 3.574% | 1-in-17,500 |

Luck Point sources (all free/earned): Telescope upgrade +1/level ×20 (§6);
Index milestones 25/50/75/100% +2 each (8); Dark Matter tree +4 (§8);
+1 per Big Bang, max +5; Supernova event +5 temporary (§10). Sum of permanent
sources can exceed 40 late-game; the cap still applies and the UI says so.

## 4. Pity (visible, carry-over, never sold)

Two independent counters, shown under the roll button as progress bars
("Epic guaranteed in ≤N rolls"), persisted in the save, **never reset by
prestige, events, or logging out** — only by hitting the tier:

- **Epic+ pity:** soft pity from roll 30 since last Epic+: Epic+ weights are
  multiplied by `1 + 0.25×(rollsSinceEpic − 29)` before renormalization
  (so the displayed effective odds already include soft pity). Hard pity:
  roll 50 since last Epic+ is guaranteed Epic-or-better, drawn from the
  Epic+ tiers in proportion to their current effective weights.
  Base-rate check: P(no Epic+ in 50 rolls) = 0.94^50 ≈ 4.5%, so hard pity is
  a rare safety net, not the normal path.
- **Legendary+ pity:** hard guarantee at roll 300 since last Legendary+,
  same proportional draw. P(no Legendary+ in 300) at base ≈ 0.43%.

No pity above Legendary: Mythic+ is covered by the deterministic shard-craft
path (§5) instead, so the top chase stays a chase with a visible floor.

## 5. Mutations, duplicates, shards (deterministic floor)

Every roll also makes an independent mutation roll (does not affect rarity
odds; mutation odds shown in the same odds panel):

| Mutation | Odds | Income multiplier | Visual |
|---|---:|---:|---|
| None | 90.0% | ×1 | — |
| Ringed | 5.0% | ×2 | cylinder ring |
| Binary | 3.0% | ×3 | small companion sphere |
| Unstable | 1.5% | ×5 | flickering particles |
| Void-touched | 0.5% | ×10 | black body, purple corona |

Expected mutation multiplier = 1.215×. A body keeps its best mutation found;
finding a better mutation upgrades it in place (celebration UI), it is never
a downgrade.

**Duplicates** (same body, mutation ≤ owned): instant Stardust salvage =
15× body base income (Common–Rare) or 3× (Epic+), × the rolled mutation
multiplier. Epic+ duplicates also grant **Star Shards**: Epic 1, Legendary 3,
Mythic 10, Cosmic 40, Singularity 250. Shards craft a *chosen* missing body
(no mutation) at: Epic 20, Legendary 60, Mythic 200, Cosmic 800,
Singularity 5,000 shards. Event Horizon is not craftable. Shards are earned
only — never sold, never tradable in v1.

## 6. Stardust economy and upgrades

Currencies: **Stardust** (soft, resets on prestige), **Star Shards** (crafting,
kept through prestige), **Dark Matter** (prestige, §8). Rolls cost nothing.
Income = sum of slotted bodies × mutation × Forge × Dark Matter bonus ×
(x2 pass if owned). Numbers display abbreviated (1.23K/M/B) with exact value
on hover/tap.

| Track | Levels | Effect | Cost of level L (Stardust) |
|---|---|---|---|
| Roll Speed | 10 | cooldown 1.00s − 0.075s/level → 0.25s min (4 rolls/s max, manual and auto alike) | 400 × 5^(L−1) |
| Telescope (Luck) | 20 | +1 Luck Point/level | 500 × 4^(L−1) |
| Forge | 15 | income ×1.15/level (×8.14 max) | 300 × 4.5^(L−1) |
| Orbit Slots | 6→12 | +1 slot (start 6) | 2K, 15K, 120K, 1M, 8M, 60M (explicit per slot) |
| Auto-Roll | 1 | unlocks auto-roll toggle | free at 250 lifetime rolls (milestone, not purchased with Stardust) |

Server enforces cooldown per player; auto-roll is just the client re-sending
"roll" at cooldown, server-validated — no offline rolls, ever.

## 7. Index

30 bodies; discovered = owned at any mutation. Index UI: silhouette + "???"
for undiscovered, tier color, income, best mutation, times rolled, and the
body's current effective odds. Completion % is the headline progress bar.
Milestones at 25/50/75/100% grant +2 Luck Points each (permanent, §3).
Separate Mutation Index (5 entries) tracks mutation discovery; completing it
grants a cosmetic orbit trail. Index discoveries are kept through prestige.

## 8. Prestige — Big Bang

Unlock: 100M Stardust earned this run. **Dark Matter gained =
floor(sqrt(runLifetimeStardust / 25,000,000))** — 100M → 2 DM, 400M → 4 DM,
2.5B → 10 DM. The confirm dialog previews exact DM gain and exactly what
resets/keeps before the player commits; no prestige without preview.

- **Resets:** Stardust, owned bodies, Roll Speed/Telescope/Forge/Slot levels.
- **Keeps:** Index + mutation discoveries, pity counters, Star Shards,
  Dark Matter + tree, paid items, cosmetics, lifetime stats.
- **Unspent Dark Matter:** +20% Stardust income each, multiplicative
  (×1.2^DM), so holding vs spending is a real choice.
- **Dark Matter tree** (spend DM, permanent): Start with 8 slots (1 DM);
  +2 Luck Points (2 DM, ×2 ranks); Auto-Roll from roll 1 (2 DM);
  Epic hard pity 50→40 (3 DM); Forge starts at level 3 (3 DM);
  Offline cap 8h→16h (2 DM); +1 starting slot & Telescope starts level 5
  (5 DM). Total tree cost 20 DM ≈ 4–6 prestiges.

## 9. Monetization (no paid random rolls)

Hard rules, from #401/#405: **never sell** rolls, luck, pity progress, shards,
Dark Matter, or any randomized item. Everything sold is deterministic,
described exactly before purchase, and none of it changes rarity odds — so
no paid-random-item treatment is triggered; if a future item ever touches
odds, it ships only with PolicyService gating + dynamic odds disclosure
(#405) and a Tier B review.

| Item | Type | Suggested price | Notes |
|---|---|---:|---|
| Auto-Roll Pass | gamepass | 299 R$ | auto-roll from first join (free path: 250 rolls) |
| +2 Orbit Slots | gamepass | 399 R$ | 12→14 slots; free cap stays 12 |
| ×2 Stardust | gamepass | 499 R$ | applies to income/salvage/offline; not odds |
| Offline Vault | gamepass | 199 R$ | offline cap 8h→24h |
| Cosmic Trails / Forge skins | gamepass/cosmetic | 149–399 R$ | purely visual |
| VIP Plot | gamepass | 599 R$ | bigger plot, gold ring, nameplate |

No developer-product consumables in v1. No trading in v1 (scam/dup surface,
#405); revisit only with server-authoritative two-sided confirm. Spend
visibility: settings page shows total Robux spent in-game and lifetime rolls.

## 10. Offline and events

- **Offline gains:** 60% of slotted income rate at logout × elapsed server
  time, cap 8h (16h tree / 24h pass), minimum absence 5 min, claimed via
  welcome-back panel showing the exact math. No rolls/pity/shards offline.
- **Supernova:** server-wide, every 45 min, lasts 5 min: +5 Luck Points for
  everyone (cap 40 still applies), announced 1 min ahead, skybox tint +
  banner. Odds UI updates live; pity counters unaffected.
- **Daily login:** Stardust = 30 min of current income rate (min 500) + 5
  Star Shards. No streak reset punishment — missing a day just misses a day.
- **Weekly Constellation:** discover 3 named bodies (rotating, always
  Rare-or-below targets so it's completable) → 25 shards + trail fragment.
  Targets rerun; progress never expires mid-week without carry-over credit.

## 11. Save data (Tier B — save-parsing)

Server-authoritative, DataStore with session locking, schema version field
from day one. Fields: version, stardust, shards, darkMatter, dmTree ranks,
owned bodies {bodyId: bestMutation, timesRolled}, slotted bodyIds,
upgrade levels, pity counters {sinceEpic, sinceLegendary}, index discoveries,
lifetime {rolls, stardustThisRun, stardustAllTime, prestiges}, lastSeen
server timestamp, settings. Client never sends amounts/rarities. Migration
function per version bump; corrupt/missing fields default, never wipe.

## 12. First-playable scope cut

**In (first playable, per #402 shell):** 1 plot type, roll button + reveal UI,
22 bodies (Common–Legendary full table + 2 Mythic), rarity weights as §2
renormalized over included tiers *or* full table with Cosmic+ bodies present
but unslotted-display-only — decide in scaffold task; recommendation: ship
full 30-body table immediately since bodies are data rows, the cost is
visuals, and Event Horizon 1-in-1M is the marketing hook. 3 upgrade tracks
(Speed, Telescope, Slots), Epic pity (soft+hard), mutations, Index,
DataStore save, odds panel, auto-roll milestone.
**Out until v1:** prestige/Big Bang, Forge track, shards/crafting, offline
gains, supernova/daily/weekly events, all monetization, trading, leaderboards
beyond best-body flex, multiple places.
**Done-when (first playable):** 2-player Studio server test — both roll,
slot, upgrade, save, rejoin with state intact; odds panel sums to 100.0000%;
seeded pity test forces Epic at roll 50; CI green (StyLua/Selene/luau-lsp/
headless logic tests/rojo build per #402). Owner playtests feel/visuals.

## 13. Risks and open owner decisions

- Visual sameness (colored spheres): mitigated by rings/companions/particles/
  size/material variance; owner playtest is the real check (#404 risk).
- Performance on low-end devices: particle/light caps above, quality toggle,
  14-body render cap; test on a low-end profile before public release.
- Name/trademark check for "Starforge RNG" before publishing (owner step).
- Repo creation + token scope + Roblox place are owner steps per #402;
  integrator partition: muse-integrator-2 (games).
- Prices in §9 are suggestions; owner sets final Robux prices.
- Age rating / Content Ratings Questionnaire answers must match shipped
  monetization (no paid random items keeps this simplest, #401).

## Appendix — balance simulation (evidence)

Greedy-bot simulation (auto-roll at cooldown, always buy cheapest affordable
upgrade, best bodies slotted, Telescope luck only — no Index/event/DM luck,
so real pacing is slightly faster): 20 seeds × 2h. Median results:
first Epic 0.2 min, first Legendary 1.0 min, first Mythic 3.6 min, first
Cosmic 8.9 min; 100M run-lifetime Stardust (first Big Bang unlock) at
48.0 min median; 2h lifetime ≈ 564M Stardust, ~16.7K rolls, 29/30 bodies
discovered. Human play (not perfect auto-roll) should land first prestige
in the 45–90 min target band. Script + full output retained by builder-1;
re-run it whenever §2/§6 numbers change.
