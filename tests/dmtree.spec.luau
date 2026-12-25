--!strict
-- Dark Matter tree purchase spec (agent-board #584): pure DmTree
-- purchase against Config.DmTree (DESIGN section 8 costs, total 18),
-- the Types validator, the HandlerCore reject/throttle/not-loaded
-- paths, and PanelMath rows incl. the unspent-multiplier tradeoff.
-- Runs headless under Lune; no DataModel dependencies.

local Config = require("../src/shared/Config")
local Types = require("../src/shared/Types")
local DmTree = require("../src/server/DmTree")
local HandlerCore = require("../src/server/HandlerCore")
local PanelMath = require("../src/client/PanelMath")

local function run(): number
	local checks = 0
	local function check(condition: boolean, message: string)
		assert(condition, message)
		checks += 1
	end
	local function approx(actual: number, expected: number): boolean
		return math.abs(actual - expected) < 1e-9
	end

	-- Validator: exact shape, known node only, no client amounts.
	check(Types.isDmTreePurchaseRequest({ node = "LuckPlus2" }), "valid DM request accepted")
	check(not Types.isDmTreePurchaseRequest({ node = "FreeRolls" }), "unknown node rejected")
	-- Removed in #607: the old auto-roll node is no longer purchasable.
	check(not Types.isDmTreePurchaseRequest({ node = "AutoRollStart" }), "removed node rejected")
	check(not Types.isDmTreePurchaseRequest({ node = "LuckPlus2", cost = 0 }), "client cost field rejected")
	check(not Types.isDmTreePurchaseRequest({}), "empty DM request rejected")
	check(not Types.isDmTreePurchaseRequest("LuckPlus2"), "non-table DM request rejected")
	check(not Types.isDmTreePurchaseRequest(nil), "nil DM request rejected")

	-- Insufficient DM: refused, no mutation.
	local broke = Types.defaultPlayerState()
	broke.darkMatter = 1
	local refused = DmTree.purchase(broke, Config, "LuckPlus2")
	check(not refused.ok and refused.error == "InsufficientDarkMatter", "insufficient DM refused")
	check(broke.darkMatter == 1 and (broke.dmTree.LuckPlus2 or 0) == 0, "refused purchase does not mutate")

	-- Exact balance buys rank 1; second rank costs the same 2 DM.
	local buyer = Types.defaultPlayerState()
	buyer.darkMatter = 4
	local first = DmTree.purchase(buyer, Config, "LuckPlus2")
	check(first.ok and first.costPaid == 2 and first.newRank == 1, "LuckPlus2 rank 1 costs 2 DM")
	check(buyer.darkMatter == 2 and buyer.dmTree.LuckPlus2 == 1, "purchase deducts and ranks up")
	local second = DmTree.purchase(buyer, Config, "LuckPlus2")
	check(second.ok and second.newRank == 2 and buyer.darkMatter == 0, "LuckPlus2 rank 2 costs 2 DM")
	buyer.darkMatter = 99
	local maxed = DmTree.purchase(buyer, Config, "LuckPlus2")
	check(not maxed.ok and maxed.error == "MaxLevel", "rank cap enforced")
	check(buyer.darkMatter == 99, "MaxLevel purchase does not deduct")

	-- Unknown node / corrupt balances never buy.
	local invalid = DmTree.purchase(buyer, Config, "FreeRolls" :: any)
	check(not invalid.ok and invalid.error == "InvalidRequest", "unknown node InvalidRequest")
	check(not DmTree.isNode("FreeRolls") and DmTree.isNode("EpicPity40"), "isNode knows the six nodes")
	check(not DmTree.isNode("AutoRollStart"), "removed node is not a node")
	local nanState = Types.defaultPlayerState()
	nanState.darkMatter = 0 / 0
	check(not DmTree.purchase(nanState, Config, "StartSlots8").ok, "NaN DM cannot buy")
	local infState = Types.defaultPlayerState()
	infState.darkMatter = math.huge
	check(not DmTree.purchase(infState, Config, "StartSlots8").ok, "inf DM cannot buy")

	-- Buying the whole tree costs exactly the DESIGN total, 18 DM.
	local rich = Types.defaultPlayerState()
	rich.darkMatter = 18
	for _, node in ipairs(Config.DmTree) do
		for _ = 1, node.maxRank do
			local result = DmTree.purchase(rich, Config, node.id :: any)
			check(result.ok, "buying " .. node.id .. " succeeds with 18 DM")
		end
	end
	check(rich.darkMatter == 0, "full DM tree costs exactly 18 DM")

	-- Handler: validation, not-loaded gate, throttle, success push.
	local states: { [string]: any } = {}
	local successCalls = 0
	local loaded = true
	local handler = HandlerCore.newDmTreeHandler({
		isDmTreePurchaseRequest = Types.isDmTreePurchaseRequest,
		isLoaded = function(_key: any)
			return loaded
		end,
		getState = function(key: any)
			return states[key]
		end,
		purchase = function(state: any, node: string)
			return DmTree.purchase(state, Config, node :: any)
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
	alice.darkMatter = 5
	states.alice = alice
	local bad = handler.invoke("alice", { node = "LuckPlus2", amount = 0 }, 100, at(1000))
	check(not bad.ok and bad.error == "InvalidRequest" and alice.darkMatter == 5, "handler rejects extra fields")
	local bought = handler.invoke("alice", { node = "EpicPity40" }, 101, at(1001))
	check(bought.ok == true and bought.newRank == 1 and bought.costPaid == 3, "handler purchase succeeds")
	check(alice.darkMatter == 2 and successCalls == 1, "handler deducts and pushes once")
	local throttled = handler.invoke("alice", { node = "StartSlots8" }, 101.1, at(1001))
	check(not throttled.ok and throttled.error == "RateLimited", "handler throttles inside interval")
	loaded = false
	local notLoaded = handler.invoke("alice", { node = "StartSlots8" }, 102, at(1002))
	check(not notLoaded.ok and notLoaded.error == "NotLoaded", "not-loaded gate blocks purchase")
	check(alice.darkMatter == 2 and (alice.dmTree.StartSlots8 or 0) == 0, "not-loaded purchase does not mutate")
	loaded = true
	local ghost = handler.invoke("ghost", { node = "StartSlots8" }, 103, at(1003))
	check(not ghost.ok and ghost.error == "NotLoaded", "missing state is NotLoaded")

	-- Panel rows: Config order, affordability, multiplier tradeoff.
	local panelState = Types.defaultPlayerState()
	panelState.darkMatter = 5
	local rows = PanelMath.dmTreeRows(panelState, Config)
	check(#rows == 7, "one DM row per node")
	check(rows[1].node == "StartSlots8" and rows[1].cost == 1 and rows[1].affordable, "first row StartSlots8 1 DM")
	check(rows[7].node == "SlotAndTelescopeStart" and rows[7].cost == 5, "last row costs 5 DM")
	check(approx(rows[1].multiplierBefore, 1.2 ^ 5), "unspent multiplier x1.2 per DM")
	check(approx(rows[1].multiplierAfter, 1.2 ^ 4), "spending 1 DM drops multiplier a step")
	-- Armed confirm text (#599): exact tradeoff, shown on first click.
	local confirmText = PanelMath.dmConfirmText(rows[1])
	check(confirmText ~= nil, "affordable row has confirm text")
	check(string.find(confirmText :: string, "spend 1 DM", 1, true) ~= nil, "confirm text names the DM spent")
	check(
		string.find(confirmText :: string, "Income x2.49 -> x2.07", 1, true) ~= nil,
		"confirm text shows multiplier before -> after"
	)
	panelState.dmTree.StartSlots8 = 1
	panelState.darkMatter = 0
	rows = PanelMath.dmTreeRows(panelState, Config)
	check(rows[1].cost == nil and not rows[1].affordable, "maxed row has no cost")
	check(PanelMath.dmConfirmText(rows[1]) == nil, "maxed row has no confirm text")
	check(rows[2].cost == 2 and not rows[2].affordable, "unaffordable row flagged")
	check(approx(rows[2].multiplierAfter, rows[2].multiplierBefore), "unaffordable tradeoff is flat")

	return checks
end

return run
