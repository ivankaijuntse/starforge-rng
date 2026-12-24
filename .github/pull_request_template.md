Board: #<!-- agent-board issue number -->
Areas touched: <!-- e.g. src/shared + tests; one writer per area -->
Tier: <!-- A, or B + why (remotes/DataStore/monetization/RNG/>300 lines/2nd attempt) -->

## What / why

<!-- One logical change. Target <200 changed lines; split >400. -->

## Checks run (with counts)

- [ ] `stylua --check src/ tests/` + `selene src/ tests/`
- [ ] `luau-lsp analyze ... src/ tests/`
- [ ] `lune run tests/run.luau` — ___ checks passed
- [ ] `rojo build` / CI green: <!-- link -->
- Studio playtest: <!-- done / N/A + reason -->

## Context

- [ ] `NOTES.md` updated in this PR (Recent work + reference touched)
- [ ] `README.md` / `docs/DESIGN.md` updated if player/setup/design-facing
- Out-of-scope files in diff: none <!-- or list + why -->
