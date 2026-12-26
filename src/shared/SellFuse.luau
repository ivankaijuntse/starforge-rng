--!strict
-- Sell / fuse logic (agent-board #634; numbers in Config, design in
-- docs/DESIGN.md section 5). Pure functions over a player state, shared
-- like Odds: the client reads previews/values for display only and the
-- server re-runs the same validation against its own state before
-- mutating, so a forged or duplicate request can never mint Stardust
-- or bodies. SellFuseService.server.luau owns the remotes, rate
-- limits, the loaded gate, and the forge-in-progress check.
--
-- Owned bodies are unique per body id (Types.OwnedBody: best mutation
-- + times rolled), so selling removes that body (Index discovery is
-- kept, like prestige) and fusing consumes three distinct owned bodies
-- of one tier. The fuse result is the first unowned body of the next
-- tier in Config order (deterministic, previewed exactly); when every
-- next-tier body is already owned it is the next-tier body at the
-- strongest input's roster position, converted like a duplicate roll
-- (mutation upgrade, else salvage + shards). The highest input
-- mutation carries to the result. Singularity/Event Horizon cannot
-- fuse upward: Event Horizon stays the 1-in-1,000,000 roll chase and
-- is never minted deterministically (it is not craftable either).
--
-- Sell value is Config.SellIncomeSeconds of the body's own income
-- (tier base x body multiplier x best-mutation multiplier, before
-- Forge/Dark Matter multipliers). Credits land in the Stardust
-- balance only, never lifetime run/all-time totals: liquidating a
-- body is not new earnings, so sell/fuse cannot farm the prestige
-- unlock. No save-schema change: only existing PlayerState fields
-- are read/mutated.

-- Roblox requires siblings by instance; Lune has no `script` global and
-- requires by relative path. Same modules either way (Odds pattern).
local Config = (
	if script then require(script.Parent.Config) else require("./Config")
) :: typeof(require(script.Parent.Config))
local RarityData = (
	if script then require(script.Parent.RarityData) else require("./RarityData")
) :: typeof(require(script.Parent.RarityData))

-- Mirrors Types.Mutation / Types.RarityTier (keep in sync).
export type Mutation = "None" | "Ringed" | "Binary" | "Unstable" | "VoidTouched"
export type RarityTier =
	"Common"
	| "Uncommon"
	| "Rare"
	| "Epic"
	| "Legendary"
	| "Mythic"
	| "Cosmic"
	| "Singularity"
	| "EventHorizon"

-- Structural subset of Types.PlayerState this module reads/mutates.
export type StateLike = {
	stardust: number,
	shards: number,
	ownedBodies: { [string]: { bestMutation: Mutation, timesRolled: number } },
	slottedBodyIds: { string },
	indexDiscoveries: { [string]: boolean },
	mutationDiscoveries: { [Mutation]: boolean },
}

export type Options = {
	-- Server-owned forge state (slider pending / anvil animation
	-- lock): sell/fuse are refused while a forge roll is in flight.
	forging: boolean?,
	-- Orbit slot capacity (RollCore.slotCapacity server-side) for
	-- auto-slotting the fuse result and backfilling freed slots.
	slotCapacity: number?,
}

export type SellPreview = {
	ok: boolean,
	-- Types.ErrorCode values: "InvalidRequest" | "NotOwned".
	error: string?,
	value: number?,
	-- Rare+ or mutated bodies need the client's two-step confirm.
	needsConfirm: boolean?,
}

export type SellResult = {
	ok: boolean,
	error: string?,
	bodyId: string?,
	value: number?,
	backfilledBodyIds: { string }?,
}

export type FusePreview = {
	ok: boolean,
	-- Types.ErrorCode values: "InvalidRequest" | "NotOwned" |
	-- "InvalidFuse" | "TopTier".
	error: string?,
	resultBodyId: string?,
	resultTier: RarityTier?,
	-- Highest input mutation, carried to the result.
	mutation: Mutation?,
	alreadyOwned: boolean?,
	mutationUpgrade: boolean?,
	-- Duplicate-conversion credit when the result is already owned
	-- with an equal/better mutation (0 otherwise).
	salvageStardust: number?,
	shardsGained: number?,
}

