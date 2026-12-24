--!strict
-- Pure-logic spec for T7 upgrades (agent-board #437): Config cost
-- curves, purchase success/failure paths with no mutation on failure,
-- and the luck/speed/slots effects other services read. Runs headless
-- under Lune; no DataModel dependencies.

local Config = require("../src/shared/Config")
local Types = require("../src/shared/Types")
local Upgrades = require("../src/server/Upgrades")
local HudMath = require("../src/client/HudMath")

local function approx(actual: number, expected: number): boolean
	return math.abs(actual - expected) < 1e-9
end

local function run(): number
	local checks = 0
	local function check(condition: boolean, message: string)
		assert(condition, message)
		checks += 1
	end

	local function richState()
		local state = Types.defaultPlayerState()
		state.stardust = 1e15
		return state
	end

	-- Cost curves from Config/DESIGN section 6.
	local fresh = Types.defaultPlayerState()
	check(Upgrades.costForNextLevel(fresh, Config, "RollSpeed") == 400, "RollSpeed L1 costs 400")
	check(Upgrades.costForNextLevel(fresh, Config, "Telescope") == 500, "Telescope L1 costs 500")
	check(Upgrades.costForNextLevel(fresh, Config, "Forge") == 300, "Forge L1 costs 300")
	check(Upgrades.costForNextLevel(fresh, Config, "OrbitSlots") == 2_000, "first extra slot costs 2K")
	fresh.upgrades.rollSpeed = 1
	check(Upgrades.costForNextLevel(fresh, Config, "RollSpeed") == 2_000, "RollSpeed L2 costs 400x5")
	fresh.upgrades.telescope = 2
	check(Upgrades.costForNextLevel(fresh, Config, "Telescope") == 8_000, "Telescope L3 costs 500x4^2")
	fresh.upgrades.forge = 1
	check(approx(Upgrades.costForNextLevel(fresh, Config, "Forge") :: number, 1_350), "Forge L2 costs 300x4.5")
	local slotCosts = { 2_000, 15_000, 120_000, 1_000_000, 8_000_000, 60_000_000 }
	for level, expected in ipairs(slotCosts) do
		local state = Types.defaultPlayerState()
		state.upgrades.orbitSlots = level - 1
		check(Upgrades.costForNextLevel(state, Config, "OrbitSlots") == expected, "OrbitSlots explicit cost curve")
	end

	-- Max levels: no next cost, purchase refused without mutation.
	for _, track in ipairs({ "RollSpeed", "Telescope", "Forge", "OrbitSlots" } :: { Upgrades.TrackName }) do
		local state = richState()
		local max = Upgrades.maxLevel(Config, track) :: number
		local field = ({ RollSpeed = "rollSpeed", Telescope = "telescope", Forge = "forge", OrbitSlots = "orbitSlots" })[track];
		(state.upgrades :: any)[field] = max
		check(Upgrades.costForNextLevel(state, Config, track) == nil, track .. " has no cost at max level")
		local before = state.stardust
		local result = Upgrades.purchase(state, Config, track)
		check(not result.ok and result.error == "MaxLevel", track .. " purchase at max returns MaxLevel")
		check(state.stardust == before, track .. " MaxLevel purchase does not deduct")
	end
	check(Upgrades.maxLevel(Config, "RollSpeed") == 10, "RollSpeed max 10")
	check(Upgrades.maxLevel(Config, "Telescope") == 20, "Telescope max 20")
	check(Upgrades.maxLevel(Config, "OrbitSlots") == 6, "OrbitSlots max 6 purchases")

	-- Successful purchase deducts exactly and levels up; exact balance works.
	local buyer = Types.defaultPlayerState()
	buyer.stardust = 400
	local bought = Upgrades.purchase(buyer, Config, "RollSpeed")
	check(bought.ok and bought.costPaid == 400 and bought.newLevel == 1, "purchase reports cost and new level")
	check(buyer.stardust == 0 and buyer.upgrades.rollSpeed == 1, "purchase deducts and levels up")
	local broke = Upgrades.purchase(buyer, Config, "RollSpeed")
	check(not broke.ok and broke.error == "InsufficientStardust", "insufficient funds refused")
	check(buyer.stardust == 0 and buyer.upgrades.rollSpeed == 1, "insufficient-funds purchase does not mutate")

	-- Unknown track is an invalid request, never a crash or a charge.
	local invalid = Upgrades.purchase(richState(), Config, "AutoRoll" :: any)
	check(not invalid.ok and invalid.error == "InvalidRequest", "unknown track returns InvalidRequest")
	check(not Upgrades.isTrack("AutoRoll") and Upgrades.isTrack("Forge"), "isTrack knows the four tracks")

	-- Buying out a track: levels and total spend follow the curve.
	local maxed = richState()
	local spent = 0
	for _ = 1, 10 do
		local result = Upgrades.purchase(maxed, Config, "RollSpeed")
		check(result.ok, "RollSpeed buyout purchase succeeds")
		spent += result.costPaid :: number
	end
	check(maxed.upgrades.rollSpeed == 10, "RollSpeed buyout reaches level 10")
	check(approx(spent, 400 * (5 ^ 10 - 1) / 4), "RollSpeed buyout total follows geometric curve")

	-- Effects: cooldown, Telescope luck, orbit slots.
	local effects = Types.defaultPlayerState()
	check(approx(Upgrades.rollCooldownSeconds(effects, Config), 1), "base cooldown 1s")
	effects.upgrades.rollSpeed = 1
	check(approx(Upgrades.rollCooldownSeconds(effects, Config), 0.925), "RollSpeed L1 cooldown 0.925s")
	effects.upgrades.rollSpeed = 10
	check(approx(Upgrades.rollCooldownSeconds(effects, Config), 0.25), "RollSpeed max cooldown floored at 0.25s")
	for level = 0, 10 do
		local state = Types.defaultPlayerState()
		state.upgrades.rollSpeed = level
		check(
			approx(Upgrades.rollCooldownSeconds(state, Config), HudMath.cooldownSeconds(state :: any, Config :: any)),
			"server cooldown matches HUD countdown math"
		)
	end
	effects.upgrades.telescope = 7
	check(Upgrades.telescopeLuckPoints(effects) == 7, "Telescope grants +1 luck point per level")

	local slots = Types.defaultPlayerState()
	check(Upgrades.orbitSlotCount(slots, Config) == 6, "starting orbit slots 6")
	check(Upgrades.orbitSlotCount(slots, Config, true) == 8, "+2 slots pass adds two slots at start")
	slots.upgrades.orbitSlots = 6
	check(Upgrades.orbitSlotCount(slots, Config) == 12, "purchased slots reach free cap 12")
	check(
		Upgrades.orbitSlotCount(slots, Config, true) == 14,
		"+2 slots pass takes a maxed player 12 to 14 without DM bonuses"
	)
	local dmSlots = Types.defaultPlayerState()
	dmSlots.dmTree.StartSlots8 = 1
	check(Upgrades.orbitSlotCount(dmSlots, Config) == 8, "StartSlots8 node starts at 8 slots")
	dmSlots.dmTree.SlotAndTelescopeStart = 1
	check(Upgrades.orbitSlotCount(dmSlots, Config) == 9, "SlotAndTelescopeStart adds a starting slot")
	dmSlots.upgrades.orbitSlots = 6
	check(Upgrades.orbitSlotCount(dmSlots, Config) == 12, "free cap 12 still applies with DM bonuses")
	check(Upgrades.orbitSlotCount(dmSlots, Config, true) == 14, "+2 slots pass raises cap to 14")

	return checks
end

return run
