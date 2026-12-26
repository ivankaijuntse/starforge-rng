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
2. True odds disclosed in the Index at all times (odds panel is a
   Studio-only dev window, #633): base *and*
   current effective odds, summing to exactly 100% -- including the
   timing strike's conditional luck bonus as a disclosed no-bonus ->
   perfect-strike (+5 luck) range (§6), each column summing to exactly
   100.0000%. Pity counters are
   hidden (mechanic unchanged, §4) and the Rare+ reveal "1 in X" is
   presentation-exaggerated 10x rarer than the true base odds (owner
   #497, confirmed #574 option B, 2026-12-25).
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
Genre restyle (agent-board #498, original primitives only, no copied assets
or flashing): each tier also has a bright accent color (rarity identity for
titles/glow/HUD, readable even on near-black top-tier bodies), flat neon aura
discs and circling orbs that grow with rarity (capped at 3 each), a floating
name/tier title from Rare up, rising aura particles, an expanding
rarity-colored reveal ring from Epic up, and plot dressing (forge aura discs
+ sparks, corner pillars with neon caps).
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
Index milestones 25/50/75/100% +1 each (4; tuned from +2 by #484 sim, appendix); Dark Matter tree +4 (§8);
+1 per Big Bang, max +5; Supernova event +5 temporary (§10). Sum of permanent
sources can exceed 40 late-game; the cap still applies and the UI says so.

## 4. Pity (hidden counters, carry-over, never sold)

Two independent counters, **not shown to the player** (owner #497,
confirmed #574 option B, 2026-12-25: no progress bars or "guaranteed in
≤N rolls" label; the HUD shows luck only), persisted in the save,
**never reset by prestige, events, or logging out** — only by hitting
the tier. The mechanic is unchanged and soft pity still feeds the
displayed effective odds in the Index, which always shows the
true odds (odds panel Studio-only, #633). Separately, the Rare+ reveal appends a "1 in X" figure that
is presentation-exaggerated 10x rarer than the true base tier odds
(e.g. Rare true 12% reveals as 1 in 83; Event Horizon true 0.0001%
reveals as 1 in 10.00M); it is display-only (`HudMath.revealOdds`) and
never changes the rolled or Index-disclosed odds:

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
path (§5) instead, so the top chase stays a chase with a hidden floor.

## 5. Mutations, duplicates, shards (deterministic floor)

Every roll also makes an independent mutation roll (does not affect rarity
odds; mutation odds shown in the Studio-only odds panel, #633):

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

**Sell / fuse (agent-board #634).** The SELL/FUSE plot stations are
working mechanics, opened from the HUD rail toggles. Owned bodies are
unique per body id, so:

- **Sell:** pick an owned body, see its exact Stardust value, confirm
  (two-step for Rare+ or mutated bodies). Value =
  `Config.SellIncomeSeconds` (180s = 3 minutes) of the body's own
  income (tier base x body multiplier x best-mutation multiplier,
  before Forge/Dark Matter multipliers): Pebble Asteroid 144,
  average Rare ~2,048, average Epic ~7,166, Event Horizon 27M.
  Sanity: a slotted body kept instead earns the same in 3 minutes
  and is still owned afterwards, so selling is liquidity (an upgrade
  now), never the income-optimal move; the multiple is 12x the
  Common-Rare duplicate salvage (15s) and 60x the Epic+ salvage (3s)
  because a unique owned body + its mutation is given up, not a
  duplicate. The credit lands in the Stardust balance only, never
  lifetime run/all-time totals, so liquidation cannot farm the
  prestige unlock. Index/mutation discoveries are kept (like
  prestige); a freed orbit slot backfills with the strongest spare.
- **Fuse:** combine 3 distinct owned bodies of the same tier into
  1 body of the next tier, previewed exactly before a two-step
  confirm. The result is the first unowned next-tier body in roster
  order; if every next-tier body is owned, it is the body at the
  strongest input's roster position, converted like a duplicate roll
  (mutation upgrade, else salvage + shards). The highest input
  mutation carries. Inputs above Cosmic cannot fuse: Singularity
  and Event Horizon never fuse upward, so Event Horizon stays the
  1-in-1,000,000 roll chase and is never minted deterministically
  (it is not craftable either). Sanity vs forge odds: three distinct
  same-tier bodies are a collection, not a roll -- e.g. 3 distinct
  Epics (4.2% tier, ~104 expected rolls to collect 3 distinct at
  base odds) for a guaranteed Legendary vs the 1.4% direct roll
  (~71 expected rolls, which also yields salvage/shards along the
  way), and the fused body's income (~137/s average Legendary) is
  only modestly above the three inputs combined (~120/s), with the
  real gain being freed orbit slots and Index progress. 3 Cosmic
  (the whole tier) fuse to a Singularity, still far rarer to
  assemble than the 0.0099% direct roll is to hit once.
- Both are server-authoritative exactly-once (client sends body ids
  only; duplicate/forged/mixed/unowned selections are rejected),
  rate-limited, and refused while a forge roll is in flight
  (slider pending or anvil animation lock). No save-schema change.

## 6. Stardust economy and upgrades

Currencies: **Stardust** (soft, resets on prestige), **Star Shards** (crafting,
kept through prestige), **Dark Matter** (prestige, §8). Rolls cost nothing.
Income = sum of slotted bodies × mutation × Forge × Dark Matter bonus ×
(x2 pass if owned). Numbers display abbreviated (1.23K/M/B) with exact value
on hover/tap.

| Track | Levels | Effect | Cost of level L (Stardust) |
|---|---|---|---|
| Roll Speed | 10 | cooldown 1.00s − 0.075s/level → 0.25s min (4 rolls/s max) | 400 × 5^(L−1) |
| Telescope (Luck) | 20 | +1 Luck Point/level | 500 × 4^(L−1) |
| Forge | 15 | income ×1.12/level (×5.47 max; tuned from ×1.15 by #484 sim) | 300 × 4.5^(L−1) |
| Orbit Slots | 6→12 | +1 slot (start 6) | 2K, 15K, 120K, 1M, 8M, 60M (explicit per slot) |

Server enforces cooldown per player. Rolling is manual only
(agent-board #607 removed the auto-roll toggle/unlock/node/pass);
no offline rolls, ever.

**Timing-slider forge roll (agent-board #606, owner correction
2026-12-25):** pressing FORGE starts a server-owned slider whose
marker oscillates up and down (1.8s full cycle) past a green zone
(half-width 0.09 of the track, centre server-drawn in [0.15, 0.85]);
the player strikes by clicking/tapping anywhere (or space; HUD
button clicks are processed input and never strike) within a 6s
window, with their character standing at the plot anvil, hammer
in hand. The server
computes the marker position from its own elapsed time when the
strike arrives (0.12s latency tolerance; a client-reported position
is rejected by the exact-shape validator) and grants a one-roll luck
bonus: +5 Luck Points at the zone centre, scaling linearly to 0 at
the zone edge, 0 outside with no penalty below base luck
(PERFECT <= 0.02, GREAT <= 0.05, GOOD inside the zone, else MISS).
The bonus feeds the section 3 luck formula for that roll only; the
40-point cap still applies, and it is free skill — never sold. Because
the bonus is conditional on strike accuracy, the Index detail
discloses the true base odds (no luck, no pity, #649) beside the
true effective odds as a range (agent-board #619):
base -> no-bonus effective -> perfect-strike effective (+5 luck), computed
with the same `Odds` math the server rolls with
(`Odds.strikeOddsRange`), each column summing to exactly 100.0000%;
in-between strikes scale between the ends. The server stamps the
slider start in replicated server time (`workspace:GetServerTimeNow()`,
returned in the start response) and the client phases the displayed
marker from that stamp, so start-response latency does not shift the
display behind the server-scored phase (only the strike's own transit
remains, inside the 0.12s tolerance); the client still sends no
position/accuracy. A window timeout completes the roll exactly once
as a no-bonus strike; when the server backstop completes it first,
the granted outcome is retained and returned to the client's strike
invoke so the reveal still plays (never granted twice). A strike
sent within the gate's 0.05s minimum invoke interval after start
returns RateLimited with the slider still pending; the client keeps
the panel up and retries the same intent-only strike (bounded:
0.1s wait, 30 retries, agent-board #621) so the roll is collected
rather than granted unseen by the backstop.
After the strike, the player's own character hammers the planet
on the plot anvil once per tier from Common up to the rolled tier
(strikes = tier index + 1) at 0.75s per strike (lengthened from
0.45s, agent-board #632), capped at 5.25s total (was 3.6s); the
swing, hammer, and tier-coloured planet are server-driven so other
players see the hitting, and position/control restore afterwards
(death/disconnect mid-forge cleans up without touching the grant).
The grant is applied at strike time (animation is reveal-only) and
rolling stays locked for the longer of the cooldown and the
animation.

## 7. Index

30 bodies; discovered = owned at any mutation. Index UI: silhouette + "???"
for undiscovered, tier color, income, best mutation, times rolled, and the
body's current effective odds as the no-bonus -> perfect-strike range
(§6, #619; cells show the 1-in-N range, the detail pane both percents).
Completion % is the headline progress bar.
Milestones at 25/50/75/100% grant +1 Luck Point each (permanent, §3; #484).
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
  +2 Luck Points (2 DM, ×2 ranks); Epic hard pity 50→40 (3 DM);
  Forge starts at level 3 (3 DM); Offline cap 4h→16h (2 DM);
  +1 starting slot & Telescope starts level 5 (5 DM). Total tree
  cost 18 DM ≈ 4–6 prestiges. (The 2 DM auto-roll node was removed
  in #607; v1 saves that bought it are refunded 2 DM on load.)

## 9. Monetization (no paid random rolls)

Hard rules, from #401/#405: **never sell** rolls, luck, pity progress, shards,
Dark Matter, or any randomized item. Everything sold is deterministic,
described exactly before purchase, and none of it changes rarity odds — so
no paid-random-item treatment is triggered; if a future item ever touches
odds, it ships only with PolicyService gating + dynamic odds disclosure
(#405) and a Tier B review.

| Item | Type | Suggested price | Notes |
|---|---|---:|---|
| +2 Orbit Slots | gamepass | 399 R$ | 12→14 slots; free cap stays 12 |
| ×2 Stardust | gamepass | 499 R$ | applies to income/salvage/offline; not odds |
| Offline Vault | gamepass | 199 R$ | offline cap 4h→24h |
| Cosmic Trails / Forge skins | gamepass/cosmetic | 149–399 R$ | purely visual |
| VIP Plot | gamepass | 599 R$ | bigger plot, gold ring, nameplate |

No developer-product consumables in v1. No trading in v1 (scam/dup surface,
#405); revisit only with server-authoritative two-sided confirm. Spend
visibility: settings page shows total Robux spent in-game and lifetime rolls.

## 10. Offline and events

- **Offline gains:** 60% of slotted income rate at logout × elapsed server
  time, cap 4h (16h tree / 24h pass; base cap lowered 8h→4h by
  agent-board #526), minimum absence 5 min, settled server-side at load
  and shown in a Welcome Back modal with the exact math (amount,
  credited time, rate, cap; no paid multiplier button). No
  rolls/pity/shards offline.
- **Friend boost (#526, cap #635):** +15% Stardust income per friend
  in the same server, capped at +50% total, counted server-side
  (friends actually in the server; non-friends/alts add nothing),
  shown bottom-right above the version label with the live percent
  and friend count (invite wording only at +0%). Free for everyone,
  never sold; applies to the income tick only -- never
  odds/luck/pity, salvage, or offline gains (no friend boost
  offline).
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
DataStore save, Index odds disclosure.
**Out until v1:** prestige/Big Bang, Forge track, shards/crafting, offline
gains, supernova/daily/weekly events, all monetization, trading, leaderboards
beyond best-body flex, multiple places.
**Done-when (first playable):** 2-player Studio server test — both roll,
slot, upgrade, save, rejoin with state intact; Index odds sum to 100.0000%;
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

Original greedy-bot simulation (rolls at cooldown, always buy cheapest
affordable upgrade, best bodies slotted, Telescope luck only — no
Index/event/DM luck, so real pacing is slightly faster): 20 seeds × 2h.
Median results: first Epic 0.2 min, first Legendary 1.0 min, first Mythic
3.6 min, first Cosmic 8.9 min; 100M run-lifetime Stardust (first Big Bang
unlock) at 48.0 min median; 2h lifetime ≈ 564M Stardust, ~16.7K rolls,
29/30 bodies discovered. Human play (not perfect cooldown rolling) should land
first prestige in the 45–90 min target band.

Re-run on the shipped code (agent-board #484): `tools/balance_sim.luau`
drives the real RollCore/Economy/Upgrades/Prestige modules headless
(Lune), greedy bot as above but with all implemented luck sources (Index
milestones included), no prestige/offline/events/DM/passes/shard-crafting.
100 seeds × 2h, medians. The shipped numbers ran ahead of target
(prestige 40.6 min, 2h 982M) because Index luck was unmodeled above;
tuning numbers only — Index milestone luck +2 → +1 each (§3/§7) and Forge
×1.15 → ×1.12/level (§6) — lands on target:

| Metric (median) | #406 target | Before #484 | After #484 |
|---|---:|---:|---:|
| First Epic | 0.2 min (<1) | 0.20 min | 0.20 min |
| First Legendary | 1.0 min | 0.57 min | 0.58 min |
| First Mythic | 3.6 min | 1.83 min | 1.91 min |
| First Cosmic | 8.9 min | 6.46 min | 7.73 min |
| First Singularity | — | 21.88 min | 26.87 min (98/100 seeds) |
| First prestige (100M) | 48.0 min | 40.59 min | 48.29 min |
| 2h run-lifetime Stardust | ≈564M | 982M | 646M |
| 2h rolls | ~16.7K | 17,860 | 16,861 |
| 2h bodies discovered | 29/30 | 29/30 | 29/30 |
| 2h Star Shards (unspent) | — | 5,864 | 4,459 |

Stardust curve after #484 (median run-lifetime / income): 10m 2.68M /
9.1K/s, 20m 13.01M / 22.7K/s, 30m 32.53M / 44.1K/s, 45m 79.81M /
71.3K/s, 60m 157.69M / 95.7K/s, 90m 377.57M / 130.7K/s, 120m 645.72M /
161.7K/s. Pity impact (same seeds, pity counters zeroed as ablation):
median prestige 48.29 → 49.83 min and 2h lifetime 646M → 634M without
pity; hard Epic pity triggered a median 1×/2h, hard Legendary 0×, with
831 soft-pity rolls — pity is tail insurance, not the normal path, as
§4 intended. Legendary/Mythic firsts still land ahead of the appendix
bot (luck sources the bot omitted); further slowing would mean cutting
rarity weights or luck sources, not taken here. Re-run
`lune run tools/balance_sim.luau 100` whenever §2/§3/§6 numbers change
and update this table in the same PR.
