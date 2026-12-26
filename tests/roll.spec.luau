--!strict
-- Pure-logic spec for the server roll system (T5, agent-board #436;
-- numbers pinned to docs/DESIGN.md #406 sections 3-6). Injected
-- random01 values and clock times pin tier/body/mutation draws, the
-- cooldown/rate-limit gate, and duplicate handling headless.

local RollCore = require("../src/server/RollCore")
local Types = require("../src/shared/Types")

local function freshState()
	return Types.defaultPlayerState()
end

local function approx(actual: number, expected: number): boolean
	return math.abs(actual - expected) < 1e-9
end

-- Deterministic draws: tier 0 is the lowest tier the pity state allows
-- (Common normally, Epic/Legendary under hard pity), body 0 the first
-- body in the tier, mutation 0 is None.
local LOWEST = { tier = 0, body = 0, mutation = 0 }

local function run(): number
	local checks = 0
	local function check(condition: boolean, message: string)
		assert(condition, message)
		checks += 1
	end

	-- Cooldown (#406 section 6): 1.00s, -0.075s/level, 0.25s floor,
	-- levels clamped so corrupt state cannot roll faster.
	local state = freshState()
	check(RollCore.cooldownSeconds(state) == 1, "base cooldown 1s")
	state.upgrades.rollSpeed = 5
	check(approx(RollCore.cooldownSeconds(state), 0.625), "roll speed 5 cooldown 0.625s")
	state.upgrades.rollSpeed = 10
	check(RollCore.cooldownSeconds(state) == 0.25, "roll speed 10 cooldown 0.25s")
	state.upgrades.rollSpeed = 99
	check(RollCore.cooldownSeconds(state) == 0.25, "roll speed clamps at max level")
	state.upgrades.rollSpeed = -3
	check(RollCore.cooldownSeconds(state) == 1, "negative roll speed clamps to base")

	-- Luck points (#406 section 3): Telescope + Index milestones +
	-- DM LuckPlus2 + Big Bangs, capped at 40; unknown discoveries and
	-- over-max ranks do not count.
	state = freshState()
	check(RollCore.luckPoints(state) == 0, "fresh luck 0")
	state.upgrades.telescope = 10
	check(RollCore.luckPoints(state) == 10, "telescope 10 luck 10")
	for _, bodyId in ipairs({
		"pebble-asteroid",
		"dust-comet",
		"ice-chunk",
		"rusty-meteoroid",
		"amber-moonlet",
		"verdant-planetoid",
		"twin-pebbles",
		"crystal-asteroid",
		"not-a-body",
	}) do
		state.indexDiscoveries[bodyId] = true
	end
	check(RollCore.luckPoints(state) == 11, "8/30 discovered adds 25% milestone +1 (#484), unknown ignored")
	state.dmTree.LuckPlus2 = 2
	state.lifetime.prestiges = 9
	check(RollCore.luckPoints(state) == 20, "DM +4 and prestige luck capped at +5")
	state.upgrades.telescope = 20
	state.dmTree.LuckPlus2 = 99
	check(RollCore.luckPoints(state) == 30, "over-max telescope/DM ranks clamp (20+1+4+5)")

	-- Epic hard pity denominator and slot capacity.
	state = freshState()
	check(RollCore.epicHardPityRolls(state) == 50, "epic hard pity 50")
	state.dmTree.EpicPity40 = 1
	check(RollCore.epicHardPityRolls(state) == 40, "EpicPity40 node lowers to 40")
	check(RollCore.slotCapacity(state) == 6, "starting slots 6")
	state.upgrades.orbitSlots = 6
	check(RollCore.slotCapacity(state) == 12, "orbit slots max 12 free")
	state.dmTree.StartSlots8 = 1
	state.dmTree.SlotAndTelescopeStart = 1
	check(RollCore.slotCapacity(state) == 12, "DM start slots still cap at 12 free")
	state.upgrades.orbitSlots = 0
	check(RollCore.slotCapacity(state) == 9, "DM start slots 8 + 1")

	-- Mutation draw boundaries (#406 section 5).
	check(RollCore.mutationFor(0) == "None", "mutation 0 is None")
	check(RollCore.mutationFor(0.8999) == "None", "mutation under 90% is None")
	check(RollCore.mutationFor(0.9) == "Ringed", "mutation at 90% is Ringed")
	check(RollCore.mutationFor(0.95) == "Binary", "mutation at 95% is Binary")
	check(RollCore.mutationFor(0.98) == "Unstable", "mutation at 98% is Unstable")
	check(RollCore.mutationFor(0.995) == "VoidTouched", "mutation at 99.5% is VoidTouched")

	-- New body: discovery, ownership, auto-slot, pity/lifetime update.
	state = freshState()
	local outcome = RollCore.performRoll(state, LOWEST)
	check(outcome.bodyId == "pebble-asteroid" and outcome.tier == "Common", "lowest draw is Pebble Asteroid")
	check(outcome.isNewDiscovery and outcome.slotted, "new body discovered and slotted")
	check(outcome.duplicateStardust == 0 and outcome.shardsGained == 0, "new body pays no salvage/shards")
	check(state.ownedBodies["pebble-asteroid"].timesRolled == 1, "owned timesRolled 1")
	check(state.pity.sinceEpic == 1 and state.pity.sinceLegendary == 1, "Common increments pity")
	check(state.lifetime.rolls == 1, "lifetime rolls 1")
	check(state.mutationDiscoveries.None == true, "None mutation discovery recorded (index can reach 5/5)")

	-- Duplicate Common: salvage 15x body income (0.8/s) x mutation.
	outcome = RollCore.performRoll(state, LOWEST)
	check(not outcome.isNewDiscovery and not outcome.isMutationUpgrade, "duplicate is not discovery/upgrade")
	check(approx(outcome.duplicateStardust, 12), "Common duplicate salvage 12 stardust")
	check(approx(state.stardust, 12) and approx(state.lifetime.stardustThisRun, 12), "salvage credited")
	check(state.ownedBodies["pebble-asteroid"].timesRolled == 2, "duplicate timesRolled 2")

	-- Better mutation upgrades in place (no salvage); worse never
	-- downgrades and salvages at the rolled mutation multiplier.
	outcome = RollCore.performRoll(state, { tier = 0, body = 0, mutation = 0.92 })
	check(outcome.isMutationUpgrade and outcome.mutation == "Ringed", "Ringed upgrades owned Pebble")
	check(outcome.duplicateStardust == 0, "mutation upgrade pays no salvage")
	check(state.ownedBodies["pebble-asteroid"].bestMutation == "Ringed", "best mutation kept")
	check(state.mutationDiscoveries.Ringed == true, "mutation discovery recorded")
	outcome = RollCore.performRoll(state, { tier = 0, body = 0, mutation = 0.96 })
	check(
		outcome.isMutationUpgrade and state.ownedBodies["pebble-asteroid"].bestMutation == "Binary",
		"Binary upgrades"
	)
	outcome = RollCore.performRoll(state, LOWEST)
	check(not outcome.isMutationUpgrade, "None duplicate does not downgrade Binary")
	check(state.ownedBodies["pebble-asteroid"].bestMutation == "Binary", "best mutation survives duplicate")

	-- Hard pity through the roll: Epic at 50, Legendary at 300 wins;
	-- Epic duplicate salvage 3x income + 1 shard (#406 section 5).
	state = freshState()
	state.pity = { sinceEpic = 49, sinceLegendary = 49 }
	outcome = RollCore.performRoll(state, LOWEST)
	check(outcome.tier == "Epic" and outcome.bodyId == "solar-flare-star", "roll 50 guarantees Epic")
	check(state.pity.sinceEpic == 0 and state.pity.sinceLegendary == 50, "Epic resets Epic pity only")
	state.pity = { sinceEpic = 49, sinceLegendary = 50 }
	outcome = RollCore.performRoll(state, LOWEST)
	check(approx(outcome.duplicateStardust, 84), "Epic duplicate salvage 3x28=84")
	check(outcome.shardsGained == 1 and state.shards == 1, "Epic duplicate grants 1 shard")
	state.pity = { sinceEpic = 0, sinceLegendary = 299 }
	outcome = RollCore.performRoll(state, LOWEST)
	check(outcome.tier == "Legendary" and outcome.bodyId == "crimson-supergiant", "roll 300 guarantees Legendary")
	check(state.pity.sinceEpic == 0 and state.pity.sinceLegendary == 0, "Legendary resets both pity counters")

	-- Auto-slot: full slots replace the weakest only when beaten.
	state = freshState()
	for _, bodyId in ipairs({
		"pebble-asteroid",
		"dust-comet",
		"ice-chunk",
		"rusty-meteoroid",
		"amber-moonlet",
		"verdant-planetoid",
	}) do
		state.ownedBodies[bodyId] = { bestMutation = "None", timesRolled = 1 }
		table.insert(state.slottedBodyIds, bodyId)
	end
	state.pity = { sinceEpic = 49, sinceLegendary = 0 }
	outcome = RollCore.performRoll(state, LOWEST)
	check(outcome.slotted and #state.slottedBodyIds == 6, "Epic auto-slots into full slots")
	check(state.slottedBodyIds[1] == "solar-flare-star", "weakest slotted body replaced")
	state.pity = { sinceEpic = 0, sinceLegendary = 0 }
	outcome = RollCore.performRoll(state, { tier = 0, body = 0.3, mutation = 0 })
	check(outcome.bodyId == "dust-comet" and outcome.slotted, "already-slotted body stays slotted")
	local strong = freshState()
	for _, bodyId in ipairs({
		"solar-flare-star",
		"frost-giant",
		"magnetar-pup",
		"golden-dwarf",
		"crimson-supergiant",
		"azure-hypergiant",
	}) do
		strong.ownedBodies[bodyId] = { bestMutation = "None", timesRolled = 1 }
		table.insert(strong.slottedBodyIds, bodyId)
	end
	outcome = RollCore.performRoll(strong, LOWEST)
	check(not outcome.slotted and #strong.slottedBodyIds == 6, "weak new body does not displace stronger slotted")

	-- Attempt gate: invalid shape (client-supplied rarity) rejected
	-- without mutating state or consuming the cooldown.
	state = freshState()
	local gate: RollCore.Gate = {}
	local result = RollCore.attemptRoll(state, gate, false, LOWEST, 100)
	check(not result.ok and result.error == "InvalidRequest", "invalid request rejected")
	check(state.lifetime.rolls == 0 and gate.lastRollAt == nil, "invalid request mutates nothing")
	result = RollCore.attemptRoll(state, gate, true, LOWEST, 100.1)
	check(result.ok and result.outcome ~= nil and result.cooldownSeconds == 1, "valid roll after invalid succeeds")

	-- Cooldown: early invoke reports remaining, on-time succeeds.
	result = RollCore.attemptRoll(state, gate, true, LOWEST, 100.6)
	check(not result.ok and result.error == "Cooldown", "early roll is Cooldown")
	check(approx(result.cooldownSeconds, 0.5), "cooldown remaining 0.5s")
	check(state.lifetime.rolls == 1, "cooldown attempt does not roll")
	result = RollCore.attemptRoll(state, gate, true, LOWEST, 101.1)
	check(result.ok and state.lifetime.rolls == 2, "roll at cooldown boundary succeeds")

	-- Rate limit: invokes inside 0.05s are RateLimited even when the
	-- request is invalid; the window recovers from the last accepted
	-- invoke, and spam never rolls.
	result = RollCore.attemptRoll(state, gate, true, LOWEST, 101.12)
	check(not result.ok and result.error == "RateLimited", "invoke inside 0.05s is RateLimited")
	result = RollCore.attemptRoll(state, gate, false, LOWEST, 101.13)
	check(not result.ok and result.error == "RateLimited", "invalid spam is rate-limited first")
	result = RollCore.attemptRoll(state, gate, true, LOWEST, 101.2)
	check(not result.ok and result.error == "Cooldown", "after rate window, cooldown applies")
	check(state.lifetime.rolls == 2, "rate-limited spam never rolls")

	-- Speed upgrade shortens the gate cooldown to the 0.25s floor.
	state = freshState()
	state.upgrades.rollSpeed = 10
	local gate2: RollCore.Gate = {}
	result = RollCore.attemptRoll(state, gate2, true, LOWEST, 200)
	check(result.ok and result.cooldownSeconds == 0.25, "max speed cooldown 0.25s")
	result = RollCore.attemptRoll(state, gate2, true, LOWEST, 200.24)
	check(not result.ok and result.error == "Cooldown", "0.24s at max speed still cooling down")
	-- 200.30, not 200.25: the 200.24 invoke is inside the rate window.
	result = RollCore.attemptRoll(state, gate2, true, LOWEST, 200.3)
	check(result.ok, "past 0.25s cooldown at max speed rolls")

	-- NotLoaded gate (T8 integration, board #458): loaded=false rejects
	-- before the gate is touched -- no mutation, no cooldown or
	-- rate-limit consumption -- and the same invoke succeeds once loaded.
	state = freshState()
	local gate3: RollCore.Gate = {}
	result = RollCore.attemptRoll(state, gate3, true, LOWEST, 300, false)
	check(not result.ok and result.error == "NotLoaded", "unloaded roll is NotLoaded")
	check(state.lifetime.rolls == 0, "NotLoaded mutates nothing")
	check(gate3.lastInvokeAt == nil and gate3.lastRollAt == nil, "NotLoaded consumes no gate")
	result = RollCore.attemptRoll(state, gate3, true, LOWEST, 300, true)
	check(result.ok and state.lifetime.rolls == 1, "loaded roll at same instant succeeds")

	return checks
end

return run
