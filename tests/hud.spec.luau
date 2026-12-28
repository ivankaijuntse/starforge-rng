--!strict
-- Pure-logic spec for HUD display math (T11, agent-board #417; odds via
-- shared Odds since #426): mock states only. Pins odds disclosure
-- agreement with Odds.effectiveOdds (displayPercent and the formatted
-- panel sum to exactly 100.0000, EpicPity40 option + denominator, soft
-- pity from the next roll), luck points, income, cooldown floor,
-- deadline-based cooldown remaining, and number formatting.

local Config = require("../src/shared/Config")
local Types = require("../src/shared/Types")
local HudMath = require("../src/client/HudMath")
local Odds = require("../src/shared/Odds")

-- Effective odds exactly as the HUD panel computes them.
local function panelOdds(state: Types.PlayerState): { Odds.TierOdds }
	return Odds.effectiveOdds(HudMath.luckPoints(state, Config), state.pity, {
		epicHardPityRolls = HudMath.epicHardPityRolls(state, Config),
	})
end

local function sumDisplay(odds: { Odds.TierOdds }): number
	local total = 0
	for _, tier in ipairs(odds) do
		total += tier.displayPercent
	end
	return total
end

-- Sum of the %.4f strings the player actually sees.
local function sumFormatted(odds: { Odds.TierOdds }): number
	local total = 0
	for _, tier in ipairs(odds) do
		total += tonumber(string.format("%.4f", tier.displayPercent)) or 0
	end
	return total
end

local function run(): number
	local checks = 0
	local function check(condition: boolean, message: string)
		assert(condition, message)
		checks += 1
	end
	local function approx(actual: number, expected: number): boolean
		return math.abs(actual - expected) < 1e-6
	end

	-- Fresh state: effective odds equal base odds and sum to 100.
	local state = Types.defaultPlayerState()
	local odds = panelOdds(state)
	local base = Odds.effectiveOdds(0, { sinceEpic = 0, sinceLegendary = 0 })
	check(#odds == 9, "nine tiers in odds panel")
	check(approx(sumDisplay(odds), 100), "display odds sum to exactly 100.0000")
	check(approx(sumFormatted(odds), 100), "formatted odds sum to exactly 100.0000")
	check(approx(base[1].displayPercent, 55) and approx(odds[1].displayPercent, 55), "Common 55% at base")
	check(approx(odds[9].displayPercent, 0.0001), "Event Horizon 0.0001% at base")
	check(HudMath.epicHardPityRolls(state, Config) == Config.EpicHardPityRolls, "Epic pity denominator 50 by default")
	check(HudMath.luckPoints(state, Config) == 0, "no luck points fresh")
	check(HudMath.incomePerSecond(state, Config) == 0, "no income with nothing slotted")
	check(HudMath.cooldownSeconds(state, Config) == 1, "base cooldown 1s")

	-- Luck: Telescope 10 = 10 points = 2x multiplier; Epic+ share rises,
	-- Common share falls after renormalization, sum stays 100.
	state.upgrades.telescope = 10
	check(HudMath.luckPoints(state, Config) == 10, "telescope levels are luck points")
	local lucky = panelOdds(state)
	check(approx(sumDisplay(lucky), 100), "lucky display odds sum to exactly 100.0000")
	check(approx(sumFormatted(lucky), 100), "Telescope 10 formatted odds sum to exactly 100.0000")
	check(lucky[4].percent > base[4].percent, "Epic effective above base with luck")
	check(lucky[1].percent < base[1].percent, "Common renormalized down with luck")
	state.upgrades.telescope = 20
	check(approx(sumFormatted(panelOdds(state)), 100), "Telescope 20 formatted odds sum to exactly 100.0000")
	state.upgrades.telescope = 10
	state.upgrades.telescope = 20
	state.lifetime.prestiges = 99
	check(HudMath.luckPoints(state, Config) == 25, "prestige luck capped at +5")
	state.dmTree.LuckPlus2 = 2
	check(HudMath.luckPoints(state, Config) == 29, "DM tree LuckPlus2 ranks add 2 each")

	-- Soft pity applies to the next roll: at sinceEpic = 29 the next roll
	-- is roll 30, so Epic weights already carry the 1.25x factor.
	local pity = Types.defaultPlayerState()
	pity.pity.sinceEpic = 28
	local beforeSoft = Odds.effectiveWeights(0, pity.pity)
	pity.pity.sinceEpic = 29
	local atSoft = Odds.effectiveWeights(0, pity.pity)
	check(approx(atSoft[4] / beforeSoft[4], 1.25), "soft pity 1.25x from next roll 30")
	local soft = panelOdds(pity)
	check(soft[4].percent > base[4].percent, "soft pity lifts Epic")
	check(approx(sumFormatted(soft), 100), "soft pity formatted odds sum to exactly 100.0000")
	pity.pity.sinceEpic = Config.EpicHardPityRolls - 1
	local hardEpic = panelOdds(pity)
	check(approx(hardEpic[1].percent, 0), "hard pity zeroes Common")
	check(approx(hardEpic[3].percent, 0), "hard pity zeroes Rare")
	check(hardEpic[4].percent > 0 and approx(sumDisplay(hardEpic), 100), "hard pity Epic+ sums to 100.0000")
	pity.pity.sinceLegendary = Config.LegendaryHardPityRolls - 1
	local hardLegendary = panelOdds(pity)
	check(approx(hardLegendary[4].percent, 0), "legendary guarantee zeroes Epic")
	check(hardLegendary[5].percent > 0, "Legendary guaranteed band nonzero")
	check(approx(sumDisplay(hardLegendary), 100), "Legendary+ sums to 100.0000")

	-- EpicPity40 DM node: denominator 40 and the guarantee lands at
	-- sinceEpic = 39 through the Odds option the panel passes.
	local dm = Types.defaultPlayerState()
	dm.dmTree.EpicPity40 = 1
	check(HudMath.epicHardPityRolls(dm, Config) == 40, "EpicPity40 denominator is 40")
	dm.pity.sinceEpic = 39
	local dmOdds = panelOdds(dm)
	check(approx(dmOdds[1].percent, 0) and dmOdds[4].percent > 0, "EpicPity40 guarantees Epic+ at roll 40")
	check(approx(sumFormatted(dmOdds), 100), "EpicPity40 formatted odds sum to exactly 100.0000")
	dm.dmTree.EpicPity40 = 0
	check(panelOdds(dm)[1].percent > 0, "without EpicPity40 roll 40 is not guaranteed")

	-- Income: slotted pulsar (120 x 1.25) Ringed (x2), Forge 0, DM 0.
	local earner = Types.defaultPlayerState()
	earner.ownedBodies["pulsar"] = { bestMutation = "Ringed", timesRolled = 1 }
	earner.ownedBodies["pebble-asteroid"] = { bestMutation = "None", timesRolled = 1 }
	earner.slottedBodyIds = { "pulsar", "not-a-body" }
	check(approx(HudMath.incomePerSecond(earner, Config), 300), "slotted income with mutation, unknown skipped")
	earner.darkMatter = 1
	check(approx(HudMath.incomePerSecond(earner, Config), 360), "unspent DM adds 20% income")

	-- Cooldown floor and formatting.
	earner.upgrades.rollSpeed = 10
	check(approx(HudMath.cooldownSeconds(earner, Config), Config.MinRollCooldownSeconds), "cooldown floor")
	-- Deadline countdown (#431): remaining follows elapsed time, so the
	-- 0.25s minimum is honored exactly, not quantized to 0.1s ticks.
	check(approx(HudMath.cooldownRemaining(10.25, 10), 0.25), "min cooldown remaining at start")
	check(approx(HudMath.cooldownRemaining(10.25, 10.1), 0.15), "remaining tracks elapsed time")
	check(approx(HudMath.cooldownRemaining(10.25, 10.24), 0.01), "remaining near deadline")
	check(HudMath.cooldownRemaining(10.25, 10.25) == 0, "remaining zero at deadline")
	check(HudMath.cooldownRemaining(10.25, 11) == 0, "remaining never negative")
	check(HudMath.formatNumber(999) == "999", "format hundreds")
	check(HudMath.formatNumber(1250) == "1.25K", "format thousands")
	check(HudMath.formatNumber(3400000) == "3.40M", "format millions")

	-- Reveal profile (#485): common quick/small/no backdrop, Epic+
	-- bigger/longer/backdrop, monotonic across bands, rank clamped,
	-- duration scales with Config.RevealSeconds.
	local common = HudMath.revealProfile(1, Config.RevealSeconds)
	local rare = HudMath.revealProfile(3, Config.RevealSeconds)
	local epic = HudMath.revealProfile(4, Config.RevealSeconds)
	local legendary = HudMath.revealProfile(5, Config.RevealSeconds)
	local horizon = HudMath.revealProfile(9, Config.RevealSeconds)
	check(common.backdropTransparency == 1 and rare.toSize == common.toSize, "common-rare reveal has no backdrop")
	check(common.seconds < Config.RevealSeconds, "common reveal faster than base")
	check(
		approx(epic.seconds, Config.RevealSeconds) and epic.backdropTransparency < 1,
		"epic reveal at base with backdrop"
	)
	check(
		legendary.toSize > epic.toSize and legendary.holdSeconds > epic.holdSeconds,
		"legendary reveal bigger, holds longer"
	)
	check(horizon.toSize > legendary.toSize and horizon.seconds > legendary.seconds, "mythic+ reveal biggest, slowest")
	check(HudMath.revealProfile(0, 1).toSize == common.toSize, "rank below 1 clamps to common")
	check(HudMath.revealProfile(99, 1).toSize == horizon.toSize, "rank above 9 clamps to top band")
	check(approx(HudMath.revealProfile(5, 2).seconds, 2.8), "reveal seconds scale with base")
	-- Reveal ring flash (#498): none below Epic, brighter with rarity.
	check(common.flashTransparency == 1 and rare.flashTransparency == 1, "no reveal flash below Epic")
	check(epic.flashTransparency < 1, "epic reveal flashes")
	check(
		legendary.flashTransparency < epic.flashTransparency and horizon.flashTransparency < legendary.flashTransparency,
		"reveal flash brightens with rarity"
	)

	-- Reveal odds (#497): no odds below Rare; Rare+ display is
	-- exaggerated 10x rarer than the true base tier percent
	-- (presentation only -- Odds/Config true odds untouched, pinned
	-- above), oneIn is the reciprocal for "1 in X" text.
	check(HudMath.revealOdds(1, 55) == nil, "common reveal shows no odds")
	check(HudMath.revealOdds(2, 27) == nil, "uncommon reveal shows no odds")
	check(HudMath.revealOdds(3, 0) == nil, "zero percent shows no odds")
	local rareOdds = HudMath.revealOdds(3, Config.RarityTiers[3].weight / 10_000)
	check(rareOdds ~= nil and approx(rareOdds.displayPercent, 1.2), "rare reveal odds exaggerated 12% -> 1.2%")
	check(rareOdds ~= nil and approx(rareOdds.oneIn, 100 / 1.2), "rare reveal oneIn reciprocal")
	local horizonOdds = HudMath.revealOdds(9, Config.RarityTiers[9].weight / 10_000)
	check(
		horizonOdds ~= nil and approx(horizonOdds.displayPercent, 0.00001) and approx(horizonOdds.oneIn, 10_000_000),
		"event horizon reveal odds exaggerated 0.0001% -> 0.00001%"
	)
	check(approx(base[3].displayPercent, 12), "true rare odds unchanged by reveal exaggeration")

	-- Friend boost label + Welcome Back text (#526): exact server
	-- percent/count, duration formatting, capped-absence line only
	-- when the absence ran past the credited cap.
	check(HudMath.friendBoostText(0, 0) == "Friend boost: +0% (invite friends!)", "solo friend boost label")
	check(HudMath.friendBoostText(1, 15) == "Friend boost: +15% (1 friend in server)", "one-friend boost label")
	check(HudMath.friendBoostText(3, 45) == "Friend boost: +45% (3 friends in server)", "three-friend boost label")
	check(HudMath.friendBoostText(10, 50) == "Friend boost: +50% (10 friends in server)", "capped boost label (#635)")
	check(HudMath.formatDuration(5 * 60) == "5m", "duration minutes")
	check(HudMath.formatDuration(2 * 3600 + 5 * 60) == "2h 05m", "duration hours+minutes")
	check(HudMath.formatDuration(4 * 3600) == "4h", "duration whole hours")
	local welcome = HudMath.welcomeBackText(12_345, 4 * 3600, 9 * 3600, 4, 0.6)
	check(string.find(welcome, "+12.35K Stardust", 1, true) ~= nil, "welcome shows credited amount")
	check(string.find(welcome, "4h at 60% offline rate (cap 4h)", 1, true) ~= nil, "welcome shows exact math")
	check(string.find(welcome, "Away 9h -- earnings capped.", 1, true) ~= nil, "welcome notes the cap")
	local welcomeShort = HudMath.welcomeBackText(600, 3600, 3600, 4, 0.6)
	check(string.find(welcomeShort, "capped", 1, true) == nil, "uncapped welcome omits cap line")
	check(string.find(welcomeShort, "Already added to your balance.", 1, true) ~= nil, "welcome says credited")

	-- Strike retry (#621): only a transient RateLimited strike is
	-- retried, after a wait clearing the server gate's 0.05s minimum
	-- invoke interval, and the retry budget is bounded so the panel
	-- cannot spin forever; every other outcome stops immediately.
	local firstRetry = HudMath.strikeRetryDelaySeconds(1, "RateLimited")
	check(firstRetry ~= nil and firstRetry > 0.05, "rate-limited strike retries after the 0.05s gate")
	check(HudMath.strikeRetryDelaySeconds(30, "RateLimited") ~= nil, "last bounded strike retry allowed")
	check(HudMath.strikeRetryDelaySeconds(31, "RateLimited") == nil, "strike retry budget is bounded")
	check(HudMath.strikeRetryDelaySeconds(1, "NoPendingRoll") == nil, "non-rate-limit strike error not retried")
	check(HudMath.strikeRetryDelaySeconds(1, nil) == nil, "missing strike error not retried")
	check(HudMath.strikeRetryDelaySeconds(0, "RateLimited") == nil, "attempt count is 1-based")

	-- Odds panel gate (#633): Studio/dev only, never players.
	check(HudMath.oddsPanelVisible(true) == true, "odds panel visible in Studio")
	check(HudMath.oddsPanelVisible(false) == false, "odds panel hidden for players")

	-- Planet label (#633): stardust amount only, no per-second text.
	check(HudMath.planetStardustLabel(3) == "+3 stardust", "planet label amount only")
	check(HudMath.planetStardustLabel(0) == "+0 stardust", "planet label zero")
	check(string.find(HudMath.planetStardustLabel(120), "/s", 1, true) == nil, "planet label has no /s")

	-- Gain popups (#725): small fixed pool, rises and fades; text is
	-- amount + unit from the shared formatter.
	local popup = HudMath.popupProfile()
	check(popup.poolSize >= 3 and popup.poolSize <= 8, "popup pool is small and fixed")
	check(popup.riseScale > 0 and popup.riseScale < 0.2, "popup rises a short float")
	check(popup.seconds > 0.5 and popup.seconds < 2, "popup readable then gone")
	check(HudMath.gainPopupText(240, "Stardust") == "+240 Stardust", "stardust popup text")
	check(HudMath.gainPopupText(150_000, "XP") == "+150.00K XP", "big gain popup compacts")

	return checks
end

return run
