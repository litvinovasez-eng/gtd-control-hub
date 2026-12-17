--[[
    GTD CONTROL HUB DELTA v2.2.52 - BIG TEXT
    Repairs the v2.2.51 extension insertion, preserves real compiler diagnostics,
    and doubles every small custom UI font (TextSize <= 12) across the hub.
]]

local SOURCE_URL = "https://raw.githubusercontent.com/litvinovasez-eng/gtd-control-hub/main/GTD_Control_Hub_Delta_v2.2.51_PROFILE_AUTOQUEUE.lua"
local compiler = loadstring or load
if type(compiler) ~= "function" then
    error("GTD v2.2.52: executor compiler unavailable")
end

local downloaded, source = pcall(function()
    return game:HttpGet(SOURCE_URL)
end)
if not downloaded or type(source) ~= "string" or #source < 1000 then
    error("GTD v2.2.52: could not download v2.2.51: " .. tostring(source))
end

-- Fix the v2.2.51 extension: remove its orphaned delimiter and append the
-- extension to the existing Survival patch, so it runs in the correct scope.
local openToken = "local extension = [==============["
local closeToken = "]==============]"
local openStart, openEnd = string.find(source, openToken, 1, true)
if not openStart then
    error("GTD v2.2.52: extension start marker not found")
end
if string.find(source, openToken, openEnd + 1, true) then
    error("GTD v2.2.52: extension start marker is ambiguous")
end
local closeStart, closeEnd = string.find(source, closeToken, openEnd + 1, true)
if not closeStart then
    error("GTD v2.2.52: extension end marker not found")
end

local extensionBody = string.sub(source, openEnd + 1, closeStart - 1)
local orphan = "\n]=============]\n"
local badStart, badEnd = string.find(extensionBody, orphan, 1, true)
if not badStart then
    error("GTD v2.2.52: expected invalid v2.2.51 delimiter was not found")
end
if string.find(extensionBody, orphan, badEnd + 1, true) then
    error("GTD v2.2.52: multiple invalid extension delimiters found")
end
extensionBody = string.sub(extensionBody, 1, badStart - 1)
    .. "\n"
    .. string.sub(extensionBody, badEnd + 1)

local fontPatch = [====[
-- v2.2.52: double small text throughout the GTD Control Hub.
-- The shared make() helper covers labels, buttons, text boxes, Survival UI,
-- Performance UI and Lobby Setup UI, including controls created later.
source = plainReplace(source,
[[local function make(className, props, parent)
    local obj = Instance.new(className)]],
[[local function make(className, props, parent)
    if type(props) == "table"
        and (className == "TextLabel" or className == "TextButton" or className == "TextBox") then
        local originalTextSize = tonumber(props.TextSize)
        if originalTextSize and originalTextSize <= 12 then
            props.TextSize = originalTextSize * 2
        end
    end
    local obj = Instance.new(className)]],
"double small text in shared UI factory", 1)

-- These few controls set TextSize again after make() has created them.
do
    local textOverrides = {
        {"open.TextSize = 8", "open.TextSize = 16", "open text box"},
        {"DashAutoSkipButton.TextSize = 9", "DashAutoSkipButton.TextSize = 18", "dashboard auto-skip"},
        {"DashAutoDifficultyButton.TextSize = 8", "DashAutoDifficultyButton.TextSize = 16", "dashboard difficulty"},
        {"DashAutoReplayButton.TextSize = 8", "DashAutoReplayButton.TextSize = 16", "dashboard replay"},
        {"DashDiffCycle.TextSize = 8", "DashDiffCycle.TextSize = 16", "dashboard difficulty cycle"},
        {"State.MacroPickerButton.TextSize = 10", "State.MacroPickerButton.TextSize = 20", "macro picker"},
        {"State.CreateMacroButton.TextSize = 9", "State.CreateMacroButton.TextSize = 18", "create macro button"},
        {"State.MacroRefreshButton.TextSize = 9", "State.MacroRefreshButton.TextSize = 18", "macro refresh button"},
    }
    for _, item in ipairs(textOverrides) do
        source = plainReplace(source, item[1], item[2], item[3], 1)
    end
end
]====]

