--!strict
-- Rarity/body data view (T3, agent-board #415). Config.luau stays the
-- single source for balance numbers (weights, bodies, income, #406
-- section 2); this module indexes them and adds the code-first visual
-- params (diameter, tier color, material) the renderer and Index UI
-- read, so tuning a number never means editing two tables. Pure logic:
-- no DataModel APIs, runs headless under Lune for tests.

-- Roblox requires siblings by instance; Lune has no `script` global and
-- requires by relative path. Same module either way.
local Config = (
	if script then require(script.Parent.Config) else require("./Config")
) :: typeof(require(script.Parent.Config))

-- Mirrors Types.RarityTier / Config.TierName (exported module types do
-- not resolve through the conditional require above; keep in sync).
export type RarityTier =
	"Common"
	| "Uncommon"
	| "Rare"
	| "Epic"
	| "Legendary"
	| "Mythic"
	| "Cosmic"
	| "Singularity"
	| "EventHorizon"

export type Rgb = { r: number, g: number, b: number }

export type TierVisual = {
	tier: RarityTier,
	-- 0-based: Common = 0, Epic = 3, EventHorizon = 8 (luck formula, #406 s3).
	index: number,
	diameterStuds: number,
	color: Rgb,
	-- Bright rarity-identity color for floating titles, aura rings/orbs,
	-- particles, lights, and HUD/reveal text (#498). Separate from the
	-- body color so near-black Singularity/Event Horizon bodies still
	-- read at a glance, the way genre RNG games color-code rarity.
	accentColor: Rgb,
	material: string,
	transparency: number,
	particleRatePerSecond: number,
	-- Genre aura language, code-generated only (#498): flat neon aura
	-- discs under the body, small orbs circling it, and a floating
	-- name/tier title. All scale with rarity and stay capped.
	auraRings: number,
	orbCount: number,
	showFloatingTitle: boolean,
}

export type BodyData = {
	id: string,
	name: string,
	tier: RarityTier,
	tierIndex: number,
	incomePerSecond: number,
	diameterStuds: number,
	color: Rgb,
	accentColor: Rgb,
	material: string,
	transparency: number,
	hasRing: boolean,
	auraRings: number,
	orbCount: number,
	showFloatingTitle: boolean,
}

-- Visuals (#406 section 2, restyled #498 after the Roblox RNG genre:
-- dark backdrop, saturated rarity color as identity, floating titles,
-- aura discs/orbs, rising particles; original code-generated primitives
-- only, no copied assets, no flashing): diameter 1.2 studs (Common) to
-- 6 (Event Horizon), Neon for Epic+, particle rate capped at 40/s/body.
local tierVisuals: { TierVisual } = {
	{
		tier = "Common",
		index = 0,
		diameterStuds = 1.2,
		color = { r = 168, g = 158, b = 145 },
		material = "SmoothPlastic",
		transparency = 0,
		particleRatePerSecond = 0,
		accentColor = { r = 200, g = 200, b = 210 },
		auraRings = 0,
		orbCount = 0,
		showFloatingTitle = false,
	},
	{
		tier = "Uncommon",
		index = 1,
		diameterStuds = 1.6,
		color = { r = 110, g = 200, b = 120 },
		material = "SmoothPlastic",
		transparency = 0,
		particleRatePerSecond = 0,
		accentColor = { r = 110, g = 220, b = 130 },
		auraRings = 0,
		orbCount = 0,
		showFloatingTitle = false,
	},
	{
		tier = "Rare",
		index = 2,
		diameterStuds = 2.0,
		color = { r = 80, g = 160, b = 255 },
		material = "SmoothPlastic",
		transparency = 0,
		particleRatePerSecond = 5,
		accentColor = { r = 80, g = 170, b = 255 },
		auraRings = 1,
		orbCount = 0,
		showFloatingTitle = true,
	},
	{
		tier = "Epic",
		index = 3,
		diameterStuds = 2.5,
		color = { r = 175, g = 90, b = 255 },
		material = "Neon",
		transparency = 0,
		particleRatePerSecond = 10,
		accentColor = { r = 190, g = 110, b = 255 },
		auraRings = 1,
		orbCount = 1,
		showFloatingTitle = true,
	},
	{
		tier = "Legendary",
		index = 4,
		diameterStuds = 3.1,
		color = { r = 255, g = 180, b = 60 },
		material = "Neon",
		transparency = 0,
		particleRatePerSecond = 16,
		accentColor = { r = 255, g = 190, b = 60 },
		auraRings = 2,
		orbCount = 1,
		showFloatingTitle = true,
	},
	{
		tier = "Mythic",
		index = 5,
		diameterStuds = 3.8,
		color = { r = 255, g = 80, b = 110 },
		material = "Neon",
		transparency = 0,
		particleRatePerSecond = 22,
		accentColor = { r = 255, g = 90, b = 160 },
		auraRings = 2,
		orbCount = 2,
		showFloatingTitle = true,
	},
	{
		tier = "Cosmic",
		index = 6,
		diameterStuds = 4.6,
		color = { r = 90, g = 230, b = 255 },
		material = "Neon",
		transparency = 0,
		particleRatePerSecond = 28,
		accentColor = { r = 90, g = 240, b = 255 },
		auraRings = 3,
		orbCount = 2,
		showFloatingTitle = true,
	},
	{
		tier = "Singularity",
		index = 7,
		diameterStuds = 5.3,
		color = { r = 40, g = 30, b = 70 },
		material = "Neon",
		transparency = 0,
		particleRatePerSecond = 34,
		accentColor = { r = 170, g = 140, b = 255 },
		auraRings = 3,
		orbCount = 3,
		showFloatingTitle = true,
	},
	{
		tier = "EventHorizon",
		index = 8,
		diameterStuds = 6.0,
		color = { r = 10, g = 10, b = 16 },
		material = "Neon",
		transparency = 0,
		particleRatePerSecond = 40,
		accentColor = { r = 255, g = 240, b = 200 },
		auraRings = 3,
		orbCount = 3,
		showFloatingTitle = true,
	},
}

-- Per-body visual overrides (#406 section 2: Glass for Ice/Aurora/Void
-- variants, flat ring for Ringed Giant). Everything else uses its tier.
local bodyOverrides: { [string]: { material: string?, transparency: number?, hasRing: boolean? } } = {
	["ice-chunk"] = { material = "Glass", transparency = 0.35 },
	["aurora-planet"] = { material = "Glass", transparency = 0.25 },
	["void-leviathan"] = { material = "Glass", transparency = 0.3 },
	["ringed-giant"] = { hasRing = true },
}

local visualsByTier: { [string]: TierVisual } = {}
for _, visual in ipairs(tierVisuals) do
	visualsByTier[visual.tier] = visual
end

local bodies: { BodyData } = {}
local bodiesById: { [string]: BodyData } = {}
local bodiesByTier: { [string]: { BodyData } } = {}
for _, body in ipairs(Config.Bodies) do
	local tier = Config.tierByName(body.tier)
	local visual = visualsByTier[body.tier]
	assert(tier ~= nil and visual ~= nil, "body tier must exist: " .. body.id)
	local override = bodyOverrides[body.id]
	local data: BodyData = {
		id = body.id,
		name = body.name,
		tier = body.tier,
		tierIndex = visual.index,
		incomePerSecond = tier.baseIncomePerSecond * body.incomeMultiplier,
		diameterStuds = visual.diameterStuds,
		color = visual.color,
		accentColor = visual.accentColor,
		auraRings = visual.auraRings,
		orbCount = visual.orbCount,
		showFloatingTitle = visual.showFloatingTitle,
		material = if override and override.material then override.material else visual.material,
		transparency = if override and override.transparency then override.transparency else visual.transparency,
		hasRing = if override and override.hasRing then override.hasRing else false,
	}
	table.insert(bodies, data)
	bodiesById[data.id] = data
	local inTier = bodiesByTier[data.tier]
	if inTier == nil then
		inTier = {}
		bodiesByTier[data.tier] = inTier
	end
	table.insert(inTier, data)
end

local RarityData = {
	TierVisuals = tierVisuals,
	Bodies = bodies,
}

function RarityData.tierIndex(tier: RarityTier): number
	local visual = visualsByTier[tier]
	assert(visual ~= nil, "unknown tier: " .. tier)
	return visual.index
end

function RarityData.visualForTier(tier: RarityTier): TierVisual
	local visual = visualsByTier[tier]
	assert(visual ~= nil, "unknown tier: " .. tier)
	return visual
end

function RarityData.bodyById(id: string): BodyData?
	return bodiesById[id]
end

-- Bodies in a tier, in Config order; each is equally likely within the
-- tier (#406 section 2). Returns the shared table: do not mutate.
function RarityData.bodiesInTier(tier: RarityTier): { BodyData }
	local inTier = bodiesByTier[tier]
	assert(inTier ~= nil, "unknown tier: " .. tier)
	return inTier
end

-- Structural validation for tests/boot: weights sum to 1,000,000, 30
-- unique bodies, every tier has bodies and a visual, incomes positive.
function RarityData.validate(): (boolean, string?)
	if Config.totalRarityWeight() ~= 1_000_000 then
		return false, "rarity weights do not sum to 1,000,000"
	end
	if #bodies ~= 30 then
		return false, "expected 30 bodies, got " .. #bodies
	end
	local seen: { [string]: boolean } = {}
	for _, body in ipairs(bodies) do
		if seen[body.id] then
			return false, "duplicate body id: " .. body.id
		end
		seen[body.id] = true
		if body.incomePerSecond <= 0 then
			return false, "non-positive income: " .. body.id
		end
	end
	local previousRings, previousOrbs = 0, 0
	for _, visual in ipairs(tierVisuals) do
		-- Aura language only grows with rarity and stays capped (#498),
		-- and every accent stays bright enough to read as title text.
		if visual.auraRings < previousRings or visual.orbCount < previousOrbs then
			return false, "aura rings/orbs must not shrink with rarity: " .. visual.tier
		end
		if visual.auraRings > 3 or visual.orbCount > 3 or visual.particleRatePerSecond > 40 then
			return false, "visual caps exceeded: " .. visual.tier
		end
		if math.max(visual.accentColor.r, visual.accentColor.g, visual.accentColor.b) < 200 then
			return false, "accent color too dark to read: " .. visual.tier
		end
		if visual.showFloatingTitle ~= (visual.index >= 2) then
			return false, "floating titles start at Rare: " .. visual.tier
		end
		previousRings, previousOrbs = visual.auraRings, visual.orbCount
	end
	for _, tier in ipairs(Config.RarityTiers) do
		if visualsByTier[tier.name] == nil then
			return false, "missing visual for tier: " .. tier.name
		end
		local inTier = bodiesByTier[tier.name]
		if inTier == nil or #inTier == 0 then
			return false, "no bodies in tier: " .. tier.name
		end
	end
	return true, nil
end

return RarityData
