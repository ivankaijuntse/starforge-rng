--!strict
-- Owner-supplied Creator Store assets (agent-board #784, asset pass
-- 1/3 vs the reference video; #785 pass 2/3 placement/composition
-- fixes). This is the single config module for
-- every external asset ID the game may load: verified store identity
-- (name/type/creator/price, checked on the Creator Store pages
-- 2026-12-28), the reference-video element it replicates, where it is
-- placed, and the primitive fallback that stays when loading fails.
--
-- Safety contract (enforced in src/server/AssetLoader.luau): assets
-- load server-side only, once, via InsertService:LoadAsset; every
-- Script/LocalScript/ModuleScript inside is destroyed before the
-- clone is parented; parts are anchored and non-colliding; a failed
-- or oversized load leaves the v0.16.0 primitive dressing untouched.
-- Style/GFX only: no asset may add gameplay (no chopping, hatching,
-- stealing, mounts, zones, strength, or paid boosts), so kits whose
-- value is their scripts or a prohibited mechanic are logged here
-- with enabled = false and the exact reason instead of being placed.

export type Placement = {
	-- Offset from the plot centre, in studs.
	dx: number,
	dz: number,
	-- The clone is scaled so its bounding-box height is this tall,
	-- unless the footprint cap below scales it down further.
	targetHeightStuds: number,
	-- Rotation-safe cap on the clone's wider horizontal extent, so
	-- a wide/flat pack piece can never swallow a path, pen or fence
	-- just because its height matched (#785).
	maxFootprintStuds: number,
	rotationYDegrees: number,
}

export type AssetEntry = {
	id: number,
	-- Verified Creator Store identity; never guess these.
	name: string,
	creator: string,
	assetType: string,
	price: string,
	-- Reference-video element this replicates (style only).
	videoElement: string,
	enabled: boolean,
	-- Why an entry is not placed, or how a placed one is used.
	note: string,
	-- Primitive dressing that remains if the load fails.
	fallback: string,
	placements: { Placement },
}

local entries: { AssetEntry } = {
	{
		id = 97424713340885,
		name = "Stud Nature Starter Pack",
		creator = "@Erenderjeager",
		assetType = "Model",
		price = "free (no Robux price shown)",
		videoElement = "studded trees/bushes/flowers/rocks dressing the plot edges (opening, 0:44)",
		enabled = true,
		note = "41-piece nature pack; loader picks spread child models as corner/edge props. "
			.. "Its wind-animation scripts are stripped, so props are static. Pass 2/3 "
			.. "(#785) pulled placements inboard off the fence/cliffs and off the station-"
			.. "pen corner the old (+/-24, 8) pair sat on, with footprint caps.",
		fallback = "blocky crystal/rock corner clusters (#724) stay",
		placements = {
			{ dx = -22, dz = -16, targetHeightStuds = 7, maxFootprintStuds = 7, rotationYDegrees = 20 },
			{ dx = 22, dz = -16, targetHeightStuds = 7, maxFootprintStuds = 7, rotationYDegrees = -35 },
			{ dx = -22, dz = -2, targetHeightStuds = 5.5, maxFootprintStuds = 6, rotationYDegrees = 110 },
			{ dx = 22, dz = -2, targetHeightStuds = 5.5, maxFootprintStuds = 6, rotationYDegrees = -80 },
			{ dx = -12, dz = -21.5, targetHeightStuds = 4.5, maxFootprintStuds = 5, rotationYDegrees = 55 },
			{ dx = 12, dz = -21.5, targetHeightStuds = 4.5, maxFootprintStuds = 5, rotationYDegrees = -140 },
		},
	},
	{
		id = 128071741625902,
		name = "Stud pack V1",
		creator = "@Gaelrivera135",
		assetType = "Model",
		price = "free (no Robux price shown)",
		videoElement = "classic stud-style props along the fence (opening)",
		enabled = true,
		note = "Store description gives no contents, so identity beyond the name is "
			.. "unverified; loader places spread child models defensively at small "
			.. "scale and skips oversized pieces. Pass 2/3 (#785) moved them out of the "
			.. "narrow pen-to-fence south corridor and off the crystal clusters to flank "
			.. "the south entrance and the north path end.",
		fallback = "post-rail perimeter fence + crystal clusters (#724) stay",
		placements = {
			{ dx = -9, dz = 24, targetHeightStuds = 3, maxFootprintStuds = 3.5, rotationYDegrees = 0 },
			{ dx = 9, dz = 24, targetHeightStuds = 3, maxFootprintStuds = 3.5, rotationYDegrees = 90 },
			{ dx = -7, dz = -22.5, targetHeightStuds = 3, maxFootprintStuds = 3.5, rotationYDegrees = 45 },
			{ dx = 7, dz = -22.5, targetHeightStuds = 3, maxFootprintStuds = 3.5, rotationYDegrees = -45 },
		},
	},
	{
		id = 88819831632185,
		name = "Studded Egg Pack V2",
		creator = "@6umpk1n",
		assetType = "Model",
		price = "free (no Robux price shown)",
		videoElement = "studded egg props flanking the pedestal (0:44-2:12)",
		enabled = true,
		note = "Static decoration only: two pack children flank the forge pedestal. "
			.. "No hatching/stealing/egg gameplay; contained scripts are stripped. Pass "
			.. "2/3 (#785) eased them out/down so the glowing pedestal disc stays the "
			.. "focal point from spawn, clear of the anvil stance.",
		fallback = "glowing yellow pedestal disc + stone plinth (#724) stay",
		placements = {
			{ dx = -8.5, dz = 1.5, targetHeightStuds = 2.8, maxFootprintStuds = 3, rotationYDegrees = 15 },
			{ dx = 8.5, dz = 1.5, targetHeightStuds = 2.8, maxFootprintStuds = 3, rotationYDegrees = -15 },
		},
	},
	{
		id = 111515176976335,
		name = "UIverse Main HUD Kit (Free)",
		creator = "@BeePlayz000",
		assetType = "Model",
		price = "free",
		videoElement = "main HUD layout (opening)",
		enabled = false,
		note = "Not placed: script-dependent HUD (offers, lucky wheel, rewards, codes, "
			.. "data saving, game-pass IDs). Stripping its scripts leaves dead UI over "
			.. "the code-built HUD, and offers/wheel are paid-boost surfaces. The "
			.. "v0.12.0 Theme HUD already replicates the video layout.",
		fallback = "code-built Theme HUD (#723) stays",
		placements = {},
	},
	{
		id = 77441472563864,
		name = "UIverse Skill Tree Kit (Free)",
		creator = "@BeePlayz000",
		assetType = "Model",
		price = "free",
		videoElement = "honeycomb upgrade tree panel (panels, 2:14-6:28)",
		enabled = false,
		note = "Not placed: its four paths are STEAL/ECONOMY/DEFENSE/HATCHING around "
			.. "an EGG THIEF hub (prohibited stealing/egg gameplay) and it is "
			.. "script-dependent (leaderstats, saving, refunds). DM tree panel "
			.. "already covers the upgrade-tree surface.",
		fallback = "code-built DM tree panel stays",
		placements = {},
	},
	{
		id = 77461106559173,
		name = "UIverse Nametag Kit (Free)",
		creator = "@BeePlayz000",
		assetType = "Model",
		price = "free",
		videoElement = "overhead player nameplate (opening)",
		enabled = false,
		note = "Not placed: script-dependent role tags/voice indicator; stripping "
			.. "scripts leaves nothing usable. The purple banner nameplate (#724) "
			.. "already replicates the video element.",
		fallback = "purple banner nameplate (#724) stays",
		placements = {},
	},
	{
		id = 119058874566751,
		name = "UIverse Daily Reward Popup Kit (Free)",
		creator = "@BeePlayz000",
		assetType = "Model",
		price = "free",
		videoElement = "reward reveal popup (reveals, 4:26)",
		enabled = false,
		note = "Not placed: script-dependent popup for a daily-reward feature "
			.. "starforge does not have; adding one is new gameplay, out of scope "
			.. "for a style pass. Reveal popups (#725) already cover the element.",
		fallback = "code-built reveal/gain popups (#725) stay",
		placements = {},
	},
	{
		id = 106206596734864,
		name = "Steal An Egg",
		creator = "Muslim Staff",
		assetType = "Model",
		price = "free (no Robux price shown)",
		videoElement = "unverified",
		enabled = false,
		note = "Not placed: store description gives no contents at all, so what "
			.. "this model contains is unverified, and its name is the prohibited "
			.. "stealing/egg mechanic. Owner Studio inspection needed before any "
			.. "use; never guess its identity.",
		fallback = "all v0.16.0 primitive dressing stays",
		placements = {},
	},
}

local AssetConfig = {
	Entries = entries,
	-- Loader safety caps (AssetLoader enforces; pinned in tests).
	MaxDescendantsPerProp = 300,
	MinScale = 0.02,
	MaxScale = 25,
	-- Placement centres must stay inside the fenced plot interior;
	-- centre + half footprint must stay inside the fence itself
	-- (perimeter fence at +/-27, PlotService buildPerimeterFence).
	PlotHalfExtentStuds = 26,
	FenceHalfExtentStuds = 27,
}

function AssetConfig.enabledEntries(): { AssetEntry }
	local enabled: { AssetEntry } = {}
	for _, entry in ipairs(entries) do
		if entry.enabled then
			table.insert(enabled, entry)
		end
	end
	return enabled
end

-- Pure contract check so a bad edit fails in Lune, not in Studio.
function AssetConfig.validate(): (boolean, string?)
	local seenIds: { [number]: boolean } = {}
	for _, entry in ipairs(entries) do
		if entry.id <= 0 or entry.id % 1 ~= 0 then
			return false, "asset id must be a positive integer: " .. entry.name
		end
		if seenIds[entry.id] then
			return false, "duplicate asset id: " .. tostring(entry.id)
		end
		seenIds[entry.id] = true
		if entry.name == "" or entry.creator == "" or entry.fallback == "" then
			return false, "asset entry missing identity/fallback: " .. tostring(entry.id)
		end
		if entry.enabled and #entry.placements == 0 then
			return false, "enabled asset has no placements: " .. entry.name
		end
		if not entry.enabled and entry.note == "" then
			return false, "disabled asset must state why: " .. entry.name
		end
		for _, placement in ipairs(entry.placements) do
			if
				math.abs(placement.dx) > AssetConfig.PlotHalfExtentStuds
				or math.abs(placement.dz) > AssetConfig.PlotHalfExtentStuds
			then
				return false, "placement outside plot fence: " .. entry.name
			end
			if placement.targetHeightStuds <= 0 or placement.targetHeightStuds > 12 then
				return false, "placement height out of range: " .. entry.name
			end
			if placement.maxFootprintStuds <= 0 or placement.maxFootprintStuds > 8 then
				return false, "placement footprint out of range: " .. entry.name
			end
			local halfFootprint = placement.maxFootprintStuds / 2
			if
				math.abs(placement.dx) + halfFootprint > AssetConfig.FenceHalfExtentStuds
				or math.abs(placement.dz) + halfFootprint > AssetConfig.FenceHalfExtentStuds
			then
				return false, "placement footprint crosses fence: " .. entry.name
			end
			-- Composition guard (#785): a capped footprint may not
			-- cover the path cross (NS x +/-3; station row z 12..18)
			-- or a station pen (x 13..27 / -27..-13, z 8..22), the
			-- surfaces the reference keeps readable (paths 0:26-1:20,
			-- stalls/signs 2:12). Rects from PlotService geometry.
			local function covers(minX: number, maxX: number, minZ: number, maxZ: number): boolean
				return placement.dx + halfFootprint > minX
					and placement.dx - halfFootprint < maxX
					and placement.dz + halfFootprint > minZ
					and placement.dz - halfFootprint < maxZ
			end
			if
				covers(-3, 3, -26, 32)
				or covers(-26, 26, 12, 18)
				or covers(13, 27, 8, 22)
				or covers(-27, -13, 8, 22)
			then
				return false, "placement footprint covers path/pen: " .. entry.name
			end
		end
	end
	return true, nil
end

return AssetConfig
