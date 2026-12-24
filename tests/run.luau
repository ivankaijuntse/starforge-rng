--!strict
-- Headless test runner (Lune). Add a spec require + call per spec file;
-- a failed assert exits nonzero and fails CI.

local runConfigSpec = require("./config.spec.luau")

local total = runConfigSpec()
print(string.format("starforge tests: %d checks passed", total))
