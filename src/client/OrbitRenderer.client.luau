--!strict
-- Orbit renderer (T10, agent-board #417): the player's best bodies orbit
-- their plot as code-built primitives (spheres, cylinder rings, companion
-- spheres, capped PointLights/particles). Display only — state comes from
-- the server via GetState/StateSync (T2 contract); the client never
-- decides rarity, currency, or ownership. The orbit anchors to the
-- assigned plot's centre (agent-board #583): PlotSlot attribute plus the
-- plot model's OwnerUserId/CenterX/CenterZ attributes, re-resolved when
-- the slot changes or the character respawns; spawn position is only a
-- pre-assignment fallback. Remotes are bound when they appear instead of
-- WaitForChild-hanging.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Config"))
local RarityData = require(ReplicatedStorage:WaitForChild("RarityData"))
local Remotes = require(ReplicatedStorage:WaitForChild("Remotes"))
local Types = require(ReplicatedStorage:WaitForChild("Types"))
local OrbitSelection = require(script.Parent:WaitForChild("OrbitSelection"))
local HudMath = require(script.Parent:WaitForChild("HudMath"))
local Theme = require(script.Parent:WaitForChild("Theme"))

type PlayerState = Types.PlayerState
type Entry = {
	part: BasePart,
	ring: BasePart?,
	companion: BasePart?,
	companionSeparation: number,
	diameter: number,
	auraDiscs: { BasePart },
	orbs: { BasePart },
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
local assignedCentre: Vector3? = nil
local fallbackCentre: Vector3? = nil
local latestRevision = -1
local lastSignature: string? = nil

-- Resolve the assigned plot's centre from replicated attributes
-- (#583): the player's PlotSlot names the slot, the matching model
-- under Workspace/StarforgePlots must also be owned by this player
-- (slot reuse), and its CenterX/CenterZ are the anchor at orbit
-- height. Attribute values are untyped, so only numbers are passed
-- to the pure resolver. Nil until assignment replicates.
local function resolveAssignedCentre(): Vector3?
	local plotSlot = player:GetAttribute("PlotSlot")
	if typeof(plotSlot) ~= "number" then
		return nil
	end
	local plotsFolder = Workspace:FindFirstChild("StarforgePlots")
	if plotsFolder == nil then
		return nil
	end
	local plots: { OrbitSelection.PlotLike } = {}
	for _, model in ipairs(plotsFolder:GetChildren()) do
		local slotIndex = model:GetAttribute("SlotIndex")
		local ownerUserId = model:GetAttribute("OwnerUserId")
		local centerX = model:GetAttribute("CenterX")
		local centerZ = model:GetAttribute("CenterZ")
		if
			typeof(slotIndex) == "number"
			and typeof(ownerUserId) == "number"
			and typeof(centerX) == "number"
			and typeof(centerZ) == "number"
		then
			table.insert(plots, {
				slotIndex = slotIndex,
				ownerUserId = ownerUserId,
				centerX = centerX,
				centerZ = centerZ,
			})
		end
	end
	local centre = OrbitSelection.plotCentre(plots, plotSlot, player.UserId)
	if centre == nil then
		return nil
	end
	return Vector3.new(centre.x, Config.PlotBaseTopYStuds + Config.PlotOrbitHeightStuds, centre.z)
end

local function plotCentre(): Vector3?
	if assignedCentre == nil then
		-- Retry until assignment replicates (folder/model may land
		-- after the PlotSlot attribute); once resolved it is cached
		-- and only the invalidation hooks below re-resolve it.
		assignedCentre = resolveAssignedCentre()
	end
	if assignedCentre ~= nil then
		return assignedCentre
	end
	-- Pre-assignment fallback only: where the character first spawns,
	-- dropped as soon as a plot is assigned (never cached past it).
	if fallbackCentre == nil then
		local character = player.Character
		local root = if character ~= nil then character:FindFirstChild("HumanoidRootPart") else nil
		if root ~= nil and root:IsA("BasePart") then
			fallbackCentre = (root :: BasePart).Position + Vector3.new(0, 7, 0)
		end
	end
	return fallbackCentre
end

-- Re-resolve on assignment/slot change and on respawn (#583), so the
-- orbit follows join, respawn, and plot-slot reuse instead of staying
-- pinned to the first spawn.
local function invalidateCentre()
	assignedCentre = nil
	fallbackCentre = nil
end
player:GetAttributeChangedSignal("PlotSlot"):Connect(invalidateCentre)
player.CharacterAdded:Connect(invalidateCentre)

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

local function render(state: PlayerState, selected: { OrbitSelection.SelectedBody })
	for _, child in ipairs(folder:GetChildren()) do
		child:Destroy()
	end
	entries = {}
	local radii = Config.OrbitRingRadiiStuds
	for index, item in ipairs(selected) do
		-- Visual params come from RarityData (T3) so the renderer and the
		-- Index UI cannot diverge; only mutation tints stay local.
		local bodyData = RarityData.bodyById(item.body.id)
		local visual = RarityData.visualForTier(item.body.tier)
		local color = MUTATION_TINTS[item.mutation] or Color3.fromRGB(visual.color.r, visual.color.g, visual.color.b)
		-- Bright rarity accent (#498) for glow/title/aura so near-black
		-- top-tier bodies still read; mutation tint wins when present.
		local accent = MUTATION_TINTS[item.mutation]
			or Color3.fromRGB(visual.accentColor.r, visual.accentColor.g, visual.accentColor.b)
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
			light.Color = accent
			light.Range = 10 + item.tierRank
			light.Brightness = 0.6 + item.tierRank * 0.1
			light.Parent = part
		end
		if visual.particleRatePerSecond > 0 then
			local particles = Instance.new("ParticleEmitter")
			particles.Color = ColorSequence.new(accent)
			-- DESIGN s2: the Low quality toggle halves particle rates.
			local qualityScale = if state.settings.quality == "Low" then 0.5 else 1
			particles.Rate = math.min(Config.ParticleRateCapPerBody, visual.particleRatePerSecond * qualityScale)
			-- Rising aura sparks (#498): drift up, shrink, fade out.
			particles.Lifetime = NumberRange.new(0.8, 1.6)
			particles.Speed = NumberRange.new(1.5, 3)
			particles.Acceleration = Vector3.new(0, 2, 0)
			particles.SpreadAngle = Vector2.new(25, 25)
			particles.LightEmission = 1
			particles.Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.35),
				NumberSequenceKeypoint.new(1, 0),
			})
			particles.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.15),
				NumberSequenceKeypoint.new(1, 1),
			})
			particles.Parent = part
		end
		local ring: BasePart? = nil
		if item.mutation == "Ringed" or (bodyData ~= nil and bodyData.hasRing) then
			ring = makePart(
				item.body.id .. "-ring",
				Vector3.new(0.12, diameter * 2, diameter * 2),
				accent,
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
		-- Aura discs + circling orbs + floating title (#498): the genre
		-- aura language in code primitives, counts/caps from RarityData.
		local auraDiscs: { BasePart } = {}
		for discIndex = 1, visual.auraRings do
			local discDiameter = diameter * (1.7 + 0.5 * (discIndex - 1))
			local disc = makePart(
				item.body.id .. "-aura" .. discIndex,
				Vector3.new(0.08, discDiameter, discDiameter),
				accent,
				Enum.Material.Neon
			)
			disc.Shape = Enum.PartType.Cylinder
			disc.Transparency = 0.55 + 0.12 * (discIndex - 1)
			disc.Parent = folder
			table.insert(auraDiscs, disc)
		end
		local orbs: { BasePart } = {}
		for orbIndex = 1, visual.orbCount do
			local orbSize = 0.35 + diameter * 0.05
			local orb = makePart(
				item.body.id .. "-orb" .. orbIndex,
				Vector3.new(orbSize, orbSize, orbSize),
				accent,
				Enum.Material.Neon
			)
			orb.Shape = Enum.PartType.Ball
			orb.Parent = folder
			table.insert(orbs, orb)
		end
		-- Overhead label stack (#525, #633; restacked #806): every
		-- body shows its stardust amount only ("+3 stardust", body
		-- income x mutation, before Forge/DM; no per-second
		-- wording); Rare+ shows the full outlined stack, one row
		-- each top to bottom Mutation / Rarity / Income / Name
		-- (Theme.overheadLabelStack; no Price row -- bodies are
		-- never for sale), each row its own colour.
		do
			local mutationMultiplier = 1
			local mutationDisplay = item.mutation
			for _, mutation in ipairs(Config.Mutations) do
				if mutation.id == item.mutation then
					mutationMultiplier = mutation.incomeMultiplier
					-- Display name ("Void-touched"), not the raw id (#807).
					mutationDisplay = mutation.name
				end
			end
			local income = (if bodyData then bodyData.incomePerSecond else 0) * mutationMultiplier
			local incomeText = HudMath.planetStardustLabel(income)
			local rows: { Theme.OverheadLabelRow }
			if visual.showFloatingTitle then
				local tierDisplay = item.body.tier
				for _, tierEntry in ipairs(Config.RarityTiers) do
					if tierEntry.name == item.body.tier then
						tierDisplay = tierEntry.displayName
					end
				end
				rows = Theme.overheadLabelStack(mutationDisplay, tierDisplay, incomeText, item.body.name)
			else
				rows = { { kind = "income", text = incomeText } }
			end
			local function rowColor(kind: string): Color3
				if kind == "mutation" then
					local rgb = Theme.mutationAccent(item.mutation)
					return Color3.fromRGB(rgb.r, rgb.g, rgb.b)
				elseif kind == "rarity" then
					return accent
				elseif kind == "income" then
					return Color3.fromRGB(Theme.PopupGreen.r, Theme.PopupGreen.g, Theme.PopupGreen.b)
				end
				return Color3.fromRGB(255, 255, 255)
			end
			local billboard = Instance.new("BillboardGui")
			billboard.Name = "FloatingTitle"
			billboard.Size = UDim2.fromOffset(190, #rows * 19)
			billboard.StudsOffset = Vector3.new(0, diameter / 2 + 0.7 + #rows * 0.32, 0)
			billboard.MaxDistance = 140
			billboard.AlwaysOnTop = false
			for rowIndex, row in ipairs(rows) do
				local label = Instance.new("TextLabel")
				label.Name = "Label" .. row.kind
				label.Position = UDim2.fromScale(0, (rowIndex - 1) / #rows)
				label.Size = UDim2.fromScale(1, 1 / #rows)
				label.BackgroundTransparency = 1
				label.Text = row.text
				label.TextColor3 = rowColor(row.kind)
				label.TextStrokeColor3 = Color3.fromRGB(Theme.Outline.r, Theme.Outline.g, Theme.Outline.b)
				label.TextStrokeTransparency = 0
				label.Font = Enum.Font.FredokaOne
				label.TextSize = if row.kind == "name" then 18 else 16
				local rowStroke = Instance.new("UIStroke")
				rowStroke.Color = Color3.fromRGB(Theme.Outline.r, Theme.Outline.g, Theme.Outline.b)
				rowStroke.Thickness = 2
				rowStroke.Parent = label
				label.Parent = billboard
			end
			billboard.Parent = part
		end
		-- Ring/phase/speed/height from the pure layout (#485): even
		-- spacing within each ring, outer rings slower and offset.
		local slot = OrbitSelection.orbitSlot(index, #selected, radii)
		table.insert(entries, {
			part = part,
			ring = ring,
			companion = companion,
			companionSeparation = companionSeparation,
			diameter = diameter,
			auraDiscs = auraDiscs,
			orbs = orbs,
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
		for discIndex, disc in ipairs(entry.auraDiscs) do
			-- Aura discs hover under the body and breathe slowly (no
			-- flashing); larger discs sit lower and pulse out of phase.
			local pulse = 1 + math.sin(now * 1.6 + entry.phase + discIndex) * 0.05
			local discDiameter = entry.diameter * (1.7 + 0.5 * (discIndex - 1)) * pulse
			disc.Size = Vector3.new(0.08, discDiameter, discDiameter)
			disc.CFrame = CFrame.new(position + Vector3.new(0, -entry.diameter * 0.7 - 0.18 * (discIndex - 1), 0))
				* CFrame.Angles(0, 0, math.pi / 2)
		end
		for orbIndex, orb in ipairs(entry.orbs) do
			local orbAngle = now * 1.8 + entry.phase + (orbIndex - 1) * (2 * math.pi / #entry.orbs)
			local orbRadius = entry.diameter * 0.95
			orb.CFrame = CFrame.new(
				position
					+ Vector3.new(
						math.cos(orbAngle) * orbRadius,
						math.sin(now * 2.2 + orbIndex) * entry.diameter * 0.22,
						math.sin(orbAngle) * orbRadius
					)
			)
		end
		if entry.companion ~= nil then
			local separation = entry.companionSeparation
			local offset =
				Vector3.new(math.cos(now * 2.4) * separation, separation * 0.3, math.sin(now * 2.4) * separation)
			entry.companion.CFrame = CFrame.new(position + offset)
		end
	end
end)

-- Validate the whole payload shape (#586) before rendering any of it:
-- a malformed push is ignored, never partially applied.
local function applySync(sync: any)
	if not Types.isStateSync(sync) then
		return
	end
	local payload = sync :: Types.StateSync
	if payload.revision < latestRevision then
		return -- stale push; a newer response already rendered
	end
	latestRevision = payload.revision
	local selected =
		OrbitSelection.select(payload.state, Config.Bodies, Config.RarityTiers, Config.MaxRenderedBodiesPerPlot)
	-- Signature guard (#582): balance-only pushes (the 1s economy
	-- tick) select the same bodies; skip the full instance rebuild
	-- unless the selection, mutation, order, or quality changed.
	local signature = OrbitSelection.signature(selected, payload.state.settings.quality)
	if signature == lastSignature then
		return
	end
	lastSignature = signature
	render(payload.state, selected)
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
