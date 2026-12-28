--!strict
-- Server-side loader for owner-supplied Creator Store assets
-- (agent-board #784, asset pass 1/3). The ID list, verified store
-- identity, placements and fallbacks live in
-- src/shared/AssetConfig.luau; this module only loads and places.
--
-- Safety rules, in order:
-- 1. Load once per asset per server (cached template, cloned per
--    plot; never LoadAsset in a loop) via InsertService:LoadAsset
--    inside pcall. Any failure -- asset not owned/free, owner has
--    not enabled free-asset insertion, moderation, network -- leaves
--    the v0.16.0 primitive dressing in place and warns once.
-- 2. Strip before parenting: every Script/LocalScript/ModuleScript
--    (backdoor prevention), plus prompts/detectors, GUIs, sounds,
--    lights and particle emitters, so a loaded prop can only be
--    inert geometry. Parts are anchored, non-colliding, non-query,
--    non-touch, shadowless.
-- 3. Bound the blast radius: a prop over the descendant cap is
--    skipped, scale is clamped, and placement is code-positioned
--    inside the plot fence. Gameplay/economy/odds never read this.

local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AssetConfig = require(ReplicatedStorage:WaitForChild("AssetConfig"))

type AssetEntry = AssetConfig.AssetEntry
type Placement = AssetConfig.Placement

-- Sanitized templates, loaded at most once each. A false entry is a
-- remembered failure so a broken asset warns once, not per plot.
local templates: { [number]: Model | false } = {}
local loading: { [number]: boolean } = {}

local function sanitize(root: Instance)
	for _, descendant in ipairs(root:GetDescendants()) do
		if
			descendant:IsA("LuaSourceContainer")
			or descendant:IsA("ProximityPrompt")
			or descendant:IsA("ClickDetector")
			or descendant:IsA("GuiObject")
			or descendant:IsA("BillboardGui")
			or descendant:IsA("SurfaceGui")
			or descendant:IsA("Sound")
			or descendant:IsA("Light")
			or descendant:IsA("ParticleEmitter")
			or descendant:IsA("Trail")
			or descendant:IsA("Beam")
			or descendant:IsA("Humanoid")
		then
			descendant:Destroy()
		elseif descendant:IsA("BasePart") then
			descendant.Anchored = true
			descendant.CanCollide = false
			descendant.CanQuery = false
			descendant.CanTouch = false
			descendant.CastShadow = false
		end
	end
end

local function loadTemplate(entry: AssetEntry): Model?
	local cached = templates[entry.id]
	if cached ~= nil then
		return if cached == false then nil else cached
	end
	if loading[entry.id] then
		-- Another plot is already loading it; that plot's clones are
		-- the ones that matter, this plot keeps its primitives.
		return nil
	end
	loading[entry.id] = true
	local ok, result = pcall(function()
		return InsertService:LoadAsset(entry.id)
	end)
	loading[entry.id] = nil
	if not ok or typeof(result) ~= "Instance" then
		templates[entry.id] = false
		warn(
			string.format(
				"[Starforge] asset %d (%s) failed to load, keeping primitive fallback: %s",
				entry.id,
				entry.name,
				tostring(result)
			)
		)
		return nil
	end
	local model = result :: Instance
	sanitize(model)
	local wrapped: Model
	if model:IsA("Model") then
		wrapped = model
	else
		wrapped = Instance.new("Model")
		wrapped.Name = entry.name
		model.Parent = wrapped
	end
	templates[entry.id] = wrapped
	return wrapped
end

-- Pack assets arrive as folders/models of many child props; a single
-- prop asset arrives as one model. Return the child models/parts to
-- place (spread across the pack for variety), or the whole template
-- when there is nothing sensible to pick from.
local function pickProps(template: Model, count: number): { Instance }
	local container: Instance = template
	-- Descend through single-folder wrappers (organized packs).
	for _ = 1, 3 do
		local children = container:GetChildren()
		if #children == 1 and children[1]:IsA("Folder") then
			container = children[1]
		else
			break
		end
	end
	local candidates: { Instance } = {}
	for _, child in ipairs(container:GetChildren()) do
		if child:IsA("Model") or child:IsA("BasePart") then
			table.insert(candidates, child)
		end
	end
	if #candidates <= 1 then
		return { template }
	end
	local picked: { Instance } = {}
	for index = 1, count do
		-- Even stride so a 41-piece pack contributes varied props,
		-- and every plot gets the same deterministic set.
		local at = 1 + math.floor((index - 1) * #candidates / count)
		table.insert(picked, candidates[at])
	end
	return picked
end

local function placeProp(
	prop: Instance,
	placement: Placement,
	center: { x: number, z: number },
	baseTopY: number,
	parent: Instance,
	entry: AssetEntry
)
	if #prop:GetDescendants() > AssetConfig.MaxDescendantsPerProp then
		warn(
			string.format(
				"[Starforge] asset %d (%s) prop over descendant cap, skipped",
				entry.id,
				entry.name
			)
		)
		return
	end
	local clone = prop:Clone()
	sanitize(clone)
	local model: Model
	if clone:IsA("Model") then
		model = clone
	else
		model = Instance.new("Model")
		model.Name = entry.name
		clone.Parent = model
	end
	model.Name = string.format("OwnerAsset_%d", entry.id)
	-- Scale to the configured height, clamped so a mis-sized asset
	-- can never swallow the plot or vanish.
	local _, size = model:GetBoundingBox()
	if size.Y > 0.01 then
		local scale = math.clamp(
			placement.targetHeightStuds / size.Y,
			AssetConfig.MinScale,
			AssetConfig.MaxScale
		)
		model:ScaleTo(scale)
	end
	-- Centre the bounding box on the placement, bottom on the floor
	-- (grass/stone top sits ~0.45 above baseTopY, #724).
	local targetX = center.x + placement.dx
	local targetZ = center.z + placement.dz
	local floorY = baseTopY + 0.45
	model:PivotTo(
		CFrame.new(targetX, floorY, targetZ)
			* CFrame.Angles(0, math.rad(placement.rotationYDegrees), 0)
	)
	local boxCFrame, boxSize = model:GetBoundingBox()
	model:PivotTo(
		model:GetPivot()
			+ Vector3.new(
				targetX - boxCFrame.Position.X,
				floorY - (boxCFrame.Position.Y - boxSize.Y / 2),
				targetZ - boxCFrame.Position.Z
			)
	)
	model.Parent = parent
end

local AssetLoader = {}

-- Decorate one freshly built plot. Runs async per asset so a slow
-- LoadAsset never delays spawn; if the plot is released (destroyed)
-- while loading, the clones are simply never parented. The
-- primitive dressing is already built by PlotService and stays as
-- the fallback under/behind every prop.
function AssetLoader.decoratePlot(
	plotModel: Model,
	center: { x: number, z: number },
	baseTopY: number
)
	local folder = Instance.new("Folder")
	folder.Name = "OwnerAssets"
	folder.Parent = plotModel
	for _, entry in ipairs(AssetConfig.enabledEntries()) do
		task.spawn(function()
			local template = loadTemplate(entry)
			if template == nil or folder.Parent == nil then
				return
			end
			local props = pickProps(template, #entry.placements)
			for index, placement in ipairs(entry.placements) do
				local prop = props[((index - 1) % #props) + 1]
				placeProp(prop, placement, center, baseTopY, folder, entry)
			end
		end)
	end
end

return AssetLoader
