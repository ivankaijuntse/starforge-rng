--!strict
-- Orbit renderer (T10, agent-board #417): the player's best bodies orbit
-- their plot as code-built primitives (spheres, cylinder rings, companion
-- spheres, capped PointLights/particles). Display only — state comes from
-- the server via GetState/StateSync (T2 contract); the client never
-- decides rarity, currency, or ownership. Plot assignment is T4, so until
-- then the orbit centre is a mock fixture: where the character first
-- spawns. Server handlers for GetState/StateSync land in later tasks, so
-- remotes are bound when they appear instead of WaitForChild-hanging.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Config"))
local RarityData = require(ReplicatedStorage:WaitForChild("RarityData"))
local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))
local Types = require(ReplicatedStorage:WaitForChild("Types"))
local OrbitSelection = require(script.Parent:WaitForChild("OrbitSelection"))

type PlayerState = Types.PlayerState
type Entry = {
	part: BasePart,
	ring: BasePart?,
	companion: BasePart?,
	companionSeparation: number,
	radius: number,
	height: number,
	speed: number,
	phase: number,
}

local MUTATION_TINTS: { [string]: Color3 } = {
	Unstable = Color3.fromRGB(255, 120, 40),
	VoidTouched = Color3.fromRGB(140, 60, 255),
}

local player = Players.LocalPlayer
local folder = Instance.new("Folder")
folder.Name = "StarforgeOrbit_" .. tostring(player.UserId)
local existing = Workspace:FindFirstChild(folder.Name)
if existing ~= nil then
	existing:Destroy()
end
folder.Parent = Workspace

local entries: { Entry } = {}
local centre: Vector3? = nil
local latestRevision = -1

local function plotCentre(): Vector3?
	if centre ~= nil then
		return centre
	end
	local character = player.Character
	local root = if character ~= nil then character:FindFirstChild("HumanoidRootPart") else nil
	if root ~= nil and root:IsA("BasePart") then
		centre = (root :: BasePart).Position + Vector3.new(0, 7, 0)
	end
	return centre
end

-- RarityData material names are plain strings (pure module); map the
-- ones it can emit to Enum values, defaulting to SmoothPlastic.
local function materialFor(name: string): Enum.Material
	if name == "Neon" then
		return Enum.Material.Neon
	elseif name == "Glass" then
		return Enum.Material.Glass
	end
	return Enum.Material.SmoothPlastic
end

local function makePart(name: string, size: Vector3, color: Color3, material: Enum.Material): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Color = color
	part.Material = material
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	return part
end

