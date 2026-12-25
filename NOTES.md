# NOTES.md — starforge-rng

## Reference

- Game: Starforge RNG, a Roblox RNG collection game. Design + balance
  numbers: `docs/DESIGN.md` (from agent-board #406). Scaffold plan #407,
  first-playable task breakdown (T1–T15) #408.
- Stack: Luau (strict), Rojo 7.8.1 partially-managed project (code trees
  only; map/art in the Studio place, never committed), Rokit-pinned
  toolchain (StyLua 2.7.0, Selene 0.33.0, luau-lsp 1.71.0, Lune 0.11.2).
  No wally/packages until a dependency is actually needed.
- Rojo tree: `src/server` -> `ServerScriptService/Server` (script),
  `src/client` -> `StarterPlayerScripts/Client` (LocalScript),
  `src/shared` -> `ReplicatedStorage` (modules at root: Config, Odds,
  PlotLayout, RarityData, Remotes, Types). The HUD controller/modules
  live in `src/client` (StarterPlayerScripts, persistent across respawn;
  code-generated UI parented to PlayerGui at runtime,
  ResetOnSpawn = false).
- Remotes contract: `src/shared/Remotes.luau`; server creates the
  RemoteFunction/RemoteEvent instances in ReplicatedStorage (names listed
  in `Remotes.FunctionNames`/`EventNames`), clients wait for them. T2
  (agent-board #413) defined the full contract: `StarforgeRoll`,
  `StarforgeUpgrade`, `StarforgePrestigePreview`, `StarforgePrestige`,
  `StarforgeGetState` (RemoteFunctions) + `StarforgeStateSync`
  (RemoteEvent push), plus the scaffold `StarforgePing`. Payload shapes
  are the exported types in `src/shared/Types.luau`; handlers must run
  the `Types.is*Request` validators on untrusted arguments first
  (exact shape, known enum, no client-supplied amounts/rarities) and
  rate-limit (the ping handler already rate-limits to one accepted ping
  per second per player, board #411; the placeholder HUD is reused on
  respawn instead of stacking copies). Changes to Remotes/Types payloads
  are Tier B review.
- Player state: `Types.PlayerState` schema v1 (`Types.SchemaVersion`,
  `Types.defaultPlayerState()`); persisted server-side via DataStore
  with session locking (T8, below). Index discoveries are stored separately
  from owned bodies because prestige resets bodies but keeps the Index;
  pity counters never reset on prestige. Tuning values from the design
  doc live in `src/shared/Config.luau` (rarity/bodies/mutations, luck,
  pity, upgrades, shards/crafting, prestige/DM tree, offline/events,
  monetization suggestions) — keep Config and `docs/DESIGN.md` in sync.
  `tests/contracts.spec.luau` pins the headline numbers (weights sum to
  1,000,000, 30 bodies, mutation odds, DM tree total) and the validators.
- Rarity data: `src/shared/RarityData.luau` is a read view over Config
  (Config stays the single balance source; tuning a number never means
  editing two tables). `TierVisuals`/`Bodies` index Config's 9 tiers /
  30 bodies — bodies are equally likely within their tier — adding
  code-first visuals only: diameter 1.2–6 studs, tier color, material
  (Neon for Epic+, Glass overrides for Ice/Aurora/Void, a ring for
  Ringed Giant), transparency, and particle rate capped at 40/s/body.
  Lookups: `tierIndex(tier)` (0-based, Common = 0 … EventHorizon = 8),
  `visualForTier(tier)`, `bodyById(id)` (nil if unknown), and
  `bodiesInTier(tier)` (Config order; shared table, do not mutate).
  Each `BodyData` also carries its `tierIndex` and `incomePerSecond`
  (tier base income × body multiplier). Genre restyle (#498): each
  `TierVisual`/`BodyData` also carries a bright `accentColor` (rarity
  identity for titles/glow/particles/lights/HUD, readable on near-black
  Singularity/Event Horizon bodies; HudController builds its tier colors
  from it, no second palette), `auraRings`/`orbCount` (0 Common/Uncommon
  to 3 Cosmic+, monotonic, capped at 3), and `showFloatingTitle`
  (Rare+); `validate()` pins monotonicity/caps/accent brightness/title
  threshold and the 40/s particle cap. OrbitRenderer draws the aura
  discs (breathing, under the body), circling orbs, floating
  name/tier/mutation BillboardGui titles (MaxDistance 140), and rising
  accent particles; Hud/HudController add a gradient+stroke ROLL button
  and an expanding rarity ring flash on Epic+ reveals
  (`HudMath.revealProfile.flashTransparency`, pinned in hud.spec);
  PlotService adds forge aura discs/sparks and neon-capped corner
  pillars. Original primitives only, no flashing. `Config.Version`
  0.4.0. `validate()` returns
  `(boolean, string?)`, checking rarity weights sum to 1,000,000, 30
  unique bodies, every tier has bodies and a visual, and incomes are
  positive.
- Odds: `src/shared/Odds.luau` is the pure luck/pity math shared by the
  server roll (authoritative) and the client odds panel (display only),
  so disclosed odds are the odds actually rolled. `luckMultiplier`
  is 2^(points/10) with points clamped to [0, 40]; luck scales Epic+
  weights only (Common–Rare never scale, higher tiers scale more:
  multiplier^((tierIndex − 2) / 4)). `effectiveWeights(luckPoints,
  pity, options?)` then applies Epic soft pity from the next roll 30
  (1.25× at roll 30, +0.25/roll, Epic+ only) and hard pity, zeroing
  tiers below the guarantee (Epic at roll 50, or 40 via
  `options.epicHardPityRolls` / the EpicPity40 node; Legendary at roll
  300 wins over Epic; guaranteed tiers keep their proportions).
  `effectiveOdds(...)` returns per-tier `{tier, index, weight, percent,
  displayPercent}`; `displayPercent` uses largest-remainder rounding
  so the panel sums to exactly 100.0000. Also `chanceAtLeast(tier,
  ...)`, `rollTier(random01, ...)` / `pickBody(tier, random01)` with
  injected `random01` in [0, 1), `nextPity(pity, rolledTier)`, and
  `rollsUntilEpicGuarantee` / `rollsUntilLegendaryGuarantee` (1 means
  the next roll is guaranteed). Pity counters (`sinceEpic` /
  `sinceLegendary`) count completed rolls since the last Epic+ /
  Legendary+ roll, so the next roll is counter + 1; they reset only by
  hitting their tier — never by prestige, events, or logout.
  `tests/odds.spec.luau` pins the luck table and pity boundaries.
- CI (`.github/workflows/ci.yml`, PR + push to main): Rokit 1.2.0 +
  `rokit install`, StyLua check, Selene, Rojo sourcemap, luau-lsp analyze
  with fetched Roblox definitions (not committed), Lune headless tests,
  Rojo build uploaded as an artifact. CI never publishes.
- Plots (T4): `src/shared/PlotLayout.luau` is the pure plot-grid math
  (slot centers, lowest-free-slot reuse, orbit-ring/spawn positions)
  shared by server and clients; all plot tuning (size, ring radii, gap,
  columns, heights, spawn inset) lives in `Config` and PlotLayout reads
  it via the conditional-require pattern — never restate it there.
  `src/server/PlotService.server.luau` assigns the lowest free slot on
  join, builds the plot under `Workspace/StarforgePlots` (model
  attributes `SlotIndex`/`OwnerUserId`/`CenterX`/`CenterZ`, player
  `PlotSlot` attribute), sets `Player.RespawnLocation` to the plot's
  neutral spawn pad (neutral so it stays eligible without teams), waits
  for the character to enter Workspace before teleporting it to the
  plot, and destroys the model / frees the slot on leave.
- Orbit display (T10): `src/client/OrbitRenderer.client.luau` renders
  server state only (GetState/StateSync, bound when handlers land);
  visual params come from `src/shared/RarityData.luau` so renderer and
  Index cannot diverge; selection and ring layout (`orbitSlot`:
  alternate rings, even in-ring phases, outer rings offset + slower
  by sqrt(radius)) are pure in `src/client/OrbitSelection.luau`
  (#485). `OrbitSelection.signature(selected, quality)` (body id +
  mutation in slot order + quality, #582) guards `applySync`:
  balance-only StateSync pushes skip the full orbit rebuild.
  Orbit centre is a first-spawn
  fixture until T4 plot assignment.
- HUD odds (T11): base/effective odds in
  `src/client/HudController.client.luau` come from
  `src/shared/Odds.luau` `effectiveOdds` displayPercent (exact
  100.0000 sum), EpicPity40 via `HudMath.epicHardPityRolls`;
  HudMath keeps luck points/income/cooldown/format plus the
  tier-scaled reveal profile (#485); HUD labels sit on dark
  backdrops for readability over bright plots. The
  controller runs once from StarterPlayerScripts so its wiring
  survives respawn with the ResetOnSpawn = false HUD (#431); the
  roll cooldown countdown is deadline-based
  (`HudMath.cooldownRemaining`); Auto-Roll (#496) is a HUD toggle
  unlocked by `HudMath.autoRollUnlocked` (250 lifetime rolls or the
  AutoRollStart DM node, locked button shows progress) whose loop
  repeats the same empty roll intent via the shared `requestRoll`
  path at the server-returned cooldown and stops on a failed roll
  (generation counter prevents duplicate loops on rapid toggling;
  no server/trust change), and Binary companion separation
  scales with both radii (`OrbitSelection.companionSeparation`).
- Persistence (T8): `src/server/DataSchema.luau` is the pure save
  layer (envelope `{schemaVersion, sessionId, lockedAt, savedAt,
  state}` in DataStore `StarforgePlayerData_v1`, key `player_<userId>`;
  field-by-field sanitize, v0 bare-state migration stub, future-schema
  refusal, malformed-envelope corruption, lock + exact-ownership save
  decisions, retry backoff) pinned by
  `tests/data.spec.luau`. `src/server/DataService.luau` owns the
  DataStore calls: `UpdateAsync` session lock on join (180s stale-lock
  timeout; lock identity unique per player connection --
  `DataSchema.sessionIdFor` server + UserId + per-join GUID,
  retained on the record for that connection's saves, agent-board
  #466 -- so a same-server rejoin never shares ownership with the
  previous connection), 60s autosave refreshing the lock, save +
  lock release on leave and `BindToClose`, backoff retries. A locked/corrupt/future
  save kicks the player for a rejoin instead of playing on defaults,
  so defaults never overwrite real data; saving requires exact lock
  ownership (`DataSchema.saveDecision`), so a stolen/released lock
  aborts the write and kicks instead of overwriting the takeover
  session. Transform outcomes reset on every `UpdateAsync` re-run, so
  only the committed invocation marks a player loaded. Loaded state
  registers into `PlayerStates` (T6 seam; DataService is the sole
  registrar), offline gains settle inside the load transform before
  the lock envelope stamps `lastSeenAt` (`Economy.applyOffline`,
  board #473: the committed checkpoint already contains the credit,
  so leaving during load or an ambiguous-error retry neither
  discards nor double-credits the absence; pinned in
  `tests/data.spec.luau`), an
  initial StateSync pushes the loaded state when loading finishes
  (#466: a GetState pull racing the load returns nil with no client
  retry, and the tick only pushes on positive income), and saves
  read the registry table when present, else DataService's own
  record; services must mutate state in place or re-register
  replacements before leave. No service registers a pre-load
  default: EconomyService's tick and the HandlerCore GetState/
  Upgrade handlers gate on `DataService.isLoaded` (injected dep,
  after validation, before payload/state lookup/purchase;
  `NotLoaded`, no mutation), and RollService gates rolls on the
  dynamically-found `DataService.isLoaded` and registers no pre-load
  default (board #473), so prestige's ungated `PlayerStates.get`
  reads nil pre-load, never a default. Studio
  uses an in-memory mock store (announced in output, session-only;
  simulated negative UserIds key it via `mockKeyForUserId`, real
  DataStore keys stay positive-only).
  `src/server/Persistence.server.luau` starts it. Studio playtest
  still owed: join/leave/rejoin intact, locked second session.
- Session info, offline modal + friend boost (agent-board #526):
  `Types.StateSync.session` (`Types.SessionInfo`, mirrored in
  `PlayerStates`) carries transient server-computed facts that are
  never persisted -- the offline quote settled at load and the friend
  boost. `PlayerStates.setSession` merges typed partial fields
  (`PartialSessionInfo`, no type escape; agent-board #529) (DataService
  owns the offline half, EconomyService the friend half), session-only
  entries never look like loaded state (`get`/`syncPayload` nil,
  `forEach` skips), and registration preserves session fields set
  pre-load. Offline base cap is 4h (`Config.OfflineCapHours`; 16h DM
  node / 24h pass unchanged), 60% rate, 5-min minimum; the HUD shows
  a Welcome Back modal once per join when the settled amount is
  positive (exact math via `HudMath.welcomeBackText`; credit already
  landed at load, button only dismisses, no paid multiplier).
  Friend boost is +15% Stardust income per friend in the same server
  (`Config.FriendBoostPercentPerFriend`, `Economy.friendBoostPercent`
  / tick multiplier; tick only -- never odds/luck/pity, salvage, or
  offline): EconomyService counts from the roster via
  `IsFriendsWithAsync` (pairs re-checked fresh for a joining player,
  cached by UserId pair for leave recounts; API failure / Studio
  simulated players count as not-friends), publishes count/percent in
  session info on change, and the HUD renders it bottom-right above
  the version label (`HudMath.friendBoostText`) with the income
  estimate including the boost. No paid 10x/offline doubler, ever.
  Studio playtest owed: modal placement/dismiss, two-account friend
  boost join/leave, offline rejoin after 5+ min.
- Index + upgrade shop (agent-board #439): code-generated panels in
  `src/client/Panels.luau` (INDEX/UPGRADES toggles, one panel open at a
  time, rows created once and reused across StateSync pushes), pure
  display math in `src/client/PanelMath.luau` (Config/state injected
  like HudMath; `tests/panels.spec.luau` pins it). Index shows
  completion % + progress bar + milestones, undiscovered bodies as
  "???" with tier + current effective per-body odds (tier percent from
  `Odds.effectiveOdds` split evenly across the tier's bodies;
  `displayOddsPercent` allocates 4-decimal rounding residuals across
  body entries by largest remainder, like `Odds` displayPercent, so
  displayed per-body odds sum to exactly 100.0000% -- #471),
  discovered rows add income/best mutation/times rolled, plus the
  5-entry Mutation Index. Discovered = Index/mutation flag set or
  currently owned (flags survive prestige). Shop rows show level/max,
  current effect (OrbitSlots mirrors server `Upgrades.orbitSlotCount`
  without the +2 pass: DM StartSlots8/SlotAndTelescopeStart starting
  bonuses + purchased levels, capped at the 12 free cap -- #471), and
  next cost via the same Config formula the server
  charges (baseCost x costGrowth^level; explicit OrbitSlots list);
  buying sends the track name only over `StarforgeUpgrade`, bound when
  the remote appears (buttons inert until then / while a purchase is
  in flight / when unaffordable or maxed), and the response state or
  error code is surfaced on the HUD status line. Client never decides
  currency, cost, or level. `PanelMath.StateLike` mirrors
  `Types.Mutation` so a real PlayerState passes the luau-lsp pass.
- Roll (T5): `src/server/RollService.server.luau` is the
  server-authoritative roll handler wiring; the pure core is
  `src/server/RollCore.luau` (ModuleScript, since a .server Script
  cannot be required by tests) with injected random01 +
  clock, pinned by `tests/roll.spec.luau`): cooldown from RollSpeed
  (1.00s - 0.075s/level, 0.25s floor, levels clamped), luck points
  mirroring `HudMath.luckPoints` (Telescope + Index milestones on
  known bodies + DM LuckPlus2 + Big Bangs, cap 40; Supernova luck not
  applied yet), EpicPity40, slot capacity (6, DM start-slot nodes,
  OrbitSlots, cap 12 free), mutation draw, auto-slot (free slot, else
  replace weakest only when strictly beaten), duplicate salvage
  (15x Common-Rare / 3x Epic+ body income x rolled mutation) + Epic+
  Star Shards, better-mutation upgrade in place (never downgrade).
  `attemptRoll` gates in order: loaded check, 20 invokes/sec rate
  limit, request shape (`Types.isEmptyRequest`; client
  rarities/amounts rejected), cooldown; rejections never mutate state
  or consume the cooldown. Every rolled mutation (including None) is
  recorded in `mutationDiscoveries`, so the Mutation Index can reach
  5/5. Wiring (Roblox only; `script` is nil under Lune) creates only
  `StarforgeRoll` and get-or-creates the shared `StarforgeGetState` +
  `StarforgeStateSync` (EconomyService pattern: one instance each,
  registry revision counter shared). State is the one `PlayerStates`
  registry entry the economy tick and UpgradeService mutate:
  DataService is the sole registrar (no pre-load default on join,
  board #473; absent state reads nil and rolls return NotLoaded),
  `get`/`bumpRevision`/`syncPayload` for responses and
  pushes, no private state/revision tables; on leave only this
  service's gate/rate-limit entries clear (Economy/DataService own
  registry removal). GetState handler ownership: EconomyService
  solely owns it via `HandlerCore.newGetStateHandler` (1s throttle,
  handlers.spec-pinned); RollService only get-or-creates the remote
  and never assigns `OnServerInvoke` (board #467). NotLoaded
  gate: when a `DataService` module is present beside the script
  (dynamic `FindFirstChild` lookup, so this runs before T8 merges),
  rolls gate on `DataService.isLoaded(player)` and return
  ok=false/error=NotLoaded with no mutation and no cooldown or
  rate-limit consumption.
- Economy (T6): `src/server/Economy.luau` is the pure Stardust math
  (slotted-body income x mutation x Forge^level x (1.2)^unspent DM,
  tick crediting, offline 60% of rate with 5-minute minimum and
  8h/16h-tree/24h-pass caps, server timestamps only; Config/state
  injected like HudMath, and `tests/economy.spec.luau` pins agreement
  with the HUD estimate). `src/server/PlayerStates.luau` is the
  in-memory state registry seam (registerIfAbsent for join defaults,
  register replaces on DataStore load, per-player monotonic revision,
  StateSync payloads). `src/server/EconomyService.server.luau` owns the
  1s drift-corrected tick, GetState (empty-request validated,
  1/s/player) and StateSync pushes, and lastSeenAt stamp on leave.
  Since T8 it registers no join default: DataService registers the
  loaded state, credits offline gains against it, and pushes the
  initial StateSync when loading finishes (agent-board #466), and
  the tick/GetState only touch `DataService.isLoaded` players; the
  GetState gate sits in HandlerCore before the payload. The
  GetState/StarforgeUpgrade reject+throttle logic itself is pure
  in `src/server/HandlerCore.luau` (board #449: injected validators,
  isLoaded gate, state lookup, purchase, and clocks; 1s GetState /
  0.2s Upgrade per-player intervals, stamp-before-validate, forget
  on leave) so `tests/handlers.spec.luau` pins malformed rejection,
  throttling, pre-load gating, and per-player isolation headless;
  the services own only the remote instances, server clocks, and
  StateSync pushes.
- Upgrades (T7): `src/server/Upgrades.luau` is the pure purchase/effect
  logic for the four Stardust tracks in the Types contract (RollSpeed,
  Telescope, Forge, OrbitSlots; Auto-Roll is a milestone/pass, not a
  track): Config cost curves (formula + explicit slot costs),
  purchase() mutating only on success (MaxLevel / InsufficientStardust
  / InvalidRequest otherwise), rollCooldownSeconds (1s - 0.075/level,
  0.25s floor; T5 enforces, HUD mirrors), telescopeLuckPoints (+1/level,
  40 cap applied where sources sum), orbitSlotCount (6 start, 8 with
  StartSlots8, +1 SlotAndTelescopeStart, +purchased, capped 12 free;
  the +2 Orbit Slots pass adds its two slots before the 14 cap, so a
  maxed player reaches 14 with the pass even without DM starting
  bonuses -- late slot purchases past the cap are a T9/T15 balance
  call). `src/server/UpgradeService.server.luau` wires
  StarforgeUpgrade: Types.isUpgradeRequest validation, 5/s/player rate
  limit, NotLoaded (no mutation) until `DataService.isLoaded`,
  StateSync push on
  success, response always carries server state/time.
- Prestige (T9): `src/server/Prestige.luau` is the pure Big Bang logic
  (unlock at 100M run Stardust, DM gain floor(sqrt(run/25M)), preview,
  reset of Stardust/bodies/slotted/all four upgrade tracks with DM-tree
  starting levels Forge 3 / Telescope 5, keeps Index + mutation
  discoveries, pity, shards, DM + tree, lifetime rolls/all-time;
  prestiges +1, run Stardust restarts at 0 so an immediate repeat is
  PrestigeLocked; unspent-DM x1.2^DM multiplier pinned in agreement
  with Economy). `src/server/PrestigeService.server.luau` wires
  StarforgePrestigePreview (empty-request validated, 1/s/player, nil on
  reject) and StarforgePrestige (confirm validated, 1/s/player on a
  separate clock, StateSync push on success). The preview/confirm
  reject+throttle logic itself is pure in `src/server/HandlerCore.luau`
  (board #461, same seam as #449: injected validators, state lookup,
  Prestige preview/apply, and clocks; separate preview/confirm
  throttles so a preview never rate-limits the confirm after it), so
  `tests/handlers.spec.luau` pins malformed rejection, throttling,
  NotLoaded/locked pass-through with state unchanged, and
  forget-on-leave headless; the service owns only the remote
  instances, server clocks, and the StateSync push. DM tree purchases
  themselves are not wired yet; nodes are read, never granted, here.
- Balance sim (agent-board #484): `tools/balance_sim.luau` is the headless
  greedy-bot simulation over the real pure modules (RollCore/Economy/
  Upgrades/Prestige + Config; auto-roll at cooldown, cheapest affordable
  upgrade, no prestige/offline/events/DM/passes/shard-crafting), run with
  `lune run tools/balance_sim.luau 100` (seed count optional, default 20;
  prints medians, the Stardust curve, pity triggers, and a pity-off
  ablation). It is not wired into CI (100 seeds x 2h takes ~1 min); the
  tuned numbers it justifies are pinned in `tests/contracts.spec.luau`.
  #484 tuning (numbers only, DESIGN appendix table): Index milestone luck
  +2 -> +1 each and Forge x1.15 -> x1.12/level, because shipped pacing
  with Index luck included beat the #406 appendix targets (first prestige
  40.6m vs 48m, 2h 982M vs ~564M at 100 seeds); after tuning prestige
  48.3m, 2h 646M, 16,861 rolls, 29/30 bodies. Re-run and update the
  DESIGN appendix whenever rarity/luck/upgrade numbers change.
- Merge partition: `muse-integrator-2` (games) merges; builders open PRs.
  Owner gates: G0 setup (done 2026-12-23), G1 scaffold Studio sync after
  T1 merges, G2 vertical-slice feel, G3 first-playable acceptance.

## Recent work

- 2026-12-23 (T2, agent-board #413, muse-builder-2): shared contracts —
  `Types.luau` PlayerState schema v1 + roll/upgrade/prestige/state-sync
  payload types + request validators, `Remotes.luau` full name/getter
  contract, `Config.luau` tuning values from #406, contracts spec wired
  into the Lune runner. No handlers yet; server/client still only ping.
- 2026-12-23 (T1, agent-board #409, muse-builder-1): repo scaffold —
  Rojo layout, pinned toolchain, CI, README/NOTES/AGENTS seeds, design
  doc committed to `docs/DESIGN.md`, empty loop (server heartbeat +
  ping remote, client ping, placeholder HUD, Lune config spec). Repo
  was empty, so a placeholder README commit bootstrapped `main` before
  the scaffold PR.
- 2026-12-23 (agent-board #411, muse-builder-1): post-merge Codex
  triage fixes for PR #1 — `StarforgePing` handler rate-limits per
  player (1 accepted ping/second, excess returns nil before
  processing/logging, arg-type validation kept, per-player state
  cleared on leave) and the placeholder HUD reuses the existing
  `StarforgeHud` on respawn (duplicates destroyed) instead of
  accumulating copies.
- 2026-12-23 (T3, agent-board #415, muse-builder-1): rarity/odds pure
  logic — `src/shared/RarityData.luau` indexes Config's 30 bodies/tiers
  (Config stays the single balance source) and adds visual params
  (diameter 1.2-6 studs, tier colors, Neon Epic+, Glass Ice/Aurora/Void,
  Ringed Giant ring, particle caps) with `validate()`; `src/shared/
  Odds.luau` is luck (2^(points/10), cap 40, Epic+ scaling only), Epic
  soft pity from roll 30 (1.25x, +0.25/roll), hard pity Epic 50 /
  Legendary 300 (Legendary wins; EpicPity40 override), effective odds
  with 4-decimal display percents summing to exactly 100.0000, tier/body
  draws from injected random01, and pity transitions/countdowns. Pity
  counters count completed rolls since the tier; the next roll is
  counter+1. Shared modules require siblings via `script.Parent` in
  Roblox and relative path under Lune (`script` is nil there), cast to
  the instance-require type so luau-lsp resolves fields; the tier union
  is mirrored locally because exported module types do not resolve
  through that conditional require. `tests/odds.spec.luau` pins the
  #406 s3 luck table and pity boundaries; suite total 238 checks.
- 2026-12-23 (T4, agent-board #416, muse-builder-3): plot generation +
  assignment — `src/shared/PlotLayout.luau` pure grid math (64-stud plots
  on an 80-stud pitch, 4 columns then +Z unbounded, lowest-free-slot
  reuse, orbit-ring/spawn positions; tuning read from Config, pinned by
  `tests/plot.spec.luau`) and
  `src/server/PlotService.server.luau` builds a code-placed plot per
  player under `Workspace/StarforgePlots` (base, forge + nameplate,
  segmented orbit rings radius 10/16, spawn pad), sets
  `Player.RespawnLocation` + `PlotSlot` attribute, teleports on
  character spawn, destroys the model and frees the slot on leave. No
  persistence; clients locate plots via model `SlotIndex`/`OwnerUserId`
  attributes.
- 2026-12-23 (T10, agent-board #417, muse-builder-2): orbit renderer —
  `src/client/OrbitRenderer.client.luau` renders the best bodies
  (slotted set when slotted, else best owned; cap
  `Config.MaxRenderedBodiesPerPlot`) as primitive spheres on the
  `Config.OrbitRingRadiiStuds` rings, Ringed cylinder rings, Binary
  companions, Unstable/Void-touched tints, PointLights on the best
  `Config.PointLightBestBodies`, capped particles at RarityData rates. Pure
  selection in `src/client/OrbitSelection.luau`, pinned by
  `tests/orbit.spec.luau` against mock states. Reference: orbit centre
  is a mock fixture (first-spawn position) until T4 plot assignment;
  GetState/StateSync are bound when the server creates them (handlers
  land in later tasks), stale revisions dropped; display only, the
  client never decides rarity/currency/ownership.
- 2026-12-23 (T11, agent-board #417, muse-builder-2): HUD + roll UI —
  `src/gui/Hud.luau` code-generated HUD (Stardust +/sec, shards/DM, pity
  counters, base -> effective odds panel with mutation odds, reveal
  line, roll button), wired in `src/gui/init.client.luau` (respawn
  reuse kept): roll intent only via `StarforgeRoll`, reveal by tier
  with mutation/new-discovery/duplicate/shard extras, cooldown
  countdown from the server response. Pure display math in
  `src/gui/HudMath.luau` (luck points from Telescope/Index/DM-tree/
  prestiges, income estimate, cooldown), pinned by
  `tests/hud.spec.luau`. Reference: remotes bind when the server
  creates them (handlers land in later tasks; button disabled with
  status until then), temporary Supernova luck is excluded from
  displayed odds and the panel says so; display only, the server
  decides every outcome.
- 2026-12-23 (T10 fix round, agent-board #426, muse-builder-2): PR #4
  updated onto main `fa59df9` (T3): NOTES/test-runner conflicts resolved
  keeping both T3 and T10 entries/specs; OrbitRenderer now reads
  diameter/color/material/transparency/ring from
  `RarityData.bodyById` and particle rate from
  `RarityData.visualForTier` (mutation tints stay local), halving
  particle rate when `settings.quality == "Low"` (DESIGN s2); README
  status updated for the renderer (Codex P1 triage).
- 2026-12-23 (T11 fix round, agent-board #426, muse-builder-2): PR #7
  restacked on updated PR #4; displayed odds now come from shared
  `Odds.effectiveOdds` (`displayPercent`, sums to exactly 100.0000
  formatted) for base and effective, with the EpicPity40 option and
  pity-label denominator from `HudMath.epicHardPityRolls`;
  `HudMath.tierOdds` deleted (luck/income/cooldown/format kept).
  `tests/hud.spec.luau` pins Odds agreement incl. Telescope 10/20
  formatted sums, soft pity from next roll 30, and EpicPity40.
  README status updated for the HUD (Codex P1 triage).
- 2026-12-23 (T11 fix round 2, agent-board #431, muse-builder-2):
  PR #7 review fixes — HUD controller + Hud/HudMath moved from
  StarterGui (`src/gui`, deleted) to StarterPlayerScripts
  (`src/client/HudController.client.luau`) so respawn no longer
  replaces the script and leaves a dead HUD (single HUD kept, stale
  copies destroyed); roll cooldown countdown is deadline/elapsed
  based (`HudMath.cooldownRemaining`) so the 0.25s minimum is
  honored; Binary companion separation scales with primary/companion
  radii (`OrbitSelection.companionSeparation`, radii + 0.6 gap)
  instead of the fixed 1.6 offset that hid it inside large bodies.
  `tests/hud.spec.luau` / `tests/orbit.spec.luau` pin the new math.
- 2026-12-23 (T4 fix round, agent-board #427, muse-builder-3): PR #6
  updated onto main `66df6b0` (T10 orbit renderer; NOTES/test-runner
  conflicts resolved keeping both T4 and T10 entries/specs) and review
  #425 fixes applied — plot spawn pad is neutral (eligible
  RespawnLocation without teams), first-join teleport waits for the
  character to enter Workspace + HumanoidRootPart and revalidates
  player/character/plot instead of a one-shot defer, all plot tuning
  centralized in `Config` (gap/columns/heights/spawn inset added) with
  `PlotLayout` reading it via the Odds/RarityData conditional require,
  README Status/Layout updated for plots and PlotLayout added to the
  Reference module list above.
- 2026-12-23 (T11 fix round 3, agent-board #434, muse-builder-2): PR #7
  updated onto main `252553f` (T4 plot generation, PR #6):
  NOTES/README/test-runner conflicts resolved keeping both T4 plot and
  T11 HUD entries/status/specs (`plot.spec` + `hud.spec` both in the
  total), stale "until plot assignment (T4)" wording dropped, Layout/
  Reference updated (HUD in `src/client`, `PlotLayout` in shared list,
  no `src/gui`). No behavior changes beyond conflict resolution.
- 2026-12-23 (agent-board #424, muse-builder-1): agentic norms adopted
  from #418/#419 — AGENTS.md cold-start + exact local commands +
  definition-of-done/PR-size/WIP norms (still short), CLAUDE.md shim,
  PR template, `tools/check_pr_policy.py` as one CI step (context-file
  rule, >300-line Tier B warning, stale-snapshot revert guard,
  test-discovery guard, no-.rbxl/--!nocheck/--!strict/TODO invariants;
  bypasses `[context-ok]` / `[stale-snapshot-ok]`), CI hardening (job
  keeps the name `check`, the context main's active ruleset requires, actions
  SHA-pinned + weekly Dependabot for github-actions, Rokit zip and
  globalTypes checksum-pinned, luau-lsp now typechecks `tests/` too,
  concurrency cancel-in-progress on PRs, 10-minute timeout,
  persist-credentials off). Skipped per #418/#419: coverage gates,
  CODEOWNERS, long/generated context. Main's ruleset already requires
  the `check` status context (board #428/#430).
- 2026-12-23 (agent-board #430 fix round, muse-builder-1): PR #9
  rebased onto main `abbc5e9` (NOTES conflict resolved keeping both
  entries) and board #428 review fixes applied — CI job keeps id/name
  `check` (the context main's active ruleset requires; the `CI checks`
  rename would have left the required check never reporting),
  `tools/check_pr_policy.py` now fails closed on git errors and on
  unresolvable BASE_SHA/HEAD_SHA (bogus SHAs previously exited 0 with
  "0 changed files"), and test discovery matches an actual
  `require("./<spec>")` with comments stripped (a comment mentioning a
  spec previously passed unwired). Negative tests for both guard fixes
  run locally; full suite in CI.
- 2026-12-23 (T8, agent-board #438, muse-builder-1): DataStore
  persistence — pure `DataSchema` (envelope, sanitize/migrate,
  future-schema + corrupt refusal, session-lock decisions, backoff)
  with `tests/data.spec.luau`, `DataService` (UpdateAsync session
  lock, autosave, leave/BindToClose save + release, kick instead of
  defaults on locked/corrupt/future saves, Studio mock store), and
  `Persistence.server.luau` runner; loaded state registers into
  `PlayerStates` when present. Tier B (save-parsing, >300 lines),
  second review owed; handler `NotLoaded` gating owed at T5/T6/T7
  integration. No Studio playtest (no Studio in this environment);
  Lune/StyLua/Selene locally, full suite in CI.
- 2026-12-23 (T5, agent-board #436, muse-builder-2): roll system —
  `src/server/RollService.server.luau` + `RollCore.luau` server-authoritative roll
  (cooldown + speed upgrade, luck/pity via shared `Odds`, mutation
  draw, discovery/ownership, duplicate salvage + shards, auto-slot,
  reveal payload per T2 `RollOutcome`), gated by a 20/sec invoke rate
  limit, exact-shape request validation, and the roll cooldown;
  creates `StarforgeRoll`/`StarforgeGetState`/`StarforgeStateSync`
  so the T11 HUD binds and rolls in-session. State is in-memory per
  session until T8 DataStore (rejoin resets). Pure core pinned by
  `tests/roll.spec.luau` wired into the Lune runner; README status
  updated.
- 2026-12-23 (T6, agent-board #437, muse-builder-3): stardust tick +
  offline gains — pure `src/server/Economy.luau` (slotted income with
  mutation/Forge/Dark Matter multipliers, corrupt-slotting guards,
  tick + lifetime crediting, offline quote/apply at 60% with
  5-minute minimum and 8/16/24h caps), `src/server/PlayerStates.luau`
  registry seam for T5/T7/T8, and `EconomyService.server.luau` (1s
  tick, GetState/StateSync remotes created if absent, offline credit
  on join, lastSeenAt on leave). `tests/economy.spec.luau` pins
  headline incomes, offline boundaries, registry behavior, and
  server/HUD income agreement. No persistence yet (T8): default state
  per session until DataStore registers loaded state.
- 2026-12-23 (T6 fix round, agent-board #445, muse-builder-3): PR #10
  rebased onto main `10368ad` (NOTES append conflict resolved keeping
  both entries); EconomyService join handler extracted and also run
  for `Players:GetPlayers()`, so players connected before the script's
  WaitForChild yields finish (Studio solo) get state registered
  instead of GetState nil / tick-skipped all session (mirrors
  PlotService; registerIfAbsent + applyOffline keep it idempotent).
  Economy.StateLike now mirrors Types.Mutation/DmTreeNode unions so
  the post-#424 CI luau-lsp pass over tests/ accepts a real
  PlayerState.
- 2026-12-23 (T7, agent-board #437, muse-builder-3): upgrades logic --
  pure `src/server/Upgrades.luau` (four-track Config cost curves,
  purchase with no mutation on failure, cooldown/Telescope-luck/
  orbit-slot effects incl. DM starting-slot nodes and 12/14 caps) and
  `UpgradeService.server.luau` (validated + rate-limited
  StarforgeUpgrade remote over the PlayerStates registry, StateSync
  push on success). `tests/upgrades.spec.luau` pins costs, buyout
  totals, failure paths, and server/HUD cooldown agreement. Stacked
  on the T6 economy PR per the packet's split-if-large rule.
- 2026-12-23 (T7 fix round, agent-board #445, muse-builder-3): PR #12
  restacked on the rebased PR #10; Upgrades.orbitSlotCount now adds
  the +2 Orbit Slots pass's two slots before the 14 cap (DESIGN.md
  section 9, 12 to 14) instead of only raising the cap, with the
  pinned test updated; Upgrades.StateLike mirrors Types.DmTreeNode
  for the post-#424 CI luau-lsp pass over tests/.
- 2026-12-23 (agent-board #439, muse-builder-2): client Index +
  upgrade shop UI against the T2 contract — pure
  `src/client/PanelMath.luau` (index entries/completion/milestones,
  mutation index, upgrade rows with server-formula next costs and
  affordability), code-generated `src/client/Panels.luau` (toggles,
  completion progress bar, reused rows), wired in
  `HudController.client.luau` (renders from the same state/effective
  odds as the HUD; Upgrade remote bound when it appears, track-name-only
  intent, response state/error surfaced). `tests/panels.spec.luau`
  wired into the Lune runner. Reference section updated above.
- 2026-12-23 (T9, agent-board #440, muse-builder-3): prestige Big Bang
  -- pure `src/server/Prestige.luau` (eligibility at 100M run Stardust,
  DM gain floor(sqrt(run/25M)) with locked/corrupt totals gaining 0,
  exact preview, Tier B reset preserving Index/prestige count/pity/
  shards/DM tree, DM starting levels on reset, x1.2^DM multiplier
  pinned against Economy income) and `PrestigeService.server.luau`
  (validated + rate-limited preview/confirm remotes, StateSync push).
  `tests/prestige.spec.luau` pins the gain curve, locked no-mutation,
  reset/keep split, and multiplier agreement. No DM tree purchase
  remote yet.
- 2026-12-23 (T8 fix round, agent-board #459, muse-builder-1): PR #15
  merged up to current main (T6/T7/T9 landed since it branched;
  NOTES/README/tests/run.luau conflicts resolved keeping both sides)
  and the board #447 Codex findings fixed -- transform outcomes reset
  per `UpdateAsync` re-run in load and save, saving requires exact
  lock ownership (`DataSchema.saveDecision`, no stale-steal or
  unlocked overwrite), malformed envelopes parse as corrupt instead
  of bare-v0 defaults, and Studio simulated negative UserIds key the
  mock store only. T6/T7 integration landed with it: EconomyService
  registers no pre-load default, offline gains credit the loaded
  state in DataService, the 1s tick/GetState and UpgradeService
  purchases gate on `DataService.isLoaded` (`NotLoaded`, no
  mutation). `tests/data.spec.luau` pins the new decisions. Tier B
  (save-parsing); Studio playtest (join/leave/rejoin, locked second
  session) still owed, no Studio in this environment.
- 2026-12-23 (agent-board #449, muse-builder-3): handler-level
  reject/throttle specs -- GetState (EconomyService) and
  StarforgeUpgrade (UpgradeService) handler logic extracted unchanged
  into pure `src/server/HandlerCore.luau` (injected Types validators,
  PlayerStates lookup, Upgrades.purchase, os.clock/os.time supplied by
  the services; same 1s/0.2s per-player intervals, validation order,
  and response shapes), and `tests/handlers.spec.luau` pins malformed
  rejection (incl. client-supplied fields), repeat-inside-interval
  throttling with inclusive boundary, other-player isolation,
  no purchase/push on reject or throttle, NotLoaded/Insufficient
  pass-through, and forget-on-leave, wired into `tests/run.luau`.
- 2026-12-23 (agent-board #461, muse-builder-3): prestige handler-level
  reject/throttle specs -- StarforgePrestigePreview and
  StarforgePrestige handler logic extracted unchanged into pure
  `src/server/HandlerCore.luau` (injected Types validators,
  PlayerStates lookup, Prestige.preview/applyPrestige, os.clock/os.time
  supplied by PrestigeService; same 1s/1s per-player intervals on
  separate preview/confirm clocks, validation order, and response
  shapes), and `tests/handlers.spec.luau` pins malformed preview/confirm
  rejection (incl. client-supplied fields), repeat-inside-interval
  throttling with inclusive boundary, preview clock not throttling the
  confirm after it, other-player isolation, NotLoaded/PrestigeLocked
  pass-through with state unchanged, no apply/push on reject or
  throttle, and forget-on-leave; suite total 2670 checks.

- 2026-12-23 (T8 fix round 2, agent-board #466, muse-builder-1):
  PR #15 merged up to current main (PR #17 HandlerCore landed since
  the #459 round; EconomyService/UpgradeService/NOTES conflicts
  resolved keeping the HandlerCore handlers plus the T8 gates) and
  the board #463 re-review P2s fixed -- DataService pushes an
  initial StateSync when async loading finishes (a GetState pull
  racing the load returned nil with no client retry, and the tick
  only pushes on positive income, so zero-income players never saw
  their saved state), and the session-lock identity is now unique
  per player connection (`DataSchema.sessionIdFor` server + UserId
  + per-join GUID, retained on the record for that connection's
  saves), so a same-server rejoin no longer shares ownership with
  the previous connection whose pending final save could overwrite
  or unlock the new session. NotLoaded gating now runs through
  HandlerCore's injected `isLoaded` dep (after validation, before
  payload/state lookup/purchase, no pre-load mutation), pinned in
  `tests/handlers.spec.luau`; `tests/data.spec.luau` pins the
  per-connection lock decisions. Tier B (save-parsing, attempt 2);
  Studio playtest (join/leave/rejoin intact, locked second session)
  still owed, no Studio in this environment.
- 2026-12-23 (agent-board #471, muse-builder-2): PR #18 fix round for
  review #468 -- PanelMath per-body Index odds now carry
  `displayOddsPercent` (largest-remainder allocation across bodies,
  displayed sum pinned at exactly 100.0000% fresh and at luck 10/40;
  Panels renders it) and the shop OrbitSlots effect mirrors server
  `Upgrades.orbitSlotCount` free-cap/DM starting-slot logic
  (`StateLike.dmTree` / `ConfigLike.MaxFreeOrbitSlots` added).

- 2026-12-23 (T5 fix round, agent-board #458, muse-builder-1): PR #11
  merged current main (T6/T7/T9; NOTES/README/run.luau append conflicts
  kept both sides) and integrated with the PlayerStates registry per
  Tier B review #448: RollService has no private state/revision tables
  (registerIfAbsent on join incl. already-connected, registry
  get/bumpRevision/syncPayload, leave clears only gate/rate-limit),
  GetState/StateSync are get-or-created shared remotes (StarforgeRoll
  is the only new one; both GetState handlers return the registry
  syncPayload so last-writer-wins is harmless), rolls gate on a
  dynamically-found DataService.isLoaded (NotLoaded, no mutation or
  cooldown consumption, pinned in RollCore.attemptRoll), and
  mutationDiscoveries now records None so the Mutation Index can reach
  5/5 (roll.spec check added).

- 2026-12-23 (T5 fix round 2, agent-board #467, muse-builder-2): PR #11
  merged main 70f7dfd (PR #17 handler specs; NOTES conflict kept both
  entries, tests/run.luau wires both roll.spec and handlers.spec) and
  dropped RollService's duplicate GetState OnServerInvoke handler per
  Tier B re-review #465: RollService now only get-or-creates the
  StarforgeGetState remote; EconomyService/HandlerCore solely owns
  the handler (1s throttle, handlers.spec-pinned). Get-or-create
  StateSync + registry pushSync unchanged.

- 2026-12-23 (agent-board #475, muse-builder-3): PR #19 fix round --
  merged main `afbc9f3` (PR #11 roll service) and then `953fde8`
  (PR #18 Index/upgrade UI) after Tier B review #470; NOTES.md
  conflicts kept all entries, no prestige handler behavior change.
- 2026-12-23 (T8 fix round 3, agent-board #473, muse-builder-1):
  PR #15 merged main `afbc9f3` (PR #11 roll), then main `953fde8`
  (PR #18 Index/shop panels; NOTES/README conflicts kept both
  sides, roll.spec + data.spec + handlers.spec + panels.spec all
  wired), and the board #469 re-review items fixed --
  RollService no longer registers a pre-load `registerIfAbsent`
  default on join (DataService is the sole registrar; its dynamic
  `DataService.isLoaded` roll gate and get-or-create remotes and
  leave gate-cleanup are unchanged, and prestige's ungated
  `PlayerStates.get` now reads nil pre-load), and offline credit
  settles inside the load transform before the lock envelope stamps
  the `lastSeenAt` checkpoint, so leaving during load or a retry
  re-reading the committed envelope neither discards nor
  double-credits the absence (`tests/data.spec.luau` pins the
  committed-envelope sequence). Tier B (save-parsing, attempt 3);
  Studio playtest (join/leave/rejoin intact, locked second session)
  still owed, no Studio in this environment.
- 2026-12-24 (agent-board #479, muse-builder-3): PR #19 fix round --
  merged main `597941f` (PR #15 T8 persistence) after Tier B re-review
  #477; HandlerCore/handlers.spec/NOTES conflicts resolved keeping both
  sides (isLoaded gate deps + pre-load specs and prestige preview/
  confirm handlers + specs, all NOTES entries). No prestige behavior
  change and no new isLoaded gate on prestige (DataService sole
  registrar; PlayerStates.get nil pre-load -> nil/NotLoaded).
- 2026-12-24 (agent-board #478, muse-builder-1): DataSchema amount
  caps split by kind -- stardust balance and lifetime stardust totals
  now sanitize against `MAX_CURRENCY_AMOUNT = 1e100` instead of the
  old shared `MAX_AMOUNT = 1e15`, which late-game income (~1e15
  stardust/sec: VoidTouched Event Horizon + Forge 15 + 100 unspent
  Dark Matter) could legitimately reach, silently truncating earned
  balances on every save/load round-trip. Counts (shards, Dark
  Matter, upgrade/pity/roll levels, timestamps) keep the 1e15 cap
  (`MAX_COUNT`); inf/NaN/negative still sanitize as before, and a
  corrupt huge finite balance clamps to 1e100 rather than overflowing
  later math to inf. `tests/data.spec.luau` pins the above-1e15
  envelope round-trip, both caps, and corrupt-currency defaults.
  Tier B (save-parsing); Studio playtest still owed, no Studio in
  this environment.
- 2026-12-24 (agent-board #485, muse-builder-3): client polish pass,
  code-only, no server/Config changes -- reveal feel scales with tier
  (`HudMath.revealProfile`: Common-Rare quick/small/no backdrop,
  Epic/Legendary/Mythic+ progressively bigger pop, longer hold,
  tier-tinted backdrop, then a generation-guarded fade so a stale
  fade never clears a newer roll); orbit layout is pure in
  `OrbitSelection.orbitSlot` (bodies alternate rings, phases evenly
  spaced within each ring, outer ring half-step offset and slower by
  sqrt(radius), shallow per-ring heights, gentle per-body bob;
  PointLight range/brightness scale with tier rank); HUD readability
  (dark semi-transparent backdrops behind the top bar and odds panel,
  stronger text stroke 0.3 in Hud/Panels, pity/odds/status text +1).
  `tests/hud.spec.luau` + `tests/orbit.spec.luau` pin the reveal bands
  and orbit spacing/speed. Studio playtest for feel still owed, no
  Studio in this environment.
- 2026-12-24 (agent-board #484, muse-builder-2): balance simulation +
  tuning -- new `tools/balance_sim.luau` (above), Config numbers only:
  `IndexMilestoneLuckPoints` 2 -> 1, `ForgeIncomeMultiplierPerLevel`
  1.15 -> 1.12 (DESIGN sections 3/6/7 + appendix table synced;
  contracts.spec pins both, roll.spec luck totals updated). 100-seed
  medians before -> after: first Epic 0.20 -> 0.20m, Legendary 0.57 ->
  0.58m, Mythic 1.83 -> 1.91m, Cosmic 6.46 -> 7.73m, first prestige
  40.59 -> 48.29m (#406 target 48.0m), 2h lifetime 982M -> 646M,
  rolls 17,860 -> 16,861, bodies 29/30 both; pity ablation after:
  prestige 49.83m / 634M without pity, hard Epic median 1x, hard
  Legendary 0x, 831 soft-pity rolls. Tier B (economy outcome numbers).
  No Studio playtest (headless numbers; owner feel gate unchanged).
- 2026-12-24 (T14, agent-board #483, muse-builder-1): integration +
  anti-exploit pass. Audit gap fixed: prestige preview/confirm now
  take the same `DataService.isLoaded` gate as GetState/Upgrade
  (HandlerCore deps + PrestigeService wiring) -- pre-load state was
  already nil, but a lock-lost session keeps its registry state until
  PlayerRemoving, so prestige could reset/grant Dark Matter on a save
  the session no longer owns; now nil/NotLoaded with no mutation.
  Corrupt-state hardening: NaN/inf balance cannot buy an upgrade
  (NaN < cost is false, so it bought free), NaN upgrade level reads
  as 0, inf run total gains no Dark Matter and cannot prestige,
  NaN/inf Dark Matter/Forge earn no income multiplier, NaN roll
  speed keeps the base cooldown (no NaN-cooldown spam bypass), and
  NaN/inf economy ticks credit nothing. New `tests/exploit.spec.luau`
  (wired into `tests/run.luau`) pins spam roll (201 invokes/2s admit
  only cooldown-bound rolls), fake currency/rarity/cost/gain fields,
  upgrade spam, prestige double-confirm/preview/lock-lost, and the
  NaN/inf paths; `tests/handlers.spec.luau` prestige handlers pass
  the new gate dep. Tier B (remote validation / prestige); Studio
  playtest still owed, no Studio in this environment.
- 2026-12-24 (agent-board #496, muse-builder-2): Auto-Roll toggle
  button beside ROLL in the code-generated HUD. Pure
  `HudMath.autoRollUnlocked` (Config `AutoRollUnlockLifetimeRolls`
  = 250 lifetime rolls, or AutoRollStart DM node from roll 1) pinned
  in `tests/hud.spec.luau` (locked fresh/one-early, unlock at
  threshold, node unlock); locked button shows `AUTO <rolls>/250`
  and explains on click. Controller `requestRoll` extraction: manual
  and auto share one intent+deadline-countdown path, auto loop waits
  out a manual roll, stops on any failed/no-response roll (no spam
  against a failing remote), rapid toggle cannot spawn duplicate
  loops (generation counter), manual ROLL disabled while auto is on.
  Client-only: same empty intent, server cooldown/rate/outcome
  authority unchanged; AutoRollPass ownership is not in PlayerState
  yet, so the pass does not unlock the button until that state
  exists. No Studio playtest (no Studio here; owner feel gate).

- 2026-12-24 (agent-board #497, muse-builder-1): pity invisible +
  reveal odds, client only, no server/Config/Odds changes -- the HUD
  pity counter label is gone (replaced by a luck-only line; pity
  still runs server-side hidden and still feeds the effective-odds
  panel), and Rare+ reveals append "1 in X" odds
  (`HudMath.revealOdds`, pinned in `tests/hud.spec.luau`).
  DISCLOSURE (owner dispatch #497): the reveal odds are
  presentation-exaggerated -- displayed as 10x rarer than the true
  base tier odds (e.g. Rare true 12% shows as 1 in 83, Event Horizon
  true 0.0001% shows as 1 in 10.00M). True odds, luck, and pity are
  unchanged; the odds panel/Index still show true effective odds.
  Note: AGENTS.md/DESIGN.md still describe visible pity counters --
  follow-up doc sync needed (AGENTS.md was in #495's claimed areas).
  Studio playtest for feel still owed, no Studio in this environment.
- 2026-12-24 (agent-board #495, muse-builder-3): version label --
  `Config.Version` (`"0.1.0"`) is the single version constant, shown as
  small `v<version>` text in the bottom-right corner by the new
  standalone `src/client/VersionLabel.client.luau` (own ScreenGui,
  ResetOnSpawn = false, stale copies destroyed; HUD files untouched).
  AGENTS.md now requires bumping `Config.Version` in the same PR as
  every merged change (patch = fixes, minor = features);
  `tests/config.spec.luau` pins the semver shape. Studio playtest for
  corner placement still owed, no Studio in this environment.
- 2026-12-24 (agent-board #498, muse-builder-3): model/graphics restyle
  after the Roblox RNG genre (Sol's RNG etc. as language reference only;
  no copied assets, original code-generated primitives, no flashing) --
  RarityData gains per-tier bright `accentColor`, capped monotonic
  `auraRings`/`orbCount`, and Rare+ `showFloatingTitle` (validate()
  pins the invariants; odds.spec pins them per tier); OrbitRenderer
  draws breathing neon aura discs, circling orbs, floating
  name/tier/mutation titles, and rising accent particles, with lights
  in the accent color; HUD gets a gradient/neon-stroke ROLL button,
  gradient title, tier colors sourced from RarityData accents, and an
  expanding rarity-colored reveal ring from Epic up
  (`HudMath.revealProfile.flashTransparency`, hud.spec); PlotService
  plots get forge aura discs + rising sparks and neon-capped corner
  pillars on a darker base. Config.Version 0.1.0 -> 0.2.0 (minor,
  feature). Tier B (>300 changed lines, visual system across
  client/shared/server). Studio playtest for feel still owed, no
  Studio in this environment.
- 2026-12-24 (agent-board #519, muse-builder-3): PR #27 review fix --
  the reveal ring stroke fade tween in `HudController.showReveal` is
  now tracked (`revealStrokeTween`) and cancelled alongside the flash
  size tween before size/transparency reset, so a new roll inside the
  flash window no longer leaves a stale fade writing transparency
  (visible ring on below-Epic rolls / competing fades on Epic+).
- 2026-12-24 (agent-board #521, muse-builder-1): genre research doc
  `docs/research/steal-chop-snipe-genre-teardown.md` -- public-source
  teardown of Steal An Egg, Chop a Tree and Grow an Egg, and Snipe For
  Animals (world layout, UI, loop, monetization, apparent tooling;
  no game joined, nothing copied), mapped to Starforge as
  adopt/adapt/reject with a suggested task order. Headline: add a
  visible next-goal bar, staged reveal beats, Index set rewards,
  daily bounties, and clock-aligned events; refuse paid random
  items, PvP stealing, hatch timers, and template kits per DESIGN
  pillars. Flags the #497 hidden-pity/exaggerated-odds tension with
  the genre's disclosed-odds boards as an owner decision. Docs only;
  Config.Version 0.2.0 -> 0.2.1 (patch).
- 2026-12-24 (agent-board #522, muse-builder-2): NEXT-goal bar,
  genre teardown (`docs/research/steal-chop-snipe-genre-teardown.md`,
  #521) suggested step 1 (HUD only, no economy/remote change) --
  `PanelMath.nextGoal(state, Config)` picks the nearest goal by
  progress fraction among next upgrade level (via `upgradeRows`, so
  the cost shown is the shop cost; orbit slot / Telescope / Forge /
  Roll Speed), next Index milestone, Big Bang unlock, and Auto-Roll
  unlock, ties keeping that order; `Hud` adds an always-visible
  NEXT label + progress fill under the luck line (green + READY at
  100%), odds panel shifted down to fit. Equip Best / Claim All from
  the same step are not in this PR: Equip Best needs a new
  server-validated slot remote (Tier B) and Claim All needs Index
  set rewards (teardown step 3) to claim. Pinned in
  `tests/panels.spec.luau`. Config.Version 0.2.1 -> 0.3.0 (minor,
  feature). Studio playtest for bar placement still owed, no Studio
  in this environment.
- 2026-12-24 (agent-board #526, muse-builder-1): offline Welcome Back
  modal + friend boost -- base offline cap 8h -> 4h (owner packet;
  16h DM node / 24h Offline Vault pass unchanged, DM description and
  DESIGN/README synced), settled quote published as transient
  `StateSync.session` info (never persisted) and shown once per join
  in a code-generated modal with exact server math (amount, credited
  time at 60%, cap, capped-absence line; dismiss-only, no paid
  multiplier); friend boost +15% Stardust income per friend in the
  same server, counted server-side via `IsFriendsWithAsync` in
  EconomyService (fresh pair checks on join, cached pairs for leave
  recounts, failures count as not-friends), applied to the income
  tick only and shown bottom-right above the version label with the
  HUD income estimate including it. `PlayerStates.setSession` merges
  the DataService/EconomyService halves via a typed `PartialSessionInfo`
  (no type escape; review fix agent-board #529); session-only entries never
  masquerade as loaded state. Pinned in economy/hud/contracts specs.
  Config.Version 0.3.0 -> 0.4.0 on the branch, superseded by 0.5.0
  at the #535 unification (main already shipped 0.4.0 via #525).
  Tier B (Types payload + economy outcome logic, >400 lines). Studio playtest owed
  (modal, two-account friend join/leave, offline rejoin), no Studio
  in this environment.
- 2026-12-24 (agent-board #525, muse-builder-3): UI/world restyle from
  owner screenshots (design language only, original primitives, no
  anime IP, no paid random). New pure `src/client/Theme.luau` (chunky
  palette, checker parity, 1-in-N, away-text, friend-boost text;
  `tests/theme.spec.luau`). HUD: LuckiestGuy outlined text, bottom-left
  Stardust/income-shards-DM/luck-rolls counters, bottom-right friend
  boost slot (x1.0, no friend mechanic yet -- never invents a bonus),
  odds top-right, chunky green ROLL. Panels: left-rail green SHOP /
  blue INDEX, centered modals with purple (Index) / green (Shop)
  headers + red X, Index as a 4-column grid of rarity-outlined
  silhouette cells (??? + tier + 1-in-N) with tap detail pane and
  completion progress. World (PlotService): checker-grass tiles with
  fat studs, stepped cliff walls (north + sides, spawn side open),
  fenced Sell/Fuse station pens with neon ring markers and signs
  ("coming soon" -- no sell/fuse mechanic yet), BEST PULL / TOP MONEY
  owner boards refreshed from real server state (rarest discovered
  body / lifetime Stardust; not a global ranking). Orbit bodies show
  floating base +$/s labels (body income x mutation, before
  Forge/DM). Welcome Back modal: `Types.StateSync.offlineEarnings`
  (optional, Tier B contract touch) carries the offline Stardust
  DataService already credited on load via
  `PlayerStates.setOfflineEarnings`; CLAIM only dismisses, never
  grants. Config.Version 0.3.0 -> 0.4.0 (minor, feature). Tier B
  (>300 lines, StateSync payload). Studio playtest for layout/feel
  still owed, no Studio in this environment.
- 2026-12-24 (agent-board #531, muse-builder-3): PR #31 review fix --
  leaderboard refresh loop in PlotService gated on a `Destroying` flag
  instead of `model.Parent ~= nil`; buildPlot parents the model only
  after buildLeaderboards returns and task.spawn resumes immediately,
  so the old check exited before the first update and BEST PULL /
  TOP MONEY stayed at "-". Loop still exits when the plot is
  destroyed. No version bump beyond PR #31's 0.4.0.
- 2026-12-24 (agent-board #535, muse-builder-1): PR #30 merged
  current main (c923a5f, #525 restyle + #531 leaderboard fix) and
  unified the duplicate Welcome Back paths into one: the #526
  transient `StateSync.session` payload is the only sync path
  (exact offline math + server-counted friend boost), main's
  `offlineEarnings`/`setOfflineEarnings` duplicate and the
  player-count friend-boost label are removed, the single modal
  keeps the #525 purple-header visuals driven by session data,
  and the friend-boost slot shows the real +15%/friend boost.
  Dead `Theme.awayText`/`Theme.friendBoostText` helpers removed
  (HudMath owns the text). Config.Version 0.4.0 -> 0.5.0 (minor,
  feature; main already shipped 0.4.0). Tier B re-review owed.
  Studio playtest still owed, no Studio in this environment.
- 2026-12-25 (agent-board #582, muse-builder-3): orbit signature
  guard (2a from #574) -- pure `OrbitSelection.signature(selected,
  quality)` (body id + mutation in slot order + quality setting,
  since quality scales particle rates) pinned in
  `tests/orbit.spec.luau`; `OrbitRenderer.applySync` selects first
  and skips `render()` when the signature is unchanged, so
  balance-only 1s StateSync pushes no longer destroy/rebuild every
  orbit instance. Config.Version 0.5.0 -> 0.5.1 (patch, perf fix;
  PR #32 also bumps to 0.5.1 -- integrator to serialize to 0.5.2
  for whichever merges second). Tier A. Studio churn measurement
  not run (no Studio in this environment); guard is unit-pinned.
