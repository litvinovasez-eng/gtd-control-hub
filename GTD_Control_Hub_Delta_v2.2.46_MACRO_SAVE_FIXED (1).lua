--[[
    GTD CONTROL HUB • DELTA v2.2.46 MACRO SAVE FIX
    Downloads the existing v2.2.45 loader, injects verified macro file/index
    persistence checks, then runs the patched loader.
]]

local SOURCE_URL = "https://raw.githubusercontent.com/litvinovasez-eng/gtd-control-hub/main/GTD_Control_Hub_Delta_v2.2.45_SURVIVAL_FIXED.lua"
local compiler = loadstring or load
if type(compiler) ~= "function" then
    error("GTD v2.2.46: executor compiler unavailable")
end

local downloaded, oldLoader = pcall(function()
    return game:HttpGet(SOURCE_URL)
end)
if not downloaded or type(oldLoader) ~= "string" or oldLoader == "" then
    error("GTD v2.2.46: could not download v2.2.45: " .. tostring(oldLoader))
end

local marker = "-- Inject the Survival patch before the v2.2.37 loader compiles its final hub source."
local markerStart, markerEnd = string.find(oldLoader, marker, 1, true)
if not markerStart then
    error("GTD v2.2.46: macro patch insertion point not found in v2.2.45")
end
if string.find(oldLoader, marker, markerEnd + 1, true) then
    error("GTD v2.2.46: macro patch insertion point is ambiguous")
end

