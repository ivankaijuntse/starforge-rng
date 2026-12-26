--!strict
-- Shared tuning config (T2, agent-board #413). Every value here comes from
-- docs/DESIGN.md (agent-board #406); keep the two in sync when either
-- changes. The server is the source of truth for outcomes: clients read
-- these values for display (odds panel, costs) and prediction only, and
-- never send amounts or rarities back. No paid random rolls, ever: nothing
-- in Monetization changes odds, luck, pity, shards, or Dark Matter.

-- Tier/mutation/track ids match the unions in Types.luau; keep in sync.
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

export type RarityTierConfig = {
	name: TierName,
	displayName: string,
	weight: number,
	baseIncomePerSecond: number,
}

export type BodyConfig = {
	id: string,
	name: string,
	tier: TierName,
	incomeMultiplier: number,
}

export type MutationConfig = {
	id: string,
	name: string,
	oddsPercent: number,
	incomeMultiplier: number,
}

export type UpgradeTrackConfig = {
	id: string,
	maxLevel: number,
	baseCost: number?,
	costGrowth: number?,
	explicitCosts: { number }?,
}

export type DmTreeNodeConfig = {
	id: string,
	cost: number,
	maxRank: number,
	description: string,
}

export type MonetizationConfig = {
	id: string,
	name: string,
	priceRobux: number,
}

-- Rarity table (#406 section 2). Weights are per 1,000,000 and sum to
-- exactly 1,000,000; within a tier each body is equally likely. Income is
-- Stardust/sec while slotted, before mutation/Forge/Dark Matter multipliers.
local rarityTiers: { RarityTierConfig } = {
	{ name = "Common", displayName = "Common", weight = 550_000, baseIncomePerSecond = 1 },
	{ name = "Uncommon", displayName = "Uncommon", weight = 270_000, baseIncomePerSecond = 3 },
	{ name = "Rare", displayName = "Rare", weight = 120_000, baseIncomePerSecond = 10 },
	{ name = "Epic", displayName = "Epic", weight = 42_000, baseIncomePerSecond = 35 },
	{ name = "Legendary", displayName = "Legendary", weight = 14_000, baseIncomePerSecond = 120 },
	{ name = "Mythic", displayName = "Mythic", weight = 3_200, baseIncomePerSecond = 450 },
	{ name = "Cosmic", displayName = "Cosmic", weight = 700, baseIncomePerSecond = 1_800 },
	{ name = "Singularity", displayName = "Singularity", weight = 99, baseIncomePerSecond = 12_000 },
	{ name = "EventHorizon", displayName = "Event Horizon", weight = 1, baseIncomePerSecond = 150_000 },
}

-- The 30 bodies (#406 section 2). The four bodies in a tier use
-- 0.8x / 1.0x / 1.25x / 1.5x of the tier base income (Cosmic 0.8/1.0/1.25,
-- Singularity 0.8/1.25, Event Horizon 1.0).
local bodies: { BodyConfig } = {
	{ id = "pebble-asteroid", name = "Pebble Asteroid", tier = "Common", incomeMultiplier = 0.8 },
	{ id = "dust-comet", name = "Dust Comet", tier = "Common", incomeMultiplier = 1 },
	{ id = "ice-chunk", name = "Ice Chunk", tier = "Common", incomeMultiplier = 1.25 },
	{ id = "rusty-meteoroid", name = "Rusty Meteoroid", tier = "Common", incomeMultiplier = 1.5 },
	{ id = "amber-moonlet", name = "Amber Moonlet", tier = "Uncommon", incomeMultiplier = 0.8 },
	{ id = "verdant-planetoid", name = "Verdant Planetoid", tier = "Uncommon", incomeMultiplier = 1 },
	{ id = "twin-pebbles", name = "Twin Pebbles", tier = "Uncommon", incomeMultiplier = 1.25 },
	{ id = "crystal-asteroid", name = "Crystal Asteroid", tier = "Uncommon", incomeMultiplier = 1.5 },
	{ id = "ocean-world", name = "Ocean World", tier = "Rare", incomeMultiplier = 0.8 },
	{ id = "ember-world", name = "Ember World", tier = "Rare", incomeMultiplier = 1 },
	{ id = "ringed-giant", name = "Ringed Giant", tier = "Rare", incomeMultiplier = 1.25 },
	{ id = "aurora-planet", name = "Aurora Planet", tier = "Rare", incomeMultiplier = 1.5 },
	{ id = "solar-flare-star", name = "Solar Flare Star", tier = "Epic", incomeMultiplier = 0.8 },
	{ id = "frost-giant", name = "Frost Giant", tier = "Epic", incomeMultiplier = 1 },
	{ id = "magnetar-pup", name = "Magnetar Pup", tier = "Epic", incomeMultiplier = 1.25 },
	{ id = "golden-dwarf", name = "Golden Dwarf", tier = "Epic", incomeMultiplier = 1.5 },
	{ id = "crimson-supergiant", name = "Crimson Supergiant", tier = "Legendary", incomeMultiplier = 0.8 },
	{ id = "azure-hypergiant", name = "Azure Hypergiant", tier = "Legendary", incomeMultiplier = 1 },
	{ id = "pulsar", name = "Pulsar", tier = "Legendary", incomeMultiplier = 1.25 },
	{ id = "quasar-seed", name = "Quasar Seed", tier = "Legendary", incomeMultiplier = 1.5 },
	{ id = "neutron-star", name = "Neutron Star", tier = "Mythic", incomeMultiplier = 0.8 },
	{ id = "white-dwarf-heart", name = "White Dwarf Heart", tier = "Mythic", incomeMultiplier = 1 },
	{ id = "dark-star", name = "Dark Star", tier = "Mythic", incomeMultiplier = 1.25 },
	{ id = "phoenix-star", name = "Phoenix Star", tier = "Mythic", incomeMultiplier = 1.5 },
	{ id = "galaxy-core", name = "Galaxy Core", tier = "Cosmic", incomeMultiplier = 0.8 },
	{ id = "nebula-mother", name = "Nebula Mother", tier = "Cosmic", incomeMultiplier = 1 },
	{ id = "void-leviathan", name = "Void Leviathan", tier = "Cosmic", incomeMultiplier = 1.25 },
	{ id = "micro-black-hole", name = "Micro Black Hole", tier = "Singularity", incomeMultiplier = 0.8 },
	{ id = "kerr-singularity", name = "Kerr Singularity", tier = "Singularity", incomeMultiplier = 1.25 },
	{ id = "event-horizon", name = "Event Horizon", tier = "EventHorizon", incomeMultiplier = 1 },
}

-- Mutations (#406 section 5): independent roll, does not affect rarity odds.
local mutations: { MutationConfig } = {
	{ id = "None", name = "None", oddsPercent = 90, incomeMultiplier = 1 },
	{ id = "Ringed", name = "Ringed", oddsPercent = 5, incomeMultiplier = 2 },
	{ id = "Binary", name = "Binary", oddsPercent = 3, incomeMultiplier = 3 },
	{ id = "Unstable", name = "Unstable", oddsPercent = 1.5, incomeMultiplier = 5 },
	{ id = "VoidTouched", name = "Void-touched", oddsPercent = 0.5, incomeMultiplier = 10 },
}

-- Upgrade tracks (#406 section 6). Cost of level L is
-- baseCost * costGrowth^(L-1), except OrbitSlots which lists explicit costs
-- for slots 7-12. Rolling is manual only (agent-board #607).
local upgradeTracks: { UpgradeTrackConfig } = {
	{ id = "RollSpeed", maxLevel = 10, baseCost = 400, costGrowth = 5 },
	{ id = "Telescope", maxLevel = 20, baseCost = 500, costGrowth = 4 },
	{ id = "Forge", maxLevel = 15, baseCost = 300, costGrowth = 4.5 },
	{ id = "OrbitSlots", maxLevel = 6, explicitCosts = { 2_000, 15_000, 120_000, 1_000_000, 8_000_000, 60_000_000 } },
}

-- Dark Matter tree (#406 section 8); total cost 18 DM.
local dmTree: { DmTreeNodeConfig } = {
	{ id = "StartSlots8", cost = 1, maxRank = 1, description = "Start with 8 slots" },
	{ id = "LuckPlus2", cost = 2, maxRank = 2, description = "+2 Luck Points" },
	{ id = "EpicPity40", cost = 3, maxRank = 1, description = "Epic hard pity 50 to 40" },
	{ id = "ForgeStart3", cost = 3, maxRank = 1, description = "Forge starts at level 3" },
	{ id = "OfflineCap16h", cost = 2, maxRank = 1, description = "Offline cap 4h to 16h" },
	{ id = "SlotAndTelescopeStart", cost = 5, maxRank = 1, description = "+1 starting slot, Telescope starts level 5" },
}

-- Monetization (#406 section 9): deterministic items only, suggested prices
-- (owner sets final Robux prices). None of these changes rarity odds.
local monetization: { MonetizationConfig } = {
	{ id = "PlusTwoOrbitSlots", name = "+2 Orbit Slots", priceRobux = 399 },
	{ id = "DoubleStardust", name = "x2 Stardust", priceRobux = 499 },
	{ id = "OfflineVault", name = "Offline Vault", priceRobux = 199 },
	{ id = "VipPlot", name = "VIP Plot", priceRobux = 599 },
}

local bodiesById: { [string]: BodyConfig } = {}
for _, body in ipairs(bodies) do
	bodiesById[body.id] = body
end

local tiersByName: { [string]: RarityTierConfig } = {}
for _, tier in ipairs(rarityTiers) do
	tiersByName[tier.name] = tier
end

local Config = {
	GameName = "Starforge RNG",

	-- Single version constant (agent-board #495), shown bottom-right by
	-- src/client/VersionLabel.client.luau. Bump this on every merged
	-- change (see AGENTS.md): patch for fixes, minor for features.
	Version = "0.11.1",

	RarityTiers = rarityTiers,
	Bodies = bodies,
	Mutations = mutations,
	UpgradeTracks = upgradeTracks,
	DmTree = dmTree,
	Monetization = monetization,

	-- Roll cooldown / slots (#406 section 6)
	BaseRollCooldownSeconds = 1,
	RollCooldownReductionPerLevel = 0.075,
	MinRollCooldownSeconds = 0.25,
	StartingOrbitSlots = 6,
	MaxFreeOrbitSlots = 12,
	MaxOrbitSlotsWithPass = 14,
	-- Tuned 1.15 -> 1.12 by the #484 balance sim (appendix): with Index
	-- luck included, shipped pacing beat the #406 targets (first prestige
	-- 40.6m vs 48m); 1.12 + IndexMilestoneLuckPoints 1 lands at 48.3m.
	ForgeIncomeMultiplierPerLevel = 1.12,

	-- Luck (#406 section 3): multiplier = 2^(points/10), hard cap 40 points.
	-- A tier at 0-based index i (Epic = 3) and above has its weight
	-- multiplied by LuckMultiplier^((i - 2) / 4); Common-Rare never scale.
	MaxLuckPoints = 40,
	LuckPointsPerDoubling = 10,
	LuckExponentTierOffset = 2,
	LuckExponentDivisor = 4,
	IndexMilestonePercents = { 25, 50, 75, 100 },
	-- +1 per milestone (was +2; #484 sim: Index luck was unmodeled in the
	-- #406 appendix bot and sped rarity pacing ~2x at Mythic/Cosmic).
	IndexMilestoneLuckPoints = 1,
	PrestigeLuckPointsPerBigBang = 1,
	PrestigeLuckPointsMax = 5,
	SupernovaLuckPoints = 5,

	-- Pity (#406 section 4): visible counters, never reset by prestige.
	EpicSoftPityStartRoll = 30,
	EpicSoftPityWeightPerRoll = 0.25,
	EpicHardPityRolls = 50,
	LegendaryHardPityRolls = 300,

	-- Duplicates, shards, crafting (#406 section 5). Event Horizon is not
	-- craftable and grants no shards, so it is absent from both tables.
	DuplicateSalvageIncomeMultiplierLowTier = 15,
	DuplicateSalvageIncomeMultiplierHighTier = 3,
	ShardsByTier = {
		Epic = 1,
		Legendary = 3,
		Mythic = 10,
		Cosmic = 40,
		Singularity = 250,
	},
	CraftCostByTier = {
		Epic = 20,
		Legendary = 60,
		Mythic = 200,
		Cosmic = 800,
		Singularity = 5_000,
	},

	-- Sell / fuse (agent-board #634; DESIGN section 5). Sell value is
	-- SellIncomeSeconds (3 minutes) of the body's own income including
	-- its best mutation, before Forge/Dark Matter multipliers: a
	-- slotted body kept instead earns the same in 3 minutes and is
	-- still owned afterwards, so selling is liquidity (an upgrade
	-- now), never the income-optimal move; it is 12x the Common-Rare
	-- duplicate salvage and 60x the Epic+ salvage because a unique
	-- owned body + mutation is given up, not a duplicate. The credit
	-- lands in the balance only, never lifetime totals, so it cannot
	-- farm the prestige unlock. Rare+ or mutated bodies need a
	-- two-step client confirm (SellConfirmMinTierIndex, Rare = 2).
	-- Fuse consumes FuseBodyCount distinct owned bodies of one tier
	-- into one body of the next tier, highest mutation carrying;
	-- inputs above FuseHighestInputTier (Cosmic) cannot fuse, so
	-- Event Horizon is never minted deterministically.
	SellIncomeSeconds = 180,
	SellConfirmMinTierIndex = 2,
	FuseBodyCount = 3,
	FuseHighestInputTier = "Cosmic",

	-- Prestige, Big Bang (#406 section 8):
	-- Dark Matter gained = floor(sqrt(runLifetimeStardust / 25,000,000)).
	PrestigeUnlockRunStardust = 100_000_000,
	PrestigeDarkMatterDivisor = 25_000_000,
	UnspentDarkMatterIncomeBonus = 0.2,

	-- Offline and events (#406 section 10; base cap 4h per agent-board
	-- #526, tree/pass caps unchanged). Friend boost (#526, cap #635):
	-- +15% Stardust income per friend in the same server, capped at
	-- +50% total, server-counted, free for everyone -- never sold, and
	-- it never touches odds/luck/pity or offline gains.
	OfflineRateFraction = 0.6,
	OfflineCapHours = 4,
	OfflineTreeCapHours = 16,
	OfflinePassCapHours = 24,
	OfflineMinAbsenceSeconds = 300,
	FriendBoostPercentPerFriend = 15,
	FriendBoostMaxPercent = 50,
	SupernovaIntervalSeconds = 2_700,
	SupernovaDurationSeconds = 300,
	SupernovaAnnounceAheadSeconds = 60,
	DailyLoginIncomeMinutes = 30,
	DailyLoginMinStardust = 500,
	DailyLoginShards = 5,
	WeeklyConstellationShards = 25,

	-- Plot / visuals caps (#406 section 2). PlotLayout reads these via
	-- Config; do not restate plot tuning in layout/service code.
	PlotSizeStuds = 64,
	OrbitRingRadiiStuds = { 10, 16 },
	-- Gap between neighbouring plot edges; pitch is size + gap.
	PlotGapStuds = 16,
	-- Plots fill rows of this many columns, then extend in +Z unbounded.
	PlotColumns = 4,
	-- Height of the plot base top surface; orbit rings float above it.
	PlotBaseTopYStuds = 1,
	PlotOrbitHeightStuds = 6,
	-- Spawn pad inset from the plot's south edge.
	PlotSpawnEdgeInsetStuds = 4,
	MaxRenderedBodiesPerPlot = 14,
	PointLightBestBodies = 4,
	ParticleRateCapPerBody = 40,
	RevealSeconds = 0.6,

	-- Timing-slider forge roll (agent-board #606): pressing FORGE starts
	-- a server-owned slider whose marker oscillates bottom->top->bottom
	-- every ForgeSliderPeriodSeconds; the player strikes (click/tap/
	-- space) and the server scores the marker position from its own
	-- elapsed time (ForgeMath.evaluateStrike), never a client-reported
	-- position. Centre of the green zone grants the maximum one-roll
	-- luck bonus, scaling to 0 at the zone edge; outside is no bonus
	-- and no penalty. The bonus is free skill, never sold, and the
	-- 40-point luck cap still applies. A strike not made within
	-- ForgeSliderWindowSeconds times out as a no-bonus strike and the
	-- roll still completes exactly once. After the strike the anvil
	-- sequence strikes once per tier from Common to the final tier at
	-- ForgeStrikeIntervalSeconds per strike, capped at
	-- ForgeAnimationCapSeconds total (interval shortens for top tiers).
	-- #632 lengthened the pauses between tier hits (0.45s -> 0.75s per
	-- strike, cap 3.6s -> 5.25s) while the player's own character
	-- hammers the plot anvil in the world (server-driven, replicated).
	ForgeSliderPeriodSeconds = 1.8,
	ForgeSliderWindowSeconds = 6,
	ForgeGreenZoneHalfWidth = 0.09,
	ForgePerfectHalfWidth = 0.02,
	ForgeGreatHalfWidth = 0.05,
	ForgeZoneCenterMin = 0.15,
	ForgeZoneCenterMax = 0.85,
	ForgeMaxLuckBonusPoints = 5,
	ForgeStrikeLatencyToleranceSeconds = 0.12,
	ForgeStrikeIntervalSeconds = 0.75,
	ForgeAnimationCapSeconds = 5.25,

	totalRarityWeight = function(): number
		local total = 0
		for _, tier in ipairs(rarityTiers) do
			total += tier.weight
		end
		return total
	end,

	bodyById = function(id: string): BodyConfig?
		return bodiesById[id]
	end,

	tierByName = function(name: string): RarityTierConfig?
		return tiersByName[name]
	end,
}

return Config
