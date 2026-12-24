--!strict
-- Pure-logic spec for orbit selection (T10, agent-board #417): mock states
-- only, no DataModel. Pins slotted-first display, best-first order, the
-- rendered cap, unknown-id skipping, and Binary companion separation.

local Config = require("../src/shared/Config")
local Types = require("../src/shared/Types")
local OrbitSelection = require("../src/client/OrbitSelection")

local function run(): number
	local checks = 0
	local function check(condition: boolean, message: string)
		assert(condition, message)
		checks += 1
	end
	local function approxSep(actual: number, expected: number): boolean
		return math.abs(actual - expected) < 1e-6
	end

	local empty = Types.defaultPlayerState()
	check(#OrbitSelection.select(empty, Config.Bodies, Config.RarityTiers, 14) == 0, "empty state renders nothing")

	-- Unslotted: best owned first, regardless of insertion order.
	local state = Types.defaultPlayerState()
	state.ownedBodies["pebble-asteroid"] = { bestMutation = "None", timesRolled = 3 }
	state.ownedBodies["pulsar"] = { bestMutation = "Ringed", timesRolled = 1 }
	state.ownedBodies["ocean-world"] = { bestMutation = "Binary", timesRolled = 2 }
	local picked = OrbitSelection.select(state, Config.Bodies, Config.RarityTiers, 14)
	check(#picked == 3, "all owned bodies selected when unslotted")
	check(picked[1].body.id == "pulsar" and picked[1].tierRank == 5, "Legendary first")
	check(picked[1].mutation == "Ringed", "best mutation carried for visuals")
	check(picked[2].body.id == "ocean-world" and picked[3].body.id == "pebble-asteroid", "tier order descending")
	check(picked[1].incomePerSecond == 120 * 1.25, "income is tier base x body multiplier")

	-- Slotted set wins over a better unslotted body; unknown ids skipped.
	state.slottedBodyIds = { "pebble-asteroid", "not-a-body", "pebble-asteroid" }
	local slotted = OrbitSelection.select(state, Config.Bodies, Config.RarityTiers, 14)
	check(#slotted == 1 and slotted[1].body.id == "pebble-asteroid", "slotted only, deduped, unknown skipped")

	-- Cap: own everything, render only Config.MaxRenderedBodiesPerPlot best.
	local full = Types.defaultPlayerState()
	for _, body in ipairs(Config.Bodies) do
		full.ownedBodies[body.id] = { bestMutation = "None", timesRolled = 1 }
	end
	local capped = OrbitSelection.select(full, Config.Bodies, Config.RarityTiers, Config.MaxRenderedBodiesPerPlot)
	check(#capped == Config.MaxRenderedBodiesPerPlot, "rendered cap respected")
	check(capped[1].body.id == "event-horizon", "Event Horizon is best")
	check(capped[#capped].tierRank >= 4, "cap keeps Epic-or-better when all owned")
	check(#OrbitSelection.select(full, Config.Bodies, Config.RarityTiers, 0) == 0, "cap zero renders nothing")

	-- Binary companion separation (#431): radii + surface gap, so the
	-- companion clears even the largest primary (6 studs, companion
	-- 0.45x) instead of hiding inside it at the old fixed 1.6 offset.
	local largeSep = OrbitSelection.companionSeparation(6, 6 * 0.45)
	check(approxSep(largeSep, 4.95), "large-body companion separation")
	check(largeSep - (6 * 0.45) / 2 > 6 / 2, "companion surface clears large primary")
	local smallSep = OrbitSelection.companionSeparation(1.2, 1.2 * 0.45)
	check(approxSep(smallSep, 1.47), "small-body companion separation")
	check(largeSep > smallSep, "separation scales with body size")

	return checks
end

return run
