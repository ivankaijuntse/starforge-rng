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

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Config"))
local PlotLayout = require(ReplicatedStorage:WaitForChild("PlotLayout"))
local ForgeMath = require(ReplicatedStorage:WaitForChild("ForgeMath"))
local PlayerStates = require(script.Parent:WaitForChild("PlayerStates"))

local BASE_COLOR = Color3.fromRGB(16, 16, 30)
local TRIM_COLOR = Color3.fromRGB(90, 200, 255)
local FORGE_COLOR = Color3.fromRGB(255, 170, 60)
local RING_COLORS = { Color3.fromRGB(90, 200, 255), Color3.fromRGB(180, 120, 255) }
local RING_SEGMENTS = 36
-- Chunky world palette (#525, mirrors client Theme): checker grass,
-- cliff walls, wooden fences. Original primitives only.
local GRASS_LIGHT = Color3.fromRGB(92, 214, 82)
local GRASS_DARK = Color3.fromRGB(62, 178, 66)
local CLIFF_BROWN = Color3.fromRGB(146, 96, 58)
local CLIFF_GREY = Color3.fromRGB(128, 126, 138)
local FENCE_WOOD = Color3.fromRGB(168, 116, 62)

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
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	return part
end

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
	local function band(text: string, topScale: number, heightScale: number): TextLabel
		local label = Instance.new("TextLabel")
		label.Position = UDim2.fromScale(0.04, topScale)
		label.Size = UDim2.fromScale(0.92, heightScale)
		label.BackgroundTransparency = 1
		label.Text = text
		label.TextColor3 = accent
		label.TextStrokeTransparency = 0
		label.Font = Enum.Font.LuckiestGuy
		label.TextScaled = true
		label.TextWrapped = true
		label.Parent = gui
		return label
	end
	local headingFraction = PlotLayout.SignHeadingFraction
	band(heading, 0.02, headingFraction - 0.02)
	local entryLabel = band(entry, headingFraction, 1 - headingFraction - 0.02)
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
			local stud = makePart(
				"GrassStud",
				Vector3.new(0.35, 2.6, 2.6),
				CFrame.new(x, baseTopY + 0.55, z) * CFrame.Angles(0, 0, math.pi / 2),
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

-- Sell/Fuse station (#525): chunky counter, glowing ring marker on
-- the grass, big sign. No sell/fuse mechanic exists yet, so the sign
-- says "coming soon" instead of implying a working action.
local function buildStation(model: Model, name: string, cx: number, cz: number, baseTopY: number, accent: Color3)
	local ring = makePart(
		name .. "Ring",
		Vector3.new(0.15, 11, 11),
		CFrame.new(cx, baseTopY + 0.5, cz) * CFrame.Angles(0, 0, math.pi / 2),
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
	-- Sign board on posts above the counter (#605): the text is a
	-- SurfaceGui on this board's faces (both sides, so it reads from
	-- the pen approach and from spawn), never floating beside the pad.
	local sign = PlotLayout.StationSignBoard
	for _, postX in ipairs({ cx - sign.widthStuds / 2 + 0.8, cx + sign.widthStuds / 2 - 0.8 }) do
		local post = makePart(
			name .. "SignPost",
			Vector3.new(0.5, sign.centerHeightStuds, 0.5),
			CFrame.new(postX, baseTopY + sign.centerHeightStuds / 2, cz + 3),
			FENCE_WOOD,
			Enum.Material.Wood
		)
		post.Parent = model
	end
	local signBoard = makePart(
		name .. "SignBoard",
		Vector3.new(sign.widthStuds, sign.heightStuds, 0.4),
		CFrame.new(cx, baseTopY + sign.centerHeightStuds, cz + 3),
		Color3.fromRGB(24, 22, 44),
		Enum.Material.SmoothPlastic
	)
	signBoard.Parent = model
	boardSign(signBoard, Enum.NormalId.Front, name, "coming soon", accent)
	boardSign(signBoard, Enum.NormalId.Back, name, "coming soon", accent)
	buildFencePen(model, cx, cz, baseTopY)
end

-- Owner leaderboard boards (#525): BEST PULL (rarest discovered body)
-- and TOP MONEY (lifetime Stardust), from the owner's real server
-- state, refreshed while the plot exists. Not a global ranking.
local function buildLeaderboards(model: Model, player: Player, center: { x: number, z: number }, baseTopY: number)
	local labels: { [string]: { TextLabel } } = {}
	local sign = PlotLayout.LeaderboardBoard
	for _, board in ipairs({
		{ key = "best", title = "BEST PULL", x = center.x - sign.centerOffsetX, accent = Color3.fromRGB(255, 196, 40) },
		{ key = "money", title = "TOP MONEY", x = center.x + sign.centerOffsetX, accent = Color3.fromRGB(46, 204, 84) },
	}) do
		local z = center.z + sign.zOffsetStuds
		for _, postX in ipairs({ board.x - sign.widthStuds / 2 + 1.5, board.x + sign.widthStuds / 2 - 1.5 }) do
			local post = makePart(
				"LeaderboardPost",
				Vector3.new(0.8, sign.centerHeightStuds, 0.8),
				CFrame.new(postX, baseTopY + sign.centerHeightStuds / 2, z),
				FENCE_WOOD,
				Enum.Material.Wood
			)
			post.Parent = model
		end
		local panel = makePart(
			"Leaderboard" .. board.title,
			Vector3.new(sign.widthStuds, sign.heightStuds, 0.6),
			CFrame.new(board.x, baseTopY + sign.centerHeightStuds, z),
			Color3.fromRGB(24, 22, 44),
			Enum.Material.SmoothPlastic
		)
		panel.Parent = model
		-- Text on the panel's own faces (#605), heading band above
		-- entry band; both faces so it reads from either side.
		labels[board.key] = {
			boardSign(panel, Enum.NormalId.Back, board.title, "-", board.accent),
			boardSign(panel, Enum.NormalId.Front, board.title, "-", board.accent),
		}
	end
	-- Gate on destruction, not Parent: buildPlot parents the model only
	-- after buildLeaderboards returns, so task.spawn resuming here would
	-- see Parent == nil and exit before the first refresh (#531).
	local destroyed = false
	model.Destroying:Connect(function()
		destroyed = true
	end)
	task.spawn(function()
		while not destroyed do
			local state = PlayerStates.get(player)
			if typeof(state) == "table" then
				local bestName: string? = nil
				local bestTier = -1
				local bestTierName = ""
				for index, tier in ipairs(Config.RarityTiers) do
					for _, body in ipairs(Config.Bodies) do
						if body.tier == tier.name and index > bestTier then
							local discovered = state.indexDiscoveries[body.id] == true
								or state.ownedBodies[body.id] ~= nil
							if discovered then
								bestTier = index
								bestName = body.name
								bestTierName = tier.displayName
							end
						end
					end
				end
				local bestEntry = if bestName ~= nil
					then string.format("%s\n%s", bestName, bestTierName)
					else "no pulls yet"
				local moneyEntry = string.format("%s Stardust", string.format("%.0f", state.lifetime.stardustAllTime))
				for _, label in ipairs(labels.best) do
					label.Text = bestEntry
				end
				for _, label in ipairs(labels.money) do
					label.Text = moneyEntry
				end
			end
			task.wait(5)
		end
	end)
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
	-- walls, Sell/Fuse station pens, owner leaderboard boards.
	buildCheckerGrass(model, center, size, baseTopY)
	buildCliffs(model, center, half, baseTopY)
	buildStation(model, "SELL", center.x - 20, center.z + 15, baseTopY, Color3.fromRGB(46, 204, 84))
	buildStation(model, "FUSE", center.x + 20, center.z + 15, baseTopY, Color3.fromRGB(180, 90, 255))
	buildLeaderboards(model, player, center, baseTopY)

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

	-- Forge at the center: cylinder plinth + neon core sphere + the
	-- plot's single PointLight (light caps per AGENTS.md / DESIGN.md).
	local plinth = makePart(
		"ForgePlinth",
		Vector3.new(2, 6, 6),
		CFrame.new(center.x, baseTopY + 1, center.z) * CFrame.Angles(0, 0, math.pi / 2),
		Color3.fromRGB(48, 48, 64),
		Enum.Material.Metal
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
	light.Brightness = 1.5
	light.Range = 24
	light.Parent = core

	-- Genre aura dressing (#498), code primitives only: rising forge
	-- sparks (rate well under the per-body particle cap), two flat neon
	-- aura discs on the base around the forge, and corner pillars with
	-- neon caps so a plot reads as a shrine from across the grid.
	local sparks = Instance.new("ParticleEmitter")
	sparks.Color = ColorSequence.new(FORGE_COLOR)
	sparks.Rate = 18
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
			CFrame.new(center.x, baseTopY + 0.06 + 0.04 * discIndex, center.z) * CFrame.Angles(0, 0, math.pi / 2),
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
	label.BackgroundTransparency = 1
	label.Text = string.format("%s's Starforge", player.DisplayName)
	label.TextColor3 = Color3.fromRGB(170, 235, 255)
	label.TextStrokeTransparency = 0.2
	label.Font = Enum.Font.LuckiestGuy
	label.TextScaled = true
	label.TextWrapped = true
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
