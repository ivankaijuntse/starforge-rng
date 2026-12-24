--!strict
-- Pure-logic spec for T4 plot layout (agent-board #416): grid tuning is
-- read from Config (single source), slots never overlap for N simultaneous
-- players, freed slots are reused lowest-first, and orbit/spawn
-- positions land where PlotService and the orbit renderer expect.
-- Runs headless under Lune; no DataModel dependencies.

local Config = require("../src/shared/Config")
local PlotLayout = require("../src/shared/PlotLayout")

local function approx(actual: number, expected: number): boolean
	return math.abs(actual - expected) < 1e-9
end

local function run(): number
	local checks = 0
	local function check(condition: boolean, message: string)
		assert(condition, message)
		checks += 1
	end

	-- Tuning is read from Config / DESIGN.md section 2, not restated:
	-- the radii are Config's own table, the rest Config's own values.
	check(PlotLayout.PlotSizeStuds == Config.PlotSizeStuds, "plot size read from Config (64)")
	check(PlotLayout.OrbitRingRadiiStuds == Config.OrbitRingRadiiStuds, "orbit radii are Config's table")
	check(PlotLayout.PlotGapStuds == Config.PlotGapStuds, "plot gap read from Config")
	check(PlotLayout.Columns == Config.PlotColumns, "plot columns read from Config")
	check(PlotLayout.BaseTopYStuds == Config.PlotBaseTopYStuds, "base height read from Config")
	check(PlotLayout.OrbitHeightStuds == Config.PlotOrbitHeightStuds, "orbit height read from Config")
	check(PlotLayout.SpawnEdgeInsetStuds == Config.PlotSpawnEdgeInsetStuds, "spawn inset read from Config")
	check(
		approx(PlotLayout.pitchStuds(), Config.PlotSizeStuds + Config.PlotGapStuds),
		"pitch is Config size + Config gap"
	)
	check(PlotLayout.pitchStuds() > PlotLayout.PlotSizeStuds, "pitch exceeds plot size (gap between plots)")
	-- Outer ring + largest body (6-stud Event Horizon) stays on the plot.
	local outerRadius = PlotLayout.OrbitRingRadiiStuds[#PlotLayout.OrbitRingRadiiStuds]
	check(outerRadius + 3 < PlotLayout.PlotSizeStuds / 2, "outer orbit ring fits inside the plot")

	-- First row is centered on X = 0, rows extend in +Z.
	local first = PlotLayout.slotCenter(0)
	local lastOfRow = PlotLayout.slotCenter(PlotLayout.Columns - 1)
	check(approx(first.x + lastOfRow.x, 0), "first row centered on X=0")
	check(approx(first.z, 0), "first row at Z=0")
	local secondRow = PlotLayout.slotCenter(PlotLayout.Columns)
	check(approx(secondRow.x, first.x), "second row starts under first column")
	check(approx(secondRow.z, PlotLayout.pitchStuds()), "second row one pitch in +Z")

	-- N simultaneous players: every pair of slots is overlap-free and
	-- every center is unique, well past any realistic server size.
	local playerCount = 64
	local seenCenters: { [string]: boolean } = {}
	for slot = 0, playerCount - 1 do
		local center = PlotLayout.slotCenter(slot)
		local key = string.format("%d,%d", center.x, center.z)
		check(not seenCenters[key], "unique plot center for slot " .. slot)
		seenCenters[key] = true
		for other = slot + 1, playerCount - 1 do
			check(not PlotLayout.slotsOverlap(slot, other), string.format("slots %d/%d do not overlap", slot, other))
		end
	end
	check(PlotLayout.slotsOverlap(3, 3), "a slot overlaps itself")

	-- Slot assignment: lowest free wins, freed slots are reused.
	check(PlotLayout.lowestFreeSlot({}) == 0, "empty server assigns slot 0")
	local occupied: { [number]: boolean } = {}
	for slot = 0, 5 do
		local assigned = PlotLayout.lowestFreeSlot(occupied)
		check(assigned == slot, "sequential joins fill slots in order")
		occupied[assigned] = true
	end
	occupied[2] = nil
	occupied[4] = nil
	check(PlotLayout.lowestFreeSlot(occupied) == 2, "lowest freed slot is reused first")
	occupied[2] = true
	check(PlotLayout.lowestFreeSlot(occupied) == 4, "next freed slot is reused next")
	occupied[4] = true
	check(PlotLayout.lowestFreeSlot(occupied) == 6, "full grid grows by one")

	-- Orbit positions sit on their ring at orbit height.
	local center = PlotLayout.slotCenter(5)
	for ringIndex, radius in ipairs(PlotLayout.OrbitRingRadiiStuds) do
		for position = 0, 7 do
			local x, y, z = PlotLayout.orbitPosition(center, ringIndex, position, 8)
			local distance = math.sqrt((x - center.x) ^ 2 + (z - center.z) ^ 2)
			check(approx(distance, radius), "orbit position on ring radius")
			check(approx(y, PlotLayout.BaseTopYStuds + PlotLayout.OrbitHeightStuds), "orbit position at orbit height")
		end
	end

	-- Spawn pad is inside the plot, clear of the outer orbit ring.
	local spawnX, spawnY, spawnZ = PlotLayout.spawnPosition(center)
	check(approx(spawnX, center.x), "spawn centered on plot X")
	check(spawnY > PlotLayout.BaseTopYStuds, "spawn above plot base")
	check(math.abs(spawnZ - center.z) < PlotLayout.PlotSizeStuds / 2, "spawn inside plot edge")
	check(math.abs(spawnZ - center.z) > outerRadius, "spawn clear of outer orbit ring")

	return checks
end

return run
