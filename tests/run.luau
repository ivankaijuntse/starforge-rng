--!strict
-- Headless test runner (Lune). Add a spec require + call per spec file;
-- a failed assert exits nonzero and fails CI.

local runConfigSpec = require("./config.spec")
local runContractsSpec = require("./contracts.spec")
local runOddsSpec = require("./odds.spec")
local runOrbitSpec = require("./orbit.spec")
local runHudSpec = require("./hud.spec")
local runPlotSpec = require("./plot.spec")
local runDataSpec = require("./data.spec")

local total = runConfigSpec()
	+ runContractsSpec()
	+ runOddsSpec()
	+ runOrbitSpec()
	+ runHudSpec()
	+ runPlotSpec()
	+ runDataSpec()
print(string.format("starforge tests: %d checks passed", total))
