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
  `src/shared` -> `ReplicatedStorage` (modules at root: Config,
  ForgeMath, Odds, PlotLayout, RarityData, Remotes, SellFuse, Types). The HUD controller/modules
  live in `src/client` (StarterPlayerScripts, persistent across respawn;
  code-generated UI parented to PlayerGui at runtime,
  ResetOnSpawn = false).
- Remotes contract: `src/shared/Remotes.luau`; server creates the
  RemoteFunction/RemoteEvent instances in ReplicatedStorage (names listed
  in `Remotes.FunctionNames`/`EventNames`), clients wait for them. T2
  (agent-board #413) defined the full contract: `StarforgeRoll`,
  `StarforgeUpgrade`, `StarforgePrestigePreview`, `StarforgePrestige`,
  `StarforgeGetState`, `StarforgeDmTree`, `StarforgeCraft`,
  `StarforgeSell`, `StarforgeFuse` (#634)
  (RemoteFunctions) +
  `StarforgeStateSync`
  (RemoteEvent push), plus the scaffold `StarforgePing`. Payload shapes
  are the exported types in `src/shared/Types.luau`; handlers must run
  the `Types.is*Request` validators on untrusted arguments first
  (exact shape, known enum, no client-supplied amounts/rarities) and
  rate-limit (the ping handler already rate-limits to one accepted ping
  per second per player, board #411; the placeholder HUD is reused on
  respawn instead of stacking copies). Changes to Remotes/Types payloads
  are Tier B review. Server services get-or-create their remotes through
  the one `src/server/RemoteFactory.luau` (#586, cleanup 7a; server-only,
  never `src/shared`), and clients validate GetState/StateSync payloads
  through the pure `Types.isStateSync` guard before rendering (#586,
  cleanup 7b; exact shape, malformed pushes ignored, pinned in
  `tests/contracts.spec.luau`).
- Player state: `Types.PlayerState` schema v2 (`Types.SchemaVersion`,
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
  lives in Config and is bumped every merged change; it is not
  restated here so this file cannot go stale on it (#586).
  `validate()` returns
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
  hitting their tier — never by prestige, events, or logout. Pity
  counters are hidden from the player (owner #497, confirmed #574
  option B, 2026-12-25); the Index always shows players the true
  base/effective odds (odds panel Studio-only, #633 below) including the timing strike's conditional
  bonus as a no-bonus -> perfect-strike (+5 luck) range
  (`Odds.strikeOddsRange`, #619; both columns sum to exactly
  100.0000, in-between strikes scale between), while the Rare+
  reveal "1 in X"
  (`HudMath.revealOdds`) is presentation-exaggerated 10x rarer than
  the true base tier odds, display-only.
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
  World sign text (#605) is anchored to its board: SELL/FUSE signs
  are SurfaceGuis on the board part's own faces (heading band above
  entry band, geometry pure in `PlotLayout.StationSignBoard`,
  pixels per stud capped), and the owner nameplate is a stud-sized,
  distance-capped BillboardGui adorning the forge core -- no
  pixel-sized billboards, so sign text scales with distance and
  does not overlap from spawn (`tests/plot.spec.luau` pins the
  geometry).
- Sell / fuse (#634): pure shared `src/shared/SellFuse.luau` (client
  previews + server validation, Odds pattern) over existing
  PlayerState fields (no schema change). Sell = 180s of body income
  incl. best mutation (`Config.SellIncomeSeconds`), balance-only
  credit (never lifetime totals), Index kept, freed slot backfills
  strongest spare; two-step client confirm for Rare+/mutated
  (`SellConfirmMinTierIndex` 2). Fuse = 3 distinct same-tier owned
  bodies -> first unowned next-tier body (all-owned: strongest
  input's roster position, duplicate conversion), highest mutation
  carries, Cosmic highest input (Singularity/Event Horizon never
  fuse up). `SellFuseService.server.luau` owns
  `StarforgeSell`/`StarforgeFuse` via HandlerCore handlers (1s
  throttle, loaded gate, forge gate: `ForgeState` lock stamped by
  RollService from slider window + animation lock, or a live
  `ForgeAnimation.isForging` session). Client: SELL/FUSE rail
  toggles open one Panels panel (owned-body rows from
  `PanelMath.sellFuseRows`, exact value/preview, armed confirms);
  switching SELL/FUSE mode re-renders rows/action synchronously and
  clears any armed confirm, so the displayed action always matches
  the dispatched operation (#666); pad signs name the actions.
  Pinned in `tests/sellfuse.spec.luau`
  + contracts headline numbers.
- Orbit display (T10): `src/client/OrbitRenderer.client.luau` renders
  server state only (GetState/StateSync, bound when handlers land);
  visual params come from `src/shared/RarityData.luau` so renderer and
  Index cannot diverge; selection and ring layout (`orbitSlot`:
  alternate rings, even in-ring phases, outer rings offset + slower
  by sqrt(radius)) are pure in `src/client/OrbitSelection.luau`
  (#485). `OrbitSelection.signature(selected, quality)` (body id +
  mutation in slot order + quality, #582) guards `applySync`:
  balance-only StateSync pushes skip the full orbit rebuild.
  The orbit anchors to the assigned plot (#583): OrbitRenderer reads
  the player's `PlotSlot` attribute, matches the model under
  `Workspace/StarforgePlots` by `SlotIndex` + `OwnerUserId` (pure
  `OrbitSelection.plotCentre`, so a reused slot owned by someone else
  never anchors), and centres on its `CenterX`/`CenterZ` at
  `PlotBaseTopYStuds + PlotOrbitHeightStuds`; re-resolved on
  `PlotSlot` change and respawn, spawn position only as a
  pre-assignment fallback.
- HUD odds (T11): base -> effective -> perfect-strike odds in
  `src/client/HudController.client.luau` come from
  `src/shared/Odds.luau` `effectiveOdds`/`strikeOddsRange`
  displayPercent (exact 100.0000 sum per column, #619),
  EpicPity40 via `HudMath.epicHardPityRolls`;
  HudMath keeps luck points/income/cooldown/format plus the
  tier-scaled reveal profile (#485); HUD labels sit on dark
  backdrops for readability over bright plots. The
  controller runs once from StarterPlayerScripts so its wiring
  survives respawn with the ResetOnSpawn = false HUD (#431); the
  roll cooldown countdown is deadline-based
  (`HudMath.cooldownRemaining`); rolling is manual only
  (agent-board #607 removed the AUTO toggle/loop, its lifetime-roll
  unlock, the DM node, and the pass -- ROLL is centred and widened
  into the freed space, `requestRoll` fires only on a player press),
  and Binary companion separation
  scales with both radii (`OrbitSelection.companionSeparation`).
- Odds panel + planet labels (#633): audit found the odds panel was
  visible to every player (no Studio/dev/owner gate in Hud/HudController);
  it is now a Studio-only dev window (`HudMath.oddsPanelVisible(
  RunService:IsStudio())` passed to `Hud.build`, backdrop Visible
  gated; panel text still computed in Studio). Players still get
  true odds in the Index (base + effective range in the detail
  pane, #649) and the Rare+ reveal line (separate surfaces).
  Planet floating labels show the stardust
  amount only (`HudMath.planetStardustLabel`, "+3 stardust", no
  /s or per-second wording); income mechanics and the HUD +N/sec
  total are unchanged. BEST PULL / TOP MONEY world boards were
  deleted entirely (PlotService buildLeaderboards + refresh loop,
  `PlotLayout.LeaderboardBoard`, docs references); SELL/FUSE signs
  and the nameplate stay. Pinned in tests/hud.spec.luau +
  tests/plot.spec.luau.
- Persistence (T8): `src/server/DataSchema.luau` is the pure save
  layer (envelope `{schemaVersion, sessionId, lockedAt, savedAt,
  state}` in DataStore `StarforgePlayerData_v1`, key `player_<userId>`;
  field-by-field sanitize, v0/v1 migration (v1's removed auto-roll
  setting/node drop on load, node refunded 2 DM, #607), future-schema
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
  Friend boost is +15% Stardust income per friend in the same server,
  capped at +50% total (#635; `Config.FriendBoostPercentPerFriend` /
  `Config.FriendBoostMaxPercent`, `Economy.friendBoostPercent` / tick
  multiplier; tick only -- never odds/luck/pity, salvage, or offline,
  so no friend boost on offline gains): EconomyService counts from
  the roster via `IsFriendsWithAsync` (pairs re-checked fresh for a
  joining player, cached by UserId pair for leave recounts; API
  failure / Studio simulated players count as not-friends) through
  the pure `Economy.countFriendsInServer` (self/duplicates/invalid
  ids and non-friends/alts in the server add nothing; no client
  input exists on this path), publishes count/percent in session
  info on change, and the HUD renders it bottom-right above the
  version label (`HudMath.friendBoostText`, invite wording only at
  +0%) with the income estimate including the boost. No paid
  10x/offline doubler, ever.
  Studio playtest owed: modal placement/dismiss, two-account friend
  boost join/leave, offline rejoin after 5+ min.
- Index + upgrade shop (agent-board #439): code-generated panels in
  `src/client/Panels.luau` (INDEX/UPGRADES toggles, one panel open at a
  time, rows created once and reused across StateSync pushes), pure
  display math in `src/client/PanelMath.luau` (Config/state injected
  like HudMath; `tests/panels.spec.luau` pins it). Index shows
  completion % + progress bar + milestones, undiscovered bodies as
  "???" with tier + true base per-body odds beside the current
  effective odds as a no-bonus -> perfect-strike range (base tier
  percents from `Odds.effectiveOdds(0, no pity)`, effective from
  `Odds.strikeOddsRange`, each split evenly across the tier's
  bodies, #619/#649; cells show the 1-in-N range, the detail pane
  base + both effective percents -- the player-facing base
  disclosure since the odds panel went Studio-only, #633;
  `displayBaseOddsPercent` / `displayOddsPercent` /
  `displayMaxBonusOddsPercent` allocate 4-decimal rounding residuals
  across body entries by largest remainder, like `Odds`
  displayPercent, so each displayed per-body column sums to exactly
  100.0000% -- #471),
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
- UI style spec (agent-board #723, style pass 1/5 vs reference
  video; passes 2-5 #724-#727): `src/client/Theme.luau` is the
  single palette + pure helpers (`rarityCard`, `sectionDivider`,
  `buttonFill`, pinned in `tests/theme.spec.luau`). Left rail:
  one saturated color per toggle (SHOP green/INDEX blue/DM TREE
  purple/SELL orange/FUSE pink), white icon badge + bold outlined
  label, red notify dot (SHOP = an upgrade is affordable, set in
  `Panels.renderUpgrades`). Bottom-left stats have NO panel
  (transparent group, big outlined Stardust, small +/s under);
  top-center pill title; panels dark charcoal (`PanelBody`) with
  bright green header + red X; Index cards rarity-tinted, detail
  pane dark navy (`TooltipNavy`) with rarity-tinted text; buttons
  green primary / pink secondary / grey inert (`DisabledGrey`,
  never PanelBody) / red armed-confirm; "-- SECTION --" list
  dividers. Style only: no copied assets, no reference gameplay,
  labels/odds/version placement unchanged. Brainrot style pass
  1/3 (agent-board #805, style facts only from the owner-supplied
  uncopylocked place; no code/assets/text/mechanics copied):
  FredokaOne display font everywhere in HUD/panels/version
  (SourceSansBold gain popups; Studio odds panel keeps Code for
  column alignment), thick dark UIStroke (4-5px) + white-to-grey
  UIGradient shading (Theme.gradientStops; multiplies the fill so
  dynamic state colours survive) on left-rail toggles, panels +
  headers + red X, Index/row cards, FORGE, SELL/FUSE action and
  craft buttons; Index card fills are the spec rarity palette
  mapped to the 9 tiers (Theme.rarityCard; yellow/red/magenta
  darkened for white-text contrast, card stroke now dark instead
  of tier-tinted), mutation line uses the spec hot-pink accent
  (Theme.mutationAccent). Reveal/odds tier colours still come
  from RarityData accents (shared with orbit/world, pass 2/3
  territory). Panel Title+X+scrolling card-grid layout already
  matched the spec and is unchanged.
- World style spec (agent-board #724, style pass 2/5 vs reference
  video; passes 3-5 #725-#727): `PlotService` pins bright midday
  Lighting (ClockTime 13, saturated flat look) and builds, per
  plot: saturated lime checker grass with fat studs outside a
  light stone checker tile floor (48x48, grass studs skipped
  inside it), tan studded path cross (spawn->forge->cliffs plus
  the SELL/FUSE station row), wooden post-rail perimeter fence at
  +/-27 studs with a south entrance gap on the spawn path
  (visual only, like the station pens; cliffs still behind it),
  red pitched stall roofs + cream counter fronts on SELL/FUSE,
  dark navy sign boards with white heading / accent entry / red
  strip under (board-anchored SurfaceGuis unchanged, #605),
  glowing yellow pedestal disc under a light stone forge plinth,
  purple banner nameplate with white outlined text, and blocky
  crystal/rock prop clusters colour-accented per corner
  (pink/grape/cyan/gold; recolour identity, no zones). Palette
  mirrored in `src/client/Theme.luau` world entries, pinned in
  `tests/theme.spec.luau`. Style only: no copied assets, no
  reference gameplay (no chopping/eggs/mounts/zones/strength/
  stealing/paid boosts), layout/sign text/version placement and
  gameplay/economy unchanged.
- Animation/feedback style spec (agent-board #725, style pass 3/5
  vs reference video; passes 4-5 #726-#727): pure profiles --
  `ForgeMath.impactProfile(tierIndex)` (chunk/spark counts grow
  with tier, hard-capped 14/32, planet pop overshoot, settle
  inside a strike pause; forge.spec), `HudMath.popupProfile`/
  `gainPopupText` (6-label pool, rise/fade; hud.spec), Theme
  motion scales (hover 1.05 / press 0.94, panel pop from 0.92;
  theme.spec). Server `ForgeAnimation` builds the chunk pool +
  one Rate=0 spark emitter per session, bursts them in tier
  accent colour on each hit and pops/settles the anvil planet,
  all destroyed/cancelled with the session. Client: pooled gain
  popups (duplicate Stardust/shards, strike luck, sell/fuse --
  server numbers only), big floating tier-coloured rarity word
  over the reveal (rarity-word/popup UIStroke refs retained in
  HudRefs and faded/restored with the text, #746 -- UIStroke
  transparency is independent of TextTransparency), forge-panel planet pop, panel open/close
  UIScale pop (intended state in PanelOpen attribute, generation-
  guarded close), hover/press juice on rail/close/action/craft/
  FORGE/CLAIM buttons. Style only: no copied assets/animations,
  slider/luck/server logic and tier pauses unchanged, no constant
  income popups (1s tick would spam; orbit +N labels stay).
- Style pass 4/5 spec (agent-board #726, fresh-eyes check of
  passes 1-3 vs reference video; pass 5 #727 below): ranked
  gaps were letter-glyph rail icons, Lighting-only sky, and low
  stud density. Fixed: rail badges are drawn shape icons
  (Theme.iconShapes pure descriptors -- shop bag, index book,
  DM gem, sell coin, fuse merging bodies -- rendered as frames
  in Panels.makeToggle, pinned in theme.spec); chunky white
  primitive clouds (PlotService buildClouds, once, shared,
  visual only, Theme.CloudWhite mirrored); grass studs 2x2 per
  tile and path studs every 3 studs. Deferred to pass 5: hover
  tooltip (tap detail pane exists, touch-first), stone-floor
  studs (part count/feet), chunk physics bounce/trails, top
  pill icon buttons (no features to attach), zone recolouring
  (by design, no zones). Style only; gameplay/economy/odds/
  labels/version placement unchanged.
- Style pass 5/5 spec (agent-board #727, final check vs
  reference video; completes passes 1-5 #723-#727): Index hover
  tooltip -- hovering a cell previews its detail (rarity-tinted
  text on the navy pane, reference 12:22) without selecting it,
  leaving restores the tapped cell, craft still acts on the
  tapped cell only, touch keeps tap-to-select, and the preview
  survives StateSync re-renders. Panel text now fits its frame
  like the HUD (#604 rule extended: wrap + TextScaled capped at
  design size, floor 8, Theme.fittedTextSizeRange pinned in
  theme.spec) on labels, rail toggles, close X, Index cells and
  shop/DM/sell-fuse rows/action/craft buttons, so narrow aspects
  shrink text instead of clipping it. One-palette sweep: the
  last hardcoded client colours (title gradient, forge
  track/zone/anvil/hammer/idle planet, gain popups, version
  label) are Theme entries; title ends match the Cosmic/Epic
  rarity accents and the idle planet the Common body colour.
  Accepted remaining differences (final): no zone recolouring
  or top pill icon buttons (no such starforge features; adding
  them would mimic reference gameplay), no stone-floor studs
  (part count under feet; grass/path studs already dense), no
  chunk physics bounce or glow trails (pooled tween-settle
  chunks keep the perf cap; no movement mechanic to trail), no
  constant income popups (1s tick spam), letter-free drawn
  icons instead of copied art. Style only; gameplay/economy/
  odds/timing/labels/version placement unchanged.
- Owner assets (agent-board #784, asset pass 1/3 vs reference
  video; #785 pass 2/3 placement/composition, #786 pass 3/3): the only external
  assets are the eight owner-supplied Creator Store IDs in
  `src/shared/AssetConfig.luau` (verified name/type/creator/price,
  video element, placements, primitive fallback; pinned in
  `tests/assets.spec.luau`; this section + that table are the
  final asset log). `src/server/AssetLoader.luau` loads each
  enabled asset once per server via InsertService:LoadAsset in
  pcall (concurrent plots wait for the one load), destroys every
  Script/LocalScript/ModuleScript (plus prompts/GUIs/sounds/
  lights/emitters/explosions/spawn locations/seats/movers/
  joints/constraints/force fields) before parenting, anchors
  parts non-colliding/non-query, clamps scale, enforces per-prop
  (300) and per-plot (16 placements, 1800 descendants) budgets,
  and clones per plot inside the fence; any failure -- load
  error, script-only/empty prop, oversized prop, placement
  error -- leaves the v0.16.0 primitive dressing untouched,
  warns at most once per asset, and never blocks spawn.
  Pass 2/3 (#785, v0.17.1): pickProps unwraps single-child
  Folder/Model pack wrappers (only when the inner container holds
  2+ props, so a lone prop is never dismantled); placeProp treats
  ScaleTo as absolute (factors in model:GetScale()) and caps each
  placement's footprint (maxFootprintStuds) as well as its height;
  placements moved off the station-pen corner, crystal clusters
  and the south pen-to-fence corridor to frame the entrance,
  north path end, edges and pedestal; validate() pins footprint
  inside the +/-27 fence and clear of the path cross/station
  pens, and the spec pins mirror symmetry. Pass 3/3 (#786,
  v0.17.2, final): explicit `isPack` discriminator (only verified
  packs are picked/unwrapped; a single prop is placed whole,
  closing review #791's Codex P2), Explosion/SpawnLocation/Seat/
  mover/joint stripping incl. prop roots, zone tinting (only
  near-grey placeholder parts blend 35% toward the placement's
  grass/path/stall-roof/pedestal zone colour; saturated authored
  colours and Neon stay exact, pure `AssetConfig.tintForPart`),
  mid-edge nature density + stall-corner dressing (16 placements
  per plot, all mirror-symmetric, validate-clear of paths/pens),
  per-plot descendant budget, warn-once failure paths, and no
  per-clone re-sanitize (template sanitized once at load).
  Placed: Stud Nature Starter Pack 97424713340885 (@Erenderjeager,
  corner/edge nature props), Stud pack V1 128071741625902
  (@Gaelrivera135, contents unverified, small fence props), Studded
  Egg Pack V2 88819831632185 (@6umpk1n, two static pedestal props,
  no egg gameplay). Logged but NOT placed, with reasons in config:
  UIverse Main HUD Kit 111515176976335, Skill Tree Kit
  77441472563864 (STEAL/HATCHING/EGG THIEF), Nametag Kit
  77461106559173, Daily Reward Popup Kit 119058874566751 (all
  @BeePlayz000, script-dependent; existing HUD/DM tree/nameplate/
  popups cover those video elements), and Steal An Egg
  106206596734864 (Muslim Staff; contents unverified, prohibited
  mechanic). Style only; gameplay/economy/odds/timing unchanged.
  If loads fail in Studio the owner may need to own/get the free
  assets or enable free-asset insertion for the experience;
  agents never buy assets.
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
  Timing-slider forge roll (#606): two-phase `beginRoll`/`strikeRoll`
  over `StarforgeRoll` (`Types.isRollRequest` exact `{action}` shape;
  client positions/accuracies/rarities/amounts rejected). Begin
  server-draws the green-zone centre (`ForgeMath.zoneCenterFor`,
  [0.15, 0.85]) and stamps the start; strike scores the marker from
  server elapsed time (`ForgeMath.evaluateStrike`: 1.8s triangle-wave
  period, green half-width 0.09, +5 luck at centre scaling to 0 at
  the edge, 0/no-penalty outside, PERFECT/GREAT/GOOD/MISS, 0.12s
  latency tolerance) and grants exactly once at strike time, before
  the client anvil reveal (one strike per tier Common->final,
  0.75s/strike capped 5.25s total (#632, was 0.45s/3.6s);
  `ForgeMath.tierSequence`/
  `animationSeconds`), so disconnect/reset mid-animation can neither
  lose nor duplicate the grant (StateSync push + DataService
  autosave/save-on-leave). Post-roll lock = max(cooldown, animation),
  enforced server-side. A 6s window timeout completes as a no-bonus
  MISS exactly once (late strike, or RollService's
  `completeExpiredRoll` backstop); a backstop-granted outcome is
  retained in the gate (`timedOutOutcome`, #619) and returned to the
  client's strike invoke for the reveal (consumed once, cleared by a
  newer slider or on leave, never re-granted), so it never surfaces
  as Roll failed/NoPendingRoll. Begin also stamps the start in
  replicated server time (`workspace:GetServerTimeNow()`, returned
  as `slider.startedAtServerTime`, #619) and the client phases the
  displayed marker from that stamp (`ForgeMath.elapsedSeconds`), so
  start-response latency cannot shift the display behind the
  server-scored phase; scoring still uses only the server clock and
  the client sends no position/accuracy. A strike sent within the
  gate's 0.05s minimum invoke interval after start returns
  `RateLimited` with the slider still pending; the client keeps the
  panel up and retries the same intent-only strike (bounded: 0.1s
  wait, 30 retries, `HudMath.strikeRetryDelaySeconds`, #621) so the
  roll is collected instead of granted unseen by the timeout
  backstop. Disconnecting before the
  strike abandons the pending slider with nothing granted. Both phases gate
  in order: loaded check, 20 invokes/sec rate limit, request shape;
  rejections never mutate state, consume the cooldown, or touch a
  pending slider. Client: `Hud` forge panel (vertical slider/green
  zone/marker, anvil/hammer/planet primitives, feedback+tier labels
  inside the frame, #604) + `HudController` strike input
  (click/tap anywhere or space, #632; processed HUD-button input
  never strikes, `ForgeMath.shouldStrike`) and tier-by-tier
  animation ending in the existing `showReveal`. The FORGE button
  (renamed from ROLL, #632; internal roll names unchanged) also
  moves the player's character to the plot anvil
  (`PlotService` ForgeAnvil*/ForgePlanet, `PlotLayout.ForgeAnvil`
  geometry): server `ForgeAnimation` freezes control, equips a
  code-built hammer, and tweens shoulder/hammer joints
  (`ForgeMath.hammerSwingRadians`) once per tier while the anvil
  planet climbs tier colour/size, so other players see the hitting;
  original position/control restore after, and death/disconnect/
  reset mid-forge cleans up (grant already exactly-once at strike
  time, untouched). The freeze zeroes/restores BOTH JumpHeight and
  JumpPower (plus UseJumpPower), so space-strike cannot jump a
  JumpPower-mode character (#639), and playback is session-bound:
  `ForgeAnimation.begin` returns a session id RollService passes to
  `play`/`cancel` (`ForgeMath.forgeSessionCanPlay`, forge.spec-pinned),
  so an ended session never replays -- a retained timeout outcome
  collected after its playback finished is skipped, and a
  replacement character is never teleported/frozen by an old roll. Pinned in `tests/forge.spec.luau`,
  `tests/roll.spec.luau`, `tests/exploit.spec.luau`,
  `tests/contracts.spec.luau`. Every rolled mutation (including None) is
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
  Telescope, Forge, OrbitSlots; rolling is manual only, #607):
  Config cost curves (formula + explicit slot costs),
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
  separate clock, StateSync push on success; DM tree purchases are wired by
  `DmTreeService.server.luau` since #584, below). The preview/confirm
  reject+throttle logic itself is pure in `src/server/HandlerCore.luau`
  (board #461, same seam as #449: injected validators, state lookup,
  Prestige preview/apply, and clocks; separate preview/confirm
  throttles so a preview never rate-limits the confirm after it), so
  `tests/handlers.spec.luau` pins malformed rejection, throttling,
  NotLoaded/locked pass-through with state unchanged, and
  forget-on-leave headless; the service owns only the remote
  instances, server clocks, and the StateSync push.
- Shard crafting (agent-board #585, 3b from #574, DESIGN section 5
  costs owner-confirmed): `src/server/Craft.luau` is the pure craft
  core (chosen missing body, no mutation; unknown id
  InvalidRequest, tiers with no Config craft cost -- Common-Rare
  and Event Horizon -- NotCraftable, owned AlreadyOwned,
  insufficient/NaN/inf shards InsufficientShards, no mutation on
  failure; success deducts, grants ownedBodies {None, timesRolled
  0}, sets the Index discovery, and auto-slots via the exported
  `RollCore.autoSlot` -- same free-slot/replace-weakest rule as a
  roll). Discovered-but-not-owned bodies (post-prestige) craft the
  same as undiscovered ones; undiscovered cells stay "???" in the
  panel until crafted, so the choice is by tier/cost. Wiring:
  `StarforgeCraft` remote (Types.CraftRequest/Response,
  `Types.isCraftRequest` exact shape) behind
  `HandlerCore.newCraftHandler` (validator + isLoaded gate + 0.2s
  throttle) and `CraftService.server.luau`; client craft button in
  the Index panel (Panels/PanelMath.indexEntries craft fields +
  craftConfirmText) with a two-click confirm showing the exact
  shard cost synchronously on first click. Shards stay earned-only,
  never sold (AGENTS.md). Balance sim does not model crafting and
  no numbers changed.
- Balance sim (agent-board #484): `tools/balance_sim.luau` is the headless
  greedy-bot simulation over the real pure modules (RollCore/Economy/
  Upgrades/Prestige + Config; rolls at cooldown, cheapest affordable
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

Last ~15 entries only (agent-board #586); older entries are archived
verbatim in `docs/NOTES-archive-2026-12.md` (not cold-read). When this
section grows past the cap, move the oldest entries to the archive in
the same PR.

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
- 2026-12-25 (agent-board #586, muse-builder-3): cleanups 7a/7b + NOTES
  prune (#574 items 6/7) -- `src/server/RemoteFactory.luau` is the one
  get-or-create for server remotes (Economy/Prestige/Roll/Upgrade copies
  deleted, handler ownership unchanged); pure `Types.isStateSync`
  exact-shape guard validates GetState/StateSync payloads in
  HudController/OrbitRenderer before render (malformed pushes ignored,
  13 new contracts.spec checks); NOTES Recent work capped at ~15 with
  older entries archived verbatim to `docs/NOTES-archive-2026-12.md`,
  stale `Config.Version` restatement dropped from Reference, README
  Status split into per-system bullets. Config.Version 0.5.0 -> 0.5.1
  (patch, cleanup). CI globalTypes checksum pin bumped in the same PR:
  upstream definitions changed after 2026-12-24, so the typecheck step
  failed at the checksum on every PR; local luau-lsp against the new
  definitions is clean. No behavior/mechanics change; Studio playtest
  not run (no Studio here), CI is the verification.
- 2026-12-25 (agent-board #581, muse-builder-1): doc sync for hidden
  pity + exaggerated reveal odds (owner #574 option B) -- AGENTS.md,
  docs/DESIGN.md (pillar 2, section 4 heading/intro, hidden floor),
  README.md, and NOTES.md Reference now state: pity counters hidden
  (mechanic unchanged, server-side, feeds effective odds), Rare+
  reveal "1 in X" presentation-exaggerated 10x rarer than true base
  odds (`HudMath.revealOdds`, display-only), odds panel/Index always
  disclose true base/effective odds summing to exactly 100%. No code
  or mechanics change; Config.Version 0.5.1 -> 0.5.2 (patch, docs).
  Oldest Recent work entry (#485) archived verbatim to
  docs/NOTES-archive-2026-12.md per the ~15-entry cap (#586).
- 2026-12-25 (agent-board #582, muse-builder-3): orbit signature
  guard (2a from #574) -- pure `OrbitSelection.signature(selected,
  quality)` (body id + mutation in slot order + quality setting,
  since quality scales particle rates) pinned in
  `tests/orbit.spec.luau`; `OrbitRenderer.applySync` selects first
  and skips `render()` when the signature is unchanged, so
  balance-only 1s StateSync pushes no longer destroy/rebuild every
  orbit instance. Config.Version 0.5.2 -> 0.5.3 (patch, perf fix;
  merged onto #581/PR #34 main 8c926d8, board #594). Tier A.
  Studio churn measurement not run (no Studio in this
  environment); guard is unit-pinned.
- 2026-12-25 (agent-board #583, muse-builder-3): anchor orbit to
  assigned plot (1A from #574, queued behind #582/PR #33) -- pure
  `OrbitSelection.plotCentre(plots, plotSlot, userId)` matches
  `SlotIndex` + `OwnerUserId` and rejects non-finite centres, pinned
  in `tests/orbit.spec.luau` (assigned centre, slot reused by another
  owner, unassigned/missing/empty, NaN/inf); OrbitRenderer resolves
  `PlotSlot` + plot model `CenterX`/`CenterZ` at orbit height,
  re-resolves on `PlotSlot` change and respawn, spawn position only
  as pre-assignment fallback (first-spawn fixture dropped).
  Config.Version 0.5.3 -> 0.5.4 (patch, correctness fix). Tier A.
  Oldest Recent work entry (#484) archived verbatim per the ~15 cap.
  Studio join/respawn/slot-reuse check not run (no Studio here);
  anchor logic is unit-pinned.
- 2026-12-25 (agent-board #584, muse-builder-1): Dark Matter tree
  purchase (3a, DESIGN section 8 costs owner-confirmed #574) -- new
  `StarforgeDmTree` remote (Types.DmTreePurchaseRequest/Response,
  `InsufficientDarkMatter`), pure `src/server/DmTree.luau` purchase
  (node/rank-cap/cost validation, NaN/inf fail-closed, no mutation on
  failure) behind `HandlerCore.newDmTreeHandler` (validator +
  isLoaded gate + 0.2s throttle) and `DmTreeService.server.luau`;
  client DM TREE panel (Panels/PanelMath.dmTreeRows) lists the 7
  nodes with rank/cost/effect and a two-click confirm showing the
  unspent-DM income multiplier given up (x1.2 each) synchronously on
  the first click (PanelMath.dmConfirmText, board #599 review fix;
  rebased onto main 9d20828 / PR #35, Version 0.5.4 -> 0.6.0). Node effects
  were already read from state.dmTree; full tree costs 20 DM.
  tests/dmtree.spec.luau pins purchase/handler/panel rows.
  Config.Version 0.5.4 -> 0.6.0 (minor, feature). Tier B (new remote /
  economy). Studio playtest owed (no Studio here); CI is the check.
  Oldest Recent work entry (#483) archived verbatim per the cap.
- 2026-12-25 (agent-board #585, muse-builder-2): shard crafting
  (3b, DESIGN section 5 costs owner-confirmed #574; queued behind
  #584/PR #36, resumed on its merge) -- new `StarforgeCraft` remote
  (Types.CraftRequest/Response, InsufficientShards / AlreadyOwned /
  NotCraftable), pure `src/server/Craft.luau` (chosen missing body,
  no mutation, NaN/inf fail-closed, no mutation on failure, Index
  discovery set, auto-slot via exported `RollCore.autoSlot`)
  behind `HandlerCore.newCraftHandler` (validator + isLoaded gate
  + 0.2s throttle) and `CraftService.server.luau`; client craft
  button in the Index panel (PanelMath craft fields/confirm text)
  with two-click confirm showing the exact shard cost. Costs:
  Epic 20 / Legendary 60 / Mythic 200 / Cosmic 800 / Singularity
  5,000; Event Horizon + Common-Rare not craftable.
  tests/craft.spec.luau pins craft/handler/panel paths.
  Config.Version 0.6.0 -> 0.7.0 (minor, feature). Tier B (new
  remote / economy). Studio playtest owed (no Studio here); CI is
  the check. Oldest two Recent work entries (#496/#497) archived
  verbatim per the ~15 cap.
- 2026-12-25 (agent-board #604, muse-builder-3): HUD text
  containment + NEXT UI removed (owner v0.7.0 screenshot) -- every
  Hud panel label (title, odds, stardust/stats/luck counters,
  friend boost, reveal, Welcome Back) is now a child of its panel
  frame, scale-positioned/sized relative to that frame, with
  UIPadding + ClipsDescendants on the panel and TextWrapped +
  TextScaled capped by UITextSizeConstraint (max = design size,
  min 8) so text wraps/shrinks inside its box at narrow and wide
  aspects instead of starting outside it or clipping at the edge;
  ROLL/AUTO/CLAIM button text fits the same way (reveal keeps its
  controller-tweened TextSize, wraps inside its backdrop). The
  NEXT-goal label + progress bar, its HudController render block,
  and the now-dead `PanelMath.nextGoal` (+ its spec checks) are
  deleted; the forge-level system/economy is untouched and the top
  bar shrinks to the title alone. `tools/check_pr_policy.py` pins
  the containment structure (GUI instances cannot run headless).
  Config.Version 0.7.0 -> 0.7.1 (patch, fix). Tier A. Oldest Recent
  work entry (#495) archived verbatim per the ~15 cap. Studio
  narrow/wide-aspect playtest owed (no Studio here).
- 2026-12-25 (agent-board #605, muse-builder-1): world board
  sign anchoring (owner v0.7.0 screenshot) -- BEST PULL / TOP
  MONEY headings+entries and SELL/FUSE "coming soon" text were
  pixel-sized BillboardGuis (constant screen size), so they
  overlapped each other and the owner sign from spawn. Now each
  sign is a SurfaceGui on its board part's own faces (leaderboard
  panels moved to x +/-17, 13x7; new SELL/FUSE sign boards on
  posts above the counters, both faces), heading and entry in
  disjoint bands, pixels-per-stud capped at 50; owner nameplate
  is stud-sized (11x2.2, MaxDistance 120) adorning the forge
  core. Geometry pure in `PlotLayout` sign tables, pinned in
  `tests/plot.spec.luau` (boards inside plot, gaps, spawn-view
  nameplate cone clear of leaderboard inner edges). No economy/
  odds/HUD/roll changes. Config.Version 0.7.1 -> 0.7.2 (patch). Tier A. Studio playtest owed
  (spawn view: each sign on its board, no overlap; no Studio
  here); CI is the check. Oldest Recent work entries (#495/#498)
  archived verbatim per the ~15 cap.
- 2026-12-25 (agent-board #607, muse-builder-2): auto-roll removed
  entirely (owner dispatch; sequenced after #604, before the #606
  timing-slider roll; rebased onto #605's merge e086a84) -- AUTO
  button and its unlock counter deleted, ROLL centred and widened
  (0.24 -> 0.34 scale width) into the freed space with text fitting
  its frame (#604 pattern); client loop/toggle and
  `HudMath.autoRollUnlocked` deleted, so nothing repeats the roll
  intent on a timer; Config loses `AutoRollUnlockLifetimeRolls`,
  the 2 DM tree node (tree total 20 -> 18 DM, 6 nodes), and the
  suggested pass (Config/DESIGN only, ownership was never in
  PlayerState, so no in-code progress is stranded); the DM purchase
  validator/handler now reject the removed node. PlayerState schema
  v1 -> v2 (`settings.autoRoll` and the node dropped); v1 saves
  load through DataSchema migration, which refunds the node's 2 DM
  exactly once (pinned by a v1-envelope fixture in
  tests/data.spec.luau). Manual roll behaviour, odds, pity, and
  economy otherwise unchanged. Config.Version 0.7.2 -> 0.7.3
  (patch). Tier B (save schema + DM economy). Studio playtest owed:
  ROLL only, no AUTO, version v0.7.3 bottom-right. Oldest Recent
  work entry (#519) archived verbatim per the cap.
- 2026-12-25 (agent-board #606, muse-builder-2): timing-slider
  forge roll (owner correction: it IS a timing minigame; sequenced
  after #604 HUD containment and #607 auto-roll removal, resumed on
  #607/PR #40 merge 28ea205) -- ROLL starts a server-owned vertical
  slider (1.8s up/down period, green zone half-width 0.09, centre
  server-drawn in [0.15, 0.85], 6s window); strike by panel
  click/tap or space is scored server-side from elapsed time with
  0.12s latency tolerance (client position/accuracy fields rejected
  by `Types.isRollRequest`), granting +5 one-roll luck at the centre
  scaling to 0 at the zone edge, no penalty outside, with
  PERFECT/GREAT/GOOD/MISS feedback; timeout completes exactly once
  as a no-bonus MISS (late strike or server backstop). Grant lands
  at strike time, then the anvil strikes the planet Common->final
  tier (strikes = tier index + 1, 0.45s/strike, 3.6s cap) with
  hammer swing + tier colour/size/label per strike, ending in the
  existing reveal; server lock = max(cooldown, animation). New
  pure `src/shared/ForgeMath.luau`; `RollCore.beginRoll/strikeRoll/
  completeExpiredRoll` replace `attemptRoll`; Hud forge panel
  (#604 containment). Config.Version 0.7.3 -> 0.8.0 (minor,
  feature). Tier B (remote contract + RNG/luck outcome logic).
  Studio playtest owed: slider feel/zone readability, per-tier
  anvil sequence, version v0.8.0 bottom-right (no Studio here); CI
  is the check. Oldest Recent work entry (#521) archived verbatim
  per the ~15 cap.
- 2026-12-26 (agent-board #619, muse-builder-2): PR #41 review
  fixes, same branch, no version bump (still 0.8.0) -- (1) odds
  disclosure includes the conditional strike bonus: new
  `Odds.strikeOddsRange` (no-bonus -> perfect-strike +5 luck, same
  `effectiveOdds` math, each column exactly 100.0000); odds panel
  shows base -> effective -> perfect strike with the scaling note,
  Index cells show the 1-in-N range and the detail pane both
  percents (`PanelMath` max-bonus per-body column, residuals
  allocated per column). (2) Slider display phasing: server stamps
  the start in replicated server time
  (`workspace:GetServerTimeNow()` -> `slider.startedAtServerTime`)
  and the client derives elapsed/marker phase from that stamp
  (`ForgeMath.elapsedSeconds`/`markerPositionAtServerTime`), so
  start-response transit no longer shifts the display behind the
  server-scored phase; server scoring, exact-shape validator, and
  0.12s tolerance unchanged, client still sends no
  position/accuracy. (3) Timeout reveal: `completeExpiredRoll`
  retains its granted outcome in the gate (`timedOutOutcome`); the
  client's strike invoke collects it exactly once for the anvil
  reveal instead of NoPendingRoll (invalid strikes do not consume
  it, a newer slider supersedes it, gate dropped on leave; grant
  still exactly once). Pinned in forge/odds/panels/roll specs.
  Tier B (same PR: remote payload + RNG/luck disclosure). Studio
  playtest owed: odds range readability, slider feel under latency,
  timeout reveal (no Studio here); CI is the check.
- 2026-12-26 (agent-board #621, muse-builder-2): PR #41 re-review
  fix, same branch, no version bump (still 0.8.0) -- a strike sent
  within the gate's 0.05s minimum invoke interval after start
  returned `RateLimited` without clearing the pending slider, and
  the client hid the panel without retrying, so the timeout
  backstop later granted an unseen roll whose retained outcome was
  never collected. `HudController` now keeps the panel up and
  retries the same intent-only `{ action = "strike" }` on
  `RateLimited` only (bounded via
  `HudMath.strikeRetryDelaySeconds`: 0.1s wait clearing the gate,
  30 retries; any other error stops as before). Server scoring,
  exactly-once grant, and retained-outcome collection unchanged.
  Pinned in `tests/hud.spec.luau`. Tier B (same PR). Studio
  playtest owed: immediate click/space strike on low latency
  (no Studio here); CI is the check.

- 2026-12-26 (agent-board #632, muse-builder-2): player-model forge
  hitting -- FORGE button (was ROLL; internal names unchanged),
  click/tap anywhere (or space) to strike during the timing phase
  with the prompt inside the forge frame (processed HUD-button
  input never strikes, `ForgeMath.shouldStrike`), longer pauses
  between tier hits (0.45s -> 0.75s per strike, cap 3.6s -> 5.25s;
  top-tier interval 5.25/9 = 0.583s), and the owner's character
  stands at the new plot anvil (`PlotLayout.ForgeAnvil`,
  PlotService ForgeAnvil*/ForgePlanet) hammering the planet once
  per tier: server `ForgeAnimation` moves/freezes the character,
  equips a code-built hammer, tweens shoulder/hammer joints and
  the planet's tier colour/size (replicated, other players see
  it), then restores original position/control; death/disconnect/
  reset mid-forge cleans up and the exactly-once grant at strike
  time is untouched (timeout-completed rolls animate too).
  Config.Version 0.8.0 -> 0.9.0 (minor, feature). Tier B
  (roll-adjacent). Studio playtest owed: character stance/hammer
  grip and swing readability, click-anywhere prompt, FORGE button,
  longer pauses, version v0.9.0 bottom-right (no Studio here); CI
  is the check.

- 2026-12-26 (agent-board #639, muse-builder-2): PR #42 review fix
  round (#638 Tier B, both Codex findings accepted) -- forge freeze
  now saves/zeroes/restores JumpPower + UseJumpPower as well as
  JumpHeight (space-strike could jump a JumpPower-mode frozen
  character), and `ForgeAnimation.play`/`cancel` are bound to the
  session id `begin` returned for that roll (no fallback `begin()`
  in `play`): death/reset/disconnect mid-slider skips playback
  instead of teleporting/freezing the replacement character, and a
  retained timeout outcome collected after its playback finished
  does not replay. Pure predicate `ForgeMath.forgeSessionCanPlay`
  pinned in tests/forge.spec.luau. Grant/slider/luck unchanged, no
  new remote, version stays 0.9.0 (unmerged). Studio playtest still
  owed (see #632 entry, plus: space during timing does not jump in
  either jump mode; reset mid-slider then strike/timeout does not
  move the new character; idle timeout plays once, collecting the
  retained outcome does not replay it).

- 2026-12-26 (agent-board #633, muse-builder-2): removed BEST
  PULL / TOP MONEY world boards entirely (parts, signs, 5s refresh
  loop, `PlotLayout.LeaderboardBoard`); planet floating labels
  show stardust amount only ("+3 stardust", no per-second text;
  mechanics + HUD +N/sec unchanged); odds panel audit: it was
  player-visible with no dev gate, now Studio-only dev window
  (Index odds + Rare+ reveal unchanged, separate surfaces).
  Config.Version 0.9.0 -> 0.9.1. Studio playtest owed: no boards
  on plot, planet labels, no odds panel in live server / panel
  present in Studio, v0.9.1 bottom-right (no Studio here); CI is
  the check.
  Fix round (agent-board #649, PR #43 Tier B review): gating the
  odds panel had removed the only player-facing true base-odds
  display while docs claimed the Index discloses base + effective;
  Index detail now shows per-body base (no luck/pity) beside
  effective -> perfect strike (`PanelMath` base column, residuals
  allocated so it sums to exactly 100.0000%, pinned in
  tests/panels.spec.luau). Version stays 0.9.1.

- 2026-12-26 (agent-board #635, muse-builder-2): working friend
  boost audit + cap. Audit verdict: the boost was already real
  (#526), not a placeholder -- server `IsFriendsWithAsync` roster
  counting in EconomyService, join/leave recounts, session-info
  publish, HUD live percent/count, income tick + HUD estimate both
  boosted, offline unboosted; +0% invite wording is the correct
  solo/Studio-simulated display. What was missing vs the packet:
  the +50% cap (DESIGN specced +15%/friend, silent on a cap) and
  tested counting. Added `Config.FriendBoostMaxPercent = 50`
  (4+ friends = +50%, not +60%+), capped
  `Economy.friendBoostPercent`, extracted pure
  `Economy.countFriendsInServer` (non-friends/alts/self/duplicates/
  simulated ids add nothing; no client claim path) used by
  EconomyService recounts, pinned cap/counting/label in
  economy/contracts/hud specs, DESIGN/README synced.
  Config.Version 0.9.1 -> 0.10.0 (minor, feature). Studio playtest
  owed: solo shows +0% invite (correct), friend joining the same
  live server shows +15% (1 friend) and +N/sec rises, friend
  leaving drops back to +0%, v0.10.0 bottom-right (no Studio here);
  CI is the check.

- 2026-12-26 (agent-board #634, muse-builder-3): SELL/FUSE pads are
  working mechanics -- shared pure `SellFuse` (sell 180s of body
  income incl. mutation, balance-only credit, Index kept, slot
  backfill; fuse 3 distinct same-tier -> next tier, highest
  mutation carries, Cosmic cap so Event Horizon is never minted),
  `StarforgeSell`/`StarforgeFuse` remotes (Tier B) via HandlerCore
  (validators, 1s throttle, loaded + forge-in-progress gates;
  `ForgeState` lock stamped by RollService, `ForgeAnimation.isForging`),
  SELL/FUSE rail toggles + panel with exact value/preview and
  two-step confirms (Rare+/mutated sell, all fuses), pad signs drop
  "coming soon". No save-schema change. Config.Version 0.10.0 ->
  0.11.0 (minor; rebased over #635). Tier B (Remotes/Types + economy outcome logic, >300
  lines). Pinned in tests/sellfuse.spec.luau + contracts. Studio
  playtest owed: panel layout/toggles, sell/fuse flows, pad signs,
  mid-forge refusal (no Studio here); CI is the check.

- 2026-12-26 (agent-board #666, muse-builder-3): SELL/FUSE mode
  switch re-renders synchronously (PR #45 Codex P2, parent #634) --
  `openSellFuse` flipped `sellFuseMode` without re-rendering, so
  until the next StateSync the panel could display one mode's
  rows/action while a click dispatched the other. Switching mode
  now clears any armed sell/fuse confirm and re-renders rows +
  instruction + action from the last rendered state immediately
  (before the first render it shows the new mode's instruction /
  inert action instead of the stale default). Client-only, no
  mechanic/remote/save change; no pure seam (Panels is Instance
  wiring), so no new spec. Config.Version 0.11.0 -> 0.11.1
  (patch). Tier A. Studio playtest owed: open SELL, select/arm,
  switch to FUSE (rows/action flip at once, confirm cleared),
  switch back, v0.11.1 bottom-right (no Studio here); CI is the
  check.

- 2026-12-28 (agent-board #723, muse-builder-2): style pass 1/5,
  UI/HUD restyle vs reference video (youtube 0SAmzM5OJzs; style
  only, no gameplay/assets copied). Already present from #525:
  LuckiestGuy outlined text, left rail, red X, chunky FORGE.
  Added: one-saturated-color-each rail (SHOP green / INDEX blue /
  DM TREE purple / SELL orange / FUSE pink) with white icon badges
  + red notify dot on SHOP while an upgrade is affordable;
  bottom-left stats with NO panel (transparent group, bigger
  Stardust, +/s line under) and no-panel friend boost; top-center
  pill title; charcoal panels (Theme.PanelBody) with bright green
  headers on every panel incl. Welcome Back; rarity-tinted Index
  cards (Theme.rarityCard: brown Common/blue Rare/purple Epic...);
  navy Index detail pane tinted by selected rarity; green primary
  / pink secondary (craft, fuse) / greyed inert buttons
  (Theme.buttonFill + DisabledGrey); "-- SECTION --" dividers in
  shop/DM/sell-fuse lists (Theme.sectionDivider). Pure helpers
  pinned in tests/theme.spec.luau. Gameplay/economy/odds/labels
  unchanged, odds panel still Studio-only, version bottom-right.
  Config.Version 0.11.1 -> 0.12.0 (minor, feature). Pass log:
  pass 1 = this entry; passes 2-5 (#724-#727) check/fix vs video.
  CHECK vs video: left rail + dot (opening), stats no panel
  1:12/4:54, panels 2:14/5:00/6:28 (charcoal/green header/red X/
  rarity cards/dividers/greyed), tooltip navy 12:22 (detail pane).
  Gaps for pass 4/5: icon badges are letter glyphs not drawn
  icons; no hover tooltip (tap detail only, touch-first); top pill
  is title-only (no icon pill buttons -- no such features);
  saturation/spacing density not yet compared in Studio.
  Studio playtest owed (no Studio here): rail badges/dot, stats
  readability over bright plot, panel/card colors, v0.12.0.

- 2026-12-28 (agent-board #724, muse-builder-1): style pass 2/5,
  world/GFX restyle vs reference video (youtube 0SAmzM5OJzs; style
  only, no gameplay/assets copied). Already present from #525:
  checker grass + studs, stepped cliffs, fenced SELL/FUSE pens
  with signs. Added: bright midday Lighting pinned in
  PlotService; grass saturated to lime (118,230,72)/(76,196,64);
  light stone checker tile floor inside the plot (grass studs
  skipped there, aura discs/station rings raised above it); tan
  studded path cross (spawn->forge, station row); wooden
  post-rail perimeter fence with south entrance gap (visual
  only); SELL/FUSE stalls get red pitched roofs, cream counter
  fronts, navy sign boards with white heading + red strip;
  glowing yellow pedestal disc + light stone forge plinth;
  purple banner nameplate, white outlined text; blocky
  crystal/rock props, pink/grape/cyan/gold corner accents (no
  zones). World palette in Theme + theme.spec checks.
  Gameplay/economy/odds/layout/sign text unchanged, version
  bottom-right. Config.Version 0.12.0 -> 0.13.0 (minor,
  feature). Pass log: pass 1 = #723 entry above; pass 2 = this
  entry; passes 3-5 (#725-#727) check/fix vs video. CHECK vs
  video: lime studded baseplate + tan paths (opening/0:44),
  glowing yellow pedestal disc 0:44/1:16, banner nameplate
  1:04/9:30, navy sign + red strip 1:16, red-roof cream stall
  2:12, recolour accents (strawberry 3:08/grape 7:24/cosmic
  purple 7:50/golden 11:08 -> corner crystal accents, no zones).
  Gaps for pass 4/5: no true zone recolouring (by design), stud
  density lower than reference (one fat stud per tile/path
  step), sky is Lighting-only (no authored skybox/clouds),
  saturation/spacing not yet compared in Studio. Studio
  playtest owed (no Studio here): spawn view (path/fence gap/
  banner/pedestal), stall roofs + sign readability from pen and
  spawn, stone/grass contrast, props clear of pens/stance,
  v0.13.0 bottom-right.

- 2026-12-28 (agent-board #725, muse-builder-3): style pass 3/5,
  animations/feedback vs reference video (youtube 0SAmzM5OJzs;
  style only, no gameplay/assets copied; resumed when #724's
  PR #48 merged). Already present: hammer swing + tier-climb
  planet, reveal pop/ring, orbit particles/+N labels, saturated
  outlined buttons. Added: per-hit pooled chunk burst + capped
  sparks + planet pop/settle on the world anvil (ForgeMath
  .impactProfile, session pool destroyed on cleanup) and panel
  planet pop; pooled floating gain popups (duplicate Stardust/
  shards, strike luck, sell/fuse); big floating tier-coloured
  rarity word over the reveal; panel open/close pop; button
  hover-grow/press-squash. Pure profiles pinned in forge/hud/
  theme specs. Slider/luck/server logic, tier pauses, odds and
  version placement unchanged. Config.Version 0.13.0 -> 0.14.0
  (minor, feature). Tier B (roll-adjacent). Pass log: pass 1 =
  #723, pass 2 = #724, pass 3 = this entry; passes 4-5
  (#726-#727) check/fix vs video. CHECK vs video: swing+impact
  chunk burst 0:16/0:58/11:12, floating gain numbers -994/+240/
  +150K XP (ours +Stardust/+Shards/+luck), rarity word UNCOMMON
  4:26/LEGENDARY 11:16/MYTHIC 10:22/SECRET 11:48, panel/button
  tweens 2:14/5:00. Gaps for pass 4/5: chunks tween-settle (no
  physics bounce), no glow trails/speed streaks (5:26/7:34; no
  movement mechanic to trail), no egg countdown equivalent
  (1:22; forge slider/feedback already covers timing), no
  constant small gain popups (income tick spam), hover juice is
  mouse-only (touch gets press squash). Studio playtest owed
  (no Studio here): hit burst/pop at Common/Epic/top tier,
  popup readability over bright plot, rarity word, panel pop +
  rapid toggle, button juice, sell/fuse popups, v0.14.0.
  Review fix (#746, board #745): rarity-word and pooled-popup
  UIStrokes are retained and faded/restored with their text
  (generation/tween-cancel guarded), so no dark outline remains
  after the fade; version stays v0.14.0 (PR #49 unmerged).

- 2026-12-28 (agent-board #726, muse-builder-2): style pass 4/5,
  fresh-eyes check of passes 1-3 vs reference video (youtube
  0SAmzM5OJzs; style only, no gameplay/assets copied). Ranked
  gaps: (1) rail icon badges were letter glyphs ($ ? D S F) vs
  drawn reference icons; (2) sky was Lighting-only, no clouds;
  (3) stud density low (one fat stud per grass tile, path studs
  every 6). Fixed all three: Theme.iconShapes drawn shape icons
  (bag/book/gem/coin/merging bodies) rendered in Panels badges;
  PlotService chunky primitive clouds built once (visual only);
  grass studs 2x2 per tile, path studs every 3. Deferred to
  pass 5 (#727): hover tooltip, stone-floor studs, chunk
  physics bounce/trails, top pill buttons, zone recolouring
  (by design). Gameplay/economy/odds/labels unchanged, version
  bottom-right. Config.Version 0.14.0 -> 0.15.0 (minor,
  feature). Pass log: passes 1-3 = #723-#725 entries above;
  pass 4 = this entry; pass 5 = #727. CHECK vs video: opening
  plots/UI 0:00-1:20 (drawn rail icons, clouds, denser studs),
  panels 2:14/4:44/5:00/6:28 (unchanged pass-1 match), zone
  identities 3:08/7:24/7:50/9:30/11:08 (corner accents, no
  zones, deferred by design), reveals 4:26/10:22/11:16/11:48
  (unchanged pass-3 match), late-game density 11:30-12:44
  (denser studs; hover tooltip deferred). Studio playtest owed
  (no Studio here): icon readability at rail size, clouds over
  spawn/forge views, stud density/perf, v0.15.0 bottom-right.

- 2026-12-28 (agent-board #727, muse-builder-1): style pass 5/5,
  final check vs reference video (youtube 0SAmzM5OJzs; style
  only, no gameplay/assets copied), completing passes 1-5
  (#723-#727). Fixed the closable deferred gaps from pass 4:
  Index hover tooltip preview in the navy detail pane (12:22;
  hover never selects or arms craft, leave restores the tapped
  cell, touch unchanged); panel text-in-frame fit (the #604 HUD
  rule now covers panel labels/toggles/cells/rows/buttons via
  Theme.fittedTextSizeRange, so narrow aspects shrink text to
  an 8pt floor instead of clipping, wide aspects cap at design
  size); one-palette consistency sweep (title gradient, forge
  panel parts, gain popups, version label now Theme colours,
  matching rarity accents/Common body colour). Config.Version
  0.15.0 -> 0.16.0 (minor, feature). Pass log complete: pass 1
  UI/HUD #723 v0.12.0, pass 2 world/GFX #724 v0.13.0, pass 3
  animation/feedback #725 v0.14.0, pass 4 fresh-eyes fixes #726
  v0.15.0, pass 5 final polish #727 v0.16.0 -- one chunky genre
  language across rail/panels/world/signs/reveals, original
  primitives only. Final CHECK vs video: opening/UI 0:00-1:20
  (drawn rail icons, no-panel stats, pill title, clouds, dense
  studs), panels 2:14/4:44/5:00/6:28 (charcoal/green header/red
  X/rarity cards/dividers/greyed, now text-fitted), pedestal/
  banner/signs/stalls 0:44-2:12, zone identities 3:08/7:24/
  7:50/9:30/11:08 (corner crystal accents, no zones -- accepted,
  no such feature), impact/popups/reveals 0:16/0:58/4:26/
  10:22/11:12/11:16/11:48, late density 11:30-12:44 and tooltip
  12:22 (hover preview now matches). Accepted differences and
  why: zone recolouring + top pill buttons (would invent
  reference gameplay), stone-floor studs (part count/feet),
  chunk bounce/trails (perf cap, nothing to trail), constant
  income popups (tick spam). Gameplay/economy/odds/timing
  unchanged, odds panel Studio-only, version bottom-right.
  Studio playtest owed (no Studio here; owner checklist in PR
  covers all 5 passes): hover preview vs tap/craft, narrow +
  wide aspect text fit, v0.16.0 bottom-right.

- 2026-12-28 (agent-board #784, muse-builder-2): asset pass 1/3,
  owner Creator Store assets vs reference video (youtube
  0SAmzM5OJzs; style only, no gameplay mimicry). All eight IDs
  verified on their Creator Store pages (all free Models):
  UIverse Main HUD/Skill Tree/Nametag/Daily Reward kits
  (@BeePlayz000), Steal An Egg (Muslim Staff, contents
  unverified), Stud Nature Starter Pack (@Erenderjeager), Stud
  pack V1 (@Gaelrivera135, contents unverified), Studded Egg
  Pack V2 (@6umpk1n). New `src/shared/AssetConfig.luau` (single
  ID config + asset log + validate()) and
  `src/server/AssetLoader.luau` (load once, pcall, strip all
  scripts/prompts/GUIs/sounds/lights/emitters before parenting,
  anchored non-colliding, scale-clamped, descendant-capped,
  clone per plot, primitive fallback); PlotService decorates
  each plot async so spawn never waits on a load. Placed the
  three prop packs (nature corners/edges, stud-pack fence
  props, two static pedestal eggs); the four UI kits and Steal
  An Egg are logged unplaced with exact reasons (script-
  dependent and/or prohibited steal/egg/hatch mechanics;
  existing surfaces already match those video elements).
  Config.Version 0.16.0 -> 0.17.0 (minor, feature). Tier B
  (external asset loading). CHECK vs video: nature/stud props
  at plot edges (opening/0:44), pedestal eggs (0:44-2:12),
  HUD/tree/nameplate/reveal elements unchanged from passes 1-5
  (2:14-6:28 panels, 4:26 reveals). Studio playtest owed:
  props actually load (own/get free assets or enable
  free-asset insertion if LoadAsset fails), scale/pivot of
  picked pack children, no script/GUI remnants, fallback with
  assets unavailable, v0.17.0 bottom-right.

- 2026-12-28 (agent-board #785, muse-builder-1): asset pass 2/3,
  placement/composition check vs reference video (youtube
  0SAmzM5OJzs) + review #789 Codex P2 handoffs. Ranked fixes:
  (1) pickProps unwraps single-Model pack wrappers (guarded: inner
  container must hold 2+ props) so a wrapped pack is picked per
  prop, not cloned/skipped whole; (2) placeProp ScaleTo is
  absolute, so scale now factors in model:GetScale(); (3) new
  per-placement maxFootprintStuds cap so a wide/flat pack piece
  scaled by height alone cannot cover paths/pens/fence, with
  validate() pinning footprints inside the +/-27 fence and clear
  of the path cross + station pens, spec pinning mirror symmetry;
  (4) placements: nature pulled inboard (+/-22 edges, +/-12 north,
  off the (+/-24, 8) station-pen corner), stud-pack props out of
  the south corridor/off crystal clusters to flank the entrance
  (+/-9, 24) and north path end (+/-7, -22.5), pedestal eggs eased
  to (+/-8.5, 1.5) at 2.8 studs so the pedestal glow stays focal.
  Matches kept: dense dressed edges/fences/paths (0:26-1:20),
  stalls/signs unobstructed (2:12), pedestal glow (0:44/1:16).
  Deferred to pass 3 (#786): zone-colour prop tinting (3:08/7:24/
  7:50), stall/sign extra dressing, late-plot density (11:30-
  12:44), Explosion/SpawnLocation/Seat stripping. Style only;
  scripts in assets still stripped, fallbacks retained, no
  gameplay/economy/odds change. Config.Version 0.17.0 -> 0.17.1
  (patch, placement fixes). Tier B (external asset loading).
  Studio playtest owed: actual pack-child scale/pivot/colour at
  the new placements, entrance/north framing from spawn, eggs vs
  pedestal glow, v0.17.1 bottom-right.

- 2026-12-28 (agent-board #786, muse-builder-3): asset pass 3/3
  (final) vs reference video (youtube 0SAmzM5OJzs), base eb70d45
  (pass 2/3 PR #53 merged, review #791). Closed every pass-2
  deferral: zone-colour tinting (3:08/7:24/7:50; near-grey
  placeholder parts only, authored colours exact), stall/sign
  dressing (small roof-tinted props at the stall row's north
  corners, clear of pens/row), late-plot density (11:30-12:44;
  mid-edge nature pair, 16 placements/plot total), and
  Explosion/SpawnLocation/Seat (+mover/joint/constraint/force
  field) stripping incl. prop roots; plus review #791's Codex
  P2 explicit `isPack` discriminator, per-plot descendant
  budget (1800) beside the per-prop cap (300), warn-once
  failure paths (load error / empty-after-strip / over-cap /
  placement error all keep primitive fallback, game playable),
  concurrent plots waiting on the single cached load instead of
  skipping dressing, and dropping the redundant per-clone
  re-sanitize. Final per-asset table: PLACED Stud Nature
  Starter Pack 97424713340885 (8 edge placements, grass tint),
  Stud pack V1 128071741625902 (6 entrance/north/stall
  placements, path/stall tints), Studded Egg Pack V2
  88819831632185 (2 pedestal placements, pedestal tint);
  REJECTED with reasons in AssetConfig: UIverse Main HUD
  111515176976335, Skill Tree 77441472563864, Nametag
  77461106559173, Daily Reward 119058874566751 (script-
  dependent and/or prohibited steal/egg/hatch surfaces,
  existing code-built surfaces match the video), Steal An Egg
  106206596734864 (contents unverified, prohibited mechanic).
  Accepted remaining differences: pack-child identity/scale/
  colour and actual load success are Studio-only (no load in
  CI), props are static (wind scripts stripped), UI/egg kits
  stay unplaced by design. Style only; no gameplay/economy/
  odds change. Config.Version 0.17.1 -> 0.17.2 (patch, final
  polish). Tier B (external asset loading). Studio playtest
  owed (all 3 passes): props load (own/get the free assets or
  enable free-asset insertion for the experience if LoadAsset
  warns once per asset in output), picked-child scale/pivot/
  colour incl. zone tint on grey parts, stall-corner/edge
  density from spawn, no script/GUI/seat/spawn remnants,
  fallback dressing + full playability with assets unavailable,
  v0.17.2 bottom-right; publish only after that check.

- 2026-12-28 (agent-board #805, muse-builder-2): brainrot style
  pass 1/3 (UI/font/panels; passes 2-3 #806/#807 world + final).
  FredokaOne HUD/panel/version font (SourceSansBold popups, Code
  kept for the Studio odds columns), thick dark UIStroke +
  UIGradient shading on rail/panels/headers/cards/FORGE/SELL/FUSE
  (Theme.gradientStops white-to-grey multiply, state colours
  preserved), spec rarity palette on Index cards
  (Theme.rarityCard remapped; dark card stroke), spec mutation
  accents (Theme.mutationAccent). Style only: no source
  code/assets/text/mechanics, gameplay/economy/odds/timing and
  manual rolls unchanged, version bottom-right. Config.Version
  0.17.2 -> 0.18.0 (minor, feature). Tier B (packet). Studio
  playtest owed: FredokaOne rendering at HUD/panel sizes, gradient
  + stroke look on rail/cards/FORGE, Index card contrast per tier,
  v0.18.0 bottom-right.

- 2026-12-28 (agent-board #806, muse-builder-1): brainrot style
  pass 2/3 (world/model/texture look; pass 1 #805 UI, pass 3 #807
  final). Lighting post chain in PlotService (get-or-create
  Atmosphere/ColorCorrectionEffect saturation 0.28/SunRaysEffect
  over the existing bright midday + primitive clouds; no Sky
  asset -- code-first only), red carpet with gold neon trim on
  the spawn-to-forge run, six-podium north display row with
  rarity-palette neon tops rising to centre (bodies stay in
  orbit -- adapted, not static podium bodies), SurfaceGui plot
  sign arched over the south entrance naming the owner (both
  faces, board-anchored #605), glossy smooth surfaces (all
  makePart faces Smooth, SmoothPlastic Reflectance 0.12) with
  studs receding (one low grass stud/tile, path studs every 6,
  none on the carpet), forge glow up (halo shell, PointLight
  2/28, sparks 28/s; reveal particles/flash unchanged from
  #498/#725), owner asset-pack props untouched. Overhead labels
  restacked (OrbitRenderer + pure Theme.overheadLabelStack,
  pinned in theme.spec): Rare+ one outlined FredokaOne row each
  Mutation/Rarity/Income/Name in mutation-accent/rarity-accent/
  popup-green/white; Common/Uncommon keep the #633 stardust-only
  label; spec Price row rejected (bodies never for sale).
  Style only: no source code/assets/text/mechanics, gameplay/
  economy/odds/timing and manual rolls unchanged, version
  bottom-right. Config.Version 0.18.0 -> 0.19.0 (minor,
  feature). Tier B (packet). Studio playtest owed: grade/
  atmosphere/sun-ray strength at spawn + forge, carpet/podium/
  sign framing from spawn, label stack legibility at orbit
  distance per tier/mutation, asset props still integrated,
  v0.19.0 bottom-right.

- 2026-12-28 (agent-board #807, muse-builder-3): brainrot style
  pass 3/3 final check/polish vs spec (passes 1-2 #805/#806).
  Fresh-eyes gaps fixed: world sign/nameplate/plot-sign font
  LuckiestGuy -> FredokaOne (spec font now everywhere except
  SourceSansBold popups + Studio odds Code) with a thick dark
  border stroke on the nameplate banner; overhead mutation row
  shows the display name ("Void-touched", was raw id) and every
  label row gets a 2px dark UIStroke; last unshaded client
  surfaces shaded (rail icon badge, notify dot, Index progress
  back + detail pane -- duplicate detail outline dropped, forge
  slider track/green zone) and forge hammer handle + version
  label get the chunky dark outline. Performance sanity pinned
  in tests/config.spec.luau: worst-case particles 14 rendered
  bodies x 40/s cap + 28/s forge = 588/s (<=600), point lights
  4 best bodies + 1 forge = 5/plot; source spec's thousands of
  emitters/lights rejected as a budget, adopted as look only.
  Accepted differences: no Sky asset (code-first post chain +
  primitive clouds), no Price label row (bodies never for sale),
  Common/Uncommon keep stardust-only label (#633), rarity
  yellow/red/magenta darkened for white-text contrast, podium
  row is display-only (bodies stay in orbit), laser door /
  multi-floor bases / mutation pattern skins not adopted
  (layout + code-first primitives unchanged). Style only: no
  source code/assets/text/mechanics, gameplay/economy/odds/
  timing and manual rolls unchanged. Config.Version 0.19.0 ->
  0.19.1 (patch, final polish). Tier B (packet). Owner Studio
  checklist (all 3 passes, publish gate): FredokaOne at
  HUD/panel/sign/nameplate sizes; stroke+gradient look on
  rail/cards/FORGE/panels; Index card contrast per tier;
  grade/atmosphere/sun-ray strength at spawn + forge;
  carpet/podium/plot-sign framing from spawn; overhead label
  stack legibility per tier/mutation incl. "Void-touched";
  asset-pack props still integrated; frame rate with a full
  14-body orbit; v0.19.1 bottom-right.