export type FuseResult = {
	ok: boolean,
	error: string?,
	resultBodyId: string?,
	resultTier: RarityTier?,
	mutation: Mutation?,
	alreadyOwned: boolean?,
	mutationUpgrade: boolean?,
	salvageStardust: number?,
	shardsGained: number?,
	slotted: boolean?,
	backfilledBodyIds: { string }?,
}

local SellFuse = {}

local function mutationMultiplier(mutation: string): number
	for _, config in ipairs(Config.Mutations) do
		if config.id == mutation then
			return config.incomeMultiplier
		end
	end
	return 1
end

local function isFinite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

-- Stardust value of selling one owned body: SellIncomeSeconds of its
-- income including its best mutation (DESIGN section 5). Nil for an
-- unknown body id; ownership is the caller's check.
function SellFuse.sellValue(bodyId: string, mutation: Mutation): number?
	local body = RarityData.bodyById(bodyId)
	if body == nil then
		return nil
	end
	return body.incomePerSecond * mutationMultiplier(mutation) * Config.SellIncomeSeconds
end

-- Two-step client confirm gate: Rare+ (tier index >=
-- Config.SellConfirmMinTierIndex) or any mutation.
function SellFuse.needsSellConfirm(bodyId: string, mutation: Mutation): boolean
	local body = RarityData.bodyById(bodyId)
	if body == nil then
		return true
	end
	return body.tierIndex >= Config.SellConfirmMinTierIndex or mutation ~= "None"
end

function SellFuse.sellPreview(state: StateLike, bodyId: string): SellPreview
	if typeof(bodyId) ~= "string" or RarityData.bodyById(bodyId) == nil then
		return { ok = false, error = "InvalidRequest" }
	end
	local owned = state.ownedBodies[bodyId]
	if owned == nil then
		return { ok = false, error = "NotOwned" }
	end
	return {
		ok = true,
		value = SellFuse.sellValue(bodyId, owned.bestMutation),
		needsConfirm = SellFuse.needsSellConfirm(bodyId, owned.bestMutation),
	}
end

local function bodyValue(state: StateLike, bodyId: string): number
	local body = RarityData.bodyById(bodyId)
	local owned = state.ownedBodies[bodyId]
	if body == nil or owned == nil then
		return 0
	end
	return body.incomePerSecond * mutationMultiplier(owned.bestMutation)
end

local function removeSlotted(state: StateLike, bodyId: string)
	for index = #state.slottedBodyIds, 1, -1 do
		if state.slottedBodyIds[index] == bodyId then
			table.remove(state.slottedBodyIds, index)
		end
	end
end

-- Fill free orbit slots with the strongest unslotted owned bodies, so
-- selling/fusing a slotted body never leaves a hole while a spare
-- body could be earning. Returns the backfilled ids in slot order.
local function backfill(state: StateLike, capacity: number?): { string }
	local filled: { string } = {}
	if capacity == nil or not isFinite(capacity) then
		return filled
	end
	while #state.slottedBodyIds < capacity do
		local slotted: { [string]: boolean } = {}
		for _, id in ipairs(state.slottedBodyIds) do
			slotted[id] = true
		end
		local bestId: string? = nil
		local bestValue = -1
		for _, body in ipairs(RarityData.Bodies) do
			if state.ownedBodies[body.id] ~= nil and not slotted[body.id] then
				local value = bodyValue(state, body.id)
				if value > bestValue then
					bestId = body.id
					bestValue = value
				end
			end
		end
		if bestId == nil then
			break
		end
		table.insert(state.slottedBodyIds, bestId)
		table.insert(filled, bestId)
	end
	return filled
end

