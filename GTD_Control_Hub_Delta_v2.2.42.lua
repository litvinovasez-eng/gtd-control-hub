--[[
    GTD CONTROL HUB • DELTA v2.2.42
    Survival integration isolated in its own function to avoid adding
    dozens of locals to the already large main hub chunk.
    Compiler diagnostics preserve loadstring's second return value.
]]

local compiler = loadstring or load
if type(compiler) ~= "function" then
    error("GTD v2.2.42: executor compiler unavailable")
end

local function http(url)
    local ok, result = pcall(function()
        return game:HttpGet(url)
    end)
    if not ok or type(result) ~= "string" or result == "" then
        error("GTD v2.2.42: download failed: " .. tostring(result))
    end
    return result
end

local function replaceExactlyOnce(text, oldText, newText, label)
    local first, last = string.find(text, oldText, 1, true)
    if not first then
        error("GTD v2.2.42: missing patch anchor: " .. label)
    end
    if string.find(text, oldText, last + 1, true) then
        error("GTD v2.2.42: ambiguous patch anchor: " .. label)
    end
    return string.sub(text, 1, first - 1)
        .. newText
        .. string.sub(text, last + 1)
end

local repo = "https://raw.githubusercontent.com/litvinovasez-eng/gtd-control-hub/main/"
local loaderSource = http(repo .. "GTD_Control_Hub_Delta_v2.2.37.lua")
local survivalSource = http(repo .. "GTD_Control_Hub_Delta_v2.2.40_Survival%20(1).lua")

-- Extract the existing Survival patch from the v2.2.40 integration source.
local patchOpen = "local survivalPatch = [=====["
local patchStart = string.find(survivalSource, patchOpen, 1, true)
if not patchStart then
    error("GTD v2.2.42: Survival patch declaration not found")
end

local contentStart = patchStart + #patchOpen
local patchEnd = string.find(survivalSource, "]=====]", contentStart, true)
if not patchEnd then
    error("GTD v2.2.42: Survival patch terminator not found")
end

local survivalPatch = string.sub(survivalSource, contentStart, patchEnd - 1)

-- Run the Survival page in a separate function scope. Its local variables
-- no longer consume registers in the large main Control Hub chunk.
local pageAssignment = [=[
survivalPageSource = "(function(State, Theme, Workspace, HttpService, LocalPlayer, Gui, createPage, pageTitle, card, label, createToggle, secondaryButton, setStatus)\n"
    .. survivalPageSource
    .. "\nend)(State, Theme, Workspace, HttpService, LocalPlayer, Gui, createPage, pageTitle, card, label, createToggle, secondaryButton, setStatus)"
]=]

local pageAssignAnchor = "source = plainReplace(source,\n    \"-- Minimize, close, drag and page controls.\",\n    survivalPageSource .. \"\\n-- Minimize, close, drag and page controls.\",\n    \"Survival page and escape worker\", 1)"
local pageAssignReplacement = pageAssignment .. "\n\n" .. pageAssignAnchor
survivalPatch = replaceExactlyOnce(
    survivalPatch,
    pageAssignAnchor,
    pageAssignReplacement,
    "Survival function-scope wrapper"
)

-- Preserve the real error returned by loadstring instead of printing nil.
local oldCompileBlock = [=[
local compiled, runBase = pcall(compile, source)
if not compiled or type(runBase) ~= "function" then
    error("GTD Control Hub v2.2.37: patched source compile failed: " .. tostring(runBase))
end
]=]

local newCompileBlock = [=[
local compiled, runBase, compileError = pcall(compile, source)
if not compiled then
    error("GTD Control Hub v2.2.42: base compiler raised: " .. tostring(runBase))
end
if type(runBase) ~= "function" then
    error("GTD Control Hub v2.2.42: base source compile failed: "
        .. tostring(compileError or runBase or "compiler returned no result"))
end
]=]

loaderSource = replaceExactlyOnce(
    loaderSource,
    oldCompileBlock,
    newCompileBlock,
    "base compiler diagnostics"
)

-- Inject the revised Survival patch immediately before v2.2.37 compiles
-- the transformed base source.
local compileAnchor = "local compile = loadstring or load"
local compileStart, compileEnd = string.find(loaderSource, compileAnchor, 1, true)
if not compileStart then
    error("GTD v2.2.42: v2.2.37 compile anchor not found")
end
if string.find(loaderSource, compileAnchor, compileEnd + 1, true) then
    error("GTD v2.2.42: v2.2.37 compile anchor is ambiguous")
end

local patchedLoader = string.sub(loaderSource, 1, compileStart - 1)
    .. survivalPatch .. "\n"
    .. string.sub(loaderSource, compileStart)

patchedLoader = patchedLoader:gsub("2%.2%.37", "2.2.42")

local compiled, runLoader, compileError = pcall(compiler, patchedLoader)
if not compiled then
    error("GTD v2.2.42: integrated loader compiler raised: " .. tostring(runLoader))
end
if type(runLoader) ~= "function" then
    error("GTD v2.2.42: integrated loader compile failed: "
        .. tostring(compileError or runLoader or "compiler returned no result"))
end

runLoader()
print("[GTD Control Hub v2.2.42] Control Hub + isolated Survival tab loaded.")
