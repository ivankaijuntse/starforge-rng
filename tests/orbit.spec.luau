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

	-- Signature guard (#582): balance-only pushes re-select the same
	-- bodies, so the signature must be stable across re-selection and
	-- change on mutation, slot order, membership, and quality.
	local signature = OrbitSelection.signature(picked, "High")
	local unslotted = Types.defaultPlayerState()
	unslotted.ownedBodies["pebble-asteroid"] = { bestMutation = "None", timesRolled = 3 }
	unslotted.ownedBodies["pulsar"] = { bestMutation = "Ringed", timesRolled = 1 }
	unslotted.ownedBodies["ocean-world"] = { bestMutation = "Binary", timesRolled = 2 }
	local reselected = OrbitSelection.select(unslotted, Config.Bodies, Config.RarityTiers, 14)
	check(OrbitSelection.signature(reselected, "High") == signature, "signature stable on re-selection")
	unslotted.ownedBodies["pulsar"].bestMutation = "VoidTouched"
	local mutated = OrbitSelection.select(unslotted, Config.Bodies, Config.RarityTiers, 14)
	check(OrbitSelection.signature(mutated, "High") ~= signature, "signature changes on mutation")
	check(OrbitSelection.signature(picked, "Low") ~= signature, "signature changes on quality")
	local reordered = { picked[2], picked[1], picked[3] }
	check(OrbitSelection.signature(reordered, "High") ~= signature, "signature changes on slot order")
	local subset = { picked[1], picked[2] }
	check(OrbitSelection.signature(subset, "High") ~= signature, "signature changes on membership")
	check(OrbitSelection.signature({}, "High") ~= signature, "empty signature differs")
	check(OrbitSelection.signature({}, "High") == OrbitSelection.signature({}, "High"), "empty signature stable")

	-- Assigned-plot anchor (#583): slot + owner must both match, so a
	-- freed slot reused by another player never anchors this orbit;
	-- unassigned / not-yet-replicated / non-finite centres fall back.
	local plots = {
		{ slotIndex = 0, ownerUserId = 111, centerX = -120, centerZ = 0 },
		{ slotIndex = 1, ownerUserId = 222, centerX = -40, centerZ = 0 },
		{ slotIndex = 2, ownerUserId = 111, centerX = 40, centerZ = 80 },
	}
	local anchor = OrbitSelection.plotCentre(plots, 2, 111)
	check(anchor ~= nil and anchor.x == 40 and anchor.z == 80, "anchor is assigned plot centre")
	local reused = OrbitSelection.plotCentre(plots, 1, 111)
	check(reused == nil, "slot reused by another owner does not anchor")
	check(OrbitSelection.plotCentre(plots, nil, 111) == nil, "unassigned falls back")
	check(OrbitSelection.plotCentre(plots, 7, 111) == nil, "missing plot falls back")
	check(OrbitSelection.plotCentre({}, 0, 111) == nil, "no plots falls back")
	local nanPlot = { { slotIndex = 0, ownerUserId = 111, centerX = 0 / 0, centerZ = 0 } }
	check(OrbitSelection.plotCentre(nanPlot, 0, 111) == nil, "NaN centre rejected")
	local infPlot = { { slotIndex = 0, ownerUserId = 111, centerX = 0, centerZ = math.huge } }
	check(OrbitSelection.plotCentre(infPlot, 0, 111) == nil, "infinite centre rejected")

	-- Binary companion separation (#431): radii + surface gap, so the
	-- companion clears even the largest primary (6 studs, companion
	-- 0.45x) instead of hiding inside it at the old fixed 1.6 offset.
	local largeSep = OrbitSelection.companionSeparation(6, 6 * 0.45)
	check(approxSep(largeSep, 4.95), "large-body companion separation")
	check(largeSep - (6 * 0.45) / 2 > 6 / 2, "companion surface clears large primary")
	local smallSep = OrbitSelection.companionSeparation(1.2, 1.2 * 0.45)
	check(approxSep(smallSep, 1.47), "small-body companion separation")
	check(largeSep > smallSep, "separation scales with body size")

	-- Orbit layout (#485): 12 bodies on radii {10, 16} alternate rings
	-- (6 each), phases evenly spaced within a ring, outer ring offset
	-- half a step and slower by sqrt(radius ratio), heights shallow.
	local radii = Config.OrbitRingRadiiStuds
	local slots = {}
	for index = 1, 12 do
		slots[index] = OrbitSelection.orbitSlot(index, 12, radii)
	end
	check(
		slots[1].radius == radii[1] and slots[2].radius == radii[2] and slots[3].radius == radii[1],
		"bodies alternate rings"
	)
	check(approxSep(slots[3].phase - slots[1].phase, math.pi / 3), "inner phases evenly spaced (6 per ring)")
	check(approxSep(slots[5].phase - slots[3].phase, math.pi / 3), "inner spacing uniform")
	check(approxSep(slots[2].phase, math.pi / 6), "outer ring offset half a step")
	check(slots[2].speed < slots[1].speed, "outer ring orbits slower")
	check(approxSep(slots[2].speed / slots[1].speed, math.sqrt(radii[1] / radii[2])), "speed falls with sqrt(radius)")
	local heightsOk = true
	for _, slot in ipairs(slots) do
		heightsOk = heightsOk and math.abs(slot.height) < 1.2
	end
	check(heightsOk, "orbit heights stay in a shallow band")
	local single = OrbitSelection.orbitSlot(1, 1, radii)
	check(single.phase == 0 and single.radius == radii[1], "single body starts inner at phase 0")
	check(OrbitSelection.orbitSlot(1, 3, {}).radius == 10, "empty radii fall back to 10")
	check(OrbitSelection.orbitSlot(99, 12, radii).ringIndex == slots[12].ringIndex, "index clamps to count")

	return checks
end

return run
