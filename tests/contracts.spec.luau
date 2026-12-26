--!strict
-- Pure-logic spec for the T2 shared contracts (agent-board #413): Config
-- tuning values from docs/DESIGN.md (#406), the PlayerState schema-v2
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

	-- Shards / crafting: Event Horizon is neither shard source nor craftable.
	check(Config.ShardsByTier.Epic == 1 and Config.ShardsByTier.Singularity == 250, "shard grants")
	check(Config.CraftCostByTier.Legendary == 60 and Config.CraftCostByTier.Singularity == 5_000, "craft costs")
	local shardsTable = Config.ShardsByTier :: { [string]: number }
	local craftTable = Config.CraftCostByTier :: { [string]: number }
	check(shardsTable.EventHorizon == nil, "Event Horizon grants no shards")
	check(craftTable.EventHorizon == nil, "Event Horizon is not craftable")

	-- Sell / fuse headline numbers (#634, DESIGN section 5).
	check(Config.SellIncomeSeconds == 180, "sell value is 180s of body income")
	check(Config.SellConfirmMinTierIndex == 2, "sell confirm from Rare up")
	check(Config.FuseBodyCount == 3, "fuse consumes 3 bodies")
	check(Config.FuseHighestInputTier == "Cosmic", "Cosmic is the highest fuse input")

	-- Prestige: unlock, DM formula divisor, tree total 18 DM (#607
	-- removed the 2 DM auto-roll node).
	check(Config.PrestigeUnlockRunStardust == 100_000_000, "Big Bang unlocks at 100M run Stardust")
	check(Config.PrestigeDarkMatterDivisor == 25_000_000, "DM gain divisor")
	check(math.floor(math.sqrt(100_000_000 / Config.PrestigeDarkMatterDivisor)) == 2, "100M run is 2 DM")
	local treeTotal = 0
	for _, node in ipairs(Config.DmTree) do
		treeTotal += node.cost * node.maxRank
	end
	check(treeTotal == 18, "Dark Matter tree costs 18 DM total")
	check(#Config.DmTree == 6, "six DM tree nodes")
	check(#Config.Monetization == 4, "four monetization items, no roll-automation pass")

	-- Offline / events.
	check(approx(Config.OfflineRateFraction, 0.6), "offline rate is 60%")
	check(Config.OfflineCapHours == 4 and Config.OfflinePassCapHours == 24, "offline caps 4h/24h (#526)")
	check(Config.FriendBoostPercentPerFriend == 15, "friend boost +15% per friend (#526)")
	check(Config.FriendBoostMaxPercent == 50, "friend boost capped at +50% total (#635)")
	check(Config.SupernovaIntervalSeconds == 2_700 and Config.SupernovaLuckPoints == 5, "supernova cadence")

	-- PlayerState schema v2 defaults, independent per call.
	check(Types.SchemaVersion == 2, "schema version 2")
	local state = Types.defaultPlayerState()
	check(state.version == 2, "default state version")
	check(state.stardust == 0 and state.shards == 0 and state.darkMatter == 0, "default currencies are zero")
	check(next(state.ownedBodies) == nil and #state.slottedBodyIds == 0, "default collection is empty")
	check(state.upgrades.rollSpeed == 0 and state.upgrades.orbitSlots == 0, "default upgrade levels are zero")
	check(state.pity.sinceEpic == 0 and state.pity.sinceLegendary == 0, "default pity counters are zero")
	check(state.lifetime.rolls == 0 and state.lastSeenAt == 0, "default lifetime/lastSeen")
	check(state.settings.quality == "High", "quality defaults High")
	-- any: probing for the removed (#607) setting the type refuses.
	check((state.settings :: any).autoRoll == nil, "no auto-roll setting in schema v2")
	local other = Types.defaultPlayerState()
	state.stardust = 99
	check(other.stardust == 0, "default states are independent tables")

	-- Request validators: exact shape only, nothing client-supplied to trust.
	check(Types.isEmptyRequest(nil), "empty request accepts nil")
	check(Types.isEmptyRequest({}), "empty request accepts empty table")
	check(not Types.isEmptyRequest({ amount = 100 }), "roll request with amount rejected")
	check(not Types.isEmptyRequest({ rarity = "Cosmic" }), "roll request with rarity rejected")
	check(not Types.isEmptyRequest("roll"), "non-table empty request rejected")
	-- Roll intent (#606): exact {action} shape; a forged marker
	-- position/accuracy/rarity can never reach the server scorer.
	check(Types.isRollRequest({ action = "start" }), "roll start request accepted")
	check(Types.isRollRequest({ action = "strike" }), "roll strike request accepted")
	check(not Types.isRollRequest({}), "roll request without action rejected")
	check(not Types.isRollRequest(nil), "nil roll request rejected")
	check(not Types.isRollRequest({ action = "roll" }), "unknown roll action rejected")
	check(not Types.isRollRequest({ action = "strike", position = 0.5 }), "forged marker position rejected")
	check(not Types.isRollRequest({ action = "strike", accuracy = 1 }), "forged accuracy rejected")
	check(not Types.isRollRequest({ action = "start", rarity = "Cosmic" }), "roll start with rarity rejected")
	check(Types.isUpgradeRequest({ track = "Forge" }), "valid upgrade request")
	check(not Types.isUpgradeRequest({ track = "Luck" }), "unknown upgrade track rejected")
	check(not Types.isUpgradeRequest({ track = "Forge", cost = 0 }), "upgrade request with cost rejected")
	check(not Types.isUpgradeRequest({}), "upgrade request without track rejected")
	check(not Types.isUpgradeRequest(nil), "nil upgrade request rejected")
	check(Types.isSellRequest({ bodyId = "pebble-asteroid" }), "valid sell request")
	check(not Types.isSellRequest({ bodyId = "pebble-asteroid", value = 1 }), "sell request with value rejected")
	check(
		Types.isFuseRequest({ bodyIds = { "pebble-asteroid", "dust-comet", "ice-chunk" } }),
		"valid fuse request"
	)
	check(not Types.isFuseRequest({ bodyIds = { "pebble-asteroid" } }), "short fuse request rejected")
	check(Types.isPrestigeRequest({ confirm = true }), "confirmed prestige request")
	check(not Types.isPrestigeRequest({ confirm = false }), "unconfirmed prestige rejected")
	check(not Types.isPrestigeRequest({ confirm = true, darkMatter = 99 }), "prestige with amount rejected")

	-- StateSync guard (#586): client validates server pushes before render.
	local function validSync(): any
		local syncState = Types.defaultPlayerState()
		syncState.ownedBodies["ember"] = { bestMutation = "Ringed", timesRolled = 3 }
		syncState.slottedBodyIds = { "ember" }
		syncState.dmTree.LuckPlus2 = 1
		syncState.indexDiscoveries["ember"] = true
		syncState.mutationDiscoveries.Ringed = true
		return {
			state = syncState,
			serverTime = 1_700_000_000,
			revision = 7,
			session = {
				offlineAmount = 0,
				offlineCreditedSeconds = 0,
				offlineElapsedSeconds = 0,
				offlineCapHours = 4,
				offlineRateFraction = 0.6,
				friendCount = 1,
				friendBoostPercent = 15,
			},
		}
	end
	check(Types.isStateSync(validSync()), "valid state sync accepted")
	local noSession = validSync()
	noSession.session = nil
	check(Types.isStateSync(noSession), "state sync without session accepted")
	check(not Types.isStateSync(nil), "nil state sync rejected")
	check(not Types.isStateSync({ state = Types.defaultPlayerState() }), "state sync without revision rejected")
	local nanRevision = validSync()
	nanRevision.revision = 0 / 0
	check(not Types.isStateSync(nanRevision), "NaN revision rejected")
	local extraKey = validSync()
	extraKey.amount = 100
	check(not Types.isStateSync(extraKey), "state sync with extra key rejected")
	local wrongVersion = validSync()
	wrongVersion.state.version = 99
	check(not Types.isStateSync(wrongVersion), "wrong schema version rejected")
	local missingLifetime = validSync()
	missingLifetime.state.lifetime = nil
	check(not Types.isStateSync(missingLifetime), "state without lifetime rejected")
	local badMutation = validSync()
	badMutation.state.ownedBodies.ember.bestMutation = "Shiny"
	check(not Types.isStateSync(badMutation), "unknown owned-body mutation rejected")
	local badSlotted = validSync()
	badSlotted.state.slottedBodyIds = { 42 }
	check(not Types.isStateSync(badSlotted), "non-string slotted body id rejected")
	local partialSession = validSync()
	partialSession.session.friendCount = nil
	check(not Types.isStateSync(partialSession), "partial session info rejected")
	local badQuality = validSync()
	badQuality.state.settings.quality = "Ultra"
	check(not Types.isStateSync(badQuality), "unknown quality setting rejected")
	local badNode = validSync()
	badNode.state.dmTree = { FreeRolls = 1 }
	check(not Types.isStateSync(badNode), "unknown DM tree node rejected")

	return checks
end

return run
