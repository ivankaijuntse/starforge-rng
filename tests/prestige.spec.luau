--!strict
-- Pure-logic spec for T9 prestige / Big Bang (agent-board #440):
-- eligibility + Dark Matter gain curve, preview, the reset/keep split
-- (Tier B: the one place run progress is destroyed), Dark Matter tree
-- starting levels, and the unspent-DM income multiplier agreeing with
-- Economy. Runs headless under Lune; no DataModel dependencies.

local Config = require("../src/shared/Config")
local Types = require("../src/shared/Types")
local Economy = require("../src/server/Economy")
local Prestige = require("../src/server/Prestige")

local function approx(actual: number, expected: number): boolean
	return math.abs(actual - expected) < 1e-9
end

local function run(): number
	local checks = 0
	local function check(condition: boolean, message: string)
		assert(condition, message)
		checks += 1
	end

	-- Gain curve from DESIGN section 8: floor(sqrt(run / 25M)), locked
	-- below the 100M unlock whatever the bare formula would give.
	check(Config.PrestigeUnlockRunStardust == 100_000_000, "prestige unlocks at 100M run stardust")
	check(Prestige.darkMatterGainForRun(0, Config) == 0, "no run stardust gains no Dark Matter")
	check(Prestige.darkMatterGainForRun(25_000_000, Config) == 0, "locked run gains nothing at formula 1")
	check(Prestige.darkMatterGainForRun(99_999_999, Config) == 0, "just under unlock still locked")
	check(Prestige.darkMatterGainForRun(100_000_000, Config) == 2, "100M run gains 2 DM")
	check(Prestige.darkMatterGainForRun(224_999_999, Config) == 2, "gain floors below the 225M step")
	check(Prestige.darkMatterGainForRun(225_000_000, Config) == 3, "225M run gains 3 DM")
	check(Prestige.darkMatterGainForRun(400_000_000, Config) == 4, "400M run gains 4 DM")
	check(Prestige.darkMatterGainForRun(2_500_000_000, Config) == 10, "2.5B run gains 10 DM")
	check(Prestige.darkMatterGainForRun(-100_000_000, Config) == 0, "negative run total gains nothing")
	check(Prestige.darkMatterGainForRun(0 / 0, Config) == 0, "NaN run total gains nothing")

	-- Preview is an exact, non-mutating read for the confirm dialog.
	local locked = Types.defaultPlayerState()
	locked.lifetime.stardustThisRun = 50_000_000
	local lockedPreview = Prestige.preview(locked, Config)
	check(not lockedPreview.canPrestige, "preview locked under 100M")
	check(lockedPreview.darkMatterGain == 0, "locked preview gains 0")
	check(lockedPreview.requiredRunStardust == 100_000_000, "preview reports the unlock")
	check(lockedPreview.runStardust == 50_000_000, "preview reports run stardust")
	check(locked.lifetime.stardustThisRun == 50_000_000, "preview does not mutate")

	-- Locked prestige refuses and mutates nothing.
	locked.stardust = 123_456
	locked.ownedBodies["dust-comet"] = { bestMutation = "Ringed", timesRolled = 3 }
	locked.slottedBodyIds = { "dust-comet" }
	locked.upgrades.forge = 4
	local refused = Prestige.applyPrestige(locked, Config)
	check(not refused.ok and refused.error == "PrestigeLocked", "locked prestige returns PrestigeLocked")
	check(locked.stardust == 123_456 and locked.darkMatter == 0, "locked prestige keeps stardust and DM")
	check(locked.ownedBodies["dust-comet"] ~= nil and #locked.slottedBodyIds == 1, "locked prestige keeps bodies")
	check(locked.upgrades.forge == 4 and locked.lifetime.prestiges == 0, "locked prestige keeps upgrades/count")

	-- Successful Big Bang: resets run progress, keeps permanent progress.
	local state = Types.defaultPlayerState()
	state.stardust = 90_000_000
	state.shards = 77
	state.darkMatter = 3
	state.dmTree.LuckPlus2 = 1
	state.ownedBodies["dust-comet"] = { bestMutation = "Binary", timesRolled = 9 }
	state.ownedBodies["event-horizon"] = { bestMutation = "VoidTouched", timesRolled = 1 }
	state.slottedBodyIds = { "dust-comet", "event-horizon" }
	state.upgrades = { rollSpeed = 10, telescope = 20, forge = 15, orbitSlots = 6 }
	state.pity = { sinceEpic = 41, sinceLegendary = 299 }
	state.indexDiscoveries["dust-comet"] = true
	state.indexDiscoveries["event-horizon"] = true
	state.mutationDiscoveries.Binary = true
	state.lifetime = { rolls = 5_000, stardustThisRun = 400_000_000, stardustAllTime = 900_000_000, prestiges = 2 }
	state.lastSeenAt = 1_700_000_000
	state.settings.quality = "Low"

	local preview = Prestige.preview(state, Config)
	check(preview.canPrestige and preview.darkMatterGain == 4, "400M preview can prestige for 4 DM")

	local result = Prestige.applyPrestige(state, Config)
	check(result.ok and result.darkMatterGain == 4, "prestige succeeds and reports 4 DM")
	check(state.darkMatter == 7, "Dark Matter accumulates (3 + 4)")
	check(state.lifetime.prestiges == 3, "prestige count increments")
	check(state.stardust == 0, "stardust resets")
	check(next(state.ownedBodies) == nil and #state.slottedBodyIds == 0, "owned and slotted bodies reset")
	check(
		state.upgrades.rollSpeed == 0
			and state.upgrades.telescope == 0
			and state.upgrades.forge == 0
			and state.upgrades.orbitSlots == 0,
		"all four upgrade tracks reset without DM starting nodes"
	)
	check(state.lifetime.stardustThisRun == 0, "run stardust restarts at 0")
	check(state.shards == 77, "shards are kept")
	check(state.dmTree.LuckPlus2 == 1, "Dark Matter tree is kept")
	check(state.indexDiscoveries["event-horizon"] == true, "Index discoveries are kept")
	check(state.mutationDiscoveries.Binary == true, "mutation discoveries are kept")
	check(state.pity.sinceEpic == 41 and state.pity.sinceLegendary == 299, "pity counters never reset")
	check(state.lifetime.rolls == 5_000, "lifetime rolls are kept")
	check(state.lifetime.stardustAllTime == 900_000_000, "all-time stardust is kept")
	check(state.lastSeenAt == 1_700_000_000 and state.settings.quality == "Low", "lastSeenAt/settings are kept")

	-- A second immediate prestige is locked: the new run starts at 0.
	local again = Prestige.applyPrestige(state, Config)
	check(not again.ok and again.error == "PrestigeLocked", "second immediate prestige is locked")
	check(state.darkMatter == 7 and state.lifetime.prestiges == 3, "locked repeat grants nothing")

	-- Dark Matter tree starting levels apply to the new run.
	local tree = Types.defaultPlayerState()
	tree.dmTree.ForgeStart3 = 1
	tree.dmTree.SlotAndTelescopeStart = 1
	tree.upgrades = { rollSpeed = 5, telescope = 12, forge = 9, orbitSlots = 4 }
	tree.lifetime.stardustThisRun = 100_000_000
	local treeResult = Prestige.applyPrestige(tree, Config)
	check(treeResult.ok and treeResult.darkMatterGain == 2, "tree prestige gains 2 DM at 100M")
	check(tree.upgrades.forge == 3, "ForgeStart3 starts Forge at level 3")
	check(tree.upgrades.telescope == 5, "SlotAndTelescopeStart starts Telescope at level 5")
	check(tree.upgrades.rollSpeed == 0 and tree.upgrades.orbitSlots == 0, "other tracks still reset to 0")

	-- Unspent Dark Matter multiplier: x1.2^DM, and Economy pays exactly
	-- that factor on ticked income.
	local earner = Types.defaultPlayerState()
	local bodyId = Config.Bodies[1].id
	earner.ownedBodies[bodyId] = { bestMutation = "None", timesRolled = 1 }
	earner.slottedBodyIds = { bodyId }
	check(approx(Prestige.incomeMultiplier(earner, Config), 1), "0 DM multiplies income by 1")
	local baseIncome = Economy.incomePerSecond(earner, Config)
	check(baseIncome > 0, "slotted body earns base income")
	earner.darkMatter = 1
	check(approx(Prestige.incomeMultiplier(earner, Config), 1.2), "1 DM multiplies income by 1.2")
	check(approx(Economy.incomePerSecond(earner, Config), baseIncome * 1.2), "Economy pays the 1 DM multiplier")
	earner.darkMatter = 5
	check(approx(Prestige.incomeMultiplier(earner, Config), 1.2 ^ 5), "5 DM multiplies income by 1.2^5")
	check(
		approx(Economy.incomePerSecond(earner, Config), baseIncome * Prestige.incomeMultiplier(earner, Config)),
		"Economy and Prestige multipliers agree"
	)

	return checks
end

return run
