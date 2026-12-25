--!strict
-- Pure Index / upgrade-shop display math (agent-board #439): collection
-- entries + completion, mutation index, and upgrade rows (level, next
-- cost, affordability) from state + Config. No DataModel dependencies so
-- Lune tests pin it against mock states; Config/state are passed in like
-- HudMath. Display only — the client never decides currency: buying sends
-- the track name only (Types.UpgradeRequest) and the server computes the
-- cost and new level from its own state. Costs shown here use the same
-- Config formula the server charges (docs/DESIGN.md section 6).

export type TierName =
	"Common"
	| "Uncommon"
	| "Rare"
	| "Epic"
	| "Legendary"
	| "Mythic"
	| "Cosmic"
	| "Singularity"
	| "EventHorizon"

-- Mirrors Types.UpgradeTrack (keep in sync).
export type TrackName = "RollSpeed" | "Telescope" | "Forge" | "OrbitSlots"

export type TierLike = {
	name: TierName,
	displayName: string,
	weight: number,
	baseIncomePerSecond: number,
}

export type BodyLike = {
	id: string,
	name: string,
	tier: TierName,
	incomeMultiplier: number,
}

export type MutationLike = {
	id: string,
	name: string,
	oddsPercent: number,
	incomeMultiplier: number,
}

export type DmTreeNodeConfigLike = {
	id: string,
	cost: number,
	maxRank: number,
	description: string,
}

export type TrackConfigLike = {
	id: string,
	maxLevel: number,
	baseCost: number?,
	costGrowth: number?,
	explicitCosts: { number }?,
}

-- Exact record like Config.CraftCostByTier (a string indexer would
-- reject the real Config under luau-lsp); absent tier = not craftable.
export type CraftCostsLike = {
	Epic: number?,
	Legendary: number?,
	Mythic: number?,
	Cosmic: number?,
	Singularity: number?,
}

export type ConfigLike = {
	RarityTiers: { TierLike },
	Bodies: { BodyLike },
	Mutations: { MutationLike },
	UpgradeTracks: { TrackConfigLike },
	DmTree: { DmTreeNodeConfigLike },
	CraftCostByTier: CraftCostsLike,
	UnspentDarkMatterIncomeBonus: number,
	BaseRollCooldownSeconds: number,
	RollCooldownReductionPerLevel: number,
	MinRollCooldownSeconds: number,
	StartingOrbitSlots: number,
	MaxFreeOrbitSlots: number,
	ForgeIncomeMultiplierPerLevel: number,
	IndexMilestonePercents: { number },
	PrestigeUnlockRunStardust: number,
	AutoRollUnlockLifetimeRolls: number,
}

-- Mirrors Types.Mutation so a real PlayerState satisfies StateLike
-- under the CI luau-lsp pass (same pattern as HudMath/Economy).
export type MutationName = "None" | "Ringed" | "Binary" | "Unstable" | "VoidTouched"

-- Mirrors Types.DmTreeNode exactly (keep in sync), same pattern as
-- Upgrades.StateLike: a string indexer would reject a real PlayerState.
export type DmTreeNodeName =
	"StartSlots8"
	| "LuckPlus2"
	| "AutoRollStart"
	| "EpicPity40"
	| "ForgeStart3"
	| "OfflineCap16h"
	| "SlotAndTelescopeStart"

export type StateLike = {
	stardust: number,
	shards: number,
	darkMatter: number,
	dmTree: { [DmTreeNodeName]: number },
	ownedBodies: { [string]: { bestMutation: MutationName, timesRolled: number } },
	upgrades: { rollSpeed: number, telescope: number, forge: number, orbitSlots: number },
	indexDiscoveries: { [string]: boolean },
	mutationDiscoveries: { [MutationName]: boolean },
	lifetime: { rolls: number, stardustThisRun: number, stardustAllTime: number, prestiges: number },
}

export type IndexEntry = {
	bodyId: string,
	-- "???" until discovered (DESIGN section 7 silhouette entry).
	displayName: string,
	tier: TierName,
	tierDisplayName: string,
	discovered: boolean,
	-- Tier base income x body multiplier, before mutation/Forge/DM.
	incomePerSecond: number,
	bestMutation: string?,
	timesRolled: number,
	-- Current effective chance of this body on the next roll, percent:
	-- tier percent split evenly across the bodies in the tier.
	oddsPercent: number,
	-- oddsPercent rounded to 4 decimals for display, with rounding
	-- residuals allocated across body entries (largest remainder, like
	-- Odds.effectiveOdds displayPercent) so the displayed per-body
	-- values sum to exactly 100.0000% (AGENTS.md odds disclosure).
	displayOddsPercent: number,
	-- Currently owned (not just Index-discovered): owned bodies and
	-- tiers with no Config craft cost (Common-Rare, Event Horizon)
	-- have craftCost nil. Display copy of the server cost (#585).
	owned: boolean,
	craftCost: number?,
	craftAffordable: boolean,
}

export type MutationEntry = {
	id: string,
	displayName: string,
	discovered: boolean,
	oddsPercent: number,
	incomeMultiplier: number,
}

export type UpgradeRow = {
	track: TrackName,
	displayName: string,
	effect: string,
	level: number,
	maxLevel: number,
	-- Nil when maxed. Display copy of the server formula; the server
	-- recomputes and charges its own value on purchase.
	nextCost: number?,
	affordable: boolean,
}

export type DmTreeRow = {
	node: DmTreeNodeName,
	displayName: string,
	description: string,
	rank: number,
	maxRank: number,
	-- Nil when maxed. Display copy of Config cost; server recomputes.
	cost: number?,
	affordable: boolean,
	-- Unspent-DM income multiplier before / after buying this rank
	-- (x1.2 per unspent DM, DESIGN section 8): the confirm tradeoff.
	multiplierBefore: number,
	multiplierAfter: number,
}

local DM_NODE_DISPLAY: { [DmTreeNodeName]: string } = {
	StartSlots8 = "Start Slots 8",
	LuckPlus2 = "Luck +2",
	AutoRollStart = "Auto-Roll Start",
	EpicPity40 = "Epic Pity 40",
	ForgeStart3 = "Forge Start 3",
	OfflineCap16h = "Offline Cap 16h",
	SlotAndTelescopeStart = "Slot + Telescope Start",
}

local TRACK_ORDER: { TrackName } = { "RollSpeed", "Telescope", "Forge", "OrbitSlots" }

local TRACK_DISPLAY: { [TrackName]: string } = {
	RollSpeed = "Roll Speed",
	Telescope = "Telescope",
	Forge = "Forge",
	OrbitSlots = "Orbit Slots",
}

local PanelMath = {}

local function levelOf(state: StateLike, track: TrackName): number
	if track == "RollSpeed" then
		return state.upgrades.rollSpeed
	elseif track == "Telescope" then
		return state.upgrades.telescope
	elseif track == "Forge" then
		return state.upgrades.forge
	end
	return state.upgrades.orbitSlots
end

-- One entry per Config body, in Config order. `tierPercents` is the
-- effective per-tier percent (Odds.effectiveOdds percent, keyed by tier
-- name) so each body shows its current effective odds (DESIGN s7).
-- displayOddsPercent allocates 4-decimal rounding residuals across the
-- body entries by largest remainder (ties keep Config order), so the
-- displayed values sum to the tier total at exactly 4 decimals --
-- 100.0000% for real effective odds -- instead of drifting when each
-- body is formatted independently (99.9998% at fresh state, #468).
-- Discovered = Index flag set (kept through prestige) or currently owned.
function PanelMath.indexEntries(
	state: StateLike,
	config: ConfigLike,
	tierPercents: { [string]: number }
): { IndexEntry }
	local tierByName: { [string]: TierLike } = {}
	for _, tier in ipairs(config.RarityTiers) do
		tierByName[tier.name] = tier
	end
	local bodiesInTier: { [string]: number } = {}
	for _, body in ipairs(config.Bodies) do
		bodiesInTier[body.tier] = (bodiesInTier[body.tier] or 0) + 1
	end
	local heldShards = state.shards
	if heldShards ~= heldShards or heldShards == math.huge or heldShards < 0 then
		heldShards = 0
	end
	local entries: { IndexEntry } = {}
	for _, body in ipairs(config.Bodies) do
		local tier = tierByName[body.tier]
		local owned = state.ownedBodies[body.id]
		local discovered = state.indexDiscoveries[body.id] == true or owned ~= nil
		local tierPercent = tierPercents[body.tier] or 0
		local costs = config.CraftCostByTier
		local tierCost: number? = nil
		if body.tier == "Epic" then
			tierCost = costs.Epic
		elseif body.tier == "Legendary" then
			tierCost = costs.Legendary
		elseif body.tier == "Mythic" then
			tierCost = costs.Mythic
		elseif body.tier == "Cosmic" then
			tierCost = costs.Cosmic
		elseif body.tier == "Singularity" then
			tierCost = costs.Singularity
		end
		table.insert(entries, {
			bodyId = body.id,
			displayName = if discovered then body.name else "???",
			tier = body.tier,
			tierDisplayName = if tier ~= nil then tier.displayName else body.tier,
			discovered = discovered,
			incomePerSecond = (if tier ~= nil then tier.baseIncomePerSecond else 0) * body.incomeMultiplier,
			bestMutation = if owned ~= nil then owned.bestMutation else nil,
			timesRolled = if owned ~= nil then owned.timesRolled else 0,
			oddsPercent = tierPercent / math.max(bodiesInTier[body.tier] or 1, 1),
			displayOddsPercent = 0,
			owned = owned ~= nil,
			craftCost = if owned == nil then tierCost else nil,
			craftAffordable = owned == nil and tierCost ~= nil and heldShards >= tierCost,
		})
	end
	local remainders: { { index: number, remainder: number } } = {}
	local assignedUnits = 0
	local totalPercent = 0
	for index, entry in ipairs(entries) do
		local units = math.floor(entry.oddsPercent * 10_000)
		assignedUnits += units
		totalPercent += entry.oddsPercent
		remainders[index] = { index = index, remainder = entry.oddsPercent * 10_000 - units }
		entry.displayOddsPercent = units / 10_000
	end
	table.sort(remainders, function(a: { index: number, remainder: number }, b: { index: number, remainder: number })
		if a.remainder == b.remainder then
			return a.index < b.index
		end
		return a.remainder > b.remainder
	end)
	local leftover = math.floor(totalPercent * 10_000 + 0.5) - assignedUnits
	for i = 1, math.clamp(leftover, 0, #entries) do
		entries[remainders[i].index].displayOddsPercent += 0.0001
	end
	return entries
end

-- Headline completion (DESIGN s7): discovered bodies / total, percent,
-- plus how many Index milestones that reaches (+1 Luck Point each, s3/#484;
-- HudMath.luckPoints counts the same milestones from the raw flags).
function PanelMath.indexCompletion(
	state: StateLike,
	config: ConfigLike
): { discovered: number, total: number, percent: number, milestonesReached: number }
	local discovered = 0
	for _, body in ipairs(config.Bodies) do
		if state.indexDiscoveries[body.id] == true or state.ownedBodies[body.id] ~= nil then
			discovered += 1
		end
	end
	local total = #config.Bodies
	local percent = if total > 0 then discovered / total * 100 else 0
	local milestones = 0
	for _, milestone in ipairs(config.IndexMilestonePercents) do
		if percent >= milestone then
			milestones += 1
		end
	end
	return { discovered = discovered, total = total, percent = percent, milestonesReached = milestones }
end

-- Mutation Index (DESIGN s7): one entry per Config mutation. Discovered
-- = flag set, or some owned body's best mutation is this one.
function PanelMath.mutationEntries(state: StateLike, config: ConfigLike): { MutationEntry }
	local entries: { MutationEntry } = {}
	for _, mutation in ipairs(config.Mutations) do
		local discovered = state.mutationDiscoveries[mutation.id :: MutationName] == true
		if not discovered then
			for _, owned in pairs(state.ownedBodies) do
				if owned.bestMutation == mutation.id then
					discovered = true
					break
				end
			end
		end
		table.insert(entries, {
			id = mutation.id,
			displayName = if discovered then mutation.name else "???",
			discovered = discovered,
			oddsPercent = mutation.oddsPercent,
			incomeMultiplier = mutation.incomeMultiplier,
		})
	end
	return entries
end

local function effectText(state: StateLike, config: ConfigLike, track: TrackName, level: number): string
	if track == "RollSpeed" then
		local cooldown = math.max(
			config.BaseRollCooldownSeconds - level * config.RollCooldownReductionPerLevel,
			config.MinRollCooldownSeconds
		)
		return string.format("roll cooldown %.2fs", cooldown)
	elseif track == "Telescope" then
		return string.format("+%d Luck Points", level)
	elseif track == "Forge" then
		return string.format("income x%.2f", config.ForgeIncomeMultiplierPerLevel ^ level)
	end
	-- Mirror server Upgrades.orbitSlotCount without the +2 pass (pass
	-- ownership is not in client state): Dark Matter starting-slot
	-- bonuses (StartSlots8 raises the start to 8, SlotAndTelescopeStart
	-- adds 1) plus purchased levels, capped at the free cap (#468).
	local slots = config.StartingOrbitSlots
	if (state.dmTree.StartSlots8 or 0) > 0 then
		slots = math.max(slots, 8)
	end
	if (state.dmTree.SlotAndTelescopeStart or 0) > 0 then
		slots += 1
	end
	slots = math.min(slots + level, config.MaxFreeOrbitSlots)
	return string.format("%d orbit slots", slots)
end

-- Upgrade shop rows in display order. Next cost mirrors the server
-- formula (DESIGN s6): baseCost * costGrowth^level, or the explicit
-- per-slot list for OrbitSlots; nil at max level. Unknown tracks in
-- Config are skipped; a missing track config yields no row.
function PanelMath.upgradeRows(state: StateLike, config: ConfigLike): { UpgradeRow }
	local byId: { [string]: TrackConfigLike } = {}
	for _, track in ipairs(config.UpgradeTracks) do
		byId[track.id] = track
	end
	local rows: { UpgradeRow } = {}
	for _, track in ipairs(TRACK_ORDER) do
		local trackConfig = byId[track]
		if trackConfig ~= nil then
			local level = levelOf(state, track)
			local nextCost: number? = nil
			if level < trackConfig.maxLevel then
				if trackConfig.explicitCosts ~= nil then
					nextCost = trackConfig.explicitCosts[level + 1]
				elseif trackConfig.baseCost ~= nil and trackConfig.costGrowth ~= nil then
					nextCost = trackConfig.baseCost * trackConfig.costGrowth ^ level
				end
			end
			table.insert(rows, {
				track = track,
				displayName = TRACK_DISPLAY[track],
				effect = effectText(state, config, track, level),
				level = level,
				maxLevel = trackConfig.maxLevel,
				nextCost = nextCost,
				affordable = nextCost ~= nil and state.stardust >= nextCost,
			})
		end
	end
	return rows
end

-- Dark Matter tree rows in Config order (agent-board #584, DESIGN
-- section 8). Unknown node ids in Config are skipped (the server
-- validator would reject them anyway). multiplierAfter assumes the
-- purchase happens; at max rank / unaffordable it equals before.
function PanelMath.dmTreeRows(state: StateLike, config: ConfigLike): { DmTreeRow }
	local rows: { DmTreeRow } = {}
	local held = state.darkMatter
	if held ~= held or held == math.huge or held < 0 then
		held = 0
	end
	local perDm = 1 + config.UnspentDarkMatterIncomeBonus
	for _, nodeConfig in ipairs(config.DmTree) do
		local displayName = DM_NODE_DISPLAY[nodeConfig.id :: DmTreeNodeName]
		if displayName ~= nil then
			local node = nodeConfig.id :: DmTreeNodeName
			local rank = state.dmTree[node] or 0
			if rank ~= rank then
				rank = 0
			end
			rank = math.max(math.floor(rank), 0)
			local maxed = rank >= nodeConfig.maxRank
			local cost: number? = if maxed then nil else nodeConfig.cost
			local affordable = cost ~= nil and held >= (cost :: number)
			table.insert(rows, {
				node = node,
				displayName = displayName,
				description = nodeConfig.description,
				rank = rank,
				maxRank = nodeConfig.maxRank,
				cost = cost,
				affordable = affordable,
				multiplierBefore = perDm ^ held,
				multiplierAfter = if affordable then perDm ^ (held - (cost :: number)) else perDm ^ held,
			})
		end
	end
	return rows
end

-- Armed (first-click) confirm line for a DM row (agent-board #599):
-- the exact unspent-multiplier tradeoff, shown synchronously on the
-- first click -- never only after the next StateSync -- so a fast
-- second click cannot buy before the tradeoff was on screen. Nil
-- when the row has no next rank to buy.
function PanelMath.dmConfirmText(row: DmTreeRow): string?
	if row.cost == nil then
		return nil
	end
	return string.format(
		"CONFIRM: spend %d DM? Income x%.2f -> x%.2f (click again)",
		row.cost,
		row.multiplierBefore,
		row.multiplierAfter
	)
end

-- Armed (first-click) confirm line for crafting an Index entry
-- (agent-board #585): exact shard cost, shown synchronously on the
-- first click like dmConfirmText, so a fast second click cannot
-- spend unseen. Undiscovered bodies stay "???" until crafted.
-- Nil when the entry cannot be crafted.
function PanelMath.craftConfirmText(entry: IndexEntry): string?
	if entry.craftCost == nil then
		return nil
	end
	return string.format(
		"CONFIRM: craft %s (%s) for %d Shards? No mutation (click again)",
		entry.displayName,
		entry.tierDisplayName,
		entry.craftCost
	)
end

export type NextGoal = {
	label: string,
	current: number,
	target: number,
	unit: string,
	-- 0..1, clamped; 1 means ready to claim/buy/unlock now.
	progress: number,
	ready: boolean,
}

-- NEXT-goal bar (agent-board #522, genre teardown step 1): the single
-- nearest goal -- cheapest-progress next upgrade level (orbit slot /
-- Telescope / Forge / Roll Speed via upgradeRows, so the cost shown is
-- the shop cost), next Index milestone, Big Bang unlock, or Auto-Roll
-- unlock -- by progress fraction, ties keeping the earlier candidate
-- in that order. Display only: no new currency, no economy change, and
-- buying/prestiging still go through the existing server remotes.
-- Nil only when every candidate is complete/maxed.
function PanelMath.nextGoal(state: StateLike, config: ConfigLike): NextGoal?
	local best: NextGoal? = nil
	local function consider(goal: NextGoal)
		goal.progress = math.clamp(goal.progress, 0, 1)
		goal.ready = goal.progress >= 1
		if best == nil or goal.progress > (best :: NextGoal).progress then
			best = goal
		end
	end
	-- Cheapest next level is the upgrade candidate (fresh: Forge 300).
	local cheapest: UpgradeRow? = nil
	for _, row in ipairs(PanelMath.upgradeRows(state, config)) do
		if row.nextCost ~= nil and (cheapest == nil or row.nextCost < (cheapest :: UpgradeRow).nextCost :: number) then
			cheapest = row
		end
	end
	if cheapest ~= nil then
		local row = cheapest :: UpgradeRow
		local cost = row.nextCost :: number
		consider({
			label = string.format("%s Lv %d", row.displayName, row.level + 1),
			current = math.min(state.stardust, cost),
			target = cost,
			unit = "Stardust",
			progress = if cost > 0 then state.stardust / cost else 1,
			ready = false,
		})
	end
	local completion = PanelMath.indexCompletion(state, config)
	for _, milestone in ipairs(config.IndexMilestonePercents) do
		if completion.percent < milestone then
			local needed = math.ceil(milestone / 100 * completion.total)
			consider({
				label = string.format("Index %d%% milestone (+1 Luck)", milestone),
				current = completion.discovered,
				target = needed,
				unit = "bodies",
				progress = if needed > 0 then completion.discovered / needed else 1,
				ready = false,
			})
			break
		end
	end
	consider({
		label = "Big Bang unlock",
		current = math.min(state.lifetime.stardustThisRun, config.PrestigeUnlockRunStardust),
		target = config.PrestigeUnlockRunStardust,
		unit = "run Stardust",
		progress = state.lifetime.stardustThisRun / config.PrestigeUnlockRunStardust,
		ready = false,
	})
	if state.lifetime.rolls < config.AutoRollUnlockLifetimeRolls and (state.dmTree.AutoRollStart or 0) == 0 then
		consider({
			label = "Auto-Roll unlock",
			current = state.lifetime.rolls,
			target = config.AutoRollUnlockLifetimeRolls,
			unit = "rolls",
			progress = state.lifetime.rolls / config.AutoRollUnlockLifetimeRolls,
			ready = false,
		})
	end
	return best
end

return PanelMath
