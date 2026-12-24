# Starforge RNG

A Roblox RNG collection game: every roll creates a star, rare rolls create
black holes, and your best bodies orbit your plot where other players can
see them. Free core rolls always — no paid rolls, luck, or pity — with odds
disclosed in-game at all times.

Design and balance source of truth: [`docs/DESIGN.md`](docs/DESIGN.md)
(agent-board #406). Build plan and task breakdown: agent-board #407/#408.

## Status

Scaffold (T1): Rojo layout, pinned toolchain, CI, and an empty-but-running
loop (server heartbeat, one ping remote round-trip, placeholder HUD, one
headless test). Gameplay tasks (T2 contracts onward) build on this.

## Layout

Filesystem is the source of truth for code; Roblox Studio is the
build/playtest/publish target only. This is a partially-managed Rojo
project: Rojo syncs code trees only, while map/art/Lighting live in the
Studio place and are never committed as binary place files.

```
default.project.json   Rojo tree (see below)
rokit.toml             pinned toolchain
src/server/            -> ServerScriptService/Server (authoritative logic)
src/client/            -> StarterPlayerScripts/Client (input/UI, untrusted)
src/shared/            -> ReplicatedStorage (Config, Remotes contract, Types)
src/gui/               -> StarterGui/Gui (code-generated UI only)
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
