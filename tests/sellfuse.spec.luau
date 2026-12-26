--!strict
-- Sell / fuse spec (agent-board #634): pure shared SellFuse against
-- Config numbers (DESIGN section 5: sell = 180s of body income,
-- fuse 3 same-tier -> next tier, highest mutation carries, Cosmic
-- is the highest fuse input), the Types validators, the HandlerCore
-- reject/throttle/not-loaded/forge paths, ForgeState, and PanelMath
-- rows/preview. Runs headless under Lune; no DataModel dependencies.

local Config = require("../src/shared/Config")
local Types = require("../src/shared/Types")
local SellFuse = require("../src/shared/SellFuse")
local HandlerCore = require("../src/server/HandlerCore")
local ForgeState = require("../src/server/ForgeState")
local PanelMath = require("../src/client/PanelMath")

local function run(): number
	local checks = 0
	local function check(condition: boolean, message: string)
		assert(condition, message)
		checks += 1
	end
	local function approx(actual: number?, expected: number): boolean
		return actual ~= nil and math.abs(actual - expected) < 1e-9
	end
	local function own(state: any, bodyId: string, mutation: string?)
		state.ownedBodies[bodyId] = { bestMutation = mutation or "None", timesRolled = 1 }
		state.indexDiscoveries[bodyId] = true
	end

	-- Validators: exact shape, ids only, no forged amounts/results.
	check(Types.isSellRequest({ bodyId = "pebble-asteroid" }), "valid sell request accepted")
	check(not Types.isSellRequest({ bodyId = "pebble-asteroid", value = 999 }), "sell with forged value rejected")
	check(not Types.isSellRequest({ bodyId = "" }), "empty sell body id rejected")
	check(not Types.isSellRequest({}), "empty sell request rejected")
	check(not Types.isSellRequest("pebble-asteroid"), "non-table sell request rejected")
	check(
		Types.isFuseRequest({ bodyIds = { "pebble-asteroid", "dust-comet", "ice-chunk" } }),
		"valid fuse request accepted"
	)
	check(
		not Types.isFuseRequest({ bodyIds = { "pebble-asteroid", "dust-comet" } }),
		"two-body fuse request rejected"
	)
	check(
		not Types.isFuseRequest({ bodyIds = { "pebble-asteroid", "dust-comet", "ice-chunk", "rusty-meteoroid" } }),
		"four-body fuse request rejected"
	)
	check(
		not Types.isFuseRequest({
			bodyIds = { "pebble-asteroid", "dust-comet", "ice-chunk" },
			resultBodyId = "event-horizon",
		}),
		"fuse with forged result rejected"
	)
	check(
		not Types.isFuseRequest({ bodyIds = { "pebble-asteroid", "dust-comet", 42 } }),
		"fuse with non-string id rejected"
	)
	check(not Types.isFuseRequest({ bodyIds = "pebble-asteroid" }), "fuse with non-table ids rejected")
	check(not Types.isFuseRequest(nil), "nil fuse request rejected")

	-- Sell value formula: 180s of tier base x body x mutation income.
	check(approx(SellFuse.sellValue("pebble-asteroid", "None"), 144), "Common sell value 0.8 x 180")
	check(approx(SellFuse.sellValue("rusty-meteoroid", "VoidTouched"), 2700), "mutated sell value scales x10")
	check(approx(SellFuse.sellValue("ocean-world", "None"), 1440), "Rare sell value 8 x 180")
	check(approx(SellFuse.sellValue("event-horizon", "None"), 27_000_000), "Event Horizon sell value")
	check(SellFuse.sellValue("nope", "None") == nil, "unknown body has no sell value")
	-- Confirm gate: Rare+ or mutated; plain Common/Uncommon is one click.
	check(not SellFuse.needsSellConfirm("dust-comet", "None"), "plain Common needs no confirm")
	check(not SellFuse.needsSellConfirm("amber-moonlet", "None"), "plain Uncommon needs no confirm")
	check(SellFuse.needsSellConfirm("amber-moonlet", "Ringed"), "mutated Uncommon needs confirm")
	check(SellFuse.needsSellConfirm("ocean-world", "None"), "Rare needs confirm")
	check(SellFuse.needsSellConfirm("event-horizon", "None"), "Event Horizon needs confirm")

	-- Sell happy path + exactly once: credit once, body gone, Index
	-- discovery kept, lifetime totals untouched (liquidation is not
	-- earnings), duplicate request credits nothing.
	local seller = Types.defaultPlayerState()
	own(seller, "pebble-asteroid")
	own(seller, "ocean-world")
	own(seller, "amber-moonlet")
	seller.slottedBodyIds = { "pebble-asteroid", "ocean-world" }
	local preview = SellFuse.sellPreview(seller, "ocean-world")
	check(preview.ok and approx(preview.value, 1440) and preview.needsConfirm == true, "sell preview value+confirm")
	local sold = SellFuse.applySell(seller, "ocean-world", { slotCapacity = 2 })
	check(sold.ok and approx(sold.value, 1440), "sell succeeds at previewed value")
	check(seller.stardust == 1440, "sell credits balance")
	check(seller.lifetime.stardustThisRun == 0 and seller.lifetime.stardustAllTime == 0, "sell skips lifetime totals")
	check(seller.ownedBodies["ocean-world"] == nil, "sold body removed")
	check(seller.indexDiscoveries["ocean-world"] == true, "Index discovery kept after sell")
	check(
		#seller.slottedBodyIds == 2 and seller.slottedBodyIds[2] == "amber-moonlet",
		"freed orbit slot backfilled with strongest spare"
	)
	check(sold.backfilledBodyIds ~= nil and sold.backfilledBodyIds[1] == "amber-moonlet", "backfill reported")
	local duplicate = SellFuse.applySell(seller, "ocean-world", { slotCapacity = 2 })
	check(not duplicate.ok and duplicate.error == "NotOwned", "duplicate sell rejected NotOwned")
	check(seller.stardust == 1440, "duplicate sell credits nothing")

	-- Sell rejects: unowned, unknown, forging, corrupt balance.
	local unowned = SellFuse.applySell(seller, "ember-world")
	check(not unowned.ok and unowned.error == "NotOwned", "unowned sell rejected")
	local unknown = SellFuse.applySell(seller, "free-body")
	check(not unknown.ok and unknown.error == "InvalidRequest", "unknown sell rejected")
	local forging = SellFuse.applySell(seller, "pebble-asteroid", { forging = true })
	check(not forging.ok and forging.error == "ForgeInProgress", "sell during forge rejected")
	check(seller.ownedBodies["pebble-asteroid"] ~= nil and seller.stardust == 1440, "forge sell does not mutate")
	local corrupt = Types.defaultPlayerState()
	own(corrupt, "pebble-asteroid")
	corrupt.stardust = 0 / 0
	check(not SellFuse.applySell(corrupt, "pebble-asteroid").ok, "NaN balance cannot sell")
	check(corrupt.ownedBodies["pebble-asteroid"] ~= nil, "corrupt sell does not mutate")

	-- Fuse happy path: 3 Commons -> first unowned Uncommon, highest
	-- mutation carries, inputs consumed, result discovered + slotted.
	local fuser = Types.defaultPlayerState()
	own(fuser, "pebble-asteroid")
	own(fuser, "dust-comet", "Binary")
	own(fuser, "ice-chunk", "Ringed")
	own(fuser, "ocean-world")
	fuser.slottedBodyIds = { "pebble-asteroid", "dust-comet" }
	local fusePreview = SellFuse.fusePreview(fuser, { "pebble-asteroid", "dust-comet", "ice-chunk" })
	check(fusePreview.ok and fusePreview.resultBodyId == "amber-moonlet", "fuse preview first unowned next tier")
	check(fusePreview.resultTier == "Uncommon" and fusePreview.mutation == "Binary", "highest mutation carries")
	check(fusePreview.alreadyOwned == false, "fuse preview new body")
	local fused = SellFuse.applyFuse(fuser, { "pebble-asteroid", "dust-comet", "ice-chunk" }, { slotCapacity = 2 })
	check(fused.ok and fused.resultBodyId == "amber-moonlet" and fused.slotted == true, "fuse grants + slots result")
	local amber = fuser.ownedBodies["amber-moonlet"]
	check(amber ~= nil and amber.bestMutation == "Binary" and amber.timesRolled == 0, "fused body carries mutation")
	check(
		fuser.ownedBodies["pebble-asteroid"] == nil
			and fuser.ownedBodies["dust-comet"] == nil
			and fuser.ownedBodies["ice-chunk"] == nil,
		"fuse consumes all three inputs"
	)
	check(fuser.indexDiscoveries["amber-moonlet"] == true, "fuse sets Index discovery")
	check(fuser.mutationDiscoveries.Binary == true, "fuse sets mutation discovery")
	check(
		#fuser.slottedBodyIds == 2
			and fuser.slottedBodyIds[1] == "amber-moonlet"
			and fuser.slottedBodyIds[2] == "ocean-world",
		"fuse result slotted, freed slot backfilled"
	)
	local fusedAgain = SellFuse.applyFuse(fuser, { "pebble-asteroid", "dust-comet", "ice-chunk" }, { slotCapacity = 2 })
	check(not fusedAgain.ok and fusedAgain.error == "NotOwned", "duplicate fuse rejected, grants nothing")

	-- Fuse result selection skips owned next-tier bodies.
	local skipper = Types.defaultPlayerState()
	own(skipper, "pebble-asteroid")
	own(skipper, "dust-comet")
	own(skipper, "ice-chunk")
	own(skipper, "amber-moonlet")
	local skipPreview = SellFuse.fusePreview(skipper, { "pebble-asteroid", "dust-comet", "ice-chunk" })
	check(skipPreview.resultBodyId == "verdant-planetoid", "fuse result skips owned bodies")

	-- All next-tier owned: strongest input's roster position, then
	-- mutation upgrade or duplicate conversion (salvage + shards).
	local upgrader = Types.defaultPlayerState()
	own(upgrader, "pebble-asteroid")
	own(upgrader, "dust-comet")
	own(upgrader, "rusty-meteoroid", "Ringed")
	for _, bodyId in ipairs({ "amber-moonlet", "verdant-planetoid", "twin-pebbles", "crystal-asteroid" }) do
		own(upgrader, bodyId)
	end
	local upgradePreview = SellFuse.fusePreview(upgrader, { "pebble-asteroid", "dust-comet", "rusty-meteoroid" })
	check(upgradePreview.resultBodyId == "crystal-asteroid", "all-owned fuse picks strongest position")
	check(upgradePreview.alreadyOwned == true and upgradePreview.mutationUpgrade == true, "fuse mutation upgrade preview")
	local upgraded = SellFuse.applyFuse(upgrader, { "pebble-asteroid", "dust-comet", "rusty-meteoroid" })
	check(upgraded.ok and upgraded.mutationUpgrade == true, "fuse mutation upgrade applies")
	check(upgrader.ownedBodies["crystal-asteroid"].bestMutation == "Ringed", "owned result mutation upgraded")
	check(upgrader.stardust == 0 and upgrader.shards == 0, "mutation upgrade pays no salvage")

	local converter = Types.defaultPlayerState()
	for _, bodyId in ipairs({ "solar-flare-star", "frost-giant", "golden-dwarf" }) do
		own(converter, bodyId)
	end
	for _, bodyId in ipairs({ "crimson-supergiant", "azure-hypergiant", "pulsar", "quasar-seed" }) do
		own(converter, bodyId)
	end
	local convertPreview = SellFuse.fusePreview(converter, { "solar-flare-star", "frost-giant", "golden-dwarf" })
	check(convertPreview.resultBodyId == "quasar-seed", "Epic fuse all-owned picks strongest position")
	check(approx(convertPreview.salvageStardust, 540), "duplicate fuse salvage 3 x 180 income")
	check(convertPreview.shardsGained == 3, "duplicate fuse grants Legendary shards")
	local converted = SellFuse.applyFuse(converter, { "solar-flare-star", "frost-giant", "golden-dwarf" })
	check(converted.ok and converter.stardust == 540 and converter.shards == 3, "duplicate fuse credits salvage+shards")
	check(converter.lifetime.stardustThisRun == 0, "fuse salvage skips lifetime totals")

	-- Highest reachable fuse: 3 Cosmic -> Singularity. Above that
	-- the cap refuses (Event Horizon is never minted).
	local cosmic = Types.defaultPlayerState()
	for _, bodyId in ipairs({ "galaxy-core", "nebula-mother", "void-leviathan" }) do
		own(cosmic, bodyId)
	end
	local cosmicPreview = SellFuse.fusePreview(cosmic, { "galaxy-core", "nebula-mother", "void-leviathan" })
	check(cosmicPreview.ok and cosmicPreview.resultBodyId == "micro-black-hole", "Cosmic fuses to Singularity")
	local top = Types.defaultPlayerState()
	own(top, "micro-black-hole")
	own(top, "kerr-singularity")
	own(top, "event-horizon")
	local topPreview = SellFuse.fusePreview(top, { "event-horizon", "event-horizon", "event-horizon" })
	check(not topPreview.ok and topPreview.error == "TopTier", "Event Horizon cannot fuse up")
	local singularityPreview = SellFuse.fusePreview(top, { "micro-black-hole", "kerr-singularity", "micro-black-hole" })
	check(not singularityPreview.ok and singularityPreview.error == "TopTier", "Singularity cannot fuse up")

	-- Fuse rejects: wrong count, mixed tiers, duplicates, unowned,
	-- unknown, forging -- none mutate.
	local rejecter = Types.defaultPlayerState()
	own(rejecter, "pebble-asteroid")
	own(rejecter, "dust-comet")
	own(rejecter, "amber-moonlet")
	local function fuseError(bodyIds: { string }): string?
		return SellFuse.fusePreview(rejecter, bodyIds).error
	end
	check(fuseError({ "pebble-asteroid", "dust-comet" }) == "InvalidFuse", "two-body fuse rejected")
	check(
		fuseError({ "pebble-asteroid", "dust-comet", "amber-moonlet", "ice-chunk" }) == "InvalidFuse",
		"four-body fuse rejected"
	)
	check(fuseError({ "pebble-asteroid", "dust-comet", "amber-moonlet" }) == "InvalidFuse", "mixed-tier fuse rejected")
	check(fuseError({ "pebble-asteroid", "pebble-asteroid", "dust-comet" }) == "InvalidFuse", "duplicate fuse rejected")
	check(fuseError({ "pebble-asteroid", "dust-comet", "ice-chunk" }) == "NotOwned", "unowned fuse input rejected")
	check(fuseError({ "pebble-asteroid", "dust-comet", "free-body" }) == "InvalidRequest", "unknown fuse input rejected")
	own(rejecter, "ice-chunk")
	local forgeFuse = SellFuse.applyFuse(rejecter, { "pebble-asteroid", "dust-comet", "ice-chunk" }, { forging = true })
	check(not forgeFuse.ok and forgeFuse.error == "ForgeInProgress", "fuse during forge rejected")
	check(rejecter.ownedBodies["pebble-asteroid"] ~= nil, "rejected fuses do not mutate")

	-- ForgeState: expiry window, clear, corrupt stamps ignored.
	ForgeState.markUntil("alice", 110)
	check(ForgeState.isForging("alice", 109), "forging inside window")
	check(not ForgeState.isForging("alice", 110), "forge window ends at expiry")
	ForgeState.markUntil("alice", 0 / 0)
	check(ForgeState.isForging("alice", 109), "NaN stamp does not clear forge state")
	ForgeState.clear("alice")
	check(not ForgeState.isForging("alice", 109), "clear ends forge state")
	check(not ForgeState.isForging("nobody", 0), "unknown key not forging")

	-- Handlers: validation, loaded gate, forge gate, throttle,
	-- success push -- the Craft handler pattern.
	local states: { [string]: any } = {}
	local successCalls = 0
	local loaded = true
	local forgingNow = false
	local function at(t: number): () -> number
		return function()
			return t
		end
	end
	local sellHandler = HandlerCore.newSellHandler({
		isSellRequest = Types.isSellRequest,
		isLoaded = function(_key: any)
			return loaded
		end,
		isForging = function(_key: any, _now: number)
			return forgingNow
		end,
		getState = function(key: any)
			return states[key]
		end,
		sell = function(state: any, bodyId: string)
			return SellFuse.applySell(state, bodyId, { slotCapacity = 6 })
		end,
		onSuccess = function(_key: any)
			successCalls += 1
		end,
	})
	local alice = Types.defaultPlayerState()
	own(alice, "pebble-asteroid")
	own(alice, "dust-comet")
	states.alice = alice
	local forged = sellHandler.invoke("alice", { bodyId = "pebble-asteroid", value = 999 }, 100, at(1000))
	check(not forged.ok and forged.error == "InvalidRequest" and alice.stardust == 0, "handler rejects forged value")
	forgingNow = true
	local forgeBlocked = sellHandler.invoke("alice", { bodyId = "pebble-asteroid" }, 101, at(1001))
	check(not forgeBlocked.ok and forgeBlocked.error == "ForgeInProgress", "handler blocks sell mid-forge")
	check(alice.ownedBodies["pebble-asteroid"] ~= nil, "forge-blocked sell does not mutate")
	forgingNow = false
	local okSell = sellHandler.invoke("alice", { bodyId = "pebble-asteroid" }, 102, at(1002))
	check(okSell.ok == true and approx(okSell.value, 144), "handler sell succeeds")
	check(alice.stardust == 144 and successCalls == 1, "handler credits and pushes once")
	local throttled = sellHandler.invoke("alice", { bodyId = "dust-comet" }, 102.5, at(1002))
	check(not throttled.ok and throttled.error == "RateLimited", "sell handler throttles inside 1s")
	loaded = false
	local notLoaded = sellHandler.invoke("alice", { bodyId = "dust-comet" }, 104, at(1004))
	check(not notLoaded.ok and notLoaded.error == "NotLoaded", "not-loaded gate blocks sell")
	check(alice.ownedBodies["dust-comet"] ~= nil, "not-loaded sell does not mutate")
	loaded = true

	local fuseHandler = HandlerCore.newFuseHandler({
		isFuseRequest = Types.isFuseRequest,
		isLoaded = function(_key: any)
			return loaded
		end,
		isForging = function(_key: any, _now: number)
			return forgingNow
		end,
		getState = function(key: any)
			return states[key]
		end,
		fuse = function(state: any, bodyIds: { string })
			return SellFuse.applyFuse(state, bodyIds, { slotCapacity = 6 })
		end,
		onSuccess = function(_key: any)
			successCalls += 1
		end,
	})
	local bob = Types.defaultPlayerState()
	own(bob, "pebble-asteroid")
	own(bob, "dust-comet")
	own(bob, "ice-chunk")
	states.bob = bob
	local forgedFuse = fuseHandler.invoke("bob", {
		bodyIds = { "pebble-asteroid", "dust-comet", "ice-chunk" },
		resultBodyId = "event-horizon",
	}, 200, at(2000))
	check(not forgedFuse.ok and forgedFuse.error == "InvalidRequest", "handler rejects forged fuse result")
	local okFuse = fuseHandler.invoke("bob", { bodyIds = { "pebble-asteroid", "dust-comet", "ice-chunk" } }, 201, at(2001))
	check(okFuse.ok == true and okFuse.resultBodyId == "amber-moonlet", "handler fuse succeeds")
	check(bob.ownedBodies["amber-moonlet"] ~= nil and successCalls == 2, "handler fuse grants and pushes once")
	local fuseThrottled =
		fuseHandler.invoke("bob", { bodyIds = { "pebble-asteroid", "dust-comet", "ice-chunk" } }, 201.5, at(2001))
	check(not fuseThrottled.ok and fuseThrottled.error == "RateLimited", "fuse handler throttles inside 1s")

	-- PanelMath rows + preview text agree with the server math.
	local panelState = Types.defaultPlayerState()
	own(panelState, "dust-comet")
	own(panelState, "ocean-world", "Ringed")
	own(panelState, "pebble-asteroid")
	own(panelState, "ice-chunk")
	panelState.slottedBodyIds = { "ocean-world" }
	local rows = PanelMath.sellFuseRows(panelState, Config)
	check(#rows == 4 and rows[1].bodyId == "pebble-asteroid", "panel rows owned bodies in Config order")
	local rowById: { [string]: PanelMath.SellFuseRow } = {}
	for _, row in ipairs(rows) do
		rowById[row.bodyId] = row
	end
	check(approx(rowById["dust-comet"].sellValue, 180), "panel sell value matches formula")
	check(approx(rowById["ocean-world"].sellValue, 2880), "panel mutated sell value 8 x2 x180")
	check(rowById["ocean-world"].needsConfirm and rowById["ocean-world"].slotted, "panel confirm + orbit flags")
	check(not rowById["dust-comet"].needsConfirm, "panel plain Common no confirm")
	local panelPreview = PanelMath.fusePreview(panelState, { "pebble-asteroid", "dust-comet", "ice-chunk" })
	check(panelPreview.ok and panelPreview.resultBodyId == "amber-moonlet", "panel fuse preview matches server")
	local previewText = PanelMath.fusePreviewText(panelPreview, "Amber Moonlet", "Uncommon", tostring)
	check(
		previewText ~= nil and string.find(previewText :: string, "Amber Moonlet", 1, true) ~= nil,
		"preview text names result"
	)
	local confirmText = PanelMath.sellConfirmText(rowById["ocean-world"], "2,880")
	check(string.find(confirmText, "for 2,880 Stardust", 1, true) ~= nil, "sell confirm text names value")

	return checks
end

return run
