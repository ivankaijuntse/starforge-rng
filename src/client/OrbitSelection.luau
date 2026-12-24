--!strict
-- Pure orbit-display selection + companion geometry (T10, agent-board
-- #417; Binary separation #431). No DataModel
-- dependencies so Lune tests can pin it against mock states; the renderer
-- passes Config data in. Display only: the server decides ownership,
-- slotting, rarity, and currency — this module never mutates state.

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

export type MutationName = "None" | "Ringed" | "Binary" | "Unstable" | "VoidTouched"

export type BodyLike = {
	id: string,
	name: string,
	tier: TierName,
	incomeMultiplier: number,
}

export type TierLike = {
	name: TierName,
	displayName: string,
	weight: number,
	baseIncomePerSecond: number,
}

export type OwnedLike = {
	bestMutation: MutationName,
	timesRolled: number,
}

export type StateLike = {
	ownedBodies: { [string]: OwnedLike },
	slottedBodyIds: { string },
}

export type SelectedBody = {
	body: BodyLike,
	tierRank: number, -- 1 = Common .. 9 = Event Horizon (Config order)
	mutation: MutationName,
	incomePerSecond: number, -- tier base x body multiplier, before mutation
}

local OrbitSelection = {}

-- Best bodies to render, capped at `cap` (Config.MaxRenderedBodiesPerPlot).
-- Slotted bodies are the display set when any are slotted (collection is
-- the base, DESIGN.md pillar 4); otherwise fall back to the best owned
-- bodies so a pre-slotting state still shows something. Unknown ids in
-- state are skipped, never trusted. Order: tier rank, then income, then
-- id, so the best body is first (lights/particles go to the head).
function OrbitSelection.select(
	state: StateLike,
	bodies: { BodyLike },
	tiers: { TierLike },
	cap: number
): { SelectedBody }
	local tierRank: { [TierName]: number } = {}
	local tierIncome: { [TierName]: number } = {}
	for index, tier in ipairs(tiers) do
		tierRank[tier.name] = index
		tierIncome[tier.name] = tier.baseIncomePerSecond
	end
	local bodyById: { [string]: BodyLike } = {}
	for _, body in ipairs(bodies) do
		bodyById[body.id] = body
	end

	local candidateIds: { string } = {}
	if #state.slottedBodyIds > 0 then
		candidateIds = state.slottedBodyIds
	else
		for id in pairs(state.ownedBodies) do
			table.insert(candidateIds, id)
		end
	end

	local selected: { SelectedBody } = {}
	local seen: { [string]: boolean } = {}
	for _, id in ipairs(candidateIds) do
		local body = bodyById[id]
		local owned = state.ownedBodies[id]
		if body ~= nil and owned ~= nil and not seen[id] then
			seen[id] = true
			table.insert(selected, {
				body = body,
				tierRank = tierRank[body.tier] or 0,
				mutation = owned.bestMutation,
				incomePerSecond = (tierIncome[body.tier] or 0) * body.incomeMultiplier,
			})
		end
	end

	table.sort(selected, function(a: SelectedBody, b: SelectedBody): boolean
		if a.tierRank ~= b.tierRank then
			return a.tierRank > b.tierRank
		end
		if a.incomePerSecond ~= b.incomePerSecond then
			return a.incomePerSecond > b.incomePerSecond
		end
		return a.body.id < b.body.id
	end)

	while #selected > math.max(cap, 0) do
		table.remove(selected)
	end
	return selected
end

-- Centre-to-centre distance for a Binary companion: both radii plus a
-- fixed surface gap, so the companion stays outside (visible beside)
-- large primaries instead of hiding inside them at a fixed offset.
function OrbitSelection.companionSeparation(primaryDiameter: number, companionDiameter: number): number
	return (primaryDiameter + companionDiameter) / 2 + 0.6
end

return OrbitSelection
