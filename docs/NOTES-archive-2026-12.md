# NOTES archive — 2026-12

Older `NOTES.md` Recent work entries, moved verbatim by agent-board #586
(context-file prune, #574 item 6): `NOTES.md` keeps only the last ~15
Recent work entries so cold starts stay cheap; this file is kept in the
repo for history and is not cold-read. Archive, never delete: when
Recent work grows past the cap again, move the oldest entries here (or
to the next month's archive) in the same PR.

## Recent work (archived)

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
  [historical: removed entirely by agent-board #607]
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
  Note: AGENTS.md/DESIGN.md still described visible pity counters at
  the time -- doc sync done in #581 (below).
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