extensionBody = extensionBody .. "\n" .. fontPatch
local nestedOpen = "[==================["
local nestedClose = "]==================]"
if string.find(extensionBody, nestedClose, 1, true) then
    error("GTD v2.2.52: nested extension delimiter collision")
end

local fixedExtension = openToken
    .. "\nsurvivalPatch = survivalPatch .. " .. nestedOpen .. "\n"
    .. extensionBody
    .. "\n" .. nestedClose .. "\n"
    .. closeToken

source = string.sub(source, 1, openStart - 1)
    .. fixedExtension
    .. string.sub(source, closeEnd + 1)

-- Inject a patch into v2.2.51 so it fixes v2.2.50's compiler diagnostic
-- after v2.2.50 has been downloaded into its `baseSource` variable.
local markerNeedle = 'local marker = "]==========]\\n\\nlocal patchedSource"'
local diagnosticMarkerStart, diagnosticMarkerEnd = string.find(source, markerNeedle, 1, true)
if not diagnosticMarkerStart then
    error("GTD v2.2.52: v2.2.50 insertion marker not found in v2.2.51")
end

local diagnosticPatch = [=======[
local oldDiagnostic = [====[
local compileOk, runPatchedLoader = pcall(compiler, patchedSource)
if not compileOk or type(runPatchedLoader) ~= "function" then
    error("GTD v2.2.50: patched loader compile failed: " .. tostring(runPatchedLoader))
end
]====]
local newDiagnostic = [====[
local compileOk, runPatchedLoader, compileError = pcall(compiler, patchedSource)
if not compileOk then
    error("GTD v2.2.50: patched loader compiler raised: " .. tostring(runPatchedLoader))
end
if type(runPatchedLoader) ~= "function" then
    error("GTD v2.2.50: patched loader compile failed: "
        .. tostring(compileError or runPatchedLoader or "compiler returned no function"))
end
]====]
local diagnosticStart, diagnosticEnd = string.find(baseSource, oldDiagnostic, 1, true)
if not diagnosticStart then
    error("GTD v2.2.52: v2.2.50 compiler diagnostic block not found")
end
baseSource = string.sub(baseSource, 1, diagnosticStart - 1)
    .. newDiagnostic
    .. string.sub(baseSource, diagnosticEnd + 1)
]=======]

source = string.sub(source, 1, diagnosticMarkerEnd)
    .. "\n" .. diagnosticPatch .. string.sub(source, diagnosticMarkerEnd + 1)

-- Give the outer v2.2.51 wrapper a useful error too.
local oldOuter = [====[
local compiled, runBase = pcall(compiler, patchedBase)
if not compiled or type(runBase) ~= "function" then
    error("GTD v2.2.51: extended loader compile failed: " .. tostring(runBase))
end
]====]
local newOuter = [====[
local compiled, runBase, outerCompileError = pcall(compiler, patchedBase)
if not compiled then
    error("GTD v2.2.52: extended loader compiler raised: " .. tostring(runBase))
end
if type(runBase) ~= "function" then
    error("GTD v2.2.52: extended loader compile failed: "
        .. tostring(outerCompileError or runBase or "compiler returned no function"))
end
]====]
local outerStart, outerEnd = string.find(source, oldOuter, 1, true)
if not outerStart then
    error("GTD v2.2.52: outer compiler diagnostic block not found")
end
source = string.sub(source, 1, outerStart - 1)
    .. newOuter
    .. string.sub(source, outerEnd + 1)

local compileOk, runLoader, compileError = pcall(compiler, source)
if not compileOk then
    error("GTD v2.2.52: loader compiler raised: " .. tostring(runLoader))
end
if type(runLoader) ~= "function" then
    error("GTD v2.2.52: loader compile failed: " .. tostring(compileError or runLoader or "no function returned"))
end

runLoader()
print("[GTD Control Hub v2.2.52] Fixed loader + double small UI text loaded.")
