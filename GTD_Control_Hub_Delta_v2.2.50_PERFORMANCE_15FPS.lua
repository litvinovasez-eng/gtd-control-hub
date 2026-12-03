--[[
    GTD CONTROL HUB • DELTA v2.2.50 PERFORMANCE CONTROLS
    Downloads the existing v2.2.45 loader, injects verified macro file/index
    persistence checks, then runs the patched loader.
]]

local SOURCE_URL = "https://raw.githubusercontent.com/litvinovasez-eng/gtd-control-hub/main/GTD_Control_Hub_Delta_v2.2.45_SURVIVAL_FIXED.lua"
local compiler = loadstring or load
if type(compiler) ~= "function" then
    error("GTD v2.2.50: executor compiler unavailable")
end

local downloaded, oldLoader = pcall(function()
    return game:HttpGet(SOURCE_URL)
end)
if not downloaded or type(oldLoader) ~= "string" or oldLoader == "" then
    error("GTD v2.2.50: could not download v2.2.45: " .. tostring(oldLoader))
end

local marker = "-- Inject the Survival patch before the v2.2.37 loader compiles its final hub source."
local markerStart, markerEnd = string.find(oldLoader, marker, 1, true)
if not markerStart then
    error("GTD v2.2.50: macro patch insertion point not found in v2.2.45")
end
if string.find(oldLoader, marker, markerEnd + 1, true) then
    error("GTD v2.2.50: macro patch insertion point is ambiguous")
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


