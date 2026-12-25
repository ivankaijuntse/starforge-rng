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

-- Stable signature of everything render() depends on (agent-board
-- #582): body id + mutation in slot order, plus the quality setting
-- (it scales particle rates). Balance-only StateSync pushes select
-- the same bodies, so an unchanged signature lets the renderer skip
-- destroying and rebuilding every orbit instance each tick.
function OrbitSelection.signature(selected: { SelectedBody }, quality: string?): string
	local parts: { string } = { quality or "" }
	for _, item in ipairs(selected) do
		table.insert(parts, item.body.id .. ":" .. item.mutation)
	end
	return table.concat(parts, "|")
end

export type PlotLike = {
	slotIndex: number,
	ownerUserId: number,
	centerX: number,
	centerZ: number,
}

export type PlotCentre = {
	x: number,
	z: number,
}

-- Assigned-plot centre for the orbit anchor (agent-board #583, 1A from
-- #574): the plot whose slot matches the player's PlotSlot attribute
-- AND whose owner is the player, so a freed slot reused by someone
-- else (or a stale model from an earlier assignment) never anchors
-- this player's orbit. Nil when unassigned or no such plot exists
-- yet; the renderer keeps its spawn fallback only until then.
-- Non-finite centres are rejected rather than orbiting at NaN.
function OrbitSelection.plotCentre(plots: { PlotLike }, plotSlot: number?, userId: number): PlotCentre?
	if plotSlot == nil then
		return nil
	end
	for _, plot in ipairs(plots) do
		if plot.slotIndex == plotSlot and plot.ownerUserId == userId then
			local x, z = plot.centerX, plot.centerZ
			if x ~= x or z ~= z or x == math.huge or x == -math.huge or z == math.huge or z == -math.huge then
				return nil
			end
			return { x = x, z = z }
		end
	end
	return nil
end

-- Centre-to-centre distance for a Binary companion: both radii plus a
-- fixed surface gap, so the companion stays outside (visible beside)
-- large primaries instead of hiding inside them at a fixed offset.
function OrbitSelection.companionSeparation(primaryDiameter: number, companionDiameter: number): number
	return (primaryDiameter + companionDiameter) / 2 + 0.6
end

export type OrbitSlot = {
	radius: number,
	phase: number, -- radians at t = 0
	speed: number, -- radians per second
	height: number, -- studs above/below the orbit centre
	ringIndex: number, -- 1-based index into the radii list
}

-- Placement for the index-th of `count` rendered bodies (best first):
-- bodies alternate rings so the best bodies spread across radii
-- instead of crowding one ring, phases are evenly spaced *within*
-- each ring (the old global phase bunched same-ring bodies), outer
-- rings start half a step offset and orbit slower (speed falls with
-- sqrt(radius), so linear speed stays calmer instead of growing with
-- radius), and heights stay in a shallow band per ring. Pure so Lune
-- tests pin spacing/speed; the renderer only adds a gentle bob.
function OrbitSelection.orbitSlot(index: number, count: number, radii: { number }): OrbitSlot
	local rings = if #radii > 0 then radii else { 10 }
	local total = math.max(count, 1)
	local slot = math.clamp(index, 1, total)
	local ringIndex = ((slot - 1) % #rings) + 1
	local ringCount = math.floor((total - ringIndex) / #rings) + 1
	local positionInRing = math.floor((slot - 1) / #rings)
	local radius = rings[ringIndex]
	local phase = positionInRing / ringCount * math.pi * 2 + (ringIndex - 1) * (math.pi / math.max(ringCount, 1))
	return {
		radius = radius,
		phase = phase,
		speed = 0.32 * math.sqrt(rings[1] / radius),
		height = (ringIndex - 1) * 1.2 - (#rings - 1) * 0.6 + ((positionInRing % 3) - 1) * 0.35,
		ringIndex = ringIndex,
	}
end

return OrbitSelection
