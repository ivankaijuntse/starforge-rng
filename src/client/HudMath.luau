--!strict
-- Pure HUD display math (T11, agent-board #417; odds moved to the shared
-- Odds module in the #426 fix round): luck points, Epic hard-pity
-- denominator, income/sec and roll cooldown estimates, number
-- formatting. No DataModel dependencies so Lune tests pin it against
-- mock states; Config data is passed in. Display/prediction only — the
-- server decides every outcome, and disclosed odds come from
-- Odds.effectiveOdds so they match the odds actually rolled. Temporary
-- Supernova luck is server-event state the client cannot see, so it is
-- excluded from displayed odds; the odds panel is Studio-only (#633)
-- and says so there, while the Index discloses odds to players.

export type TierName =
	"Common"
	| "Uncommon"
	| "Rare"
	| "Epic"
	| "Legendary"
	| "Mythic"
	| "Cosmic"
	| "Singularity"
	| "EventHorizon"

export type MutationName = "None" | "Ringed" | "Binary" | "Unstable" | "VoidTouched"

export type DmTreeNodeName =
	"StartSlots8"
	| "LuckPlus2"
	| "EpicPity40"
	| "ForgeStart3"
	| "OfflineCap16h"
	| "SlotAndTelescopeStart"

export type TierLike = {
	name: TierName,
	displayName: string,
	weight: number,
	baseIncomePerSecond: number,
}

export type BodyLike = {
	id: string,
	name: string,
	tier: TierName,
	incomeMultiplier: number,
}

export type MutationLike = {
	id: string,
	name: string,
	oddsPercent: number,
	incomeMultiplier: number,
}

export type ConfigLike = {
	RarityTiers: { TierLike },
	Bodies: { BodyLike },
	Mutations: { MutationLike },
	BaseRollCooldownSeconds: number,
	RollCooldownReductionPerLevel: number,
	MinRollCooldownSeconds: number,
	ForgeIncomeMultiplierPerLevel: number,
	MaxLuckPoints: number,
	IndexMilestonePercents: { number },
	IndexMilestoneLuckPoints: number,
	PrestigeLuckPointsPerBigBang: number,
	PrestigeLuckPointsMax: number,
	EpicHardPityRolls: number,
	UnspentDarkMatterIncomeBonus: number,
}

export type StateLike = {
	darkMatter: number,
	dmTree: { [DmTreeNodeName]: number },
	ownedBodies: { [string]: { bestMutation: MutationName, timesRolled: number } },
	slottedBodyIds: { string },
	upgrades: { rollSpeed: number, telescope: number, forge: number, orbitSlots: number },
	pity: { sinceEpic: number, sinceLegendary: number },
	indexDiscoveries: { [string]: boolean },
	lifetime: { rolls: number, stardustThisRun: number, stardustAllTime: number, prestiges: number },
}

local HudMath = {}

-- Earned luck points visible in state (DESIGN.md section 3): Telescope
-- levels, Index milestones, DM-tree LuckPlus2 ranks, Big Bangs. Capped.
function HudMath.luckPoints(state: StateLike, config: ConfigLike): number
	local points = state.upgrades.telescope
	local discovered = 0
	for _, found in pairs(state.indexDiscoveries) do
		if found then
			discovered += 1
		end
	end
	local completion = if #config.Bodies > 0 then discovered / #config.Bodies * 100 else 0
	for _, milestone in ipairs(config.IndexMilestonePercents) do
		if completion >= milestone then
			points += config.IndexMilestoneLuckPoints
		end
	end
	points += (state.dmTree.LuckPlus2 or 0) * 2
	points += math.min(state.lifetime.prestiges * config.PrestigeLuckPointsPerBigBang, config.PrestigeLuckPointsMax)
	return math.min(points, config.MaxLuckPoints)
end

-- Epic hard-pity denominator for the pity label and the Odds option:
-- the EpicPity40 Dark Matter node lowers it 50 -> 40 (DESIGN s8).
function HudMath.epicHardPityRolls(state: StateLike, config: ConfigLike): number
	if (state.dmTree.EpicPity40 or 0) > 0 then
		return 40
	end
	return config.EpicHardPityRolls
end

-- Stardust/sec estimate from slotted bodies: tier base x body x mutation
-- x Forge^level x (1 + DM bonus)^unspent DM x friend boost (server-
-- counted percent from session info, agent-board #526; omitted = solo).
-- Server tick is authoritative.
function HudMath.incomePerSecond(state: StateLike, config: ConfigLike, friendBoostPercent: number?): number
	local tierIncome: { [TierName]: number } = {}
	for _, tier in ipairs(config.RarityTiers) do
		tierIncome[tier.name] = tier.baseIncomePerSecond
	end
	local bodyById: { [string]: BodyLike } = {}
	for _, body in ipairs(config.Bodies) do
		bodyById[body.id] = body
	end
	local mutationMultiplier: { [string]: number } = {}
	for _, mutation in ipairs(config.Mutations) do
		mutationMultiplier[mutation.id] = mutation.incomeMultiplier
	end
	local total = 0
	for _, id in ipairs(state.slottedBodyIds) do
		local body = bodyById[id]
		local owned = state.ownedBodies[id]
		if body ~= nil and owned ~= nil then
			local mutation = mutationMultiplier[owned.bestMutation] or 1
			total += (tierIncome[body.tier] or 0) * body.incomeMultiplier * mutation
		end
	end
	total *= config.ForgeIncomeMultiplierPerLevel ^ state.upgrades.forge
	total *= (1 + config.UnspentDarkMatterIncomeBonus) ^ state.darkMatter
	local boost = friendBoostPercent or 0
	if boost ~= boost or boost == math.huge or boost < 0 then
		boost = 0
	end
	total *= 1 + boost / 100
	return total
end

-- Odds panel visibility (#633): the base -> effective -> perfect
-- strike panel is a dev window only, shown in Studio and never to
-- players in a live server. True odds stay disclosed to players in
-- the Index (per-body range, #619); the Rare+ reveal line is a
-- separate surface and is unchanged.
function HudMath.oddsPanelVisible(isStudio: boolean): boolean
	return isStudio
end

-- Planet floating label (#633): amount only, e.g. "+3 stardust" --
-- no per-second wording on the planet display. Income mechanics
-- (Stardust/sec tick, HUD +N/sec total) are unchanged.
function HudMath.planetStardustLabel(amount: number): string
	return string.format("+%.0f stardust", amount)
end

function HudMath.cooldownSeconds(state: StateLike, config: ConfigLike): number
	local cooldown = config.BaseRollCooldownSeconds - state.upgrades.rollSpeed * config.RollCooldownReductionPerLevel
	return math.max(cooldown, config.MinRollCooldownSeconds)
end

-- Seconds left until a cooldown deadline, from elapsed clock time.
-- The countdown loop recomputes this instead of decrementing a fixed
-- tick, so frame/wait overshoot cannot stretch or shorten the cooldown
-- (the 0.25s minimum included). Never negative.
function HudMath.cooldownRemaining(deadline: number, now: number): number
	return math.max(deadline - now, 0)
end

-- Strike retry after a transient rate limit (#621): a strike sent
-- within the server gate's 0.05s minimum invoke interval after start
-- (immediate click/space on a low-latency connection) returns
-- RateLimited without clearing the pending slider, so the client
-- must re-send the same intent-only { action = "strike" } instead of
-- hiding the panel and leaving the roll to the timeout backstop
-- unseen. attempt is the number of strike invokes already made
-- (1-based); returns the wait before the next invoke, or nil to stop
-- (any other error, or the bounded retry budget is spent). The 0.1s
-- wait clears the 0.05s gate with margin; 30 retries bound the loop
-- at ~3s of waiting, and the server still scores/grants exactly once.
function HudMath.strikeRetryDelaySeconds(attempt: number, errorName: string?): number?
	if errorName ~= "RateLimited" or attempt < 1 or attempt > 30 then
		return nil
	end
	return 0.1
end

-- Compact display: 999, 1.25K, 3.40M, 1.00B, 1.00T.
function HudMath.formatNumber(value: number): string
	local suffixes = { "", "K", "M", "B", "T", "Qa", "Qi" }
	local scaled = math.abs(value)
	local index = 1
	while scaled >= 1000 and index < #suffixes do
		scaled /= 1000
		index += 1
	end
	if index == 1 then
		return string.format("%d", math.floor(value))
	end
	return string.format("%.2f%s", if value < 0 then -scaled else scaled, suffixes[index])
end

-- Bottom-right friend-boost label (#526): exact server-counted percent
-- and friend count, so the displayed boost is the ticked boost.
function HudMath.friendBoostText(friendCount: number, friendBoostPercent: number): string
	local count = math.max(math.floor(friendCount), 0)
	local percent = math.max(math.floor(friendBoostPercent + 0.5), 0)
	if count == 0 then
		return "Friend boost: +0% (invite friends!)"
	end
	return string.format("Friend boost: +%d%% (%d friend%s in server)", percent, count, if count == 1 then "" else "s")
end

-- Compact duration for the Welcome Back modal: "5m", "2h 05m", "4h".
function HudMath.formatDuration(seconds: number): string
	local totalMinutes = math.max(math.floor(seconds / 60), 0)
	local hours = math.floor(totalMinutes / 60)
	local minutes = totalMinutes % 60
	if hours == 0 then
		return string.format("%dm", minutes)
	elseif minutes == 0 then
		return string.format("%dh", hours)
	end
	return string.format("%dh %02dm", hours, minutes)
end

-- Welcome Back modal body (#526): the exact server-computed offline
-- math -- amount credited, credited time at the offline rate, and the
-- cap when the absence ran past it. No paid multiplier is offered.
function HudMath.welcomeBackText(
	amount: number,
	creditedSeconds: number,
	elapsedSeconds: number,
	capHours: number,
	rateFraction: number
): string
	local lines = {
		string.format("Your stars earned +%s Stardust while you were away!", HudMath.formatNumber(amount)),
		string.format(
			"%s at %d%% offline rate (cap %dh)",
			HudMath.formatDuration(creditedSeconds),
			math.floor(rateFraction * 100 + 0.5),
			math.floor(capHours + 0.5)
		),
	}
	if elapsedSeconds > creditedSeconds then
		table.insert(lines, string.format("Away %s -- earnings capped.", HudMath.formatDuration(elapsedSeconds)))
	end
	table.insert(lines, "Already added to your balance.")
	return table.concat(lines, "\n")
end

export type RevealOdds = {
	displayPercent: number, -- exaggerated percent shown on the reveal
	oneIn: number, -- 100 / displayPercent, for "1 in X" text
}

-- Reveal odds for Rare+ rolls (agent-board #497, owner dispatch):
-- the displayed odds are exaggerated to look 10x rarer than the true
-- base tier percent (presentation only -- true odds, luck, and pity
-- are unchanged; disclosed in NOTES.md). Common/Uncommon reveals
-- show no odds (nil). Pure so tests pin the exaggeration factor and
-- the Rare threshold; the controller only formats the result.
function HudMath.revealOdds(tierRank: number, trueTierPercent: number): RevealOdds?
	if tierRank < 3 or trueTierPercent <= 0 then
		return nil
	end
	local displayPercent = trueTierPercent / 10
	return { displayPercent = displayPercent, oneIn = 100 / displayPercent }
end

export type RevealProfile = {
	seconds: number, -- pop-in tween duration
	fromSize: number,
	toSize: number,
	holdSeconds: number, -- readable pause before the fade-out
	backdropTransparency: number, -- 1 = no backdrop (common rolls)
	strokeTransparency: number,
	flashTransparency: number, -- expanding reveal ring; 1 = none below Epic
}

-- Reveal feel by tier rank (1 = Common .. 9 = Event Horizon, Config
-- order): common rolls stay quick and small so fast rolling (0.25s
-- cooldown floor) is not blocked by its own animation, while Epic+
-- rolls pop bigger, hold longer, and get a tinted backdrop so a rare
-- hit reads as an event. Pure so Lune tests pin the bands; the
-- controller only tweens what this returns. Rank is clamped so an
-- unknown tier from the wire degrades to the common profile.
function HudMath.revealProfile(tierRank: number, baseSeconds: number): RevealProfile
	local rank = math.clamp(math.floor(tierRank), 1, 9)
	-- stylua: ignore
	local bands: { RevealProfile } = {
		{ seconds = 0.6, fromSize = 18, toSize = 28, holdSeconds = 1.2, backdropTransparency = 1, strokeTransparency = 0.35, flashTransparency = 1 },
		{ seconds = 1, fromSize = 16, toSize = 34, holdSeconds = 2, backdropTransparency = 0.45, strokeTransparency = 0.15, flashTransparency = 0.55 },
		{ seconds = 1.4, fromSize = 14, toSize = 40, holdSeconds = 2.8, backdropTransparency = 0.32, strokeTransparency = 0.05, flashTransparency = 0.35 },
		{ seconds = 1.8, fromSize = 12, toSize = 46, holdSeconds = 3.6, backdropTransparency = 0.22, strokeTransparency = 0, flashTransparency = 0.2 },
	}
	local band = bands[if rank <= 3 then 1 elseif rank == 4 then 2 elseif rank == 5 then 3 else 4]
	return {
		seconds = baseSeconds * band.seconds,
		fromSize = band.fromSize,
		toSize = band.toSize,
		holdSeconds = band.holdSeconds,
		backdropTransparency = band.backdropTransparency,
		strokeTransparency = band.strokeTransparency,
		flashTransparency = band.flashTransparency,
	}
end
export type PopupProfile = {
	poolSize: number, -- pooled floating labels, reused round-robin
	riseScale: number, -- screen-height fraction a popup floats up
	seconds: number, -- rise + fade duration
}

-- Floating gain popups (agent-board #725, style pass 3/5): a small
-- fixed pool of outlined labels rises and fades for stardust/shard/
-- luck/sell/fuse gains, so feedback never allocates per event or
-- rebuilds per frame. Text is amount + unit only, from server
-- numbers the caller already validated.
function HudMath.popupProfile(): PopupProfile
	return { poolSize = 6, riseScale = 0.09, seconds = 1.1 }
end

function HudMath.gainPopupText(amount: number, unit: string): string
	return string.format("+%s %s", HudMath.formatNumber(amount), unit)
end

return HudMath
