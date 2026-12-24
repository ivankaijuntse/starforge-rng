--!strict
-- Plot grid layout (T4, agent-board #416): pure constants + math shared by
-- the server (PlotService places plots) and clients (orbit renderer finds
-- a plot's center/rings). No DataModel dependencies, so Lune tests can pin
-- the no-overlap and slot-reuse invariants headlessly.
--
-- PlotSizeStuds / OrbitRingRadiiStuds mirror Config.PlotSizeStuds /
-- Config.OrbitRingRadiiStuds (docs/DESIGN.md section 2: 64x64 plot, forge
-- at center, bodies orbit on rings of radius 10/16). They are restated
-- here instead of requiring Config so this module stays dependency-free
-- in both Rojo and Lune; tests/plot.spec.luau pins the two in sync.

export type PlotCenter = {
	x: number,
	z: number,
}

local PlotLayout = {
	PlotSizeStuds = 64,
	OrbitRingRadiiStuds = { 10, 16 },
	-- Gap between neighbouring plot edges; pitch is size + gap.
	PlotGapStuds = 16,
	-- Plots fill rows of this many columns, then extend in +Z without
	-- bound, so any number of simultaneous players gets a unique slot.
	Columns = 4,
	-- Height of the plot base top surface; orbit rings float above it.
	BaseTopYStuds = 1,
	OrbitHeightStuds = 6,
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

-- Spawn point for a plot owner: inside the plot's south edge, clear of
-- the outer orbit ring (radius 16) and facing the forge at the center.
-- Returns x, y, z; y is just above the base top.
function PlotLayout.spawnPosition(center: PlotCenter): (number, number, number)
	return center.x, PlotLayout.BaseTopYStuds + 0.5, center.z + PlotLayout.PlotSizeStuds / 2 - 4
end

return PlotLayout
