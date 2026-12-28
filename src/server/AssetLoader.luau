--!strict
-- Server-side loader for owner-supplied Creator Store assets
-- (agent-board #784, asset pass 1/3; #785 pass 2/3 placement fixes;
-- #786 pass 3/3 final safety/perf audit). The ID list, verified store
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
--    lights, emitters, explosions, spawn locations, seats, movers,
--    joints/constraints and force fields (#786), so a loaded prop
--    can only be inert geometry. Parts are anchored, non-colliding,
--    non-query, non-touch, shadowless.
-- 3. Bound the blast radius: per-prop and per-plot descendant caps,
--    scale clamped by height AND footprint, placement code-
--    positioned inside the plot fence, clear of paths/pens
--    (AssetConfig.validate). Every failure path -- load error,
--    script-only/empty prop, oversized prop, placement error --
--    keeps the primitive fallback, warns at most once per asset,
--    and never blocks spawn or gameplay. Gameplay/economy/odds
--    never read this.

local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AssetConfig = require(ReplicatedStorage:WaitForChild("AssetConfig"))

type AssetEntry = AssetConfig.AssetEntry
type Placement = AssetConfig.Placement

-- Sanitized templates, loaded at most once each. A false entry is a
-- remembered failure so a broken asset warns once, not per plot.
local templates: { [number]: Model | false } = {}
local loading: { [number]: boolean } = {}
-- One warning per asset per failure kind, never per plot (#786).
local warned: { [string]: boolean } = {}

local function warnOnce(key: string, message: string)
	if not warned[key] then
		warned[key] = true
		warn(message)
	end
end

-- Classes that must never survive into a placed prop: code, UI,
-- sound/light/effects, and anything functional (explosion, spawn,
-- seat, mover, joint/constraint, force field). Checked for every
-- descendant and for the prop root itself (#786).
local function isStripped(instance: Instance): boolean
	return instance:IsA("LuaSourceContainer")
		or instance:IsA("ProximityPrompt")
		or instance:IsA("ClickDetector")
		or instance:IsA("GuiObject")
		or instance:IsA("BillboardGui")
		or instance:IsA("SurfaceGui")
		or instance:IsA("Sound")
		or instance:IsA("Light")
		or instance:IsA("ParticleEmitter")
		or instance:IsA("Trail")
		or instance:IsA("Beam")
		or instance:IsA("Humanoid")
		or instance:IsA("Explosion")
		or instance:IsA("SpawnLocation")
		or instance:IsA("Seat")
		or instance:IsA("BodyMover")
		or instance:IsA("JointInstance")
		or instance:IsA("Constraint")
		or instance:IsA("ForceField")
		or instance:IsA("Fire")
		or instance:IsA("Smoke")
		or instance:IsA("Sparkles")
end

local function sanitize(root: Instance)
	for _, descendant in ipairs(root:GetDescendants()) do
		if isStripped(descendant) then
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
		-- Another plot is already loading it (#786): wait (bounded,
		-- off the spawn path) for that one load, then share the
		-- cached template/failure instead of this plot keeping
		-- primitives forever or LoadAsset running twice.
		for _ = 1, 300 do
			if not loading[entry.id] then
				break
			end
			task.wait(0.1)
		end
		local waited = templates[entry.id]
		if waited ~= nil then
			return if waited == false then nil else waited
		end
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
local function pickProps(template: Model, count: number, isPack: boolean): { Instance }
	if not isPack then
		-- Explicit discriminator (#786): a single prop is placed
		-- whole, never unwrapped/dismantled into its parts.
		return { template }
	end
	local container: Instance = template
	-- Descend through single-child Folder/Model wrappers (organized
	-- packs; LoadAsset may wrap a pack Model in another Model, #785
	-- review #789). Only unwrap when the inner container itself holds
	-- at least two pickable props, so a single prop model is never
	-- dismantled into its parts.
	for _ = 1, 3 do
		local children = container:GetChildren()
		if #children ~= 1 or not (children[1]:IsA("Folder") or children[1]:IsA("Model")) then
			break
		end
		local innerCandidates = 0
		for _, inner in ipairs(children[1]:GetChildren()) do
			if inner:IsA("Model") or inner:IsA("BasePart") then
				innerCandidates += 1
			end
		end
		if innerCandidates < 2 then
			break
		end
		container = children[1]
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

-- Returns placed descendant count (0 = skipped, fallback stays).
-- maxDescendants is the tighter of the per-prop cap and the plot's
-- remaining budget, computed by the caller (#786).
local function placeProp(
	prop: Instance,
	placement: Placement,
	center: { x: number, z: number },
	baseTopY: number,
	parent: Instance,
	entry: AssetEntry,
	maxDescendants: number
): number
	if isStripped(prop) then
		warnOnce(
			"stripped-root-" .. entry.id,
			string.format("[Starforge] asset %d (%s) prop root is a stripped class, skipped", entry.id, entry.name)
		)
		return 0
	end
	local descendants = prop:GetDescendants()
	if #descendants > maxDescendants then
		warnOnce(
			"over-cap-" .. entry.id,
			string.format("[Starforge] asset %d (%s) prop over descendant cap/budget, skipped", entry.id, entry.name)
		)
		return 0
	end
	local hasPart = prop:IsA("BasePart")
	if not hasPart then
		for _, descendant in ipairs(descendants) do
			if descendant:IsA("BasePart") then
				hasPart = true
				break
			end
		end
	end
	if not hasPart then
		-- Script/GUI-only asset: stripping left nothing to place.
		warnOnce(
			"empty-" .. entry.id,
			string.format("[Starforge] asset %d (%s) has no geometry after stripping, skipped", entry.id, entry.name)
		)
		return 0
	end
	-- Template was sanitized once at load; clones inherit anchored/
	-- stripped state, so no per-clone re-sanitize (#786 perf).
	local clone = prop:Clone()
	local model: Model
	if clone:IsA("Model") then
		model = clone
	else
		model = Instance.new("Model")
		model.Name = entry.name
		clone.Parent = model
	end
	model.Name = string.format("OwnerAsset_%d", entry.id)
	-- Scale to the configured height, capped by footprint so a
	-- wide/flat piece cannot cover a path/pen/fence, and clamped so
	-- a mis-sized asset can never swallow the plot or vanish.
	-- ScaleTo is absolute, not relative (#785 review #789): the
	-- bounding box already reflects the authored model:GetScale(),
	-- so the absolute target is current scale times the factor.
	local _, size = model:GetBoundingBox()
	if size.Y > 0.01 then
		local factor = placement.targetHeightStuds / size.Y
		local footprint = math.max(size.X, size.Z)
		if footprint > 0.01 then
			factor = math.min(factor, placement.maxFootprintStuds / footprint)
		end
		local scale = math.clamp(model:GetScale() * factor, AssetConfig.MinScale, AssetConfig.MaxScale)
		model:ScaleTo(scale)
	end
	-- Centre the bounding box on the placement, bottom on the floor
	-- (grass/stone top sits ~0.45 above baseTopY, #724).
	local targetX = center.x + placement.dx
	local targetZ = center.z + placement.dz
	local floorY = baseTopY + 0.45
	model:PivotTo(CFrame.new(targetX, floorY, targetZ) * CFrame.Angles(0, math.rad(placement.rotationYDegrees), 0))
	local boxCFrame, boxSize = model:GetBoundingBox()
	model:PivotTo(
		model:GetPivot()
			+ Vector3.new(
				targetX - boxCFrame.Position.X,
				floorY - (boxCFrame.Position.Y - boxSize.Y / 2),
				targetZ - boxCFrame.Position.Z
			)
	)
	-- Zone tint (#786): only near-grey placeholder parts blend
	-- toward the zone colour; authored colours/Neon stay exact.
	local function tintPart(part: BasePart)
		if part.Material ~= Enum.Material.Neon then
			local r, g, b = AssetConfig.tintForPart(part.Color.R, part.Color.G, part.Color.B, placement.zoneTint)
			part.Color = Color3.new(r, g, b)
		end
	end
	if clone:IsA("BasePart") then
		tintPart(clone)
	end
	for _, descendant in ipairs(clone:GetDescendants()) do
		if descendant:IsA("BasePart") then
			tintPart(descendant)
		end
	end
	model.Parent = parent
	return #descendants
end

local AssetLoader = {}

-- Decorate one freshly built plot. Runs async per asset so a slow
-- LoadAsset never delays spawn; if the plot is released (destroyed)
-- while loading, the clones are simply never parented. The
-- primitive dressing is already built by PlotService and stays as
-- the fallback under/behind every prop.
function AssetLoader.decoratePlot(plotModel: Model, center: { x: number, z: number }, baseTopY: number)
	local folder = Instance.new("Folder")
	folder.Name = "OwnerAssets"
	folder.Parent = plotModel
	-- Shared per-plot descendant budget across the async entries;
	-- check+place+charge is one synchronous segment per prop, so
	-- concurrent entry threads cannot overspend it (#786).
	local placedDescendants = 0
	for _, entry in ipairs(AssetConfig.enabledEntries()) do
		task.spawn(function()
			local template = loadTemplate(entry)
			if template == nil or folder.Parent == nil then
				return
			end
			local props = pickProps(template, #entry.placements, entry.isPack)
			for index, placement in ipairs(entry.placements) do
				if folder.Parent == nil then
					return
				end
				local prop = props[((index - 1) % #props) + 1]
				local budget = math.min(
					AssetConfig.MaxDescendantsPerProp,
					AssetConfig.MaxDescendantsPerPlot - placedDescendants
				)
				local ok, placed = pcall(placeProp, prop, placement, center, baseTopY, folder, entry, budget)
				if ok then
					placedDescendants += placed
				else
					warnOnce(
						"place-error-" .. entry.id,
						string.format(
							"[Starforge] asset %d (%s) placement failed, keeping primitive fallback: %s",
							entry.id,
							entry.name,
							tostring(placed)
						)
					)
				end
			end
		end)
	end
end

return AssetLoader