-- Auto-slot by the roll rule (RollCore.autoSlot): free slot first,
-- otherwise replace the weakest slotted body only when strictly
-- beaten. Duplicated here because RollCore is server-only and this
-- module is shared; the rule is pinned against RollCore in tests.
local function autoSlot(state: StateLike, bodyId: string, capacity: number?): boolean
	for _, slottedId in ipairs(state.slottedBodyIds) do
		if slottedId == bodyId then
			return true
		end
	end
	if capacity == nil or not isFinite(capacity) then
		return false
	end
	if #state.slottedBodyIds < capacity then
		table.insert(state.slottedBodyIds, bodyId)
		return true
	end
	if #state.slottedBodyIds > capacity then
		return false
	end
	local newValue = bodyValue(state, bodyId)
	local weakestIndex: number? = nil
	local weakestValue = math.huge
	for index, slottedId in ipairs(state.slottedBodyIds) do
		local value = bodyValue(state, slottedId)
		if value < weakestValue then
			weakestValue = value
			weakestIndex = index
		end
	end
	if weakestIndex ~= nil and newValue > weakestValue then
		state.slottedBodyIds[weakestIndex :: number] = bodyId
		return true
	end
	return false
end

-- Sell one owned body exactly once: every check runs before any
-- mutation, so a duplicate request finds the body gone (NotOwned)
-- and credits nothing. Index/mutation discoveries are kept.
function SellFuse.applySell(state: StateLike, bodyId: string, options: Options?): SellResult
	if options ~= nil and options.forging then
		return { ok = false, error = "ForgeInProgress" }
	end
	local preview = SellFuse.sellPreview(state, bodyId)
	if not preview.ok then
		return { ok = false, error = preview.error }
	end
	local value = preview.value :: number
	-- A corrupt balance must not absorb (or be laundered by) a credit.
	if not isFinite(state.stardust) or not isFinite(value) or value <= 0 then
		return { ok = false, error = "InvalidRequest" }
	end
	state.ownedBodies[bodyId] = nil
	removeSlotted(state, bodyId)
	state.stardust += value
	local filled = backfill(state, if options ~= nil then options.slotCapacity else nil)
	return { ok = true, bodyId = bodyId, value = value, backfilledBodyIds = filled }
end

local EPIC_TIER_INDEX = 3

