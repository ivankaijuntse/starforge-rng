# AGENTS.md — starforge-rng

Rules for agents working in this repo (agent-board #407/#408). Keep this
file short and human-written; detail lives in `NOTES.md` / `docs/DESIGN.md`.

**Cold start:** read `NOTES.md` (Recent work + Reference), check current
`main`, open PRs, and recent merges before editing. Relayed task lists go
stale — verify against current code before implementing. This repo is the
shared source of truth across agent accounts; one writer per area, one
claimed coding task per builder (WIP limit 1).

- **Update context every change.** In the same PR as any code change,
  update `NOTES.md` (Recent work + any reference section the change
  touches) and `README.md` when the change is player- or setup-facing.
- **Bump the version every merged change.** `Config.Version`
  (`src/shared/Config.luau`, shown bottom-right in-game) is the single
  version constant: patch for fixes, minor for features, bumped in the
  same PR as the change (agent-board #495).
- **Server-authoritative everything.** The client sends intent ("roll");
  the server decides rarity, currency, and ownership. Never trust
  client-supplied amounts, rarities, or timestamps. Every remote handler
  validates arguments and rate-limits.
- **No paid random rolls.** Never sell rolls, luck, pity progress, shards,
  Dark Matter, or any randomized item. The Index discloses the true
  base and effective odds to players (summing to exactly 100%); the
  odds panel is a Studio-only dev window, never shown to players
  (#633). Pity counters
  are hidden (the mechanic runs server-side and still feeds the effective
  odds), and the Rare+ reveal "1 in X" is presentation-exaggerated 10x
  rarer than the true base odds (owner #497, confirmed #574) -- never
  present the reveal figure as the true odds anywhere else.
- **Code-first primitives only.** Spheres/cylinders, Neon/Glass materials,
  ParticleEmitters, capped PointLights, tweens, code-generated UI. No
  custom meshes, textures, or audio for v1. GUI instances are built in
  code (`src/client/`), not authored in Studio. Sole exception
  (owner dispatch, agent-board #784): owner-supplied Creator Store
  assets listed in `src/shared/AssetConfig.luau`, loaded server-side
  by `src/server/AssetLoader.luau` with all scripts stripped before
  parenting, inert geometry only, primitive fallback on any failure.
  Never add an asset ID the owner did not supply.
- **Filesystem is source of truth.** Never edit Rojo-synced scripts in
  Studio; never commit binary place files (`.rbxl`/`.rbxlx`), Roblox
  credentials, place/universe IDs, or tokens.
- **Areas / one writer each:** `src/server`, `src/client`,
  `src/shared` + `tests` + CI. `src/shared/Remotes.luau` is the single
  remotes contract — changes are Tier B review, as are DataStore/save
  code, monetization, and RNG/economy outcome logic.
- **Toolchain is pinned** in `rokit.toml`; bump pins deliberately in
  their own PR. CI (StyLua, Selene, luau-lsp, Lune tests, Rojo build)
  must be green before merge; `muse-integrator-2` merges this repo.
- Tuning values live in `src/shared/Config.luau` (moved there by T2,
  agent-board #413) and payload/state shapes in `src/shared/Types.luau`;
  `docs/DESIGN.md` is the design source — keep Config and the design doc
  in sync when either changes, and pin headline numbers in
  `tests/contracts.spec.luau`.

## Exact local commands (same as CI)

```sh
rokit install
stylua --check src/ tests/
selene src/ tests/
rojo sourcemap default.project.json -o sourcemap.json
luau-lsp analyze --definitions=@roblox=globalTypes.d.luau --sourcemap=sourcemap.json --base-luaurc=.luaurc src/ tests/
lune run tests/run.luau
rojo build default.project.json -o build/starforge-rng.rbxl
python3 tools/check_pr_policy.py
```

(`globalTypes.d.luau` is fetched, checksum-pinned in CI, never committed.)

## PR norms + definition of done

- Branch `board-<n>-<slug>`; board number in the PR title. One logical
  change + its tests; refactor separate from behavior. Target <200
  changed lines, warn/split >400; >300 is Tier B second review (CI warns).
- Builder-done = PR open + CI green. Report base SHA, PR, CI/test counts,
  Tier A/B + why, and Studio playtest done or why not. Never claim beyond
  the verification actually done; merged/live are integrator states.
- Verification ladder: format/lint/typecheck -> pure-module Lune tests
  (seeded invariant specs for RNG/economy/plots, counts reported) ->
  Rojo build -> Studio playtest for feel only. No coverage-% gate; pin
  contracts and invariants instead.
- CI also runs `tools/check_pr_policy.py`: context-file rule
  (`[context-ok]` bypass), stale-snapshot revert guard
  (`[stale-snapshot-ok]` for intentional reverts), test-discovery guard
  (every `tests/*.spec.luau` wired into `tests/run.luau`), and invariants
  (no `.rbxl`/`.rbxlx`, no `--!nocheck`, `--!strict` everywhere, TODOs
  carry a board number).

## Luau norms

- Every `.luau` starts `--!strict`; no `any`/type-escape without a comment
  saying why (untrusted-input validators are the known exception).
- `src/shared` stays pure (no DataModel/game APIs) so Lune can test it.
- Every remote handler ships a validator, a rate limit, and a spec for
  the reject path. DataStore schema changes version the schema, keep old
  readers, and add an old-save fixture test.

## Do not start unprompted

No wally/packages or new dependencies, no paid rolls (above), no
Studio-authored GUI, no coverage gates, no CODEOWNERS, no nested
AGENTS.md, no long/generated context files. Smallest complete change wins.
