--!strict
-- Pure-logic spec for the timing-slider forge roll (agent-board
-- #606): marker motion, accuracy->bonus curve, server strike
-- scoring with latency tolerance, and the anvil tier sequence /
-- duration cap. Numbers pinned to Config (docs/DESIGN.md section 6).

local Config = require("../src/shared/Config")
local ForgeMath = require("../src/shared/ForgeMath")

local function approx(actual: number, expected: number): boolean
	return math.abs(actual - expected) < 1e-9
end

local function run(): number
	local checks = 0
	local function check(condition: boolean, message: string)
		assert(condition, message)
		checks += 1
	end

	-- Config pins (#606): slider speed/window, zone, bonus cap,
	-- latency tolerance, strike interval + animation cap.
	check(Config.ForgeSliderPeriodSeconds == 1.8, "slider period 1.8s up-and-down")
	check(Config.ForgeSliderWindowSeconds == 6, "slider window 6s")
	check(approx(Config.ForgeGreenZoneHalfWidth, 0.09), "green zone half width 0.09")
	check(Config.ForgeMaxLuckBonusPoints == 5, "max strike bonus +5 luck points")
	check(approx(Config.ForgeStrikeLatencyToleranceSeconds, 0.12), "latency tolerance 0.12s")
	check(approx(Config.ForgeStrikeIntervalSeconds, 0.75), "anvil strike interval 0.75s (#632, was 0.45s)")
	check(approx(Config.ForgeAnimationCapSeconds, 5.25), "animation cap 5.25s (#632, was 3.6s)")

	-- Marker: triangle wave from the bottom, period 1.8s.
	check(ForgeMath.markerPosition(0) == 0, "marker starts at bottom")
	check(approx(ForgeMath.markerPosition(0.45), 0.5), "marker mid-rise at quarter period")
	check(approx(ForgeMath.markerPosition(0.9), 1), "marker at top at half period")
	check(approx(ForgeMath.markerPosition(1.35), 0.5), "marker mid-fall at three-quarter period")
	check(approx(ForgeMath.markerPosition(1.8), 0), "marker back at bottom after one period")
	check(approx(ForgeMath.markerPosition(2.25), 0.5), "marker oscillates into the next period")
	check(ForgeMath.markerPosition(-1) == 0, "negative elapsed reads as start")
	check(ForgeMath.markerPosition(0 / 0) == 0, "NaN elapsed reads as start, never NaN out")

	-- Clock sync (#619): the displayed phase derives from the
	-- server-stamped start in replicated server time, so however
	-- long the start response took to arrive, the marker the player
	-- sees is the phase the server scores at that instant.
	check(approx(ForgeMath.elapsedSeconds(1000.3, 1000), 0.3), "elapsed is server-now minus server stamp")
	check(
		approx(ForgeMath.markerPositionAtServerTime(1000.3, 1000), ForgeMath.markerPosition(0.3)),
		"marker at receipt already shows 0.3s of travel, not the start"
	)
	check(
		approx(ForgeMath.markerPositionAtServerTime(1000.45, 1000), 0.5),
		"centre crossing shows at stamp + 0.45s regardless of receipt latency"
	)
	-- A strike sent on that visual centre and arriving 0.1s later is
	-- inside the 0.12s tolerance window ending at arrival.
	check(
		ForgeMath.evaluateStrike(0.55, 0.5).grade == "PERFECT",
		"synced visual centre + 0.1s transit still scores PERFECT"
	)
	check(ForgeMath.elapsedSeconds(999, 1000) == 0, "future stamp reads as 0 elapsed")
	check(ForgeMath.elapsedSeconds(0 / 0, 1000) == 0, "NaN server time reads as 0 elapsed")
	check(ForgeMath.elapsedSeconds(1000, 0 / 0) == 0, "NaN stamp reads as 0 elapsed")

	-- Bonus curve: max at centre, linear to 0 at the zone edge,
	-- 0 (never a penalty) outside.
	check(ForgeMath.bonusForDistance(0) == 5, "centre strike grants max +5 luck")
	check(approx(ForgeMath.bonusForDistance(0.045), 2.5), "halfway to edge grants half bonus")
	check(ForgeMath.bonusForDistance(0.09) == 0, "zone edge grants no bonus")
	check(ForgeMath.bonusForDistance(0.5) == 0, "outside zone grants no bonus and no penalty")
	check(ForgeMath.bonusForDistance(0 / 0) == 0, "NaN distance grants no bonus")

	-- Grades for immediate feedback.
	check(ForgeMath.gradeForDistance(0) == "PERFECT", "centre is PERFECT")
	check(ForgeMath.gradeForDistance(0.02) == "PERFECT", "perfect band edge is PERFECT")
	check(ForgeMath.gradeForDistance(0.05) == "GREAT", "great band edge is GREAT")
	check(ForgeMath.gradeForDistance(0.08) == "GOOD", "inside zone is GOOD")
	check(ForgeMath.gradeForDistance(0.09) == "MISS", "zone edge is MISS")
	check(ForgeMath.gradeForDistance(0.5) == "MISS", "outside zone is MISS")

	-- Server scoring: position comes from server elapsed time only.
	local scored = ForgeMath.evaluateStrike(0.45, 0.5)
	check(scored.grade == "PERFECT" and scored.luckBonusPoints == 5, "strike at centre time scores PERFECT +5")
	scored = ForgeMath.evaluateStrike(0, 0.85)
	check(scored.grade == "MISS" and scored.luckBonusPoints == 0, "strike far from zone scores MISS +0")
	-- Latency tolerance: at 0.54s the marker has passed the centre
	-- (position 0.6, outside the zone), but within the 0.12s window
	-- ending at arrival it crossed the centre, so it still scores.
	scored = ForgeMath.evaluateStrike(0.54, 0.5)
	check(scored.grade == "PERFECT", "latency window scores the closest approach")
	-- Beyond the tolerance the pass no longer counts: at 0.72s the
	-- window [0.60, 0.72] stays at position >= 0.667, outside.
	scored = ForgeMath.evaluateStrike(0.72, 0.5)
	check(scored.grade == "MISS" and scored.luckBonusPoints == 0, "past the latency window is a MISS")

	-- Zone centre draw stays where the whole zone fits.
	check(approx(ForgeMath.zoneCenterFor(0), 0.15), "zone centre min 0.15")
	check(approx(ForgeMath.zoneCenterFor(1), 0.85), "zone centre max 0.85")
	check(approx(ForgeMath.zoneCenterFor(0.5), 0.5), "zone centre mid draw 0.5")
	check(approx(ForgeMath.zoneCenterFor(0 / 0), 0.15), "NaN zone draw clamps to min")

	-- Anvil sequence: Common start, +1 tier per strike, stops
	-- exactly at the final tier; strikes = final index + 1.
	local sequence = ForgeMath.tierSequence(0)
	check(#sequence == 1 and sequence[1] == 0, "Common sequence is one Common strike")
	sequence = ForgeMath.tierSequence(3)
	check(#sequence == 4 and sequence[1] == 0 and sequence[4] == 3, "Epic sequence climbs Common->Epic")
	sequence = ForgeMath.tierSequence(8)
	check(#sequence == 9 and sequence[9] == 8, "Event Horizon sequence is 9 strikes")
	for index, tierIndex in ipairs(sequence) do
		check(tierIndex == index - 1, "sequence step " .. index .. " is exactly one tier up")
	end
	check(#ForgeMath.tierSequence(99) == 9, "over-range final tier clamps to Event Horizon")
	check(#ForgeMath.tierSequence(-2) == 1, "under-range final tier clamps to Common")

	-- Animation timing: base interval, shortened only to respect
	-- the total cap for top tiers.
	check(approx(ForgeMath.animationSeconds(0), 0.75), "Common animation 0.75s")
	check(approx(ForgeMath.animationSeconds(3), 3.0), "Epic animation 4 x 0.75s")
	check(approx(ForgeMath.strikeIntervalSeconds(8), 5.25 / 9), "Event Horizon interval capped to 5.25/9s")
	check(approx(ForgeMath.animationSeconds(8), 5.25), "Event Horizon animation capped at 5.25s")
	for tierIndex = 0, 8 do
		check(
			ForgeMath.animationSeconds(tierIndex) <= Config.ForgeAnimationCapSeconds + 1e-9,
			"animation within cap at tier " .. tierIndex
		)
	end

	-- Click-anywhere strike input (#632): click/tap/space strike,
	-- processed (HUD button / chat) input never does.
	check(ForgeMath.shouldStrike(false, "MouseButton1", "Unknown"), "mouse click anywhere strikes")
	check(ForgeMath.shouldStrike(false, "Touch", "Unknown"), "tap anywhere strikes")
	check(ForgeMath.shouldStrike(false, "Keyboard", "Space"), "space strikes")
	check(not ForgeMath.shouldStrike(true, "MouseButton1", "Unknown"), "HUD button click does not strike")
	check(not ForgeMath.shouldStrike(true, "Keyboard", "Space"), "processed space does not strike")
	check(not ForgeMath.shouldStrike(false, "MouseButton2", "Unknown"), "right click does not strike")
	check(not ForgeMath.shouldStrike(false, "Keyboard", "E"), "other keys do not strike")

	-- Hammer swing (#632): raised -> fast hit by phase 0.25 -> slow
	-- recover to raised by the end of the pause.
	check(approx(ForgeMath.hammerSwingRadians(0), -0.85), "swing starts raised")
	check(approx(ForgeMath.hammerSwingRadians(0.25), 0.45), "swing hits at phase 0.25")
	check(approx(ForgeMath.hammerSwingRadians(1), -0.85), "swing recovers to raised")
	check(ForgeMath.hammerSwingRadians(0.5) < 0.45, "swing is recovering mid-pause")
	check(approx(ForgeMath.hammerSwingRadians(0 / 0), -0.85), "NaN phase reads as raised")

	-- Anvil planet grows per tier, capped at the top tier.
	check(approx(ForgeMath.planetDiameterStuds(0), 0.9), "Common planet 0.9 studs")
	check(approx(ForgeMath.planetDiameterStuds(8), 0.9 + 8 * 0.18), "Event Horizon planet capped size")
	check(approx(ForgeMath.planetDiameterStuds(99), ForgeMath.planetDiameterStuds(8)), "planet size clamps")
	check(approx(ForgeMath.planetDiameterStuds(0 / 0), 0.9), "NaN tier reads as Common planet")

	-- Session-bound playback (#639): only the exact session created
	-- for the roll plays, and only once -- an ended session (death/
	-- reset, or finished timeout playback behind a retained
	-- outcome), a newer roll's session, no session, and an
	-- already-playing session all skip.
	check(ForgeMath.forgeSessionCanPlay(7, 7, false), "own session plays")
	check(not ForgeMath.forgeSessionCanPlay(7, nil, false), "ended session does not play (no replacement freeze)")
	check(not ForgeMath.forgeSessionCanPlay(7, 8, false), "newer roll's session does not play old outcome")
	check(not ForgeMath.forgeSessionCanPlay(nil, 7, false), "no session created does not play")
	check(not ForgeMath.forgeSessionCanPlay(nil, nil, false), "no session at all does not play")
	check(not ForgeMath.forgeSessionCanPlay(7, 7, true), "already playing does not replay retained timeout")

	-- Impact feedback (#725): chunks/sparks/pop grow with tier and
	-- stay hard-capped (pool bound), NaN/out-of-range clamp.
	local commonImpact = ForgeMath.impactProfile(0)
	local topImpact = ForgeMath.impactProfile(8)
	check(commonImpact.chunkCount == 6 and commonImpact.sparkCount == 8, "common impact burst is small")
	check(topImpact.chunkCount == 14 and topImpact.sparkCount == 32, "top impact burst hits the cap")
	check(
		topImpact.popScale > commonImpact.popScale and commonImpact.popScale > 1,
		"planet pop overshoots, more at top"
	)
	for tierIndex = 0, 8 do
		local profile = ForgeMath.impactProfile(tierIndex)
		check(profile.chunkCount <= 14 and profile.sparkCount <= 32, "impact capped at tier " .. tierIndex)
		check(
			profile.settleSeconds > 0 and profile.settleSeconds < ForgeMath.strikeIntervalSeconds(0),
			"impact settles inside a strike pause"
		)
	end
	check(ForgeMath.impactProfile(99).chunkCount == topImpact.chunkCount, "impact clamps high")
	check(ForgeMath.impactProfile(0 / 0).chunkCount == commonImpact.chunkCount, "NaN impact reads as Common")

	return checks
end

return run
