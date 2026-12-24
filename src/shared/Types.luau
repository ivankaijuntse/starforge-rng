--!strict
-- Shared types. The full player-state schema lands in T2 (agent-board #408);
-- the scaffold only types the ping round-trip that proves the remotes contract.

export type PingRequest = {
	sentAt: number,
}

export type PingResponse = {
	serverTime: number,
	echo: number,
}

local Types = {}

return Types
