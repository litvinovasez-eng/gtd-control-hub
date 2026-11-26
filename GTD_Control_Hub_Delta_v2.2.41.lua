--[[
    GTD CONTROL HUB • DELTA v2.2.41
    Integrated Survival tab + existing v2.2.39 macro loop/click capture.
    One loader, one Control Hub window; Survival is a native tab.
]]

local compiler = loadstring or load
if type(compiler) ~= "function" then error("GTD v2.2.41: loadstring unavailable") end

local function http(url)
    local ok, result = pcall(function() return game:HttpGet(url) end)
    if not ok or type(result) ~= "string" or result == "" then
        error("GTD v2.2.41: download failed: " .. tostring(result))
    end
    return result
end

local repo = "https://raw.githubusercontent.com/litvinovasez-eng/gtd-control-hub/main/"
local loaderSource = http(repo .. "gtd239.lua")
local survivalSource = http(repo .. "GTD_Control_Hub_Delta_v2.2.40_Survival%20(1).lua")

-- Extract the Survival patch from the existing Survival integration source.
local patchOpen = "local survivalPatch = [=====["
local patchStart = string.find(survivalSource, patchOpen, 1, true)
if not patchStart then error("GTD v2.2.41: Survival patch declaration not found") end
local contentStart = patchStart + #patchOpen
local patchEnd = string.find(survivalSource, "]=====]", contentStart, true)
if not patchEnd then error("GTD v2.2.41: Survival patch terminator not found") end
local survivalPatch = string.sub(survivalSource, contentStart, patchEnd - 1)

-- Insert the Survival page into the same source transformation as the macro
-- loop and mouse-click capture patches. Embed the patch text into loaderSource
-- so it is available when that downloaded loader is compiled.
local versionMarker = 'loaderSource = loaderSource:gsub("2%.2%.37", "2.2.39")'
local versionStart, versionEnd = string.find(loaderSource, versionMarker, 1, true)
if not versionStart or string.find(loaderSource, versionMarker, versionEnd + 1, true) then
    error("GTD v2.2.41: v2.2.39 loader insertion point missing or ambiguous")
end

local insertionPrefix = 'local survivalPatch = [=====[' .. "\n"
local insertionSuffix = "\n]=====]\n"
local compileAnchor = "local compile = loadstring or load"
local compileStart, compileEnd = string.find(loaderSource, compileAnchor, 1, true)
if not compileStart or string.find(loaderSource, compileAnchor, compileEnd + 1, true) then
    error("GTD v2.2.41: base compile anchor missing or ambiguous")
end

local insertion = insertionPrefix .. survivalPatch .. insertionSuffix .. [[
loaderSource = string.sub(loaderSource, 1, compileStart - 1)
    .. survivalPatch .. "\n"
    .. string.sub(loaderSource, compileStart)
]]

loaderSource = string.sub(loaderSource, 1, versionStart - 1)
    .. insertion .. "\n"
    .. string.sub(loaderSource, versionStart)
loaderSource = loaderSource:gsub("2%.2%.39", "2.2.41")

local compiled, runLoader = pcall(compiler, loaderSource)
if not compiled or type(runLoader) ~= "function" then
    error("GTD v2.2.41: integrated loader compile failed: " .. tostring(runLoader))
end
runLoader()
print("[GTD Control Hub v2.2.41] Existing hub + Survival tab loaded.")
