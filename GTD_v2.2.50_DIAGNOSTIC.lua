-- GTD v2.2.50 diagnostic wrapper for Madium
-- Downloads v2.2.50, fixes its swallowed compiler-error return value,
-- then runs it so the actual Luau compile error is shown instead of "nil".

local URL = "https://raw.githubusercontent.com/litvinovasez-eng/gtd-control-hub/main/GTD_Control_Hub_Delta_v2.2.50_PERFORMANCE_15FPS.lua"
local compiler = loadstring or load
if type(compiler) ~= "function" then
    error("GTD diagnostic: loadstring/load is unavailable")
end

local ok, source = pcall(function()
    return game:HttpGet(URL)
end)
if not ok or type(source) ~= "string" or #source < 1000 then
    error("GTD diagnostic: could not download v2.2.50: " .. tostring(source))
end

local oldBlock = [=[local compileOk, runPatchedLoader = pcall(compiler, patchedSource)
if not compileOk or type(runPatchedLoader) ~= "function" then
    error("GTD v2.2.50: patched loader compile failed: " .. tostring(runPatchedLoader))
end]=]

local newBlock = [=[local compileOk, runPatchedLoader, compileError = pcall(compiler, patchedSource)
if not compileOk then
    error("GTD v2.2.50: patched loader compiler threw: " .. tostring(runPatchedLoader))
end
if type(runPatchedLoader) ~= "function" then
    local detail = compileError or runPatchedLoader or "compiler returned no function"
    error("GTD v2.2.50: patched loader compile failed: " .. tostring(detail)
        .. " | source bytes=" .. tostring(#patchedSource))
end]=]

local first, last = string.find(source, oldBlock, 1, true)
if not first then
    error("GTD diagnostic: expected compiler block was not found in downloaded v2.2.50")
end
source = string.sub(source, 1, first - 1) .. newBlock .. string.sub(source, last + 1)

local run, compileError = compiler(source)
if type(run) ~= "function" then
    error("GTD diagnostic wrapper: outer compile failed: " .. tostring(compileError))
end
run()
