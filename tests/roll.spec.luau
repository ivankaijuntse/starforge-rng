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

	-- Strike bonus feeds the roll's luck (#606): the same tier draw
	-- that is Rare at base luck is Epic with a +5 centre-strike bonus
	-- (Epic+ weights scale, Common-Rare never do), and the outcome
	-- records the grade/bonus/animation for the client reveal.
	state = freshState()
	outcome = RollCore.performRoll(state, { tier = 0.937, body = 0, mutation = 0 })
	check(outcome.tier == "Rare", "draw 0.937 is Rare at base luck")
	check(outcome.strikeGrade == "MISS" and outcome.luckBonusPoints == 0, "no strike records MISS +0")
	check(outcome.animationStrikes == 3, "Rare animation is 3 strikes (Common->Uncommon->Rare)")
	state = freshState()
	outcome = RollCore.performRoll(state, { tier = 0.937, body = 0, mutation = 0 }, {
		grade = "PERFECT",
		luckBonusPoints = 5,
	})
	check(outcome.tier == "Epic", "draw 0.937 is Epic with +5 strike bonus")
	check(outcome.strikeGrade == "PERFECT" and outcome.luckBonusPoints == 5, "strike grade/bonus recorded")
	check(outcome.animationStrikes == 4, "Epic animation is 4 strikes")

	-- Two-phase gate (#606): invalid shape rejected without mutating
	-- state; strike with no pending slider grants nothing; begin
	-- hands out the server-chosen zone and grants nothing yet.
	state = freshState()
	local gate: RollCore.Gate = {}
	local result = RollCore.beginRoll(state, gate, false, 0.5, 100)
	check(not result.ok and result.error == "InvalidRequest", "invalid begin rejected")
	check(state.lifetime.rolls == 0 and gate.pending == nil, "invalid begin mutates nothing")
	result = RollCore.strikeRoll(state, gate, true, LOWEST, 100.1)
	check(not result.ok and result.error == "NoPendingRoll", "strike without slider is NoPendingRoll")
	check(state.lifetime.rolls == 0, "orphan strike grants nothing")
	result = RollCore.beginRoll(state, gate, true, 0.5, 100.2, true, 999.5)
	check(result.ok and result.slider ~= nil, "begin starts the slider")
	local slider = result.slider
	check(slider ~= nil and approx(slider.zoneCenter, 0.5), "server zone centre from its draw")
	check(
		slider ~= nil and slider.startedAtServerTime == 999.5,
		"slider carries the server-time start stamp for client phasing (#619)"
	)
	check(state.lifetime.rolls == 0 and gate.lastRollAt == nil, "begin grants nothing, spends no cooldown")
	result = RollCore.beginRoll(state, gate, true, 0.5, 100.3)
	check(not result.ok and result.error == "RollInProgress", "second begin while pending rejected")
	check(gate.pending ~= nil, "rejected begin leaves the pending slider untouched")

	-- Strike at the centre (zone 0.5 reached at 0.45s): PERFECT +5,
	-- granted exactly once; a duplicate strike grants nothing more.
	result = RollCore.strikeRoll(state, gate, true, LOWEST, 100.65)
	check(result.ok and result.outcome ~= nil, "centre strike completes the roll")
	check(
		result.outcome ~= nil and result.outcome.strikeGrade == "PERFECT" and approx(result.outcome.luckBonusPoints, 5),
		"centre strike scores PERFECT +5 server-side"
	)
	check(result.cooldownSeconds == 1, "lock is the 1s cooldown (over the 0.75s Common animation)")
	check(state.lifetime.rolls == 1 and gate.pending == nil, "grant applied once, slider cleared")
	result = RollCore.strikeRoll(state, gate, true, LOWEST, 100.8)
	check(not result.ok and result.error == "NoPendingRoll", "duplicate strike is NoPendingRoll")
	check(state.lifetime.rolls == 1, "duplicate strike never grants twice")

	-- Lock: begin during the cooldown/animation lock reports the
	-- remaining seconds and does not roll; after it, begin succeeds.
	result = RollCore.beginRoll(state, gate, true, 0.5, 101)
	check(not result.ok and result.error == "Cooldown", "begin during lock is Cooldown")
	check(approx(result.cooldownSeconds, 0.65), "lock remaining 0.65s")
	check(state.lifetime.rolls == 1, "locked begin does not roll")
	result = RollCore.beginRoll(state, gate, true, 0.5, 101.7)
	check(result.ok, "begin after lock succeeds")

	-- Timeout strike: striking after the 6s window still completes
	-- the roll exactly once, as a no-bonus MISS.
	result = RollCore.strikeRoll(state, gate, true, LOWEST, 107.8)
	check(result.ok and result.outcome ~= nil, "late strike still completes the roll")
	check(
		result.outcome ~= nil and result.outcome.strikeGrade == "MISS" and result.outcome.luckBonusPoints == 0,
		"timeout strike is a no-bonus MISS"
	)
	check(state.lifetime.rolls == 2, "timeout roll granted exactly once")

	-- Server timeout backstop: completes an expired slider once as
	-- MISS; before expiry (or with nothing pending) it is a no-op.
	result = RollCore.beginRoll(state, gate, true, 0.5, 108.9)
	check(result.ok, "begin for expiry backstop succeeds")
	result = RollCore.completeExpiredRoll(state, gate, LOWEST, 109)
	check(not result.ok and result.error == "RollInProgress", "unexpired slider left pending")
	check(state.lifetime.rolls == 2, "early expiry check grants nothing")
	result = RollCore.completeExpiredRoll(state, gate, LOWEST, 115)
	check(result.ok and result.outcome ~= nil and result.outcome.luckBonusPoints == 0, "expired slider completes MISS")
	check(state.lifetime.rolls == 3, "expiry completion granted exactly once")
	result = RollCore.completeExpiredRoll(state, gate, LOWEST, 116)
	check(not result.ok and result.error == "NoPendingRoll", "second expiry completion is a no-op")
	check(state.lifetime.rolls == 3, "expiry backstop never grants twice")

	-- Timeout reveal (#619): the backstop-granted outcome is
	-- retained, so the client's strike invoke (sent when its window
	-- ends, after the backstop fired) returns that same outcome for
	-- the reveal instead of NoPendingRoll -- granting nothing again.
	-- An invalid strike does not consume it; a second valid strike
	-- after collection is NoPendingRoll again.
	result = RollCore.strikeRoll(state, gate, false, LOWEST, 116.06)
	check(not result.ok and result.error == "InvalidRequest", "invalid strike does not collect the retained outcome")
	result = RollCore.strikeRoll(state, gate, true, LOWEST, 116.12)
	check(result.ok and result.outcome ~= nil, "strike after timeout returns the retained outcome")
	check(
		result.outcome ~= nil and result.outcome.bodyId == "pebble-asteroid" and result.outcome.strikeGrade == "MISS",
		"retained outcome is the timeout roll itself"
	)
	check(state.lifetime.rolls == 3, "collecting the retained outcome grants nothing again")
	result = RollCore.strikeRoll(state, gate, true, LOWEST, 116.2)
	check(not result.ok and result.error == "NoPendingRoll", "retained outcome is collected exactly once")
	check(state.lifetime.rolls == 3, "second collection grants nothing")

	-- A newer slider supersedes an uncollected retained outcome:
	-- after the next roll completes, an orphan strike is
	-- NoPendingRoll, never the stale timeout outcome.
	local gate4: RollCore.Gate = {}
	local state4 = freshState()
	result = RollCore.beginRoll(state4, gate4, true, 0.5, 500)
	check(result.ok, "begin for retained-supersede succeeds")
	result = RollCore.completeExpiredRoll(state4, gate4, LOWEST, 507)
	check(result.ok and state4.lifetime.rolls == 1, "timeout grants once before supersede")
	result = RollCore.beginRoll(state4, gate4, true, 0.5, 508.1)
	check(result.ok, "begin after timeout lock succeeds")
	result = RollCore.strikeRoll(state4, gate4, true, LOWEST, 508.55)
	check(result.ok and state4.lifetime.rolls == 2, "new slider strikes normally")
	result = RollCore.strikeRoll(state4, gate4, true, LOWEST, 508.7)
	check(not result.ok and result.error == "NoPendingRoll", "stale retained outcome never resurfaces")
	check(state4.lifetime.rolls == 2, "superseded retained outcome grants nothing")

	-- Rate limit: invokes inside 0.05s are RateLimited even when the
	-- request is invalid; spam never starts or completes a roll.
	state = freshState()
	local spamGate: RollCore.Gate = {}
	result = RollCore.beginRoll(state, spamGate, true, 0.5, 200)
	check(result.ok, "spam-test begin succeeds")
	result = RollCore.strikeRoll(state, spamGate, true, LOWEST, 200.02)
	check(not result.ok and result.error == "RateLimited", "strike inside 0.05s is RateLimited")
	check(spamGate.pending ~= nil and state.lifetime.rolls == 0, "rate-limited strike keeps slider, grants nothing")
	result = RollCore.beginRoll(state, spamGate, false, 0.5, 200.03)
	check(not result.ok and result.error == "RateLimited", "invalid spam is rate-limited first")
	result = RollCore.strikeRoll(state, spamGate, true, LOWEST, 200.45)
	check(result.ok and state.lifetime.rolls == 1, "strike after rate window completes once")

	-- Animation lock beats a short cooldown: at max roll speed the
	-- 0.75s Common animation locks longer than the 0.25s cooldown.
	state = freshState()
	state.upgrades.rollSpeed = 10
	local gate2: RollCore.Gate = {}
	result = RollCore.beginRoll(state, gate2, true, 0.5, 300)
	check(result.ok, "max-speed begin succeeds")
	result = RollCore.strikeRoll(state, gate2, true, LOWEST, 300.45)
	check(result.ok and approx(result.cooldownSeconds, 0.75), "lock is the 0.75s animation at max speed")
	result = RollCore.beginRoll(state, gate2, true, 0.5, 300.75)
	check(not result.ok and result.error == "Cooldown", "begin inside animation lock is Cooldown")
	result = RollCore.beginRoll(state, gate2, true, 0.5, 300.95)
	check(result.ok, "begin after animation lock succeeds")

	-- NotLoaded gate (T8 integration, board #458): loaded=false
	-- rejects before the gate is touched -- no pending slider, no
	-- cooldown or rate-limit consumption -- and the same begin
	-- succeeds once loaded.
	state = freshState()
	local gate3: RollCore.Gate = {}
	result = RollCore.beginRoll(state, gate3, true, 0.5, 400, false)
	check(not result.ok and result.error == "NotLoaded", "unloaded begin is NotLoaded")
	check(state.lifetime.rolls == 0 and gate3.pending == nil, "NotLoaded starts nothing")
	check(gate3.lastInvokeAt == nil and gate3.lastRollAt == nil, "NotLoaded consumes no gate")
	result = RollCore.beginRoll(state, gate3, true, 0.5, 400, true)
	check(result.ok, "loaded begin at same instant succeeds")

	return checks
end

return run
