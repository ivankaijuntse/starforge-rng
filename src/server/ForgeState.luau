--!strict
-- Server-owned forge-in-progress registry (agent-board #634): while a
-- player's timing slider is pending or the anvil animation lock is
-- running, sell/fuse are refused (ForgeInProgress) so a body cannot
-- be liquidated or consumed mid-reveal. RollService stamps the
-- expiry from its own gate clocks (slider window on start, the
-- max(cooldown, animation) lock on completion); the character
-- session in ForgeAnimation is the visual half of the same state.
-- Pure table + injected clock, no DataModel dependencies, so Lune
-- tests pin it headless. Keys are Player instances on the server and
-- plain values in tests (PlayerStates seam).

local expiries: { [any]: number } = {}

local ForgeState = {}

-- Mark `key` as forging until `untilAt` (server os.clock() time).
-- A later stamp replaces an earlier one (a fresh roll supersedes);
-- non-finite stamps are ignored so a corrupt clock cannot wedge a
-- player in the forging state forever.
function ForgeState.markUntil(key: any, untilAt: number)
	if untilAt ~= untilAt or untilAt == math.huge then
		return
	end
	expiries[key] = untilAt
end

function ForgeState.isForging(key: any, now: number): boolean
	local expiry = expiries[key]
	return expiry ~= nil and now < expiry
end

function ForgeState.clear(key: any)
	expiries[key] = nil
end

return ForgeState