-- Remove stale index entries and recover every real macro file from disk.
survivalPatch = survivalPatch .. [=========[
source = replaceBetween(source,
    "State.ReadMacroSlotNames = function()",
    "\nState.WriteMacroSlotIndex = function(preferredName)",
    [[State.ReadMacroSlotNames = function()
    local names, seen = {}, {}
    local canVerifyFiles = type(isfile) == "function" or type(readfile) == "function"

    local function fileExistsForName(name, listedByFilesystem)
        if listedByFilesystem then return true end
        local path = macroPath(name)
        if type(isfile) == "function" then
            local ok, result = pcall(isfile, path)
            if ok and result == true then return true end
        end
        if type(readfile) == "function" then
            local ok, contents = pcall(readfile, path)
            if ok and type(contents) == "string" then return true end
        end
        return false
    end

    local function addIfPresent(name, listedByFilesystem)
        if type(name) ~= "string" then return end
        name = name:gsub("^%s+", ""):gsub("%s+$", "")
        if name == "" then return end
        if canVerifyFiles and not fileExistsForName(name, listedByFilesystem) then return end
        State.AddMacroSlotName(names, seen, name)
    end

    -- Index entries are not proof that files still exist.
    if type(readfile) == "function" then
        local ok, raw = pcall(readfile, State.MacroIndexPath)
        if ok and type(raw) == "string" then
            local decodeOk, decoded = pcall(function() return HttpService:JSONDecode(raw) end)
            if decodeOk and type(decoded) == "table" then
                for _, name in ipairs(decoded) do addIfPresent(name, false) end
            end
        end
    end

    -- Enumerate actual JSON files to recover saves whose index write failed.
    if type(listfiles) == "function" then
        local ok, files = pcall(listfiles, "GTDControlHub/Macros")
        if ok and type(files) == "table" then
            for _, filePath in ipairs(files) do
                local normalized = tostring(filePath):gsub("\\", "/")
                local base = normalized:match("([^/]+)%.json$")
                if base and string.lower(base) ~= "index" then
                    local displayName = base
                    if type(readfile) == "function" then
                        local readOk, raw = pcall(readfile, tostring(filePath))
                        if readOk and type(raw) == "string" then
                            local decodeOk, macroData = pcall(function() return HttpService:JSONDecode(raw) end)
                            if decodeOk and type(macroData) == "table" and type(macroData.name) == "string" then
                                displayName = macroData.name
                            end
                        end
                    end
                    addIfPresent(displayName, true)
                end
            end
        end
    end

    if type(State.MacroName) == "string" then addIfPresent(State.MacroName, false) end
    table.sort(names, function(a, b) return string.lower(a) < string.lower(b) end)
    return names
end]], "filter stale macro index entries")

source = replaceBetween(source,
    "State.CreateNewMacro = function()",
    "\nlocal function makeMacroData()",
    [[State.CreateNewMacro = function()
    if State.Recording or State.RecordingArmed or State.Playing then
        setStatus("Stop recording / playback before creating another macro", Theme.amber)
        return
    end
    if State.MacroIsDraft and #State.Placements > 0 then
        setStatus("Save the current new macro before creating another", Theme.amber)
        return
    end

    local name = tostring(State.MacroNameInput.Text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then
        setStatus("Enter a name for the new macro first", Theme.amber)
        State.MacroNameInput:CaptureFocus()
        return
    end
    if #name > 48 then
        setStatus("Macro names must be 48 characters or fewer", Theme.amber)
        return
    end

    local path = macroPath(name)
    local exists = false
    -- Check real storage only. A stale name in index.json must not block creation.
    if type(isfile) == "function" then
        local checkOk, checkResult = pcall(isfile, path)
        exists = checkOk and checkResult == true
    end
    if not exists and type(readfile) == "function" then
        local readOk, readResult = pcall(readfile, path)
        exists = readOk and type(readResult) == "string"
    end
    if not exists and type(listfiles) == "function" then
        local listOk, files = pcall(listfiles, "GTDControlHub/Macros")
        if listOk and type(files) == "table" then
            local target = path:gsub("\\", "/")
            for _, filePath in ipairs(files) do
                local candidate = tostring(filePath):gsub("\\", "/")
                if candidate == target or candidate:sub(-#target) == target then
                    exists = true
                    break
                end
            end
        end
    end

    if exists then
        setStatus("A macro file with that name already exists • select it or use another name", Theme.amber)
        State.RefreshMacroSlotSelector(name)
        State.ToggleMacroDropdown()
        return
    end

    State.MacroName = name
    State.MacroIsDraft = true
    State.SelectedMacroSlotName = nil
    State.SelectedMacroSlotIndex = nil
    State.Placements = {}
    State.NextMacroSeq = 0
    State.NextTowerKey = 0
    State.LastActionClock = nil
    State.RecordedTowerByGameId = {}
    State.PendingTowerIds = {}
    State.TowerObjectByGameId = {}
    State.RecordedLevelByTowerKey = {}
    State.MacroMapId = nil
    State.MacroDifficultyId = nil
    State.MacroNight = false
    State.MacroGameStartTime = nil
    State.MacroOrigin = nil
    State.MacroStartClock = nil
    State.MacroStartElapsedOffset = 0
    State.MacroNameInput.Text = ""
    State.MacroDropdownPanel.Visible = false
    updateMacroCount()
    State.RefreshMacroSlotSelector(name)
    setStatus("New macro created: " .. name .. " • start recording to fill it", Theme.green)
end]], "check actual macro file only")
]=========]



-- Add local render simplification and an executor FPS cap selector to Settings.
survivalPatch = survivalPatch .. [===========[
local performanceUi = [====[
local function __GTDCH_InitPerformanceControls()
    local Lighting = game:GetService("Lighting")
    local PerformanceCard = card(SettingsPage,
        UDim2.fromOffset(24, 297), UDim2.new(1, -48, 0, 164), Theme.accent2)
    label(PerformanceCard, "PERFORMANCE OPTIMIZATION", 10, Theme.accent2, Enum.Font.GothamBold, {
        Position = UDim2.fromOffset(15, 12), Size = UDim2.new(1, -30, 0, 18),
        TextXAlignment = Enum.TextXAlignment.Left,
    })

    local GraphicsRow = make("Frame", {
        Position = UDim2.fromOffset(15, 38), Size = UDim2.new(1, -30, 0, 48),
        BackgroundTransparency = 1,
    }, PerformanceCard)
    label(GraphicsRow, "ULTRA-LOW GRAPHICS", 9, Theme.text, Enum.Font.GothamSemibold, {
        Position = UDim2.fromOffset(0, 0), Size = UDim2.new(1, -116, 0, 17),
        TextXAlignment = Enum.TextXAlignment.Left,
    })
    label(GraphicsRow, "Disable local visual effects, textures, shadows and extra detail", 8, Theme.muted, Enum.Font.Gotham, {
        Position = UDim2.fromOffset(0, 19), Size = UDim2.new(1, -116, 0, 25),
        TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true,
    })

    local GraphicsButton = secondaryButton( GraphicsRow, "OFF",
        UDim2.new(1, -98, 0, 7), UDim2.fromOffset(98, 29), function() end)

    local FPSRow = make("Frame", {
        Position = UDim2.fromOffset(15, 94), Size = UDim2.new(1, -30, 0, 43),
        BackgroundTransparency = 1,
    }, PerformanceCard)
    label(FPSRow, "FPS LIMIT", 9, Theme.text, Enum.Font.GothamSemibold, {
        Position = UDim2.fromOffset(0, 0), Size = UDim2.new(1, -290, 0, 17),
        TextXAlignment = Enum.TextXAlignment.Left,
    })
    label(FPSRow, "Choose 15, 30 or 60 FPS", 8, Theme.muted, Enum.Font.Gotham, {
        Position = UDim2.fromOffset(0, 19), Size = UDim2.new(1, -290, 0, 17),
        TextXAlignment = Enum.TextXAlignment.Left,
    })

    local FPS60Button = secondaryButton(FPSRow, "60 FPS",
        UDim2.new(1, -286, 0, 5), UDim2.fromOffset(88, 30), function() end)
    local FPS30Button = secondaryButton(FPSRow, "30 FPS",
        UDim2.new(1, -190, 0, 5), UDim2.fromOffset(88, 30), function() end)
    local FPS15Button = secondaryButton(FPSRow, "15 FPS",
        UDim2.new(1, -94, 0, 5), UDim2.fromOffset(88, 30), function() end)

    local PerformanceStatus = label(PerformanceCard, "Graphics: OFF  •  FPS cap: unchanged", 8, Theme.muted, Enum.Font.Gotham, {
        Position = UDim2.fromOffset(15, 141), Size = UDim2.new(1, -30, 0, 14),
        TextXAlignment = Enum.TextXAlignment.Left,
    })

    -- Keep a per-instance snapshot so OFF restores the original local visuals.
    local lowGraphicsEnabled = false
    local lowGraphicsGeneration = 0
    local propertySnapshot = setmetatable({}, {__mode = "k"})
    local lowGraphicsConnections = {}

    local function rememberAndSet(object, property, value)
        local ok, original = pcall(function() return object[property] end)
        if not ok then return end
        local properties = propertySnapshot[object]
        if not properties then
            properties = {}
            propertySnapshot[object] = properties
        end
        if properties[property] == nil then
            properties[property] = original
        end
        pcall(function() object[property] = value end)
    end

    local function simplifyInstance(object)
        if not lowGraphicsEnabled or not object then return end
        local ok = pcall(function()
            if object:IsA("BasePart") then
                rememberAndSet(object, "Material", Enum.Material.SmoothPlastic)
                rememberAndSet(object, "Reflectance", 0)
                rememberAndSet(object, "CastShadow", false)
                if object:IsA("MeshPart") then
                    rememberAndSet(object, "RenderFidelity", Enum.RenderFidelity.Performance)
                end
            end

            if object:IsA("Decal") or object:IsA("Texture") then
                rememberAndSet(object, "Transparency", 1)
            end

            if object:IsA("ParticleEmitter") or object:IsA("Trail") or object:IsA("Beam")
                or object:IsA("Smoke") or object:IsA("Fire") or object:IsA("Sparkles") then
                rememberAndSet(object, "Enabled", false)
            end

            if object:IsA("Light") or object:IsA("PostEffect") or object:IsA("Highlight")
                or object:IsA("Clouds") then
                rememberAndSet(object, "Enabled", false)
            end

            if object:IsA("Atmosphere") then
                rememberAndSet(object, "Density", 0)
                rememberAndSet(object, "Haze", 0)
                rememberAndSet(object, "Glare", 0)
            end
        end)
        if not ok then
            -- Some game-specific classes expose non-scriptable properties; skip them safely.
        end
    end

    local function disconnectLowGraphicsListeners()
        for _, connection in ipairs(lowGraphicsConnections) do
            pcall(function() connection:Disconnect() end)
        end
        table.clear(lowGraphicsConnections)
    end

    local function restoreOriginalVisuals()
        disconnectLowGraphicsListeners()
        for object, properties in pairs(propertySnapshot) do
            for property, original in pairs(properties) do
                pcall(function() object[property] = original end)
            end
            propertySnapshot[object] = nil
        end
    end

    local function applyLowGraphics()
        lowGraphicsGeneration = lowGraphicsGeneration + 1
        local thisGeneration = lowGraphicsGeneration
        lowGraphicsEnabled = true

        pcall(function()
            rememberAndSet(Lighting, "GlobalShadows", false)
        end)

        local terrain = Workspace:FindFirstChildOfClass("Terrain")
        if terrain then
            rememberAndSet(terrain, "Decoration", false)
            rememberAndSet(terrain, "WaterWaveSize", 0)
            rememberAndSet(terrain, "WaterWaveSpeed", 0)
            rememberAndSet(terrain, "WaterReflectance", 0)
            rememberAndSet(terrain, "WaterTransparency", 1)
        end

        local function connectAdded(container)
            local ok, connection = pcall(function()
                return container.DescendantAdded:Connect(function(object)
                    if lowGraphicsEnabled and thisGeneration == lowGraphicsGeneration then
                        simplifyInstance(object)
                    end
                end)
            end)
            if ok and connection then table.insert(lowGraphicsConnections, connection) end
        end
        connectAdded(Workspace)
        connectAdded(Lighting)

        local containers = {Workspace, Lighting}
        local processed = 0
        for _, container in ipairs(containers) do
            local descendants = container:GetDescendants()
            for _, object in ipairs(descendants) do
                if not lowGraphicsEnabled or thisGeneration ~= lowGraphicsGeneration then return end
                simplifyInstance(object)
                processed = processed + 1
                if processed % 300 == 0 then task.wait() end
            end
        end

        if lowGraphicsEnabled and thisGeneration == lowGraphicsGeneration then
            PerformanceStatus.Text = "Graphics: ULTRA-LOW  •  local effects reduced"
        end
    end

    local function refreshGraphicsButton()
        GraphicsButton.Text = lowGraphicsEnabled and "ON" or "OFF"
        GraphicsButton.BackgroundColor3 = lowGraphicsEnabled and Theme.green or Theme.panel3
    end

    local function setLowGraphics(enabled)
        lowGraphicsGeneration = lowGraphicsGeneration + 1
        if enabled == lowGraphicsEnabled then return end
        if enabled then
            lowGraphicsEnabled = true
            refreshGraphicsButton()
            PerformanceStatus.Text = "Applying ultra-low graphics..."
            setStatus("Ultra-low graphics: applying local visual reductions", Theme.accent2)
            task.spawn(applyLowGraphics)
        else
            lowGraphicsEnabled = false
            restoreOriginalVisuals()
            refreshGraphicsButton()
            PerformanceStatus.Text = "Graphics: OFF  •  original visuals restored"
            setStatus("Ultra-low graphics disabled • original local visuals restored", Theme.green)
        end
    end

    connect(GraphicsButton.Activated, function()
        setLowGraphics(not lowGraphicsEnabled)
    end)

    local selectedFPSCap = nil
    if type(getfpscap) == "function" then
        local ok, current = pcall(getfpscap)
        if ok then selectedFPSCap = tonumber(current) end
    end
    if not selectedFPSCap then
        selectedFPSCap = tonumber(ENV.__GTDCH_FPS_CAP)
    end

    local function refreshFPSButtons()
        FPS60Button.Text = selectedFPSCap == 60 and "✓ 60 FPS" or "60 FPS"
        FPS30Button.Text = selectedFPSCap == 30 and "✓ 30 FPS" or "30 FPS"
        FPS15Button.Text = selectedFPSCap == 15 and "✓ 15 FPS" or "15 FPS"
        FPS60Button.BackgroundColor3 = selectedFPSCap == 60 and Theme.green or Theme.panel3
        FPS30Button.BackgroundColor3 = selectedFPSCap == 30 and Theme.green or Theme.panel3
        FPS15Button.BackgroundColor3 = selectedFPSCap == 15 and Theme.green or Theme.panel3
        local shown = selectedFPSCap and (tostring(selectedFPSCap) .. " FPS") or "not changed"
        PerformanceStatus.Text = "Graphics: " .. (lowGraphicsEnabled and "ULTRA-LOW" or "OFF") .. "  •  FPS cap: " .. shown
    end

    local function setFPSCap(cap)
        if type(setfpscap) ~= "function" then
            setStatus("This executor does not expose setfpscap", Theme.red)
            return
        end
        local ok, err = pcall(setfpscap, cap)
        if not ok then
            setStatus("Could not set FPS cap to " .. tostring(cap) .. ": " .. tostring(err), Theme.red)
            return
        end
        selectedFPSCap = cap
        ENV.__GTDCH_FPS_CAP = cap
        refreshFPSButtons()
        setStatus("Client FPS cap set to " .. tostring(cap), Theme.green)
    end

    connect(FPS60Button.Activated, function() setFPSCap(60) end)
    connect(FPS30Button.Activated, function() setFPSCap(30) end)
    connect(FPS15Button.Activated, function() setFPSCap(15) end)

    State.__GTDCH_RESTORE_PERFORMANCE = function()
        if lowGraphicsEnabled then setLowGraphics(false) end
    end
    connect(Close.Activated, function()
        if type(State.__GTDCH_RESTORE_PERFORMANCE) == "function" then
            pcall(State.__GTDCH_RESTORE_PERFORMANCE)
        end
    end)

    refreshGraphicsButton()
    refreshFPSButtons()
end
__GTDCH_InitPerformanceControls()
]====]

source = plainReplace(source,
    'local InfoCard = card(SettingsPage, UDim2.fromOffset(24, 297), UDim2.new(1,-48,0,156), Theme.accent)',
    performanceUi .. '\nlocal InfoCard = card(SettingsPage, UDim2.fromOffset(24, 473), UDim2.new(1,-48,0,156), Theme.accent)',
    "performance controls and move about card", 1)

source = plainReplace(source,
[[        State.Shutdown = true
        State.Recording = false
        State.RecordingArmed = false
        State.Playing = false
        State.PlaybackArmed = false]],
[[        if type(State.__GTDCH_RESTORE_PERFORMANCE) == "function" then
            pcall(State.__GTDCH_RESTORE_PERFORMANCE)
        end
        State.Shutdown = true
        State.Recording = false
        State.RecordingArmed = false
        State.Playing = false
        State.PlaybackArmed = false]],
    "restore performance visuals during hub cleanup", 1)

source = plainReplace(source,
    'pageTitle(SettingsPage, "Settings", "Difficulty, macro behavior and AFK protection")',
    'pageTitle(SettingsPage, "Settings", "Difficulty, performance, macro behavior and AFK protection")',
    "update Settings subtitle", 1)
]===========]

]==========]

local patchedSource = string.sub(oldLoader, 1, markerStart - 1)
    .. macroPatch .. "\n" .. string.sub(oldLoader, markerStart)

local compileOk, runPatchedLoader = pcall(compiler, patchedSource)
if not compileOk or type(runPatchedLoader) ~= "function" then
    error("GTD v2.2.50: patched loader compile failed: " .. tostring(runPatchedLoader))
end

runPatchedLoader()
print("[GTD Control Hub v2.2.50] Macro fixes + ultra-low graphics + 15/30/60 FPS controls loaded.")