local macroPatch = [==========[

-- Harden macro persistence. A green "Saved" status is only allowed after
-- the macro file has been read back, decoded, indexed, and found in the list.
survivalPatch = survivalPatch .. [=========[
source = replaceBetween(source,
    "State.WriteMacroSlotIndex = function(preferredName)",
    "\nState.RenderMacroDropdown = function()",
    [[State.WriteMacroSlotIndex = function(preferredName)
    if type(writefile) ~= "function" or type(readfile) ~= "function" or type(isfile) ~= "function" then
        return false, "file read/write verification APIs unavailable"
    end

    local readOk, names = pcall(State.ReadMacroSlotNames)
    if not readOk or type(names) ~= "table" then
        return false, "could not read existing macro list: " .. tostring(names)
    end

    local seen = {}
    for _, name in ipairs(names) do
        seen[macroPath(name)] = true
    end
    State.AddMacroSlotName(names, seen, preferredName)
    table.sort(names, function(a, b) return string.lower(a) < string.lower(b) end)

    local folderOk, folderError = pcall(State.EnsureMacroFolders)
    if not folderOk then
        return false, "could not prepare macro folder: " .. tostring(folderError)
    end

    local encodeOk, encoded = pcall(function()
        return HttpService:JSONEncode(names)
    end)
    if not encodeOk or type(encoded) ~= "string" then
        return false, "could not encode macro index: " .. tostring(encoded)
    end

    local path = State.MacroIndexPath
    local writeOk, writeResult = pcall(writefile, path, encoded)
    if not writeOk or writeResult == false then
        return false, "index write failed: " .. tostring(writeResult)
    end

    local existsOk, exists = pcall(isfile, path)
    if not existsOk or not exists then
        return false, "index file is missing after write"
    end

    local verifyOk, verifyText = pcall(readfile, path)
    if not verifyOk or type(verifyText) ~= "string" or verifyText ~= encoded then
        return false, "index read-back verification failed: " .. tostring(verifyText)
    end

    local decodeOk, decoded = pcall(function()
        return HttpService:JSONDecode(verifyText)
    end)
    if not decodeOk or type(decoded) ~= "table" then
        return false, "written index is not valid JSON"
    end

    local verifiedPaths = {}
    for _, name in ipairs(decoded) do
        if type(name) == "string" then
            verifiedPaths[macroPath(name)] = true
        end
    end
    for _, name in ipairs(names) do
        if not verifiedPaths[macroPath(name)] then
            return false, "written index is missing macro: " .. tostring(name)
        end
    end

    return true
end]], "verified macro slot index")

source = replaceBetween(source,
    "local function saveMacro()",
    "\nlocal function loadMacro()",
    [[local function saveMacro()
    if type(writefile) ~= "function" then
        setStatus("File write API unavailable — macro was NOT saved", Theme.red)
        return false
    end
    if type(readfile) ~= "function" or type(isfile) ~= "function" then
        setStatus("Cannot verify saved macro: readfile/isfile unavailable", Theme.red)
        return false
    end

    local folderOk, folderError = pcall(State.EnsureMacroFolders)
    if not folderOk then
        setStatus("Could not create macro folder: " .. tostring(folderError), Theme.red)
        return false
    end

    local data = {
        format = "GTDCH_PLACEMENT_MACRO",
        version = 7,
        name = State.MacroName,
        createdAt = os.time(),
        coordinateSpace = "context_origin_relative",
        mapId = State.MacroMapId,
        difficultyId = State.MacroDifficultyId,
        night = State.MacroNight == true,
        actions = State.Placements,
    }
    local encodeOk, encoded = pcall(function()
        return HttpService:JSONEncode(data)
    end)
    if not encodeOk or type(encoded) ~= "string" then
        setStatus("Could not encode macro: " .. tostring(encoded), Theme.red)
        return false
    end

    local path = macroPath(State.MacroName)
    local listOk, existingNames = pcall(State.ReadMacroSlotNames)
    if not listOk or type(existingNames) ~= "table" then
        setStatus("Could not inspect existing macros: " .. tostring(existingNames), Theme.red)
        return false
    end
    for _, existingName in ipairs(existingNames) do
        if existingName ~= State.MacroName and macroPath(existingName) == path then
            setStatus("Macro filename conflict with '" .. tostring(existingName)
                .. "' — rename this macro before saving", Theme.red)
            return false
        end
    end

    local writeOk, writeResult = pcall(writefile, path, encoded)
    if not writeOk or writeResult == false then
        setStatus("Macro file write failed: " .. tostring(writeResult), Theme.red)
        return false
    end

    local existsOk, exists = pcall(isfile, path)
    if not existsOk or not exists then
        setStatus("Write returned, but macro file is missing: " .. path, Theme.red)
        return false
    end
    local readOk, savedText = pcall(readfile, path)
    if not readOk or type(savedText) ~= "string" or savedText ~= encoded then
        setStatus("Macro read-back verification failed: " .. tostring(savedText), Theme.red)
        return false
    end
    local decodeOk, savedData = pcall(function()
        return HttpService:JSONDecode(savedText)
    end)
    if not decodeOk or type(savedData) ~= "table"
        or savedData.format ~= "GTDCH_PLACEMENT_MACRO"
        or savedData.name ~= State.MacroName
        or type(savedData.actions) ~= "table"
        or #savedData.actions ~= #State.Placements then
        setStatus("Saved file failed macro data validation", Theme.red)
        return false
    end

    local indexOk, indexError = State.WriteMacroSlotIndex(State.MacroName)
    State.MacroIsDraft = false
    State.SelectedMacroSlotName = State.MacroName

    local refreshOk, refreshError = pcall(State.RefreshMacroSlotSelector, State.MacroName)
    if not refreshOk then
        setStatus("Macro file is saved, but list refresh failed: " .. tostring(refreshError), Theme.red)
        return false
    end

    local listed = false
    for _, name in ipairs(State.MacroSlots or {}) do
        if macroPath(name) == path then
            listed = true
            break
        end
    end
    if not listed then
        setStatus("Macro file exists, but was NOT added to the visible list. Index: "
            .. tostring(indexError or "refresh did not include file"), Theme.red)
        return false
    end

    if indexOk then
        setStatus("Saved and verified " .. #State.Placements .. " actions • macro: " .. State.MacroName, Theme.green)
    else
        setStatus("Saved and listed " .. #State.Placements .. " actions • index warning: "
            .. tostring(indexError), Theme.amber)
    end
    return true
end]], "verified macro file save")
]=========]

]==========]

local patchedSource = string.sub(oldLoader, 1, markerStart - 1)
    .. macroPatch .. "\n" .. string.sub(oldLoader, markerStart)

local compileOk, runPatchedLoader = pcall(compiler, patchedSource)
if not compileOk or type(runPatchedLoader) ~= "function" then
    error("GTD v2.2.46: patched loader compile failed: " .. tostring(runPatchedLoader))
end

runPatchedLoader()
print("[GTD Control Hub v2.2.46] Macro save/read-back/index verification patch loaded.")
