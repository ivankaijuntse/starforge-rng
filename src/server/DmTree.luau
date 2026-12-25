--!strict
-- Dark Matter tree purchase logic (agent-board #584; nodes/costs from
-- docs/DESIGN.md section 8 via Config.DmTree, owner-confirmed #574).
-- Pure functions over a player state + Config, injected like
-- Upgrades/Prestige so Lune tests pin them headless;
-- DmTreeService.server.luau owns the StarforgeDmTree remote,
-- validation, and rate limit. Server-authoritative: the client names
-- a node only (Types.DmTreePurchaseRequest) and the server computes
-- cost and rank from its own state -- client-supplied amounts are
-- never read. Node effects are already read from state.dmTree by the
-- roll/economy/prestige/HUD code; buying a rank unlocks those paths.
-- Spending Dark Matter also gives up its unspent income multiplier
-- (x1.2 each, Prestige.unspentDarkMatterMultiplier); the panel shows
-- that tradeoff before confirming (PanelMath.dmTreeRows).

-- Mirrors Types.DmTreeNode exactly (keep in sync), same pattern as
-- Upgrades: a string indexer would reject a real PlayerState.
export type DmTreeNodeName =
	"StartSlots8"
	| "LuckPlus2"
	| "AutoRollStart"
	| "EpicPity40"
	| "ForgeStart3"
	| "OfflineCap16h"
	| "SlotAndTelescopeStart"

export type NodeConfigLike = {
	id: string,
	cost: number,
	maxRank: number,
	description: string,
}

export type ConfigLike = {
	DmTree: { NodeConfigLike },
}

-- Structural subset of Types.PlayerState this module reads/mutates.
export type StateLike = {
	darkMatter: number,
	dmTree: { [DmTreeNodeName]: number },
}

export type PurchaseResult = {
	ok: boolean,
	-- Types.ErrorCode values: "InvalidRequest" | "MaxLevel" |
	-- "InsufficientDarkMatter". Rate limiting / not-loaded are the
	-- service layer's errors, not this module's.
	error: string?,
	costPaid: number?,
	newRank: number?,
}

local KNOWN_NODES: { [string]: boolean } = {
	StartSlots8 = true,
	LuckPlus2 = true,
	AutoRollStart = true,
	EpicPity40 = true,
	ForgeStart3 = true,
	OfflineCap16h = true,
	SlotAndTelescopeStart = true,
}

local DmTree = {}

local function nodeConfig(config: ConfigLike, node: DmTreeNodeName): NodeConfigLike?
	for _, candidate in ipairs(config.DmTree) do
		if candidate.id == node then
			return candidate
		end
	end
	return nil
end

function DmTree.isNode(value: any): boolean
	return typeof(value) == "string" and KNOWN_NODES[value] == true
end

-- Current rank; NaN (corrupt state) reads as 0 and negative as 0, so
-- corrupt ranks never block or discount a purchase (#483 pattern).
function DmTree.rankOf(state: StateLike, node: DmTreeNodeName): number
	local rank = state.dmTree[node] or 0
	if rank ~= rank then
		return 0
	end
	return math.max(math.floor(rank), 0)
end

-- Buy one rank. Mutates state (deduct + rank up) only on success;
-- every failure path leaves the state untouched.
function DmTree.purchase(state: StateLike, config: ConfigLike, node: DmTreeNodeName): PurchaseResult
	if not DmTree.isNode(node) then
		return { ok = false, error = "InvalidRequest" }
	end
	local candidate = nodeConfig(config, node)
	if candidate == nil then
		return { ok = false, error = "InvalidRequest" }
	end
	local rank = DmTree.rankOf(state, node)
	if rank >= candidate.maxRank then
		return { ok = false, error = "MaxLevel" }
	end
	local cost = candidate.cost
	-- Non-finite balance/cost never purchases: NaN < cost is false, so
	-- a NaN balance would otherwise buy for free (#483).
	local balanceOk = state.darkMatter == state.darkMatter
		and state.darkMatter ~= math.huge
		and cost == cost
		and cost > 0
		and state.darkMatter >= cost
	if not balanceOk then
		return { ok = false, error = "InsufficientDarkMatter" }
	end
	state.darkMatter -= cost
	local newRank = rank + 1
	state.dmTree[node] = newRank
	return { ok = true, costPaid = cost, newRank = newRank }
end

return DmTree
