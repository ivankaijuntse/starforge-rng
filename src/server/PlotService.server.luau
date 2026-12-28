--!strict
-- Plot generation + assignment (T4, agent-board #416).
--
-- Server-authoritative: on join each player is assigned the lowest free
-- grid slot (src/shared/PlotLayout.luau), a code-placed plot model is
-- built under Workspace/StarforgePlots (flat 64x64 base, forge at center,
-- two orbit rings at radius 10/16, owner nameplate, spawn pad), and the
-- player's RespawnLocation + character teleports point at their own plot.
-- On leave the model is destroyed and the slot is freed for reuse. No
-- persistence: plot contents are rebuilt from player state by later
-- tasks; this service owns placement only.
--
-- Clients find a plot via the model attributes (SlotIndex, OwnerUserId)
-- or the player's PlotSlot attribute; geometry constants live in
-- PlotLayout so the orbit renderer (T10) agrees with the server.

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local PlotLayout = require(ReplicatedStorage:WaitForChild("PlotLayout"))
local AssetLoader = require(script.Parent:WaitForChild("AssetLoader"))
local ForgeMath = require(ReplicatedStorage:WaitForChild("ForgeMath"))

local BASE_COLOR = Color3.fromRGB(16, 16, 30)
local TRIM_COLOR = Color3.fromRGB(90, 200, 255)
local FORGE_COLOR = Color3.fromRGB(255, 170, 60)
local RING_COLORS = { Color3.fromRGB(90, 200, 255), Color3.fromRGB(180, 120, 255) }
local RING_SEGMENTS = 36
-- Chunky world palette (#525; style pass 2/5 #724 vs the reference
-- video, mirrors client Theme): saturated lime checker grass, tan
-- studded paths, light stone plot floor, wooden fences, red stall
-- roofs, cream/navy signs, glowing yellow forge pedestal. Style
-- only, original primitives, no copied assets or gameplay.
local GRASS_LIGHT = Color3.fromRGB(118, 230, 72)
local GRASS_DARK = Color3.fromRGB(76, 196, 64)
local CLIFF_BROWN = Color3.fromRGB(146, 96, 58)
local CLIFF_GREY = Color3.fromRGB(128, 126, 138)
local FENCE_WOOD = Color3.fromRGB(168, 116, 62)
local PATH_TAN = Color3.fromRGB(232, 199, 138)
local PATH_TAN_DARK = Color3.fromRGB(214, 176, 110)
local STONE_LIGHT = Color3.fromRGB(226, 224, 214)
local STONE_DARK = Color3.fromRGB(202, 200, 190)
local ROOF_RED = Color3.fromRGB(214, 52, 48)
local SIGN_CREAM = Color3.fromRGB(250, 240, 214)
local SIGN_NAVY = Color3.fromRGB(20, 26, 64)
local PEDESTAL_YELLOW = Color3.fromRGB(255, 214, 64)
local CLOUD_WHITE = Color3.fromRGB(248, 250, 255)
-- Brainrot pass 2/3 (#806; mirrors client Theme): red carpet +
-- gold trim to the forge, glossy podium-row stone.
local CARPET_RED = Color3.fromRGB(214, 30, 52)
local CARPET_TRIM = Color3.fromRGB(255, 196, 40)
local PODIUM_STONE = Color3.fromRGB(240, 238, 248)
local PODIUM_TOPS = {
	Color3.fromRGB(0, 171, 40),
	Color3.fromRGB(0, 131, 171),
	Color3.fromRGB(134, 0, 171),
	Color3.fromRGB(251, 214, 0),
	Color3.fromRGB(255, 0, 0),
	Color3.fromRGB(255, 0, 221),
}

-- Bright midday sky (#724): the reference world is flat, saturated
-- and sunlit, so pin Lighting instead of inheriting place defaults.
Lighting.ClockTime = 13
Lighting.GeographicLatitude = 35
Lighting.Brightness = 2
Lighting.Ambient = Color3.fromRGB(150, 160, 175)
Lighting.OutdoorAmbient = Color3.fromRGB(170, 185, 205)
Lighting.GlobalShadows = true
Lighting.EnvironmentDiffuseScale = 0.6
Lighting.EnvironmentSpecularScale = 0.3
-- Cartoon post chain (#806): saturated daytime grade + soft haze
-- + sun rays over the primitive clouds. Get-or-create by name so
-- a place that already carries effects is restyled, not stacked.
local function lightingEffect(className: string, name: string): Instance
	local existing = Lighting:FindFirstChild(name)
	if existing ~= nil and existing.ClassName == className then
		return existing
	end
	local effect = Instance.new(className)
	effect.Name = name
	effect.Parent = Lighting
	return effect
end
local atmosphere = lightingEffect("Atmosphere", "StarforgeAtmosphere") :: Atmosphere
atmosphere.Density = 0.22
atmosphere.Offset = 0.25
atmosphere.Color = Color3.fromRGB(210, 235, 255)
atmosphere.Decay = Color3.fromRGB(120, 180, 255)
atmosphere.Glare = 0.25
atmosphere.Haze = 1.2
local grade = lightingEffect("ColorCorrectionEffect", "StarforgeGrade") :: ColorCorrectionEffect
grade.Brightness = 0.04
grade.Contrast = 0.08
grade.Saturation = 0.28
grade.TintColor = Color3.fromRGB(255, 246, 230)
local sunRays = lightingEffect("SunRaysEffect", "StarforgeSunRays") :: SunRaysEffect
sunRays.Intensity = 0.07
sunRays.Spread = 0.85

type PlotRecord = {
	slotIndex: number,
	model: Model,
	characterConnection: RBXScriptConnection,
}

local plotsFolder = Instance.new("Folder")
plotsFolder.Name = "StarforgePlots"
plotsFolder.Parent = Workspace

local occupiedSlots: { [number]: boolean } = {}
local plotsByPlayer: { [Player]: PlotRecord } = {}

local function makePart(name: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.CFrame = cframe
	part.Color = color
	part.Material = material
	part.Anchored = true
	-- Glossy smooth cartoon surfaces (#806): no default studs on
	-- any face, a little reflectance on the flat-colour plastic.
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.LeftSurface = Enum.SurfaceType.Smooth
	part.RightSurface = Enum.SurfaceType.Smooth
	part.FrontSurface = Enum.SurfaceType.Smooth
	part.BackSurface = Enum.SurfaceType.Smooth
	if material == Enum.Material.SmoothPlastic then
		part.Reflectance = 0.12
	end
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	return part
end

-- Chunky primitive clouds (style pass 4/5 #726): the reference sky
-- carries flat white cloud blobs over the plots; pass 2 left the
-- sky Lighting-only. Built once, shared by every plot, purely
-- visual (no collision/query/touch, no shadows).
local function buildClouds()
	local folder = Instance.new("Folder")
	folder.Name = "StarforgeSky"
	folder.Parent = Workspace
	-- Deterministic clusters: { x, y, z, scale }.
	local clusters = {
		{ -120, 92, -140, 1.2 },
		{ -40, 104, -170, 1.5 },
		{ 60, 96, -150, 1.1 },
		{ 150, 108, -120, 1.4 },
		{ -160, 100, -40, 1.3 },
		{ 180, 94, 20, 1.2 },
		{ -90, 110, 90, 1.4 },
		{ 90, 102, 130, 1.3 },
	}
	for _, cluster in ipairs(clusters) do
		local cx, cy, cz, scale = cluster[1], cluster[2], cluster[3], cluster[4]
		-- Overlapping flattened spheres read as one chunky blob.
		for _, puff in ipairs({
			{ 0, 0, 0, 16 },
			{ -11, -1, 2, 11 },
			{ 11, -1, -2, 12 },
			{ -5, 2, -3, 10 },
			{ 6, 2, 3, 9 },
		}) do
			local part = makePart(
				"Cloud",
				Vector3.new(puff[4] * scale, puff[4] * 0.42 * scale, puff[4] * 0.8 * scale),
				CFrame.new(cx + puff[1] * scale, cy + puff[2] * scale, cz + puff[3] * scale),
				CLOUD_WHITE,
				Enum.Material.SmoothPlastic
			)
			part.Shape = Enum.PartType.Ball
			part.CastShadow = false
			part.Parent = folder
		end
	end
end
buildClouds()

-- One orbit ring as short neon segments laid along the circle (code-first
-- primitives only, AGENTS.md). Segments are visual guides for where
-- slotted bodies orbit; the bodies themselves are rendered by T10.
local function buildOrbitRing(model: Model, center: { x: number, z: number }, ringIndex: number)
	local radius = PlotLayout.OrbitRingRadiiStuds[ringIndex]
	local segmentLength = (2 * math.pi * radius) / RING_SEGMENTS
	for segment = 0, RING_SEGMENTS - 1 do
		local x, y, z = PlotLayout.orbitPosition(center, ringIndex, segment, RING_SEGMENTS)
		local angle = (segment / RING_SEGMENTS) * math.pi * 2
		local part = makePart(
			string.format("OrbitRing%dSegment%d", ringIndex, segment),
			Vector3.new(0.3, 0.3, segmentLength * 0.9),
			CFrame.new(x, y, z) * CFrame.Angles(0, -angle, 0),
			RING_COLORS[ringIndex],
			Enum.Material.Neon
		)
		part.Transparency = 0.35
		part.Parent = model
	end
end

-- Board sign text (#605): a SurfaceGui on the board part's own
-- face, sized relative to the part (PlotLayout sign geometry), so
-- text sits on its board and scales with distance instead of
-- floating at a constant pixel size over neighbouring signs.
-- Heading and entry get disjoint bands of the face; returns the
-- entry label so callers can refresh the entry without ever
-- re-rendering (or overlapping) the heading.
local function boardSign(part: Part, face: Enum.NormalId, heading: string, entry: string, accent: Color3): TextLabel
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Sign"
	gui.Adornee = part
	gui.Face = face
	gui.PixelsPerStud = PlotLayout.SignPixelsPerStud
	gui.AlwaysOnTop = false
	gui.LightInfluence = 0
	local function band(text: string, topScale: number, heightScale: number, color: Color3): TextLabel
		local label = Instance.new("TextLabel")
		label.Position = UDim2.fromScale(0.04, topScale)
		label.Size = UDim2.fromScale(0.92, heightScale)
		label.BackgroundTransparency = 1
		label.Text = text
		label.TextColor3 = color
		label.TextStrokeTransparency = 0
		label.Font = Enum.Font.FredokaOne
		label.TextScaled = true
		label.TextWrapped = true
		label.Parent = gui
		return label
	end
	local headingFraction = PlotLayout.SignHeadingFraction
	-- White bold heading on the navy board, accent entry under it
	-- (#724, reference sign boards).
	band(heading, 0.02, headingFraction - 0.02, Color3.fromRGB(255, 255, 255))
	local entryLabel = band(entry, headingFraction, 1 - headingFraction - 0.02, accent)
	gui.Parent = part
	return entryLabel
end

-- Checker-grass floor with chunky studs (#525): 8x8 alternating
-- tiles over the base, one fat stud cylinder per tile.
local function buildCheckerGrass(model: Model, center: { x: number, z: number }, size: number, baseTopY: number)
	local tiles = 8
	local tileSize = size / tiles
	for tileX = 0, tiles - 1 do
		for tileZ = 0, tiles - 1 do
			local x = center.x - size / 2 + tileSize * (tileX + 0.5)
			local z = center.z - size / 2 + tileSize * (tileZ + 0.5)
			local light = (tileX + tileZ) % 2 == 0
			local tile = makePart(
				"GrassTile",
				Vector3.new(tileSize, 0.4, tileSize),
				CFrame.new(x, baseTopY + 0.2, z),
				if light then GRASS_LIGHT else GRASS_DARK,
				Enum.Material.SmoothPlastic
			)
			tile.CanCollide = true
			tile.CanQuery = true
			tile.Parent = model
			-- No grass studs inside the stone plot floor (#724);
			-- the courtyard slabs cover those tiles.
			if math.abs(x - center.x) < 24 and math.abs(z - center.z) < 24 then
				continue
			end
			-- Studs recede (#806): one low, flat stud per tile
			-- instead of the pass-4/5 2x2 set, so the glossy
			-- checker reads first and the studs second.
			local stud = makePart(
				"GrassStud",
				Vector3.new(0.22, 2, 2),
				CFrame.new(x, baseTopY + 0.48, z) * CFrame.Angles(0, 0, math.pi / 2),
				if light then GRASS_DARK else GRASS_LIGHT,
				Enum.Material.SmoothPlastic
			)
			stud.Shape = Enum.PartType.Cylinder
			stud.Parent = model
		end
	end
end

-- Stepped cliff walls (#525) along the north edge and partway down
-- both sides; the south (spawn) side stays open.
local function buildCliffs(model: Model, center: { x: number, z: number }, half: number, baseTopY: number)
	local heights = { 7, 10, 8, 12, 9, 11, 8, 10 }
	for index, height in ipairs(heights) do
		local x = center.x - half + 4 + (index - 1) * 8
		local block = makePart(
			"CliffNorth" .. index,
			Vector3.new(8, height, 4),
			CFrame.new(x, baseTopY + height / 2, center.z - half + 2),
			if index % 2 == 0 then CLIFF_GREY else CLIFF_BROWN,
			Enum.Material.Slate
		)
		block.CanCollide = true
		block.Parent = model
	end
	for side = -1, 1, 2 do
		for index = 1, 5 do
			local height = heights[((index + if side > 0 then 3 else 0) % #heights) + 1] - 2
			local block = makePart(
				"CliffSide",
				Vector3.new(4, height, 8),
				CFrame.new(center.x + side * (half - 2), baseTopY + height / 2, center.z - half + 8 + (index - 1) * 8),
				if index % 2 == 0 then CLIFF_BROWN else CLIFF_GREY,
				Enum.Material.Slate
			)
			block.CanCollide = true
			block.Parent = model
		end
	end
end

-- Fenced pen (#525) around a station: posts + two rails on three
-- sides, open on the north side so players walk straight in.
local function buildFencePen(model: Model, cx: number, cz: number, baseTopY: number)
	local penHalf = 7
	local function rail(x: number, z: number, sx: number, sz: number, y: number)
		local part =
			makePart("FenceRail", Vector3.new(sx, 0.35, sz), CFrame.new(x, y, z), FENCE_WOOD, Enum.Material.Wood)
		part.Parent = model
	end
	local function post(x: number, z: number)
		local part = makePart(
			"FencePost",
			Vector3.new(0.6, 2.6, 0.6),
			CFrame.new(x, baseTopY + 1.3, z),
			FENCE_WOOD,
			Enum.Material.Wood
		)
		part.Parent = model
	end
	for _, y in ipairs({ baseTopY + 1, baseTopY + 2 }) do
		rail(cx, cz + penHalf, penHalf * 2, 0.35, y) -- south
		rail(cx - penHalf, cz, 0.35, penHalf * 2, y) -- west
		rail(cx + penHalf, cz, 0.35, penHalf * 2, y) -- east
	end
	for offset = -penHalf, penHalf, 3.5 do
		post(cx + offset, cz + penHalf)
		post(cx - penHalf, cz + offset)
		post(cx + penHalf, cz + offset)
	end
end

-- Light stone tile floor (#724): the fenced plot interior reads as
-- pale checker stone against the lime grass outside it. Slabs sit
-- a hair above the grass tiles so feet/anvil/stations keep their
-- heights; the forge and station pens stand on this floor.
local function buildStoneFloor(model: Model, center: { x: number, z: number }, baseTopY: number)
	local tiles = 6
	local tileSize = 8
	for tileX = 0, tiles - 1 do
		for tileZ = 0, tiles - 1 do
			local slab = makePart(
				"StoneTile",
				Vector3.new(tileSize, 0.3, tileSize),
				CFrame.new(
					center.x - 24 + tileSize * (tileX + 0.5),
					baseTopY + 0.3,
					center.z - 24 + tileSize * (tileZ + 0.5)
				),
				if (tileX + tileZ) % 2 == 0 then STONE_LIGHT else STONE_DARK,
				Enum.Material.SmoothPlastic
			)
			slab.CanCollide = true
			slab.CanQuery = true
			slab.Parent = model
		end
	end
end

-- Tan studded paths (#724): a cross over the stone floor -- spawn
-- (south) to forge to cliffs, and west-east along the station row
-- linking SELL/FUSE -- with fat studs down each centreline.
local function buildPaths(model: Model, center: { x: number, z: number }, baseTopY: number)
	local function strip(name: string, size: Vector3, x: number, z: number)
		local path = makePart(name, size, CFrame.new(x, baseTopY + 0.5, z), PATH_TAN, Enum.Material.SmoothPlastic)
		path.Parent = model
	end
	strip("PathNorthSouth", Vector3.new(6, 0.12, 58), center.x, center.z + 3)
	strip("PathStationRow", Vector3.new(52, 0.12, 6), center.x, center.z + 15)
	-- Red carpet (#806) over the tan path for the spawn-to-forge
	-- run: entrance gap to the forge pedestal, gold trim both
	-- edges. Visual only, sits above the path, below the studs.
	local carpet = makePart(
		"ForgeCarpet",
		Vector3.new(4.4, 0.08, 23),
		CFrame.new(center.x, baseTopY + 0.6, center.z + 15.5),
		CARPET_RED,
		Enum.Material.Fabric
	)
	carpet.Parent = model
	for _, side in ipairs({ -1, 1 }) do
		local trim = makePart(
			"ForgeCarpetTrim",
			Vector3.new(0.35, 0.09, 23),
			CFrame.new(center.x + side * 2.35, baseTopY + 0.6, center.z + 15.5),
			CARPET_TRIM,
			Enum.Material.Neon
		)
		trim.Parent = model
	end
	local function stud(x: number, z: number)
		local part = makePart(
			"PathStud",
			Vector3.new(0.22, 2.2, 2.2),
			CFrame.new(x, baseTopY + 0.62, z) * CFrame.Angles(0, 0, math.pi / 2),
			PATH_TAN_DARK,
			Enum.Material.SmoothPlastic
		)
		part.Shape = Enum.PartType.Cylinder
		part.Parent = model
	end
	-- Studs every 6 studs again (#806: studs recede, glossy
	-- surfaces lead; the carpet run carries no centreline studs).
	for offset = -24, 0, 6 do
		stud(center.x, center.z + offset)
	end
	for offset = -24, 24, 6 do
		if offset ~= 0 then
			stud(center.x + offset, center.z + 15)
		end
	end
end

-- Wooden post-rail fence (#724) around the plot at +/-27 studs,
-- with a south entrance gap on the spawn path. Visual only (like
-- the station pens), so movement/gameplay are unchanged; cliffs
-- still wall the north and sides behind it.
local function buildPerimeterFence(model: Model, center: { x: number, z: number }, baseTopY: number)
	local edge = 27
	local function rail(x: number, z: number, sx: number, sz: number)
		for _, y in ipairs({ baseTopY + 1.1, baseTopY + 2.1 }) do
			local part = makePart(
				"PlotFenceRail",
				Vector3.new(sx, 0.35, sz),
				CFrame.new(x, y, z),
				FENCE_WOOD,
				Enum.Material.Wood
			)
			part.Parent = model
		end
	end
	rail(center.x, center.z - edge, edge * 2, 0.35)
	rail(center.x - edge, center.z, 0.35, edge * 2)
	rail(center.x + edge, center.z, 0.35, edge * 2)
	rail(center.x - 15.5, center.z + edge, 23, 0.35)
	rail(center.x + 15.5, center.z + edge, 23, 0.35)
	local function post(x: number, z: number)
		local part = makePart(
			"PlotFencePost",
			Vector3.new(0.6, 2.6, 0.6),
			CFrame.new(x, baseTopY + 1.3, z),
			FENCE_WOOD,
			Enum.Material.Wood
		)
		part.Parent = model
	end
	for offset = -edge, edge, 6 do
		post(center.x + offset, center.z - edge)
		if offset ~= -edge then
			post(center.x - edge, center.z + offset)
			post(center.x + edge, center.z + offset)
		end
		if math.abs(offset) >= 6 and math.abs(offset) ~= edge then
			post(center.x + offset, center.z + edge)
		end
	end
end

-- Blocky crystal/rock props (#724): original space-themed cubes in
-- the reference's flat chunky style, colour-accented per corner
-- (pink/grape/cyan/gold -- recolour identity, no zones). Low and
-- clear of paths, pens, spawn and the forge stance.
local function buildProps(model: Model, center: { x: number, z: number }, baseTopY: number)
	local clusters = {
		{ x = -24, z = -20, color = Color3.fromRGB(240, 80, 160) },
		{ x = 24, z = -20, color = Color3.fromRGB(150, 80, 255) },
		{ x = -24, z = 24, color = Color3.fromRGB(64, 200, 235) },
		{ x = 24, z = 24, color = Color3.fromRGB(255, 196, 40) },
	}
	for _, cluster in ipairs(clusters) do
		local rock = makePart(
			"PropRock",
			Vector3.new(3, 1.6, 3),
			CFrame.new(center.x + cluster.x, baseTopY + 1.1, center.z + cluster.z),
			CLIFF_GREY,
			Enum.Material.Slate
		)
		rock.Parent = model
		for index, crystal in ipairs({
			{ dx = -0.9, dz = 0.4, height = 3.4, tilt = 0.28 },
			{ dx = 0.8, dz = -0.5, height = 2.4, tilt = -0.34 },
			{ dx = 0.1, dz = 1, height = 1.7, tilt = 0.12 },
		}) do
			local part = makePart(
				"PropCrystal" .. index,
				Vector3.new(0.9, crystal.height, 0.9),
				CFrame.new(
					center.x + cluster.x + crystal.dx,
					baseTopY + 1.4 + crystal.height / 2,
					center.z + cluster.z + crystal.dz
				) * CFrame.Angles(crystal.tilt, index * 0.7, crystal.tilt),
				cluster.color,
				Enum.Material.Neon
			)
			part.Transparency = 0.15
			part.Parent = model
		end
	end
end

-- Podium row (#806): six glossy display podiums across the north
-- of the plot, rarity-palette tops rising toward the centre --
-- the podium-row presentation language, adapted to a game whose
-- bodies orbit (the row is the display backdrop, bodies stay in
-- orbit). Clear of the north path centreline, crystal corners
-- (+/-24) and the cliffs; visual only, like the props.
local function buildPodiumRow(model: Model, center: { x: number, z: number }, baseTopY: number)
	for index, offsetX in ipairs({ -18, -11, -4, 4, 11, 18 }) do
		local height = 1.6 + (3 - math.abs(index - 3.5)) * 0.55
		local podium = makePart(
			"DisplayPodium" .. index,
			Vector3.new(4.2, height, 4.2),
			CFrame.new(center.x + offsetX, baseTopY + 0.45 + height / 2, center.z - 19),
			PODIUM_STONE,
			Enum.Material.SmoothPlastic
		)
		podium.Parent = model
		local top = makePart(
			"DisplayPodiumTop" .. index,
			Vector3.new(4.6, 0.35, 4.6),
			CFrame.new(center.x + offsetX, baseTopY + 0.45 + height + 0.17, center.z - 19),
			PODIUM_TOPS[index],
			Enum.Material.Neon
		)
		top.Transparency = 0.15
		top.Parent = model
	end
end

-- Plot sign (#806): a SurfaceGui board arched over the south
-- entrance gap naming the owner, both faces, so the plot reads
-- from spawn and from inside. Text is anchored to the board
-- (boardSign, #605), never a floating billboard.
local function buildPlotSign(model: Model, center: { x: number, z: number }, baseTopY: number, displayName: string)
	for _, side in ipairs({ -1, 1 }) do
		local post = makePart(
			"PlotSignPost",
			Vector3.new(0.6, 7.6, 0.6),
			CFrame.new(center.x + side * 4.8, baseTopY + 3.8, center.z + 27),
			FENCE_WOOD,
			Enum.Material.Wood
		)
		post.Parent = model
	end
	local board = makePart(
		"PlotSignBoard",
		Vector3.new(11, 2.8, 0.4),
		CFrame.new(center.x, baseTopY + 7.4, center.z + 27),
		SIGN_NAVY,
		Enum.Material.SmoothPlastic
	)
	board.Parent = model
	boardSign(board, Enum.NormalId.Front, "STARFORGE", displayName .. "'s plot", PEDESTAL_YELLOW)
	boardSign(board, Enum.NormalId.Back, "STARFORGE", displayName .. "'s plot", PEDESTAL_YELLOW)
	local strip = makePart(
		"PlotSignStrip",
		Vector3.new(11, 0.45, 0.45),
		CFrame.new(center.x, baseTopY + 5.8, center.z + 27),
		ROOF_RED,
		Enum.Material.SmoothPlastic
	)
	strip.Parent = model
end

-- Sell/Fuse station (#525, mechanic #634): chunky counter, glowing
-- ring marker on the grass, big sign naming the working action
-- (SELL/FUSE panels in the HUD; the pads are the world markers).
local function buildStation(
	model: Model,
	name: string,
	entry: string,
	cx: number,
	cz: number,
	baseTopY: number,
	accent: Color3
)
	local ring = makePart(
		name .. "Ring",
		Vector3.new(0.15, 11, 11),
		CFrame.new(cx, baseTopY + 0.72, cz) * CFrame.Angles(0, 0, math.pi / 2),
		accent,
		Enum.Material.Neon
	)
	ring.Shape = Enum.PartType.Cylinder
	ring.Transparency = 0.55
	ring.Parent = model
	local counter = makePart(
		name .. "Counter",
		Vector3.new(7, 3, 2.5),
		CFrame.new(cx, baseTopY + 1.5, cz + 3),
		Color3.fromRGB(52, 44, 84),
		Enum.Material.SmoothPlastic
	)
	counter.CanCollide = true
	counter.Parent = model
	local top = makePart(
		name .. "CounterTop",
		Vector3.new(7.6, 0.6, 3.1),
		CFrame.new(cx, baseTopY + 3.3, cz + 3),
		accent,
		Enum.Material.Neon
	)
	top.Parent = model
	-- Cream stall front (#724) facing the pen approach, under the
	-- accent counter top; the red pitched roof goes over the sign.
	local front = makePart(
		name .. "CounterFront",
		Vector3.new(6.6, 2.2, 0.2),
		CFrame.new(cx, baseTopY + 1.6, cz + 1.65),
		SIGN_CREAM,
		Enum.Material.SmoothPlastic
	)
	front.Parent = model
	-- Sign board on posts above the counter (#605): the text is a
	-- SurfaceGui on this board's faces (both sides, so it reads from
	-- the pen approach and from spawn), never floating beside the pad.
	local sign = PlotLayout.StationSignBoard
	for _, postX in ipairs({ cx - sign.widthStuds / 2 + 0.8, cx + sign.widthStuds / 2 - 0.8 }) do
		local post = makePart(
			name .. "SignPost",
			Vector3.new(0.5, sign.centerHeightStuds + 2.6, 0.5),
			CFrame.new(postX, baseTopY + (sign.centerHeightStuds + 2.6) / 2, cz + 3),
			FENCE_WOOD,
			Enum.Material.Wood
		)
		post.Parent = model
	end
	local signBoard = makePart(
		name .. "SignBoard",
		Vector3.new(sign.widthStuds, sign.heightStuds, 0.4),
		CFrame.new(cx, baseTopY + sign.centerHeightStuds, cz + 3),
		SIGN_NAVY,
		Enum.Material.SmoothPlastic
	)
	signBoard.Parent = model
	boardSign(signBoard, Enum.NormalId.Front, name, entry, accent)
	boardSign(signBoard, Enum.NormalId.Back, name, entry, accent)
	-- Red strip under the navy board + red pitched stall roof
	-- (#724; reference stall/price-board language, style only).
	local strip = makePart(
		name .. "SignStrip",
		Vector3.new(sign.widthStuds, 0.5, 0.45),
		CFrame.new(cx, baseTopY + sign.centerHeightStuds - sign.heightStuds / 2 - 0.3, cz + 3),
		ROOF_RED,
		Enum.Material.SmoothPlastic
	)
	strip.Parent = model
	for _, side in ipairs({ -1, 1 }) do
		local roof = makePart(
			name .. "Roof",
			Vector3.new(sign.widthStuds + 1.6, 0.35, 2.8),
			CFrame.new(cx, baseTopY + sign.centerHeightStuds + 2.3, cz + 3 + side * 1.15)
				* CFrame.Angles(side * 0.5, 0, 0),
			ROOF_RED,
			Enum.Material.SmoothPlastic
		)
		roof.Parent = model
	end
	buildFencePen(model, cx, cz, baseTopY)
end

local function buildPlot(player: Player, slotIndex: number): Model
	local center = PlotLayout.slotCenter(slotIndex)
	local size = PlotLayout.PlotSizeStuds
	local baseTopY = PlotLayout.BaseTopYStuds

	local model = Instance.new("Model")
	model.Name = string.format("Plot_%d", slotIndex)
	model:SetAttribute("SlotIndex", slotIndex)
	model:SetAttribute("OwnerUserId", player.UserId)
	model:SetAttribute("CenterX", center.x)
	model:SetAttribute("CenterZ", center.z)

	-- Flat base; top surface sits at BaseTopYStuds, under the checker
	-- tiles players stand on.
	local half = size / 2
	local base = makePart(
		"Base",
		Vector3.new(size, 1, size),
		CFrame.new(center.x, baseTopY - 0.5, center.z),
		BASE_COLOR,
		Enum.Material.SmoothPlastic
	)
	base.CanCollide = true
	base.CanQuery = true
	base.Parent = model

	-- Chunky world dressing (#525): checker grass + studs, cliff
	-- walls, Sell/Fuse station pens. No BEST PULL / TOP MONEY boards
	-- (removed #633, owner dispatch).
	buildCheckerGrass(model, center, size, baseTopY)
	buildStoneFloor(model, center, baseTopY)
	buildPaths(model, center, baseTopY)
	buildCliffs(model, center, half, baseTopY)
	buildPerimeterFence(model, center, baseTopY)
	buildProps(model, center, baseTopY)
	buildPodiumRow(model, center, baseTopY)
	buildPlotSign(model, center, baseTopY, player.DisplayName)
	buildStation(
		model,
		"SELL",
		"sell bodies for Stardust",
		center.x - 20,
		center.z + 15,
		baseTopY,
		Color3.fromRGB(46, 204, 84)
	)
	buildStation(
		model,
		"FUSE",
		"fuse 3 bodies into the next tier",
		center.x + 20,
		center.z + 15,
		baseTopY,
		Color3.fromRGB(180, 90, 255)
	)

	-- Neon edge trim so plot boundaries read at a glance.
	for _, edge in ipairs({
		{ x = center.x, z = center.z - half, sx = size, sz = 0.4 },
		{ x = center.x, z = center.z + half, sx = size, sz = 0.4 },
		{ x = center.x - half, z = center.z, sx = 0.4, sz = size },
		{ x = center.x + half, z = center.z, sx = 0.4, sz = size },
	}) do
		local trim = makePart(
			"EdgeTrim",
			Vector3.new(edge.sx, 0.3, edge.sz),
			CFrame.new(edge.x, baseTopY + 0.15, edge.z),
			TRIM_COLOR,
			Enum.Material.Neon
		)
		trim.Parent = model
	end

	-- Forge at the center: light stone cylinder plinth on a glowing
	-- yellow pedestal disc (#724) + neon core sphere + the plot's
	-- single PointLight (light caps per AGENTS.md / DESIGN.md).
	local pedestal = makePart(
		"ForgePedestalDisc",
		Vector3.new(0.25, 11, 11),
		CFrame.new(center.x, baseTopY + 0.68, center.z) * CFrame.Angles(0, 0, math.pi / 2),
		PEDESTAL_YELLOW,
		Enum.Material.Neon
	)
	pedestal.Shape = Enum.PartType.Cylinder
	pedestal.Transparency = 0.15
	pedestal.Parent = model
	local plinth = makePart(
		"ForgePlinth",
		Vector3.new(2, 6, 6),
		CFrame.new(center.x, baseTopY + 1, center.z) * CFrame.Angles(0, 0, math.pi / 2),
		STONE_DARK,
		Enum.Material.SmoothPlastic
	)
	plinth.Shape = Enum.PartType.Cylinder
	plinth.CanCollide = true
	plinth.Parent = model

	local core = makePart(
		"ForgeCore",
		Vector3.new(3, 3, 3),
		CFrame.new(center.x, baseTopY + 4, center.z),
		FORGE_COLOR,
		Enum.Material.Neon
	)
	core.Shape = Enum.PartType.Ball
	core.Parent = model

	local light = Instance.new("PointLight")
	light.Color = FORGE_COLOR
	light.Brightness = 2
	light.Range = 28
	light.Parent = core
	-- Glow halo (#806): a soft transparent shell around the core
	-- so the forge blooms against the saturated grade.
	local halo = makePart(
		"ForgeHalo",
		Vector3.new(5.2, 5.2, 5.2),
		CFrame.new(center.x, baseTopY + 4, center.z),
		FORGE_COLOR,
		Enum.Material.Neon
	)
	halo.Shape = Enum.PartType.Ball
	halo.Transparency = 0.82
	halo.Parent = model

	-- Genre aura dressing (#498), code primitives only: rising forge
	-- sparks (rate well under the per-body particle cap), two flat neon
	-- aura discs on the base around the forge, and corner pillars with
	-- neon caps so a plot reads as a shrine from across the grid.
	local sparks = Instance.new("ParticleEmitter")
	sparks.Color = ColorSequence.new(FORGE_COLOR)
	sparks.Rate = 28
	sparks.Lifetime = NumberRange.new(0.8, 1.6)
	sparks.Speed = NumberRange.new(2, 3.5)
	sparks.Acceleration = Vector3.new(0, 2, 0)
	sparks.SpreadAngle = Vector2.new(20, 20)
	sparks.LightEmission = 1
	sparks.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.3),
		NumberSequenceKeypoint.new(1, 0),
	})
	sparks.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.15),
		NumberSequenceKeypoint.new(1, 1),
	})
	sparks.Parent = core
	for discIndex, disc in ipairs({
		{ diameter = 18, color = TRIM_COLOR, transparency = 0.72 },
		{ diameter = 26, color = RING_COLORS[2], transparency = 0.82 },
	}) do
		local aura = makePart(
			"ForgeAura" .. discIndex,
			Vector3.new(0.08, disc.diameter, disc.diameter),
			CFrame.new(center.x, baseTopY + 0.58 + 0.04 * discIndex, center.z) * CFrame.Angles(0, 0, math.pi / 2),
			disc.color,
			Enum.Material.Neon
		)
		aura.Shape = Enum.PartType.Cylinder
		aura.Transparency = disc.transparency
		aura.Parent = model
	end
	local pillarInset = half - 2
	for cornerIndex, corner in ipairs({
		{ x = center.x - pillarInset, z = center.z - pillarInset },
		{ x = center.x + pillarInset, z = center.z - pillarInset },
		{ x = center.x - pillarInset, z = center.z + pillarInset },
		{ x = center.x + pillarInset, z = center.z + pillarInset },
	}) do
		local pillar = makePart(
			"CornerPillar" .. cornerIndex,
			Vector3.new(0.8, 4, 0.8),
			CFrame.new(corner.x, baseTopY + 2, corner.z),
			Color3.fromRGB(36, 36, 56),
			Enum.Material.Metal
		)
		pillar.Parent = model
		local cap = makePart(
			"CornerCap" .. cornerIndex,
			Vector3.new(1.1, 1.1, 1.1),
			CFrame.new(corner.x, baseTopY + 4.6, corner.z),
			RING_COLORS[if cornerIndex % 2 == 0 then 2 else 1],
			Enum.Material.Neon
		)
		cap.Shape = Enum.PartType.Ball
		cap.Parent = model
	end

	-- Forge anvil (#632) just south of the plinth: base, stem, top
	-- plate, and the planet resting on it. ForgeAnimation stands the
	-- owner south of the anvil and hammers this planet once per tier
	-- (server-driven, so other players see it); the planet's colour
	-- and size climb the tiers and reset to grey Common size after.
	local anvilX, anvilTopY, anvilZ = PlotLayout.forgeAnvilPosition(center)
	local anvilBase = makePart(
		"ForgeAnvilBase",
		Vector3.new(2.6, 0.7, 1.8),
		CFrame.new(anvilX, baseTopY + 0.75, anvilZ),
		Color3.fromRGB(70, 75, 90),
		Enum.Material.Metal
	)
	anvilBase.CanCollide = true
	anvilBase.Parent = model
	local anvilStem = makePart(
		"ForgeAnvilStem",
		Vector3.new(1.1, 1.1, 1.1),
		CFrame.new(anvilX, baseTopY + 1.65, anvilZ),
		Color3.fromRGB(90, 95, 110),
		Enum.Material.Metal
	)
	anvilStem.Parent = model
	local anvilTop = makePart(
		"ForgeAnvilTop",
		Vector3.new(3, 0.5, 1.7),
		CFrame.new(anvilX, anvilTopY - 0.25, anvilZ),
		Color3.fromRGB(120, 128, 145),
		Enum.Material.Metal
	)
	anvilTop.CanCollide = true
	anvilTop.Parent = model
	local planetDiameter = ForgeMath.planetDiameterStuds(0)
	local planet = makePart(
		"ForgePlanet",
		Vector3.new(planetDiameter, planetDiameter, planetDiameter),
		CFrame.new(anvilX, anvilTopY + planetDiameter / 2, anvilZ),
		Color3.fromRGB(168, 158, 145),
		Enum.Material.SmoothPlastic
	)
	planet.Shape = Enum.PartType.Ball
	planet.Parent = model

	for ringIndex = 1, #PlotLayout.OrbitRingRadiiStuds do
		buildOrbitRing(model, center, ringIndex)
	end

	-- Owner nameplate over the forge (#605): stud-sized (scale, not
	-- pixel offset) and adorning the core, so it shrinks with
	-- distance like the boards instead of covering them from spawn.
	local nameplate = PlotLayout.Nameplate
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "Nameplate"
	billboard.Adornee = core
	billboard.Size = UDim2.fromScale(nameplate.widthStuds, nameplate.heightStuds)
	billboard.StudsOffset = Vector3.new(0, nameplate.offsetYStuds, 0)
	billboard.MaxDistance = nameplate.maxDistanceStuds
	billboard.AlwaysOnTop = false
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	-- Coloured banner board with white outlined text (#724).
	label.BackgroundColor3 = Color3.fromRGB(132, 62, 220)
	label.BackgroundTransparency = 0.1
	label.Text = string.format("%s's Starforge", player.DisplayName)
	label.TextColor3 = Color3.fromRGB(255, 255, 255)
	label.TextStrokeTransparency = 0
	label.Font = Enum.Font.FredokaOne
	label.TextScaled = true
	label.TextWrapped = true
	-- Brainrot final (#807): thick dark border stroke on the banner,
	-- matching the client panel/button language.
	local bannerStroke = Instance.new("UIStroke")
	bannerStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	bannerStroke.Color = Color3.fromRGB(24, 18, 32)
	bannerStroke.Thickness = 3
	bannerStroke.Parent = label
	label.Parent = billboard
	billboard.Parent = core

	-- Spawn pad at the south edge. Neutral so it is an eligible
	-- RespawnLocation for the owner regardless of TeamColor (no teams
	-- are configured; a non-neutral pad with a mismatched TeamColor is
	-- invalid and Roblox falls back to default spawn selection).
	-- Player.RespawnLocation still targets each owner at their own pad,
	-- and the teleport below covers first join.
	local spawnX, spawnY, spawnZ = PlotLayout.spawnPosition(center)
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "PlotSpawn"
	spawn.Size = Vector3.new(6, 1, 6)
	spawn.CFrame = CFrame.new(spawnX, spawnY, spawnZ)
	spawn.Color = TRIM_COLOR
	spawn.Material = Enum.Material.Neon
	spawn.Transparency = 0.5
	spawn.Anchored = true
	spawn.CanCollide = false
	spawn.Neutral = true
	spawn.Duration = 0
	spawn.Parent = model

	model.Parent = plotsFolder
	-- Owner Creator Store props (asset pass 1/3, #784): loaded async
	-- and script-stripped by AssetLoader; the primitive dressing
	-- above is the fallback if any load fails.
	AssetLoader.decoratePlot(model, center, baseTopY)
	return model
end

local function teleportToPlot(character: Model, slotIndex: number)
	local center = PlotLayout.slotCenter(slotIndex)
	local x, y, z = PlotLayout.spawnPosition(center)
	-- Face the forge at the plot center (north, -Z from the spawn pad).
	character:PivotTo(CFrame.lookAt(Vector3.new(x, y + 3, z), Vector3.new(center.x, y + 3, center.z)))
end

-- CharacterAdded can fire before the character is parented to Workspace
-- and before default spawn placement finishes, so a deferred teleport
-- can silently skip (or be overwritten). Wait until the character is in
-- Workspace with its HumanoidRootPart, let one heartbeat pass so spawn
-- placement settles, then revalidate player/character/plot before
-- teleporting. Bounded: gives up after 10s or as soon as the character
-- is no longer the player's current character / plot is released.
local function teleportWhenReady(player: Player, character: Model, slotIndex: number)
	task.spawn(function()
		local deadline = os.clock() + 10
		while character.Parent ~= Workspace do
			local record = plotsByPlayer[player]
			if player.Character ~= character or record == nil or record.slotIndex ~= slotIndex then
				return
			end
			if os.clock() >= deadline then
				return
			end
			task.wait(0.1)
		end
		if character:WaitForChild("HumanoidRootPart", 10) == nil then
			return
		end
		RunService.Heartbeat:Wait()
		local record = plotsByPlayer[player]
		if
			player.Character == character
			and character.Parent == Workspace
			and record ~= nil
			and record.slotIndex == slotIndex
		then
			teleportToPlot(character, slotIndex)
		end
	end)
end

local function assignPlot(player: Player)
	if plotsByPlayer[player] ~= nil then
		return
	end
	local slotIndex = PlotLayout.lowestFreeSlot(occupiedSlots)
	occupiedSlots[slotIndex] = true
	local model = buildPlot(player, slotIndex)
	player:SetAttribute("PlotSlot", slotIndex)
	local spawn = model:FindFirstChild("PlotSpawn")
	if spawn ~= nil and spawn:IsA("SpawnLocation") then
		player.RespawnLocation = spawn
	end
	local connection = player.CharacterAdded:Connect(function(character: Model)
		-- RespawnLocation above covers respawns; this covers first join
		-- and any place spawn that raced plot assignment. Waits for the
		-- character to enter Workspace (CharacterAdded fires before
		-- parenting) instead of deferring once and possibly skipping.
		teleportWhenReady(player, character, slotIndex)
	end)
	plotsByPlayer[player] = {
		slotIndex = slotIndex,
		model = model,
		characterConnection = connection,
	}
	if player.Character ~= nil then
		teleportWhenReady(player, player.Character, slotIndex)
	end
	print(string.format("[Starforge] plot slot %d assigned to %s", slotIndex, player.Name))
end

local function releasePlot(player: Player)
	local record = plotsByPlayer[player]
	if record == nil then
		return
	end
	plotsByPlayer[player] = nil
	occupiedSlots[record.slotIndex] = nil
	record.characterConnection:Disconnect()
	record.model:Destroy()
	print(string.format("[Starforge] plot slot %d freed (%s left)", record.slotIndex, player.Name))
end

Players.PlayerAdded:Connect(assignPlot)
Players.PlayerRemoving:Connect(releasePlot)
for _, player in ipairs(Players:GetPlayers()) do
	assignPlot(player)
end

print("[Starforge] plot service ready")
