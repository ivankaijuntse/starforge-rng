--!strict
-- Pure-logic spec for Index / upgrade-shop display math (agent-board
-- #439): mock states only. Pins completion + milestones, undiscovered
-- "???" entries, per-body effective odds (tier percent split evenly;
-- displayed values sum to exactly 100.0000), mutation index discovery,
-- and upgrade rows (server cost formula, explicit OrbitSlots costs,
-- DM starting-slot bonuses + free cap, max level, affordability).

local Config = require("../src/shared/Config")
local Types = require("../src/shared/Types")
local PanelMath = require("../src/client/PanelMath")
local Odds = require("../src/shared/Odds")

local function tierPercents(luckPoints: number): { [string]: number }
	local percents: { [string]: number } = {}
	for _, odds in ipairs(Odds.effectiveOdds(luckPoints, { sinceEpic = 0, sinceLegendary = 0 })) do
		percents[odds.tier] = odds.percent
	end
	return percents
end

local function run(): number
	local checks = 0
	local function check(condition: boolean, message: string)
		assert(condition, message)
		checks += 1
	end
	local function approx(actual: number, expected: number): boolean
		return math.abs(actual - expected) < 1e-6
	end

	-- Fresh state: nothing discovered, every entry is "???".
	local state = Types.defaultPlayerState()
	local completion = PanelMath.indexCompletion(state, Config)
	check(completion.discovered == 0 and completion.total == 30, "fresh index 0/30")
	check(completion.percent == 0 and completion.milestonesReached == 0, "fresh completion 0%")
	local entries = PanelMath.indexEntries(state, Config, tierPercents(0))
	check(#entries == 30, "one index entry per body")
	check(entries[1].displayName == "???" and not entries[1].discovered, "undiscovered shows ???")
	check(entries[1].tier == "Common" and entries[30].tier == "EventHorizon", "entries in Config order")
	-- Per-body odds: Common 55% over 4 bodies; Event Horizon 0.0001% alone.
	check(approx(entries[1].oddsPercent, 55 / 4), "common body odds split tier percent")
	check(approx(entries[30].oddsPercent, 0.0001), "event horizon body odds")
	local oddsSum = 0
	for _, entry in ipairs(entries) do
		oddsSum += entry.oddsPercent
	end
	check(approx(oddsSum, 100), "per-body odds sum to 100")
	-- Displayed (4-decimal) per-body odds allocate rounding residuals
	-- across bodies, so they sum to exactly 100.0000% (#468: formatting
	-- each body independently summed to 99.9998% at fresh state).
	local function displayedUnits(list: { PanelMath.IndexEntry }): number
		local units = 0
		for _, entry in ipairs(list) do
			units += math.floor(entry.displayOddsPercent * 10_000 + 0.5)
		end
		return units
	end
	check(displayedUnits(entries) == 1_000_000, "displayed per-body odds sum to exactly 100.0000")
	check(approx(entries[25].displayOddsPercent, 0.0233), "cosmic body displayed odds floor at 4 decimals")
	check(approx(entries[28].displayOddsPercent, 0.005), "singularity body gets a rounding residual unit")
	check(approx(entries[30].displayOddsPercent, 0.0001), "event horizon displayed odds")
	for _, luckPoints in ipairs({ 10, 40 }) do
		local luckEntries = PanelMath.indexEntries(state, Config, tierPercents(luckPoints))
		check(displayedUnits(luckEntries) == 1_000_000, "displayed odds sum to 100.0000 at luck " .. luckPoints)
	end

	-- Discovered via Index flag (kept through prestige, not owned) and
	-- via ownership; income/best/times come from the owned record.
	state.indexDiscoveries["pulsar"] = true
	state.ownedBodies["pebble-asteroid"] = { bestMutation = "Ringed", timesRolled = 3 }
	entries = PanelMath.indexEntries(state, Config, tierPercents(0))
	check(entries[1].discovered and entries[1].displayName == "Pebble Asteroid", "owned body discovered")
	check(approx(entries[1].incomePerSecond, 0.8), "body income tier base x multiplier")
	check(entries[1].bestMutation == "Ringed" and entries[1].timesRolled == 3, "best mutation + times rolled")
	local pulsar = entries[19]
	check(pulsar.bodyId == "pulsar" and pulsar.discovered, "index flag discovers without ownership")
	check(pulsar.bestMutation == nil and pulsar.timesRolled == 0, "prestige-kept discovery has no owned record")
	completion = PanelMath.indexCompletion(state, Config)
	check(completion.discovered == 2, "completion counts flag + owned")

	-- Milestones: 9/30 = 30% reaches the 25% milestone only (bodies
	-- 1-8 flagged, plus the pulsar flag above; owned overlaps flags).
	for index = 1, 8 do
		state.indexDiscoveries[Config.Bodies[index].id] = true
	end
	completion = PanelMath.indexCompletion(state, Config)
	check(completion.discovered == 9, "nine discovered (owned overlaps flag set)")
	check(completion.milestonesReached == 1, "25% milestone reached, 50% not")

	-- Mutation index: flag or an owned best mutation discovers it.
	local mutations = PanelMath.mutationEntries(state, Config)
	check(#mutations == 5, "five mutation entries")
	check(mutations[1].id == "None" and not mutations[1].discovered, "None undiscovered fresh")
	check(mutations[2].id == "Ringed" and mutations[2].discovered, "owned best mutation discovers Ringed")
	check(mutations[2].displayName == "Ringed" and mutations[3].displayName == "???", "mutation ??? until found")
	state.mutationDiscoveries.VoidTouched = true
	mutations = PanelMath.mutationEntries(state, Config)
	check(mutations[5].discovered and mutations[5].displayName == "Void-touched", "flag discovers mutation")

	-- Upgrade rows: display order, server cost formula, affordability.
	local shop = Types.defaultPlayerState()
	local rows = PanelMath.upgradeRows(shop, Config)
	check(#rows == 4, "four upgrade rows")
	check(rows[1].track == "RollSpeed" and rows[4].track == "OrbitSlots", "rows in display order")
	check(rows[1].nextCost == 400 and rows[2].nextCost == 500, "level 1 costs are base costs")
	check(rows[3].nextCost == 300 and rows[4].nextCost == 2000, "forge base + first explicit slot cost")
	check(not rows[1].affordable, "nothing affordable at 0 stardust")
	shop.stardust = 400
	rows = PanelMath.upgradeRows(shop, Config)
	check(rows[1].affordable and not rows[2].affordable, "affordability boundary is exact cost")
	shop.upgrades.rollSpeed = 1
	shop.upgrades.forge = 3
	shop.upgrades.orbitSlots = 2
	rows = PanelMath.upgradeRows(shop, Config)
	check(rows[1].nextCost == 2000, "roll speed level 2 costs 400 x 5")
	local forgeCost = rows[3].nextCost
	check(forgeCost ~= nil and approx(forgeCost, 300 * 4.5 ^ 3), "forge cost growth unrounded")
	check(rows[4].nextCost == 120000, "orbit slots explicit cost by level")
	shop.upgrades.rollSpeed = 2
	rows = PanelMath.upgradeRows(shop, Config)
	check(rows[1].effect == "roll cooldown 0.85s", "roll speed effect shows current cooldown")
	check(rows[4].effect == "8 orbit slots", "orbit slots effect shows total slots")

	-- OrbitSlots effect mirrors server Upgrades.orbitSlotCount (#468):
	-- Dark Matter starting-slot bonuses count, free cap 12 applies.
	local dmShop = Types.defaultPlayerState()
	dmShop.dmTree.StartSlots8 = 1
	rows = PanelMath.upgradeRows(dmShop, Config)
	check(rows[4].effect == "8 orbit slots", "StartSlots8 node shows 8 starting slots")
	dmShop.dmTree.SlotAndTelescopeStart = 1
	rows = PanelMath.upgradeRows(dmShop, Config)
	check(rows[4].effect == "9 orbit slots", "SlotAndTelescopeStart adds a starting slot")
	dmShop.upgrades.orbitSlots = 2
	rows = PanelMath.upgradeRows(dmShop, Config)
	check(rows[4].effect == "11 orbit slots", "purchased slots add to DM starting slots")
	dmShop.upgrades.orbitSlots = 6
	rows = PanelMath.upgradeRows(dmShop, Config)
	check(rows[4].effect == "12 orbit slots", "free cap 12 applies with DM bonuses")

	-- Max level: no next cost, never affordable.
	shop.upgrades.rollSpeed = 10
	shop.upgrades.telescope = 20
	shop.upgrades.forge = 15
	shop.upgrades.orbitSlots = 6
	shop.stardust = 1e12
	rows = PanelMath.upgradeRows(shop, Config)
	for _, row in ipairs(rows) do
		check(row.nextCost == nil and not row.affordable, row.track .. " maxed has no next cost")
		check(row.level == row.maxLevel, row.track .. " level at max")
	end

	-- NEXT-goal bar (#522): nearest goal by progress fraction.
	local fresh = Types.defaultPlayerState()
	local goal = PanelMath.nextGoal(fresh, Config)
	check(goal ~= nil and goal.label == "Forge Lv 1", "fresh next goal is cheapest upgrade (Forge)")
	check(goal ~= nil and goal.target == 300 and goal.progress == 0 and not goal.ready, "fresh goal 0/300 not ready")
	fresh.stardust = 300
	goal = PanelMath.nextGoal(fresh, Config)
	check(goal ~= nil and goal.ready and goal.progress == 1, "affordable upgrade goal is ready, progress clamped")
	check(goal ~= nil and goal.current == 300, "ready goal current capped at target")
	-- Index milestone nearer than the upgrade wins: 7/8 bodies (0.875)
	-- vs Forge at 150/300 (0.5).
	local collector = Types.defaultPlayerState()
	collector.stardust = 150
	for i = 1, 7 do
		collector.indexDiscoveries[Config.Bodies[i].id] = true
	end
	goal = PanelMath.nextGoal(collector, Config)
	check(goal ~= nil and goal.unit == "bodies" and goal.target == 8, "index milestone goal 7/8 bodies")
	check(goal ~= nil and approx(goal.progress, 7 / 8), "index goal progress fraction")
	-- Big Bang ready beats everything not ready; Auto-Roll near-unlock
	-- beats a fresh upgrade/Index.
	local banger = Types.defaultPlayerState()
	banger.lifetime.stardustThisRun = Config.PrestigeUnlockRunStardust
	goal = PanelMath.nextGoal(banger, Config)
	check(goal ~= nil and goal.label == "Big Bang unlock" and goal.ready, "big bang goal ready at unlock")
	local roller = Types.defaultPlayerState()
	roller.lifetime.rolls = Config.AutoRollUnlockLifetimeRolls - 1
	goal = PanelMath.nextGoal(roller, Config)
	check(goal ~= nil and goal.label == "Auto-Roll unlock" and not goal.ready, "auto-roll goal near unlock")
	roller.dmTree.AutoRollStart = 1
	goal = PanelMath.nextGoal(roller, Config)
	check(goal ~= nil and goal.label ~= "Auto-Roll unlock", "AutoRollStart node removes auto-roll goal")
	-- Maxed upgrades + complete Index + auto unlocked: only Big Bang.
	local done = Types.defaultPlayerState()
	done.upgrades = { rollSpeed = 10, telescope = 20, forge = 15, orbitSlots = 6 }
	for _, body in ipairs(Config.Bodies) do
		done.indexDiscoveries[body.id] = true
	end
	done.lifetime.rolls = Config.AutoRollUnlockLifetimeRolls
	done.lifetime.stardustThisRun = Config.PrestigeUnlockRunStardust / 2
	goal = PanelMath.nextGoal(done, Config)
	check(goal ~= nil and goal.label == "Big Bang unlock" and approx(goal.progress, 0.5), "only big bang goal remains")

	return checks
end

return run
