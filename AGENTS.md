# AGENTS.md — starforge-rng

Rules for agents working in this repo (agent-board #407/#408):

- **Update context every change.** In the same PR as any code change,
  update `NOTES.md` (Recent work + any reference section the change
  touches) and `README.md` when the change is player- or setup-facing.
- **Server-authoritative everything.** The client sends intent ("roll");
  the server decides rarity, currency, and ownership. Never trust
  client-supplied amounts, rarities, or timestamps. Every remote handler
  validates arguments and rate-limits.
- **No paid random rolls.** Never sell rolls, luck, pity progress, shards,
  Dark Matter, or any randomized item. Odds are disclosed in-game (base
  and effective, summing to exactly 100%) with visible pity counters.
- **Code-first primitives only.** Spheres/cylinders, Neon/Glass materials,
  ParticleEmitters, capped PointLights, tweens, code-generated UI. No
  custom meshes, textures, or audio for v1. GUI instances are built in
  code (`src/gui/`), not authored in Studio.
- **Filesystem is source of truth.** Never edit Rojo-synced scripts in
  Studio; never commit binary place files (`.rbxl`/`.rbxlx`), Roblox
  credentials, place/universe IDs, or tokens.
- **Areas / one writer each:** `src/server`, `src/client` + `src/gui`,
  `src/shared` + `tests` + CI. `src/shared/Remotes.luau` is the single
  remotes contract — changes are Tier B review, as are DataStore/save
  code, monetization, and RNG/economy outcome logic.
- **Toolchain is pinned** in `rokit.toml`; bump pins deliberately in
  their own PR. CI (StyLua, Selene, luau-lsp, Lune tests, Rojo build)
  must be green before merge; `muse-integrator-2` merges this repo.
- Balance numbers live in `docs/DESIGN.md` until T2 moves tuning into
  `src/shared/Config.luau`; keep the two in sync when either changes.