local function render(state: PlayerState)
	for _, child in ipairs(folder:GetChildren()) do
		child:Destroy()
	end
	entries = {}
	local selected = OrbitSelection.select(state, Config.Bodies, Config.RarityTiers, Config.MaxRenderedBodiesPerPlot)
	local radii = Config.OrbitRingRadiiStuds
	for index, item in ipairs(selected) do
		-- Visual params come from RarityData (T3) so the renderer and the
		-- Index UI cannot diverge; only mutation tints stay local.
		local bodyData = RarityData.bodyById(item.body.id)
		local visual = RarityData.visualForTier(item.body.tier)
		local color = MUTATION_TINTS[item.mutation] or Color3.fromRGB(visual.color.r, visual.color.g, visual.color.b)
		local diameter = if bodyData then bodyData.diameterStuds else visual.diameterStuds
		local material = materialFor(if bodyData then bodyData.material else visual.material)
		local part = makePart(item.body.id, Vector3.new(diameter, diameter, diameter), color, material)
		part.Shape = Enum.PartType.Ball
		part.Transparency = if bodyData then bodyData.transparency else visual.transparency
		part.Parent = folder
		if index <= Config.PointLightBestBodies then
			-- Rare tiers glow harder: range/brightness scale with tier
			-- rank instead of every lit body looking the same (#485).
			local light = Instance.new("PointLight")
			light.Color = color
			light.Range = 10 + item.tierRank
			light.Brightness = 0.6 + item.tierRank * 0.1
			light.Parent = part
		end
		if visual.particleRatePerSecond > 0 then
			local particles = Instance.new("ParticleEmitter")
			particles.Color = ColorSequence.new(color)
			-- DESIGN s2: the Low quality toggle halves particle rates.
			local qualityScale = if state.settings.quality == "Low" then 0.5 else 1
			particles.Rate = math.min(Config.ParticleRateCapPerBody, visual.particleRatePerSecond * qualityScale)
			particles.Lifetime = NumberRange.new(0.6, 1.2)
			particles.Speed = NumberRange.new(1, 2.5)
			particles.Size = NumberSequence.new(0.25)
			particles.Parent = part
		end
		local ring: BasePart? = nil
		if item.mutation == "Ringed" or (bodyData ~= nil and bodyData.hasRing) then
			ring = makePart(
				item.body.id .. "-ring",
				Vector3.new(0.12, diameter * 2, diameter * 2),
				color,
				Enum.Material.Glass
			)
			ring.Shape = Enum.PartType.Cylinder
			ring.Transparency = 0.35
			ring.Parent = folder
		end
		local companion: BasePart? = nil
		local companionSeparation = 0
		if item.mutation == "Binary" then
			local small = diameter * 0.45
			companion = makePart(item.body.id .. "-companion", Vector3.new(small, small, small), color, material)
			companion.Shape = Enum.PartType.Ball
			companion.Parent = folder
			-- Separation scales with both radii so the companion is not
			-- swallowed by large primaries (fixed offset hid it, #431).
			companionSeparation = OrbitSelection.companionSeparation(diameter, small)
		end
		-- Ring/phase/speed/height from the pure layout (#485): even
		-- spacing within each ring, outer rings slower and offset.
		local slot = OrbitSelection.orbitSlot(index, #selected, radii)
		table.insert(entries, {
			part = part,
			ring = ring,
			companion = companion,
			companionSeparation = companionSeparation,
			radius = slot.radius,
			height = slot.height,
			speed = slot.speed,
			phase = slot.phase,
		})
	end
end

RunService.RenderStepped:Connect(function()
	local origin = plotCentre()
	if origin == nil then
		return
	end
	local now = os.clock()
	for _, entry in ipairs(entries) do
		local angle = entry.phase + now * entry.speed
		-- Gentle bob, phase-shifted per body so the ring undulates
		-- instead of moving as a rigid disc (#485).
		local bob = math.sin(now * 0.8 + entry.phase) * 0.15
		local position = origin
			+ Vector3.new(math.cos(angle) * entry.radius, entry.height + bob, math.sin(angle) * entry.radius)
		entry.part.CFrame = CFrame.new(position)
		if entry.ring ~= nil then
			entry.ring.CFrame = CFrame.new(position) * CFrame.Angles(0, 0, math.rad(75))
		end
		if entry.companion ~= nil then
			local separation = entry.companionSeparation
			local offset =
				Vector3.new(math.cos(now * 2.4) * separation, separation * 0.3, math.sin(now * 2.4) * separation)
			entry.companion.CFrame = CFrame.new(position + offset)
		end
	end
end)

local function applySync(sync: any)
	if typeof(sync) ~= "table" or typeof(sync.state) ~= "table" or typeof(sync.revision) ~= "number" then
		return
	end
	if sync.state.version ~= Types.SchemaVersion then
		return
	end
	if sync.revision < latestRevision then
		return -- stale push; a newer response already rendered
	end
	latestRevision = sync.revision
	render(sync.state :: PlayerState)
end

-- Bind GetState/StateSync when the server creates them (later tasks);
-- until then render nothing rather than inventing bodies.
task.spawn(function()
	while true do
		local syncRemote = ReplicatedStorage:FindFirstChild(Remotes.StateSyncName)
		local getRemote = ReplicatedStorage:FindFirstChild(Remotes.GetStateName)
		local ready = syncRemote ~= nil
			and syncRemote:IsA("RemoteEvent")
			and getRemote ~= nil
			and getRemote:IsA("RemoteFunction")
		if ready then
			(syncRemote :: RemoteEvent).OnClientEvent:Connect(applySync)
			local ok, response = pcall(function(): any
				return (getRemote :: RemoteFunction):InvokeServer({})
			end)
			if ok then
				applySync(response)
			end
			return
		end
		task.wait(1)
	end
end)
