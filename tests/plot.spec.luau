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

	-- World sign geometry (#605): board rects sit inside the plot,
	-- clear each other and the nameplate cone from the spawn view,
	-- and heading/entry bands are disjoint, so sign text anchored
	-- to its board face cannot overlap neighbouring sign text.
	local half = PlotLayout.PlotSizeStuds / 2
	local board = PlotLayout.LeaderboardBoard
	local station = PlotLayout.StationSignBoard
	local nameplate = PlotLayout.Nameplate
	for _, sign in ipairs({ board, station }) do
		check(sign.centerOffsetX + sign.widthStuds / 2 < half, "sign board inside plot edge")
		check(sign.centerOffsetX - sign.widthStuds / 2 > 0, "sign boards clear the plot center line")
		check(math.abs(sign.zOffsetStuds) < half, "sign board z inside plot")
		check(sign.centerHeightStuds - sign.heightStuds / 2 > 0, "sign board bottom above plot base")
	end
	-- The two leaderboard boards and the two station signs are
	-- separated by a positive gap across the center line.
	check(2 * (board.centerOffsetX - board.widthStuds / 2) > 0, "leaderboard boards do not meet")
	check(2 * (station.centerOffsetX - station.widthStuds / 2) > 0, "station signs do not meet")
	-- Station sign bottom clears the counter top (base + 3.6).
	check(station.centerHeightStuds - station.heightStuds / 2 > 3.6, "station sign sits above its counter")
	-- Heading band [0, fraction) and entry band [fraction, 1] are
	-- disjoint and both non-empty.
	check(PlotLayout.SignHeadingFraction > 0 and PlotLayout.SignHeadingFraction < 1, "heading band inside face")
	-- Text resolution is capped, not unbounded.
	check(PlotLayout.SignPixelsPerStud > 0 and PlotLayout.SignPixelsPerStud <= 100, "sign pixels-per-stud capped")
	-- From spawn (south edge looking north), the nameplate's
	-- half-angle cone does not reach either leaderboard board's
	-- inner edge, so the owner sign cannot cover board text.
	local spawnZOffset = half - PlotLayout.SpawnEdgeInsetStuds
	local nameplateAngle = PlotLayout.spawnHalfAngle(nameplate.widthStuds / 2, spawnZOffset)
	local boardInnerAngle =
		PlotLayout.spawnHalfAngle(board.centerOffsetX - board.widthStuds / 2, spawnZOffset - board.zOffsetStuds)
	check(nameplateAngle < boardInnerAngle, "nameplate cone clear of leaderboard boards from spawn")
	-- Nameplate is stud-sized and distance-capped.
	check(nameplate.widthStuds > 0 and nameplate.heightStuds > 0, "nameplate has stud size")
	check(nameplate.maxDistanceStuds > 0 and nameplate.maxDistanceStuds <= 160, "nameplate max distance capped")
	-- Nameplate bottom clears the forge core top (core center
	-- BaseTopY + 4, radius 1.5; offset is from the core center).
	check(nameplate.offsetYStuds - nameplate.heightStuds / 2 > 1.5, "nameplate clears forge core")

	-- Forge anvil + stance (#632): anvil clear of the forge plinth
	-- (radius 3), stance south of the anvil and inside the plot.
	local anvil = PlotLayout.ForgeAnvil
	check(anvil.zOffsetStuds > 3, "anvil clear of forge plinth")
	check(anvil.standZOffsetStuds > anvil.zOffsetStuds, "stance south of anvil")
	check(anvil.standZOffsetStuds < half, "stance inside plot")
	check(anvil.topHeightStuds > 0, "anvil top above base")
	local ax, ay, az = PlotLayout.forgeAnvilPosition({ x = 10, z = 20 })
	check(ax == 10 and az == 20 + anvil.zOffsetStuds, "anvil position offsets from centre")
	check(ay == PlotLayout.BaseTopYStuds + anvil.topHeightStuds, "anvil top height from base top")
	local sx, _sy, sz = PlotLayout.forgeStandPosition({ x = 10, z = 20 })
	check(sx == 10 and sz > az, "stand position south of anvil")

	return checks
end

return run
