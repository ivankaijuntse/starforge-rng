--!strict
-- Pure-logic spec for the owner asset config (agent-board #784;
-- #785 pass 2/3 composition pins; #786 pass 3/3 final pins):
-- every owner-supplied ID is logged exactly once with a verified
-- identity, enabled assets have in-fence placements, and disabled
-- assets state why. The loader itself needs the DataModel, so it is
-- verified in Studio; this pins the contract it consumes.

local AssetConfig = require("../src/shared/AssetConfig")

local function run(): number
	local checks = 0
	local function check(condition: boolean, message: string)
		assert(condition, message)
		checks += 1
	end

	local ok, err = AssetConfig.validate()
	check(ok, "asset config validates: " .. tostring(err))

	-- The eight owner-supplied IDs (#784), each logged once.
	local expectedIds = {
		111515176976335,
		77441472563864,
		77461106559173,
		119058874566751,
		106206596734864,
		97424713340885,
		128071741625902,
		88819831632185,
	}
	check(#AssetConfig.Entries == #expectedIds, "all owner assets logged")
	local byId: { [number]: AssetConfig.AssetEntry } = {}
	for _, entry in ipairs(AssetConfig.Entries) do
		byId[entry.id] = entry
	end
	for _, id in ipairs(expectedIds) do
		check(byId[id] ~= nil, "asset logged: " .. tostring(id))
	end

	-- Only the three world-prop packs are placed; the script-dependent
	-- UI/gameplay kits stay unplaced with reasons.
	local enabled = AssetConfig.enabledEntries()
	check(#enabled == 3, "three prop packs enabled")
	local totalPlacements = 0
	for _, entry in ipairs(enabled) do
		totalPlacements += #entry.placements
		-- Explicit pack discriminator (#786): only verified packs
		-- may be picked apart; everything else is placed whole.
		check(entry.isPack, "enabled asset is a verified pack: " .. entry.name)
	end
	check(totalPlacements == 16, "final placement count is 16 per plot")
	check(totalPlacements <= AssetConfig.MaxPlacementsPerPlot, "placements within per-plot cap")
	for _, entry in ipairs(enabled) do
		check(#entry.placements >= 2, "enabled asset placed: " .. entry.name)
		for _, placement in ipairs(entry.placements) do
			check(
				math.abs(placement.dx) <= AssetConfig.PlotHalfExtentStuds
					and math.abs(placement.dz) <= AssetConfig.PlotHalfExtentStuds,
				"placement inside fence: " .. entry.name
			)
			-- Keep props off the spawn path cross and station pens.
			check(math.abs(placement.dx) >= 7, "placement off centre path: " .. entry.name)
			-- Footprint cap present and the capped footprint stays
			-- inside the +/-27 perimeter fence (#785).
			check(placement.maxFootprintStuds > 0, "footprint cap set: " .. entry.name)
			check(
				math.abs(placement.dx) + placement.maxFootprintStuds / 2 <= AssetConfig.FenceHalfExtentStuds,
				"footprint inside fence x: " .. entry.name
			)
			check(
				math.abs(placement.dz) + placement.maxFootprintStuds / 2 <= AssetConfig.FenceHalfExtentStuds,
				"footprint inside fence z: " .. entry.name
			)
			-- Composition is mirror-symmetric about the path cross,
			-- like the reference plots: every placement has a twin.
			local mirrored = false
			for _, other in ipairs(entry.placements) do
				if
					other.dx == -placement.dx
					and other.dz == placement.dz
					and other.targetHeightStuds == placement.targetHeightStuds
					and other.maxFootprintStuds == placement.maxFootprintStuds
					and other.zoneTint.r == placement.zoneTint.r
					and other.zoneTint.g == placement.zoneTint.g
					and other.zoneTint.b == placement.zoneTint.b
				then
					mirrored = true
				end
			end
			check(mirrored, "placement mirrored: " .. entry.name)
		end
	end
	for _, entry in ipairs(AssetConfig.Entries) do
		if not entry.enabled then
			check(not entry.isPack, "disabled asset is not a pickable pack: " .. entry.name)
			check(#entry.placements == 0, "disabled asset unplaced: " .. entry.name)
			check(entry.note ~= "", "disabled asset states why: " .. entry.name)
		end
		check(entry.fallback ~= "", "fallback named: " .. entry.name)
		check(entry.assetType == "Model", "verified type is Model: " .. entry.name)
	end

	-- Loader safety caps stay sane.
	check(AssetConfig.MaxDescendantsPerProp > 0, "descendant cap positive")
	check(AssetConfig.MinScale > 0 and AssetConfig.MinScale < 1, "min scale clamps down")
	check(AssetConfig.MaxScale > 1, "max scale clamps up")
	check(AssetConfig.MaxDescendantsPerPlot >= AssetConfig.MaxDescendantsPerProp, "plot budget covers one prop")
	check(AssetConfig.PlaceholderTintBlend > 0 and AssetConfig.PlaceholderTintBlend < 1, "tint blend is partial")

	-- Zone tint (#786): near-grey placeholder parts blend toward
	-- the zone colour; saturated authored colours and near-black
	-- detail are returned exact.
	local grass = { r = 118, g = 230, b = 72 }
	local gr, gg, gb = AssetConfig.tintForPart(0.5, 0.5, 0.5, grass)
	check(gg > 0.5 and gr < 0.5 and gb < 0.5, "grey part blends toward grass tint")
	local sr, sg, sb = AssetConfig.tintForPart(0.9, 0.1, 0.1, grass)
	check(sr == 0.9 and sg == 0.1 and sb == 0.1, "saturated authored colour untouched")
	local kr, kg, kb = AssetConfig.tintForPart(0.02, 0.02, 0.02, grass)
	check(kr == 0.02 and kg == 0.02 and kb == 0.02, "near-black detail untouched")

	return checks
end

return run
