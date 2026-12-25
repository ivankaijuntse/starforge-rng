--!strict
-- Shard crafting logic (agent-board #585; costs from
-- docs/DESIGN.md section 5 via Config.CraftCostByTier,
-- owner-confirmed #574). Pure functions over a player state +
-- Config, injected like DmTree so Lune tests pin them headless;
-- CraftService.server.luau owns the StarforgeCraft remote,
-- validation, and rate limit. Server-authoritative: the client
-- names a chosen missing body only (Types.CraftRequest) and the
-- server computes tier/cost and checks ownership/shards from its
-- own state -- client-supplied amounts are never read. The crafted
-- body has no mutation, counts as an Index discovery, and
-- auto-slots by the roll rule (RollCore.autoSlot, injected so this
-- module stays require-free under Lune).

export type BodyConfigLike = {
	id: string,
	tier: string,
}

export type ConfigLike = {
	Bodies: { BodyConfigLike },
	CraftCostByTier: { [string]: number },
}

-- Structural subset of Types.PlayerState this module reads/mutates.
export type StateLike = {
	shards: number,
	ownedBodies: { [string]: { bestMutation: string, timesRolled: number } },
	indexDiscoveries: { [string]: boolean },
	slottedBodyIds: { string },
}

export type CraftResult = {
	ok: boolean,
	-- Types.ErrorCode values: "InvalidRequest" | "NotCraftable" |
	-- "AlreadyOwned" | "InsufficientShards". Rate limiting /
	-- not-loaded are the service layer's errors, not this module's.
	error: string?,
	costPaid: number?,
	slotted: boolean?,
}

-- `any` state: RollCore.autoSlot takes the full PlayerState shape,
-- which StateLike is a subset of; the service passes the real state.
export type AutoSlot = (state: any, bodyId: string) -> boolean

local Craft = {}

local function bodyConfig(config: ConfigLike, bodyId: string): BodyConfigLike?
	for _, candidate in ipairs(config.Bodies) do
		if candidate.id == bodyId then
			return candidate
		end
	end
	return nil
end

-- Craft one chosen missing body. Mutates state (deduct + grant +
-- discovery + auto-slot) only on success; every failure path
-- leaves the state untouched. Discovered-but-not-owned bodies
-- (kept Index, prestige-reset bodies) craft the same as
-- undiscovered ones; "missing" means not currently owned.
function Craft.craft(state: StateLike, config: ConfigLike, bodyId: string, autoSlot: AutoSlot): CraftResult
	if typeof(bodyId) ~= "string" then
		return { ok = false, error = "InvalidRequest" }
	end
	local body = bodyConfig(config, bodyId)
	if body == nil then
		return { ok = false, error = "InvalidRequest" }
	end
	-- Tiers absent from CraftCostByTier (Common-Rare, Event Horizon)
	-- are not craftable; a corrupt cost fails the same way.
	local cost = config.CraftCostByTier[body.tier]
	if cost == nil or cost ~= cost or cost == math.huge or cost <= 0 then
		return { ok = false, error = "NotCraftable" }
	end
	if state.ownedBodies[bodyId] ~= nil then
		return { ok = false, error = "AlreadyOwned" }
	end
	-- Non-finite balance never crafts: NaN < cost is false, so a NaN
	-- balance would otherwise craft for free (#483 pattern).
	local balanceOk = state.shards == state.shards and state.shards ~= math.huge and state.shards >= cost
	if not balanceOk then
		return { ok = false, error = "InsufficientShards" }
	end
	state.shards -= cost
	state.ownedBodies[bodyId] = { bestMutation = "None", timesRolled = 0 }
	state.indexDiscoveries[bodyId] = true
	return { ok = true, costPaid = cost, slotted = autoSlot(state, bodyId) }
end

return Craft
