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

local PlotLayout = require(ReplicatedStorage:WaitForChild("PlotLayout"))

local BASE_COLOR = Color3.fromRGB(16, 16, 30)
local TRIM_COLOR = Color3.fromRGB(90, 200, 255)
local FORGE_COLOR = Color3.fromRGB(255, 170, 60)
local RING_COLORS = { Color3.fromRGB(90, 200, 255), Color3.fromRGB(180, 120, 255) }
local RING_SEGMENTS = 36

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

	-- Flat base; top surface sits at BaseTopYStuds. This is the one
	-- collidable part so players can stand/walk on their plot.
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

	-- Neon edge trim so plot boundaries read at a glance.
	local half = size / 2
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

	for ringIndex = 1, #PlotLayout.OrbitRingRadiiStuds do
		buildOrbitRing(model, center, ringIndex)
	end

	-- Owner nameplate floating over the forge.
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "Nameplate"
	billboard.Size = UDim2.fromOffset(220, 44)
	billboard.StudsOffset = Vector3.new(0, 6, 0)
	billboard.AlwaysOnTop = false
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = string.format("%s's Starforge", player.DisplayName)
	label.TextColor3 = Color3.fromRGB(170, 235, 255)
	label.TextStrokeTransparency = 0.2
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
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
