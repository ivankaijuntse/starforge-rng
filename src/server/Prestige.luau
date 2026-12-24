--!strict
-- Prestige / Big Bang logic (T9, agent-board #440; numbers from
-- docs/DESIGN.md #406 section 8 via Config.luau). Pure functions over a
-- player state + Config, injected like Economy/Upgrades so Lune tests
-- pin them headless; PrestigeService.server.luau owns the remotes,
-- validation, and rate limits. Server-authoritative: eligibility and
-- Dark Matter gain come only from the server's lifetime.stardustThisRun
-- -- the client sends confirm intent (Types.PrestigeRequest), never an
-- amount. Tier B: this is the one place run progress is destroyed, so
-- applyPrestige mutates only on success and the spec pins exactly what
-- resets vs keeps.

export type ConfigLike = {
	PrestigeUnlockRunStardust: number,
	PrestigeDarkMatterDivisor: number,
	UnspentDarkMatterIncomeBonus: number,
}

-- Mirrors Types.Mutation / Types.DmTreeNode exactly (keep in sync):
-- string indexers here would reject a real PlayerState under strict
-- typechecking of tests/ (CI since board #424).
export type MutationName = "None" | "Ringed" | "Binary" | "Unstable" | "VoidTouched"

export type DmTreeNodeName =
	"StartSlots8"
	| "LuckPlus2"
	| "AutoRollStart"
	| "EpicPity40"
	| "ForgeStart3"
	| "OfflineCap16h"
	| "SlotAndTelescopeStart"

-- Structural subset of Types.PlayerState (schema v1) this module reads
-- and mutates. Everything not listed here (shards, Index and mutation
-- discoveries, pity counters, settings, lastSeenAt) is kept through
-- prestige by construction: applyPrestige never touches it.
export type StateLike = {
	stardust: number,
	darkMatter: number,
	dmTree: { [DmTreeNodeName]: number },
	ownedBodies: { [string]: { bestMutation: MutationName, timesRolled: number } },
	slottedBodyIds: { string },
	upgrades: { rollSpeed: number, telescope: number, forge: number, orbitSlots: number },
	lifetime: { rolls: number, stardustThisRun: number, stardustAllTime: number, prestiges: number },
}

-- Types.PrestigePreview minus serverTime (the service stamps that).
export type Preview = {
	canPrestige: boolean,
	darkMatterGain: number,
	requiredRunStardust: number,
	runStardust: number,
}

export type PrestigeResult = {
	ok: boolean,
	-- Types.ErrorCode value "PrestigeLocked". Rate limiting / invalid
	-- request / not-loaded are the service layer's errors, not this
	-- module's.
	error: string?,
	darkMatterGain: number?,
}

local Prestige = {}

-- Dark Matter for a run total (#406 section 8):
-- floor(sqrt(runLifetimeStardust / 25,000,000)), so 100M -> 2, 400M -> 4,
-- 2.5B -> 10. Below the unlock the gain is 0 (locked, whatever the bare
-- formula would give), and corrupt totals (negative, NaN) gain nothing.
function Prestige.darkMatterGainForRun(runStardust: number, config: ConfigLike): number
	if runStardust ~= runStardust or runStardust == math.huge or runStardust < config.PrestigeUnlockRunStardust then
		return 0
	end
	if config.PrestigeDarkMatterDivisor <= 0 then
		return 0
	end
	return math.floor(math.sqrt(runStardust / config.PrestigeDarkMatterDivisor))
end

function Prestige.canPrestige(state: StateLike, config: ConfigLike): boolean
	local runStardust = state.lifetime.stardustThisRun
	return runStardust == runStardust and runStardust ~= math.huge and runStardust >= config.PrestigeUnlockRunStardust
end

-- Exact preview the confirm dialog shows before the player commits
-- (#406 section 8: no prestige without preview). Pure read, no mutation.
function Prestige.preview(state: StateLike, config: ConfigLike): Preview
	local runStardust = state.lifetime.stardustThisRun
	return {
		canPrestige = Prestige.canPrestige(state, config),
		darkMatterGain = Prestige.darkMatterGainForRun(runStardust, config),
		requiredRunStardust = config.PrestigeUnlockRunStardust,
		runStardust = runStardust,
	}
end

-- Unspent Dark Matter income multiplier (#406 section 8): +20% each,
-- multiplicative, (1 + bonus)^DM. Economy.incomePerSecond applies the
-- same factor to ticked income; tests/prestige.spec.luau pins the two
-- in agreement so the previewed bonus is the bonus actually paid.
function Prestige.incomeMultiplier(state: StateLike, config: ConfigLike): number
	-- Corrupt NaN/inf Dark Matter earns no bonus (#483).
	local darkMatter = state.darkMatter
	if darkMatter ~= darkMatter or darkMatter == math.huge then
		darkMatter = 0
	end
	return (1 + config.UnspentDarkMatterIncomeBonus) ^ math.max(darkMatter, 0)
end

-- Big Bang. On success, resets (#406 section 8): Stardust, owned and
-- slotted bodies, and the four upgrade tracks -- except the Dark Matter
-- tree starting levels (ForgeStart3 starts Forge at 3,
-- SlotAndTelescopeStart starts Telescope at 5; node descriptions in
-- Config.DmTree). lifetime.stardustThisRun restarts at 0 for the new
-- run, which also makes a second immediate prestige PrestigeLocked.
-- Keeps: Dark Matter (plus the gain) and tree, Index/mutation
-- discoveries, pity counters, shards, settings, and lifetime rolls /
-- stardustAllTime; lifetime.prestiges increments (the +1 Luck Point per
-- Big Bang, max +5, is read from it by HudMath). Failure mutates
-- nothing.
function Prestige.applyPrestige(state: StateLike, config: ConfigLike): PrestigeResult
	if not Prestige.canPrestige(state, config) then
		return { ok = false, error = "PrestigeLocked" }
	end
	local gain = Prestige.darkMatterGainForRun(state.lifetime.stardustThisRun, config)
	state.darkMatter += gain
	state.lifetime.prestiges += 1
	state.lifetime.stardustThisRun = 0
	state.stardust = 0
	state.ownedBodies = {}
	state.slottedBodyIds = {}
	state.upgrades = {
		rollSpeed = 0,
		telescope = if (state.dmTree.SlotAndTelescopeStart or 0) > 0 then 5 else 0,
		forge = if (state.dmTree.ForgeStart3 or 0) > 0 then 3 else 0,
		orbitSlots = 0,
	}
	return { ok = true, darkMatterGain = gain }
end

return Prestige
