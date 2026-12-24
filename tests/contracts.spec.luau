--!strict
-- Pure-logic spec for the T2 shared contracts (agent-board #413): Config
-- tuning values from docs/DESIGN.md (#406), the PlayerState schema-v1
-- defaults, and the remote-request validators in Types. Runs headless under
-- Lune; no DataModel dependencies (Remotes.luau is not required here).

local Config = require("../src/shared/Config")
local Types = require("../src/shared/Types")

local function approx(actual: number, expected: number): boolean
	return math.abs(actual - expected) < 1e-9
end

local function run(): number
	local checks = 0
	local function check(condition: boolean, message: string)
		assert(condition, message)
		checks += 1
	end

	-- Rarity table: weights sum to exactly 1,000,000, Epic+ is 6%.
	check(Config.totalRarityWeight() == 1_000_000, "rarity weights sum to 1,000,000")
	check(#Config.RarityTiers == 9, "nine rarity tiers")
	local epicPlusWeight = 0
	for index, tier in ipairs(Config.RarityTiers) do
		if index >= 4 then
			epicPlusWeight += tier.weight
		end
	end
	check(epicPlusWeight == 60_000, "Epic-or-better base chance is 6%")
	local eventHorizon = Config.tierByName("EventHorizon")
	check(eventHorizon ~= nil and eventHorizon.weight == 1, "Event Horizon is 1-in-1,000,000")
	check(Config.tierByName("Nope") == nil, "unknown tier lookup is nil")

	-- Bodies: 30 total, unique ids, per-tier counts 4/4/4/4/4/4/3/2/1.
	check(#Config.Bodies == 30, "30 bodies")
	local seenIds: { [string]: boolean } = {}
	local perTier: { [string]: number } = {}
	for _, body in ipairs(Config.Bodies) do
		check(not seenIds[body.id], "unique body id " .. body.id)
		seenIds[body.id] = true
		perTier[body.tier] = (perTier[body.tier] or 0) + 1
		check(Config.tierByName(body.tier) ~= nil, "body tier exists for " .. body.id)
		check(body.incomeMultiplier > 0, "positive income multiplier for " .. body.id)
	end
	local expectedPerTier: { [string]: number } = {
		Common = 4,
		Uncommon = 4,
		Rare = 4,
		Epic = 4,
		Legendary = 4,
		Mythic = 4,
		Cosmic = 3,
		Singularity = 2,
		EventHorizon = 1,
	}
	for tierName, expected in pairs(expectedPerTier) do
		check(perTier[tierName] == expected, "body count for " .. tierName)
	end
	local pulsar = Config.bodyById("pulsar")
	check(pulsar ~= nil and pulsar.tier == "Legendary", "bodyById finds pulsar")
	check(Config.bodyById("nope") == nil, "unknown body lookup is nil")

	-- Mutations: odds sum to 100%, expected multiplier 1.215x.
	local oddsTotal = 0
	local expectedMultiplier = 0
	for _, mutation in ipairs(Config.Mutations) do
		oddsTotal += mutation.oddsPercent
		expectedMultiplier += mutation.oddsPercent / 100 * mutation.incomeMultiplier
	end
	check(approx(oddsTotal, 100), "mutation odds sum to 100%")
	check(approx(expectedMultiplier, 1.215), "expected mutation multiplier is 1.215x")

	-- Luck / pity constants.
	check(Config.MaxLuckPoints == 40, "luck cap is 40 points")
	check(Config.LuckPointsPerDoubling == 10, "luck multiplier is 2^(points/10)")
	check(Config.EpicSoftPityStartRoll == 30, "Epic soft pity starts at roll 30")
	check(Config.EpicHardPityRolls == 50, "Epic hard pity at 50")
	check(Config.LegendaryHardPityRolls == 300, "Legendary hard pity at 300")
	check(Config.IndexMilestoneLuckPoints == 1, "Index milestones grant +1 luck each (#484 sim)")
	check(approx(Config.ForgeIncomeMultiplierPerLevel, 1.12), "Forge income x1.12/level (#484 sim)")

	-- Upgrade tracks: levels, formula inputs, explicit slot costs.
	check(#Config.UpgradeTracks == 4, "four purchasable upgrade tracks")
	local tracksById: { [string]: any } = {}
	for _, track in ipairs(Config.UpgradeTracks) do
		tracksById[track.id] = track
	end
	check(tracksById.RollSpeed.maxLevel == 10 and tracksById.RollSpeed.baseCost == 400, "Roll Speed track")
	check(tracksById.Telescope.maxLevel == 20 and tracksById.Telescope.baseCost == 500, "Telescope track")
	check(tracksById.Forge.maxLevel == 15 and tracksById.Forge.costGrowth == 4.5, "Forge track")
	local slotCosts = tracksById.OrbitSlots.explicitCosts
	check(slotCosts ~= nil and #slotCosts == 6, "six explicit slot costs")
	check(slotCosts[1] == 2_000 and slotCosts[6] == 60_000_000, "slot costs 2K to 60M")
	check(approx(Config.BaseRollCooldownSeconds - 10 * Config.RollCooldownReductionPerLevel, 0.25), "cooldown floor")
	check(Config.MinRollCooldownSeconds == 0.25, "min roll cooldown 0.25s")
	check(Config.AutoRollUnlockLifetimeRolls == 250, "auto-roll unlocks at 250 lifetime rolls")

	-- Shards / crafting: Event Horizon is neither shard source nor craftable.
	check(Config.ShardsByTier.Epic == 1 and Config.ShardsByTier.Singularity == 250, "shard grants")
	check(Config.CraftCostByTier.Legendary == 60 and Config.CraftCostByTier.Singularity == 5_000, "craft costs")
	local shardsTable = Config.ShardsByTier :: { [string]: number }
	local craftTable = Config.CraftCostByTier :: { [string]: number }
	check(shardsTable.EventHorizon == nil, "Event Horizon grants no shards")
	check(craftTable.EventHorizon == nil, "Event Horizon is not craftable")

	-- Prestige: unlock, DM formula divisor, tree total 20 DM.
	check(Config.PrestigeUnlockRunStardust == 100_000_000, "Big Bang unlocks at 100M run Stardust")
	check(Config.PrestigeDarkMatterDivisor == 25_000_000, "DM gain divisor")
	check(math.floor(math.sqrt(100_000_000 / Config.PrestigeDarkMatterDivisor)) == 2, "100M run is 2 DM")
	local treeTotal = 0
	for _, node in ipairs(Config.DmTree) do
		treeTotal += node.cost * node.maxRank
	end
	check(treeTotal == 20, "Dark Matter tree costs 20 DM total")

	-- Offline / events.
	check(approx(Config.OfflineRateFraction, 0.6), "offline rate is 60%")
	check(Config.OfflineCapHours == 4 and Config.OfflinePassCapHours == 24, "offline caps 4h/24h (#526)")
	check(Config.FriendBoostPercentPerFriend == 15, "friend boost +15% per friend (#526)")
	check(Config.SupernovaIntervalSeconds == 2_700 and Config.SupernovaLuckPoints == 5, "supernova cadence")

	-- PlayerState schema v1 defaults, independent per call.
	check(Types.SchemaVersion == 1, "schema version 1")
	local state = Types.defaultPlayerState()
	check(state.version == 1, "default state version")
	check(state.stardust == 0 and state.shards == 0 and state.darkMatter == 0, "default currencies are zero")
	check(next(state.ownedBodies) == nil and #state.slottedBodyIds == 0, "default collection is empty")
	check(state.upgrades.rollSpeed == 0 and state.upgrades.orbitSlots == 0, "default upgrade levels are zero")
	check(state.pity.sinceEpic == 0 and state.pity.sinceLegendary == 0, "default pity counters are zero")
	check(state.lifetime.rolls == 0 and state.lastSeenAt == 0, "default lifetime/lastSeen")
	check(state.settings.autoRoll == false, "auto-roll defaults off")
	local other = Types.defaultPlayerState()
	state.stardust = 99
	check(other.stardust == 0, "default states are independent tables")

	-- Request validators: exact shape only, nothing client-supplied to trust.
	check(Types.isEmptyRequest(nil), "empty request accepts nil")
	check(Types.isEmptyRequest({}), "empty request accepts empty table")
	check(not Types.isEmptyRequest({ amount = 100 }), "roll request with amount rejected")
	check(not Types.isEmptyRequest({ rarity = "Cosmic" }), "roll request with rarity rejected")
	check(not Types.isEmptyRequest("roll"), "non-table empty request rejected")
	check(Types.isUpgradeRequest({ track = "Forge" }), "valid upgrade request")
	check(not Types.isUpgradeRequest({ track = "Luck" }), "unknown upgrade track rejected")
	check(not Types.isUpgradeRequest({ track = "Forge", cost = 0 }), "upgrade request with cost rejected")
	check(not Types.isUpgradeRequest({}), "upgrade request without track rejected")
	check(not Types.isUpgradeRequest(nil), "nil upgrade request rejected")
	check(Types.isPrestigeRequest({ confirm = true }), "confirmed prestige request")
	check(not Types.isPrestigeRequest({ confirm = false }), "unconfirmed prestige rejected")
	check(not Types.isPrestigeRequest({ confirm = true, darkMatter = 99 }), "prestige with amount rejected")

	return checks
end

return run
