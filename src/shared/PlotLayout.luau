--!strict
-- Plot grid layout (T4, agent-board #416): pure constants + math shared by
-- the server (PlotService places plots) and clients (orbit renderer finds
-- a plot's center/rings). No DataModel dependencies, so Lune tests can pin
-- the no-overlap and slot-reuse invariants headlessly.
--
-- All tuning (plot size, orbit radii, gap, columns, heights, spawn
-- inset) is read from Config, the single tuning source (AGENTS.md;
-- docs/DESIGN.md section 2: 64x64 plot, forge at center, bodies orbit
-- on rings of radius 10/16). The fields below re-export the Config
-- values for callers; they are not a second copy to keep in sync.

-- Roblox requires siblings by instance; Lune has no `script` global and
-- requires by relative path. Same modules either way (Odds/RarityData
-- pattern).
local Config = (
	if script then require(script.Parent.Config) else require("./Config")
) :: typeof(require(script.Parent.Config))

export type PlotCenter = {
	x: number,
	z: number,
}

local PlotLayout = {
	PlotSizeStuds = Config.PlotSizeStuds,
	OrbitRingRadiiStuds = Config.OrbitRingRadiiStuds,
	PlotGapStuds = Config.PlotGapStuds,
	-- Rows of this many columns, then +Z without bound, so any number
	-- of simultaneous players gets a unique slot.
	Columns = Config.PlotColumns,
	BaseTopYStuds = Config.PlotBaseTopYStuds,
	OrbitHeightStuds = Config.PlotOrbitHeightStuds,
	SpawnEdgeInsetStuds = Config.PlotSpawnEdgeInsetStuds,
}

local function checkSlotIndex(slotIndex: number)
	assert(slotIndex >= 0 and slotIndex % 1 == 0, "slot index must be a non-negative integer")
end

-- Center-to-center distance between adjacent plots.
function PlotLayout.pitchStuds(): number
	return PlotLayout.PlotSizeStuds + PlotLayout.PlotGapStuds
end

-- World-space center of a 0-based slot. Rows are centered on X = 0 and
-- extend in +Z; distinct slots are always at least one pitch apart on X
-- or Z, so 64-stud plots on an 80-stud pitch can never overlap.
function PlotLayout.slotCenter(slotIndex: number): PlotCenter
	checkSlotIndex(slotIndex)
	local column = slotIndex % PlotLayout.Columns
	local row = math.floor(slotIndex / PlotLayout.Columns)
	local pitch = PlotLayout.pitchStuds()
	return {
		x = (column - (PlotLayout.Columns - 1) / 2) * pitch,
		z = row * pitch,
	}
end

-- True when two slots' plot squares would intersect (touching edges do
-- not count). Same slot trivially overlaps itself.
function PlotLayout.slotsOverlap(slotA: number, slotB: number): boolean
	local a = PlotLayout.slotCenter(slotA)
	local b = PlotLayout.slotCenter(slotB)
	return math.abs(a.x - b.x) < PlotLayout.PlotSizeStuds and math.abs(a.z - b.z) < PlotLayout.PlotSizeStuds
end

-- Lowest free slot given the set of occupied slot indices. Freed slots
-- are reused before the grid grows, so a leaving player's plot position
-- is handed to the next joiner instead of leaking grid space.
function PlotLayout.lowestFreeSlot(occupied: { [number]: boolean }): number
	local slotIndex = 0
	while occupied[slotIndex] do
		slotIndex += 1
	end
	return slotIndex
end

-- Position on an orbit ring: `positionIndex` of `positionCount` evenly
-- spaced bodies on ring `ringIndex` (1-based into OrbitRingRadiiStuds)
-- around a plot center, at orbit height. Returns x, y, z so callers can
-- build a Vector3/CFrame without this module touching the DataModel.
function PlotLayout.orbitPosition(
	center: PlotCenter,
	ringIndex: number,
	positionIndex: number,
	positionCount: number
): (number, number, number)
	local radius = PlotLayout.OrbitRingRadiiStuds[ringIndex]
	assert(radius ~= nil, "ring index out of range")
	assert(positionCount >= 1 and positionIndex >= 0 and positionIndex < positionCount, "orbit position out of range")
	local angle = (positionIndex / positionCount) * math.pi * 2
	return center.x + math.cos(angle) * radius,
		PlotLayout.BaseTopYStuds + PlotLayout.OrbitHeightStuds,
		center.z + math.sin(angle) * radius
end

-- World sign geometry (#605): every board's text is a SurfaceGui on
-- that board part's own face (or, for the owner nameplate, a
-- stud-sized BillboardGui adorning the forge core), never a
-- pixel-sized billboard -- pixel sizes stay constant on screen, so
-- distant boards' text overlapped each other from the spawn view.
-- Sizes/offsets are studs relative to the plot center; PlotService
-- builds exactly these rects and tests/plot.spec.luau pins the
-- no-overlap invariants (boards inside the plot, clear of the
-- nameplate's spawn-view cone, heading/entry bands disjoint).
export type SignBoard = {
	centerOffsetX: number,
	widthStuds: number,
	heightStuds: number,
	centerHeightStuds: number, -- above BaseTopYStuds
	zOffsetStuds: number, -- relative to plot center
}

PlotLayout.LeaderboardBoard = {
	centerOffsetX = 17,
	widthStuds = 13,
	heightStuds = 7,
	centerHeightStuds = 8,
	zOffsetStuds = -23,
} :: SignBoard

-- SELL/FUSE sign board mounted on posts above the station counter
-- (station centers at x = +/-20, z = +15; counter 3 studs south).
PlotLayout.StationSignBoard = {
	centerOffsetX = 20,
	widthStuds = 8,
	heightStuds = 3.2,
	centerHeightStuds = 5.6,
	zOffsetStuds = 18,
} :: SignBoard

-- Owner nameplate over the forge core: stud-sized so it shrinks
-- with distance like the boards, capped by maxDistanceStuds.
PlotLayout.Nameplate = {
	widthStuds = 11,
	heightStuds = 2.2,
	offsetYStuds = 3.2, -- above the forge core center (BaseTopY + 4)
	maxDistanceStuds = 120,
}

-- SurfaceGui resolution cap: text renders at most this many pixels
-- per stud of board, so close-up text stays crisp but bounded.
PlotLayout.SignPixelsPerStud = 50

-- Heading band (top fraction of a board face) vs entry band below
-- it; the two bands are disjoint by construction.
PlotLayout.SignHeadingFraction = 0.32

-- Horizontal half-angle (radians) a centered rect of halfWidth at
-- the given distance subtends from the spawn pad; used to pin that
-- the nameplate cone and the leaderboard inner edges do not meet
-- in the spawn/default camera view.
function PlotLayout.spawnHalfAngle(halfWidthStuds: number, distanceStuds: number): number
	return math.atan2(halfWidthStuds, distanceStuds)
end

-- Forge anvil + hitting stance (agent-board #632): the anvil sits
-- just south of the forge plinth (radius 3) at the plot centre and
-- the owner stands south of it facing the forge, hammering the
-- planet on the anvil top once per tier. PlotService builds the
-- anvil exactly here; ForgeAnimation stands the character here.
PlotLayout.ForgeAnvil = {
	zOffsetStuds = 4.2, -- south of plot centre, clear of the plinth
	topHeightStuds = 2.4, -- anvil top surface above BaseTopYStuds
	standZOffsetStuds = 6.9, -- owner stance, south of the anvil
}

-- World position of the anvil top surface centre for a plot.
function PlotLayout.forgeAnvilPosition(center: PlotCenter): (number, number, number)
	return center.x,
		PlotLayout.BaseTopYStuds + PlotLayout.ForgeAnvil.topHeightStuds,
		center.z + PlotLayout.ForgeAnvil.zOffsetStuds
end

-- World position for the owner's HumanoidRootPart while forging:
-- south of the anvil, facing the forge (north, -Z).
function PlotLayout.forgeStandPosition(center: PlotCenter): (number, number, number)
	return center.x,
		PlotLayout.BaseTopYStuds + 3.4,
		center.z + PlotLayout.ForgeAnvil.standZOffsetStuds
end

-- Spawn point for a plot owner: inside the plot's south edge, clear of
-- the outer orbit ring (radius 16) and facing the forge at the center.
-- Returns x, y, z; y is just above the base top.
function PlotLayout.spawnPosition(center: PlotCenter): (number, number, number)
	return center.x,
		PlotLayout.BaseTopYStuds + 0.5,
		center.z + PlotLayout.PlotSizeStuds / 2 - PlotLayout.SpawnEdgeInsetStuds
end

return PlotLayout
