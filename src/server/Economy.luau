--!strict
-- Stardust economy logic (T6, agent-board #437; numbers from
-- docs/DESIGN.md #406 sections 6/8/10 via Config.luau). Pure functions
-- over a player state + Config, injected like HudMath so Lune tests pin
-- them headless; EconomyService.server.luau owns the tick loop, the
-- remotes, and every timestamp. Server-authoritative: clients never
-- supply amounts or timestamps, and offline gains use server time only.
-- The client HUD estimate (HudMath.incomePerSecond) must agree with
-- incomePerSecond here; tests/economy.spec.luau pins that agreement so
-- displayed income is the income actually ticked.

-- Mirrors Config.TierName / Types.RarityTier (keep in sync).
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

export type ConfigLike = {
	RarityTiers: { TierLike },
	Bodies: { BodyLike },
	Mutations: { MutationLike },
	ForgeIncomeMultiplierPerLevel: number,
	UnspentDarkMatterIncomeBonus: number,
	OfflineRateFraction: number,
	OfflineCapHours: number,
	OfflineTreeCapHours: number,
	OfflinePassCapHours: number,
	OfflineMinAbsenceSeconds: number,
	FriendBoostPercentPerFriend: number,
	FriendBoostMaxPercent: number,
}

-- Mirrors Types.Mutation / Types.DmTreeNode exactly (keep in sync):
-- string indexers here would reject a real PlayerState under strict
-- typechecking of tests/ (CI since board #424).
export type MutationName = "None" | "Ringed" | "Binary" | "Unstable" | "VoidTouched"

export type DmTreeNodeName =
	"StartSlots8"
	| "LuckPlus2"
	| "EpicPity40"
	| "ForgeStart3"
	| "OfflineCap16h"
	| "SlotAndTelescopeStart"

-- Structural subset of Types.PlayerState (schema v2) this module reads
-- and mutates. The full state table is passed in and mutated in place.
export type StateLike = {
	stardust: number,
	darkMatter: number,
	dmTree: { [DmTreeNodeName]: number },
	ownedBodies: { [string]: { bestMutation: MutationName, timesRolled: number } },
	slottedBodyIds: { string },
	upgrades: { rollSpeed: number, telescope: number, forge: number, orbitSlots: number },
	lifetime: { rolls: number, stardustThisRun: number, stardustAllTime: number, prestiges: number },
	lastSeenAt: number,
}

export type OfflineQuote = {
	amount: number,
	ratePerSecond: number,
	elapsedSeconds: number,
	creditedSeconds: number,
	capHours: number,
	rateFraction: number,
}

local Economy = {}

-- Stardust/sec from slotted bodies (#406 section 6): tier base x body
-- multiplier x best-mutation multiplier, then Forge^level and
-- (1 + bonus)^unspent Dark Matter (#406 section 8). Owned but unslotted
-- bodies earn nothing. Unknown or unowned slotted ids are ignored and a
-- duplicated slotted id counts once, so a corrupt state cannot mint
-- income the roll service never granted.
function Economy.incomePerSecond(state: StateLike, config: ConfigLike): number
	local tierIncome: { [TierName]: number } = {}
	for _, tier in ipairs(config.RarityTiers) do
		tierIncome[tier.name] = tier.baseIncomePerSecond
	end
	local bodyById: { [string]: BodyLike } = {}
	for _, body in ipairs(config.Bodies) do
		bodyById[body.id] = body
	end
	local mutationMultiplier: { [string]: number } = {}
	for _, mutation in ipairs(config.Mutations) do
		mutationMultiplier[mutation.id] = mutation.incomeMultiplier
	end
	local total = 0
	local counted: { [string]: boolean } = {}
	for _, id in ipairs(state.slottedBodyIds) do
		local body = bodyById[id]
		local owned = state.ownedBodies[id]
		if body ~= nil and owned ~= nil and not counted[id] then
			counted[id] = true
			local mutation = mutationMultiplier[owned.bestMutation] or 1
			total += (tierIncome[body.tier] or 0) * body.incomeMultiplier * mutation
		end
	end
	-- Corrupt NaN/inf levels/balances earn no multiplier (#483):
	-- math.max(NaN, 0) is NaN and would poison the balance via tick.
	local forge = state.upgrades.forge
	if forge ~= forge or forge == math.huge then
		forge = 0
	end
	local darkMatter = state.darkMatter
	if darkMatter ~= darkMatter or darkMatter == math.huge then
		darkMatter = 0
	end
	total *= config.ForgeIncomeMultiplierPerLevel ^ math.max(forge, 0)
	total *= (1 + config.UnspentDarkMatterIncomeBonus) ^ math.max(darkMatter, 0)
	return total
end

local function credit(state: StateLike, amount: number)
	-- NaN amount: amount <= 0 is false, so guard explicitly (#483).
	if amount ~= amount or amount == math.huge or amount <= 0 then
		return
	end
	state.stardust += amount
	state.lifetime.stardustThisRun += amount
	state.lifetime.stardustAllTime += amount
end

-- Friend boost (agent-board #526, cap #635): +FriendBoostPercentPerFriend
-- percent Stardust income per friend in the same server, capped at
-- FriendBoostMaxPercent total. The count is computed by the server from
-- the roster (EconomyService; countFriendsInServer below); a corrupt
-- count (NaN/inf/negative/fractional) degrades to a whole non-negative
-- count so it can never mint or poison income. Free for everyone, never
-- sold, and it never touches odds/luck/pity or offline gains.
function Economy.friendBoostPercent(friendCount: number, config: ConfigLike): number
	if friendCount ~= friendCount or friendCount == math.huge then
		return 0
	end
	local percent = math.max(math.floor(friendCount), 0) * config.FriendBoostPercentPerFriend
	return math.min(percent, math.max(config.FriendBoostMaxPercent, 0))
end

-- Pure friend counting for the boost (#635): how many distinct other
-- roster members are friends of userId, per the server's own pair
-- checks (areFriends wraps IsFriendsWithAsync results cached in
-- EconomyService -- never a client claim). Self, duplicates, and
-- non-positive/non-finite ids (Studio simulations, corrupt roster)
-- never count; non-friends in the server (alts included) add nothing.
function Economy.countFriendsInServer(
	userId: number,
	rosterUserIds: { number },
	areFriends: (number, number) -> boolean
): number
	if userId ~= userId or userId == math.huge or userId <= 0 then
		return 0
	end
	local seen: { [number]: boolean } = {}
	local count = 0
	for _, otherId in ipairs(rosterUserIds) do
		if otherId == otherId and otherId ~= math.huge and otherId > 0 and otherId ~= userId and not seen[otherId] then
			seen[otherId] = true
			if areFriends(userId, otherId) then
				count += 1
			end
		end
	end
	return count
end

function Economy.friendBoostMultiplier(friendCount: number, config: ConfigLike): number
	return 1 + Economy.friendBoostPercent(friendCount, config) / 100
end

-- One income tick over elapsedSeconds of server time. Returns the
-- Stardust credited (fractional balances are kept; display rounds).
-- Non-positive elapsed credits nothing. friendCount is the server's
-- count of the player's friends in this server (friend boost, #526).
function Economy.tick(state: StateLike, config: ConfigLike, elapsedSeconds: number, friendCount: number?): number
	if elapsedSeconds ~= elapsedSeconds or elapsedSeconds == math.huge or elapsedSeconds <= 0 then
		return 0
	end
	local gained = Economy.incomePerSecond(state, config)
		* Economy.friendBoostMultiplier(friendCount or 0, config)
		* elapsedSeconds
	if gained ~= gained or gained == math.huge then
		return 0
	end
	credit(state, gained)
	return gained
end

-- Offline cap in hours (#406 sections 8-10; base 4h per agent-board
-- #526): 4h base, 16h with the OfflineCap16h Dark Matter node, 24h
-- with the Offline Vault pass.
-- Pass ownership is checked by the caller (monetization lands later);
-- the best applicable cap wins.
function Economy.offlineCapHours(state: StateLike, config: ConfigLike, hasOfflineVaultPass: boolean?): number
	local cap = config.OfflineCapHours
	if (state.dmTree.OfflineCap16h or 0) > 0 then
		cap = math.max(cap, config.OfflineTreeCapHours)
	end
	if hasOfflineVaultPass then
		cap = math.max(cap, config.OfflinePassCapHours)
	end
	return cap
end

-- Pure offline-gains quote (#406 section 10): OfflineRateFraction of the
-- current slotted rate over the absence, capped, and only for absences
-- of at least OfflineMinAbsenceSeconds. `now` is a server timestamp;
-- lastSeenAt 0 (never seen) and clock skew backwards quote zero. No
-- rolls, pity, or shards accrue offline, ever.
function Economy.offlineQuote(
	state: StateLike,
	config: ConfigLike,
	now: number,
	hasOfflineVaultPass: boolean?
): OfflineQuote
	local rate = Economy.incomePerSecond(state, config)
	local elapsed = if state.lastSeenAt > 0 then now - state.lastSeenAt else 0
	local capHours = Economy.offlineCapHours(state, config, hasOfflineVaultPass)
	local credited = 0
	if elapsed >= config.OfflineMinAbsenceSeconds then
		credited = math.min(elapsed, capHours * 3600)
	end
	return {
		amount = rate * credited * config.OfflineRateFraction,
		ratePerSecond = rate,
		elapsedSeconds = math.max(elapsed, 0),
		creditedSeconds = credited,
		capHours = capHours,
		rateFraction = config.OfflineRateFraction,
	}
end

-- Quote + credit + stamp lastSeenAt = now (server time). Safe to call
-- twice for one join: the second call sees a zero absence. lastSeenAt
-- never moves backwards.
function Economy.applyOffline(
	state: StateLike,
	config: ConfigLike,
	now: number,
	hasOfflineVaultPass: boolean?
): OfflineQuote
	local quote = Economy.offlineQuote(state, config, now, hasOfflineVaultPass)
	credit(state, quote.amount)
	if now > state.lastSeenAt then
		state.lastSeenAt = now
	end
	return quote
end

return Economy
