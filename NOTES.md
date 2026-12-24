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
  `src/shared` -> `ReplicatedStorage` (modules at root: Config, Remotes,
  Types), `src/gui` -> `StarterGui/Gui` (LocalScript, code-generated UI).
- Remotes contract: `src/shared/Remotes.luau`; server creates the
  RemoteFunction instances in ReplicatedStorage, clients wait for them.
  Scaffold ships one ping round-trip (`StarforgePing`), rate-limited
  server-side to one accepted ping per second per player; the
  placeholder HUD (`ResetOnSpawn=false`) is reused on respawn instead
  of stacking copies. T2 defines the full roll/upgrade/prestige/
  state-sync contract (Tier B).
- CI (`.github/workflows/ci.yml`, PR + push to main): Rokit 1.2.0 +
  `rokit install`, StyLua check, Selene, Rojo sourcemap, luau-lsp analyze
  with fetched Roblox definitions (not committed), Lune headless tests,
  Rojo build uploaded as an artifact. CI never publishes.
- Merge partition: `muse-integrator-2` (games) merges; builders open PRs.
  Owner gates: G0 setup (done 2026-12-23), G1 scaffold Studio sync after
  T1 merges, G2 vertical-slice feel, G3 first-playable acceptance.

## Recent work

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
