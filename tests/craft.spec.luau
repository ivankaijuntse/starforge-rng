--!strict
-- Shard crafting spec (agent-board #585): pure Craft against
-- Config.CraftCostByTier (DESIGN section 5 costs), the Types
-- validator, the HandlerCore reject/throttle/not-loaded paths, and
-- PanelMath Index craft fields. Runs headless under Lune; no
-- DataModel dependencies.

local Config = require("../src/shared/Config")
local Types = require("../src/shared/Types")
local Craft = require("../src/server/Craft")
local HandlerCore = require("../src/server/HandlerCore")
local PanelMath = require("../src/client/PanelMath")
local RollCore = require("../src/server/RollCore")

local function run(): number
	local checks = 0
	local function check(condition: boolean, message: string)
		assert(condition, message)
		checks += 1
	end
	local function craft(state: any, bodyId: string): Craft.CraftResult
		return Craft.craft(state, Config, bodyId, RollCore.autoSlot)
	end

	-- Validator: exact shape, bounded body id string, no amounts.
	check(Types.isCraftRequest({ bodyId = "solar-flare-star" }), "valid craft request accepted")
	check(not Types.isCraftRequest({ bodyId = "solar-flare-star", cost = 0 }), "client cost field rejected")
	check(not Types.isCraftRequest({ bodyId = "" }), "empty body id rejected")
	check(not Types.isCraftRequest({ bodyId = string.rep("x", 65) }), "oversized body id rejected")
	check(not Types.isCraftRequest({}), "empty craft request rejected")
	check(not Types.isCraftRequest("solar-flare-star"), "non-table craft request rejected")
	check(not Types.isCraftRequest(nil), "nil craft request rejected")

	-- Insufficient shards: refused, no mutation.
	local broke = Types.defaultPlayerState()
	broke.shards = 19
	local refused = craft(broke, "solar-flare-star")
	check(not refused.ok and refused.error == "InsufficientShards", "insufficient shards refused")
	check(broke.shards == 19 and broke.ownedBodies["solar-flare-star"] == nil, "refused craft does not mutate")
	check(broke.indexDiscoveries["solar-flare-star"] == nil, "refused craft sets no discovery")

	-- Exact balance crafts an Epic for 20: no mutation, discovery
	-- set, auto-slotted into a free slot.
	local buyer = Types.defaultPlayerState()
	buyer.shards = 20
	local crafted = craft(buyer, "solar-flare-star")
	check(crafted.ok and crafted.costPaid == 20 and crafted.slotted == true, "Epic crafts for 20 shards, slotted")
	check(buyer.shards == 0, "craft deducts shards")
	local owned = buyer.ownedBodies["solar-flare-star"]
	check(owned ~= nil and owned.bestMutation == "None" and owned.timesRolled == 0, "crafted body has no mutation")
	check(buyer.indexDiscoveries["solar-flare-star"] == true, "craft sets Index discovery")
	check(buyer.slottedBodyIds[1] == "solar-flare-star", "crafted body auto-slots")

	-- Owned bodies cannot be re-crafted; discovered-but-not-owned
	-- (post-prestige) bodies can.
	buyer.shards = 1_000
	local again = craft(buyer, "solar-flare-star")
	check(not again.ok and again.error == "AlreadyOwned", "owned body AlreadyOwned")
	check(buyer.shards == 1_000, "AlreadyOwned craft does not deduct")
	local prestiged = Types.defaultPlayerState()
	prestiged.shards = 60
	prestiged.indexDiscoveries["crimson-supergiant"] = true
	local recrafted = craft(prestiged, "crimson-supergiant")
	check(recrafted.ok and recrafted.costPaid == 60, "discovered-not-owned Legendary crafts for 60")

	-- DESIGN section 5 costs per tier; Event Horizon and Common
	-- bodies are not craftable; unknown ids are invalid.
	local rich = Types.defaultPlayerState()
	rich.shards = 5_000 + 800 + 200
	check(craft(rich, "neutron-star").costPaid == 200, "Mythic crafts for 200")
	check(craft(rich, "galaxy-core").costPaid == 800, "Cosmic crafts for 800")
	check(craft(rich, "micro-black-hole").costPaid == 5_000, "Singularity crafts for 5000")
	check(rich.shards == 0, "tier costs deduct exactly")
	rich.shards = 999_999
	local horizon = craft(rich, "event-horizon")
	check(not horizon.ok and horizon.error == "NotCraftable", "Event Horizon is not craftable")
	local common = craft(rich, "pebble-asteroid")
	check(not common.ok and common.error == "NotCraftable", "Common body is not craftable")
	local unknown = craft(rich, "free-body")
	check(not unknown.ok and unknown.error == "InvalidRequest", "unknown body InvalidRequest")
	check(rich.shards == 999_999, "rejected crafts do not deduct")

	-- Corrupt balances never craft.
	local nanState = Types.defaultPlayerState()
	nanState.shards = 0 / 0
	check(not craft(nanState, "solar-flare-star").ok, "NaN shards cannot craft")
	local infState = Types.defaultPlayerState()
	infState.shards = math.huge
	check(not craft(infState, "solar-flare-star").ok, "inf shards cannot craft")

	-- Auto-slot: full slots replace the weakest only when beaten.
	local full = Types.defaultPlayerState()
	full.shards = 20
	for _, bodyId in ipairs({
		"pebble-asteroid",
		"dust-comet",
		"ice-chunk",
		"rusty-meteoroid",
		"amber-moonlet",
		"verdant-planetoid",
	}) do
		full.ownedBodies[bodyId] = { bestMutation = "None", timesRolled = 1 }
		table.insert(full.slottedBodyIds, bodyId)
	end
	local slottedCraft = craft(full, "solar-flare-star")
	check(slottedCraft.ok and slottedCraft.slotted == true, "crafted Epic beats weakest slotted body")
	check(#full.slottedBodyIds == 6, "slot count stays at capacity")
	local strong = Types.defaultPlayerState()
	strong.shards = 20
	for _, bodyId in ipairs({
		"crimson-supergiant",
		"azure-hypergiant",
		"pulsar",
		"quasar-seed",
		"neutron-star",
		"white-dwarf-heart",
	}) do
		strong.ownedBodies[bodyId] = { bestMutation = "None", timesRolled = 1 }
		table.insert(strong.slottedBodyIds, bodyId)
	end
	local unslottedCraft = craft(strong, "solar-flare-star")
	check(unslottedCraft.ok and unslottedCraft.slotted == false, "crafted Epic does not displace stronger bodies")
	check(strong.ownedBodies["solar-flare-star"] ~= nil, "unslotted craft still grants the body")

	-- Handler: validation, not-loaded gate, throttle, success push.
	local states: { [string]: any } = {}
	local successCalls = 0
	local loaded = true
	local handler = HandlerCore.newCraftHandler({
		isCraftRequest = Types.isCraftRequest,
		isLoaded = function(_key: any)
			return loaded
		end,
		getState = function(key: any)
			return states[key]
		end,
		craft = function(state: any, bodyId: string)
			return craft(state, bodyId)
		end,
		onSuccess = function(_key: any)
			successCalls += 1
		end,
	})
	local function at(t: number): () -> number
		return function()
			return t
		end
	end
	local alice = Types.defaultPlayerState()
	alice.shards = 20
	states.alice = alice
	local bad = handler.invoke("alice", { bodyId = "solar-flare-star", amount = 0 }, 100, at(1000))
	check(not bad.ok and bad.error == "InvalidRequest" and alice.shards == 20, "handler rejects extra fields")
	local okCraft = handler.invoke("alice", { bodyId = "solar-flare-star" }, 101, at(1001))
	check(okCraft.ok == true and okCraft.costPaid == 20 and okCraft.slotted == true, "handler craft succeeds")
	check(alice.shards == 0 and successCalls == 1, "handler deducts and pushes once")
	local throttled = handler.invoke("alice", { bodyId = "frost-giant" }, 101.1, at(1001))
	check(not throttled.ok and throttled.error == "RateLimited", "handler throttles inside interval")
	loaded = false
	local notLoaded = handler.invoke("alice", { bodyId = "frost-giant" }, 102, at(1002))
	check(not notLoaded.ok and notLoaded.error == "NotLoaded", "not-loaded gate blocks craft")
	check(alice.ownedBodies["frost-giant"] == nil, "not-loaded craft does not mutate")
	loaded = true
	local ghost = handler.invoke("ghost", { bodyId = "frost-giant" }, 103, at(1003))
	check(not ghost.ok and ghost.error == "NotLoaded", "missing state is NotLoaded")

	-- Panel entries: craft cost/affordability from state + Config.
	local panelState = Types.defaultPlayerState()
	panelState.shards = 20
	local entries = PanelMath.indexEntries(panelState, Config, {})
	local byId: { [string]: PanelMath.IndexEntry } = {}
	for _, entry in ipairs(entries) do
		byId[entry.bodyId] = entry
	end
	check(byId["solar-flare-star"].craftCost == 20, "Epic entry shows 20 shard cost")
	check(byId["solar-flare-star"].craftAffordable, "Epic entry affordable at 20 shards")
	check(not byId["crimson-supergiant"].craftAffordable, "Legendary entry unaffordable at 20 shards")
	check(byId["event-horizon"].craftCost == nil, "Event Horizon entry has no craft cost")
	check(byId["pebble-asteroid"].craftCost == nil, "Common entry has no craft cost")
	local confirmText = PanelMath.craftConfirmText(byId["solar-flare-star"])
	check(confirmText ~= nil, "craftable entry has confirm text")
	check(string.find(confirmText :: string, "for 20 Shards", 1, true) ~= nil, "confirm text names the cost")
	check(PanelMath.craftConfirmText(byId["event-horizon"]) == nil, "uncraftable entry has no confirm text")
	panelState.ownedBodies["solar-flare-star"] = { bestMutation = "None", timesRolled = 0 }
	entries = PanelMath.indexEntries(panelState, Config, {})
	for _, entry in ipairs(entries) do
		byId[entry.bodyId] = entry
	end
	check(byId["solar-flare-star"].owned and byId["solar-flare-star"].craftCost == nil, "owned entry not craftable")

	return checks
end

return run