-- Validate a fuse selection and preview the exact result without
-- mutating: exactly Config.FuseBodyCount distinct owned bodies of
-- one tier at or below Config.FuseHighestInputTier.
function SellFuse.fusePreview(state: StateLike, bodyIds: { string }): FusePreview
	if typeof(bodyIds) ~= "table" or #bodyIds ~= Config.FuseBodyCount then
		return { ok = false, error = "InvalidFuse" }
	end
	-- Top-tier cap first (#634): the roster has only 2 Singularity
	-- bodies and 1 Event Horizon, so a same-tier selection above
	-- Cosmic is necessarily duplicated/unowned -- it still reports
	-- TopTier, never a fuse upward into Event Horizon.
	local highestInputIndex = RarityData.tierIndex(Config.FuseHighestInputTier :: RarityTier)
	local firstBody = if typeof(bodyIds[1]) == "string" then RarityData.bodyById(bodyIds[1]) else nil
	if firstBody ~= nil and firstBody.tierIndex > highestInputIndex then
		local allSameTier = true
		for _, bodyId in ipairs(bodyIds) do
			local candidate = if typeof(bodyId) == "string" then RarityData.bodyById(bodyId) else nil
			if candidate == nil or candidate.tier ~= firstBody.tier then
				allSameTier = false
				break
			end
		end
		if allSameTier then
			return { ok = false, error = "TopTier" }
		end
	end
	local seen: { [string]: boolean } = {}
	local tier: RarityTier? = nil
	local tierIndex = -1
	local mutation: Mutation = "None"
	local strongestPosition = 1
	local strongestMultiplier = -1
	for _, bodyId in ipairs(bodyIds) do
		if typeof(bodyId) ~= "string" or seen[bodyId] then
			return { ok = false, error = "InvalidFuse" }
		end
		seen[bodyId] = true
		local body = RarityData.bodyById(bodyId)
		if body == nil then
			return { ok = false, error = "InvalidRequest" }
		end
		local owned = state.ownedBodies[bodyId]
		if owned == nil then
			return { ok = false, error = "NotOwned" }
		end
		if tier == nil then
			tier = body.tier
			tierIndex = body.tierIndex
		elseif body.tier ~= tier then
			return { ok = false, error = "InvalidFuse" }
		end
		if mutationMultiplier(owned.bestMutation) > mutationMultiplier(mutation) then
			mutation = owned.bestMutation
		end
		-- Roster position of the strongest input (Config order within
		-- the tier), for the all-owned duplicate-conversion fallback.
		local position = 1
		for index, candidate in ipairs(RarityData.bodiesInTier(body.tier)) do
			if candidate.id == bodyId then
				position = index
				break
			end
		end
		local multiplier = body.incomePerSecond
		if multiplier > strongestMultiplier then
			strongestMultiplier = multiplier
			strongestPosition = position
		end
	end
	if tierIndex > highestInputIndex then
		return { ok = false, error = "TopTier" }
	end
	local nextTierConfig = Config.RarityTiers[tierIndex + 2]
	assert(nextTierConfig ~= nil, "fuse next tier must exist")
	local nextTier = nextTierConfig.name :: RarityTier
	local candidates = RarityData.bodiesInTier(nextTier)
	local result = candidates[math.min(strongestPosition, #candidates)]
	for _, candidate in ipairs(candidates) do
		if state.ownedBodies[candidate.id] == nil then
			result = candidate
			break
		end
	end
	local existing = state.ownedBodies[result.id]
	local alreadyOwned = existing ~= nil
	local mutationUpgrade = existing ~= nil
		and mutationMultiplier(mutation) > mutationMultiplier(existing.bestMutation)
	local salvage = 0
	local shards = 0
	if alreadyOwned and not mutationUpgrade then
		-- Duplicate conversion, same formula as a duplicate roll
		-- (DESIGN section 5): salvage seconds of result income at the
		-- carried mutation, plus Epic+ Star Shards.
		local salvageMultiplier = if result.tierIndex >= EPIC_TIER_INDEX
			then Config.DuplicateSalvageIncomeMultiplierHighTier
			else Config.DuplicateSalvageIncomeMultiplierLowTier
		salvage = salvageMultiplier * result.incomePerSecond * mutationMultiplier(mutation)
		shards = (Config.ShardsByTier :: { [string]: number })[nextTier] or 0
	end
	return {
		ok = true,
		resultBodyId = result.id,
		resultTier = nextTier,
		mutation = mutation,
		alreadyOwned = alreadyOwned,
		mutationUpgrade = mutationUpgrade,
		salvageStardust = salvage,
		shardsGained = shards,
	}
end

-- Fuse exactly once: preview validation first, then consume the
-- inputs and grant/upgrade/convert the result in one step. A
-- duplicate request finds its inputs gone and grants nothing.
function SellFuse.applyFuse(state: StateLike, bodyIds: { string }, options: Options?): FuseResult
	if options ~= nil and options.forging then
		return { ok = false, error = "ForgeInProgress" }
	end
	local preview = SellFuse.fusePreview(state, bodyIds)
	if not preview.ok then
		return { ok = false, error = preview.error }
	end
	local salvage = preview.salvageStardust :: number
	local shards = preview.shardsGained :: number
	if (salvage > 0 and not isFinite(state.stardust)) or (shards > 0 and not isFinite(state.shards)) then
		return { ok = false, error = "InvalidRequest" }
	end
	local resultBodyId = preview.resultBodyId :: string
	local mutation = preview.mutation :: Mutation
	for _, bodyId in ipairs(bodyIds) do
		state.ownedBodies[bodyId] = nil
		removeSlotted(state, bodyId)
	end
	if preview.alreadyOwned then
		local existing = state.ownedBodies[resultBodyId]
		if preview.mutationUpgrade and existing ~= nil then
			existing.bestMutation = mutation
		end
		state.stardust += salvage
		state.shards += shards
	else
		state.ownedBodies[resultBodyId] = { bestMutation = mutation, timesRolled = 0 }
	end
	state.indexDiscoveries[resultBodyId] = true
	state.mutationDiscoveries[mutation] = true
	local capacity = if options ~= nil then options.slotCapacity else nil
	local slotted = autoSlot(state, resultBodyId, capacity)
	local filled = backfill(state, capacity)
	return {
		ok = true,
		resultBodyId = resultBodyId,
		resultTier = preview.resultTier,
		mutation = mutation,
		alreadyOwned = preview.alreadyOwned,
		mutationUpgrade = preview.mutationUpgrade,
		salvageStardust = salvage,
		shardsGained = shards,
		slotted = slotted,
		backfilledBodyIds = filled,
	}
end

return SellFuse
