--[[
    GTD CONTROL HUB • DELTA v2.2.41
    FIXED: direct v2.2.37 base loader + integrated Survival tab.
    Avoids the broken gtd239.lua wrapper.
]]

local compiler = loadstring or load
if type(compiler) ~= "function" then
    error("GTD v2.2.41: executor compiler unavailable")
end

local function http(url)
    local ok, result = pcall(function()
        return game:HttpGet(url)
    end)
    if not ok or type(result) ~= "string" or result == "" then
        error("GTD v2.2.41: download failed: " .. tostring(result))
    end
    return result
end

local repo = "https://raw.githubusercontent.com/litvinovasez-eng/gtd-control-hub/main/"
local loaderSource = http(repo .. "GTD_Control_Hub_Delta_v2.2.37.lua")
local survivalSource = http(repo .. "GTD_Control_Hub_Delta_v2.2.40_Survival%20(1).lua")

-- Extract the Survival patch from the existing integration file.
local patchOpen = "local survivalPatch = [=====["
local patchStart = string.find(survivalSource, patchOpen, 1, true)
if not patchStart then
    error("GTD v2.2.41: Survival patch declaration not found")
end

local contentStart = patchStart + #patchOpen
local patchEnd = string.find(survivalSource, "]=====]", contentStart, true)
if not patchEnd then
    error("GTD v2.2.41: Survival patch terminator not found")
end

local survivalPatch = string.sub(survivalSource, contentStart, patchEnd - 1)

-- Insert the patch into v2.2.37 immediately before its compile step.
local compileAnchor = "local compile = loadstring or load"
local compileStart, compileEnd = string.find(loaderSource, compileAnchor, 1, true)
if not compileStart then
    error("GTD v2.2.41: v2.2.37 compile anchor not found")
end
if string.find(loaderSource, compileAnchor, compileEnd + 1, true) then
    error("GTD v2.2.41: v2.2.37 compile anchor is ambiguous")
end

local patchedLoader = string.sub(loaderSource, 1, compileStart - 1)
    .. survivalPatch .. "\n"
    .. string.sub(loaderSource, compileStart)

patchedLoader = patchedLoader:gsub("2%.2%.37", "2.2.41")

local compiled, runBase = pcall(compiler, patchedLoader)
if not compiled or type(runBase) ~= "function" then
    error("GTD v2.2.41: integrated loader compile failed: " .. tostring(runBase))
end

runBase()
print("[GTD Control Hub v2.2.41] Existing hub + Survival tab loaded.")
