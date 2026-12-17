--[[
    GTD CONTROL HUB DELTA v2.2.53 - BIG TEXT + LOBBY AUTOPLAY + AUTOEXEC FIX
    Repairs the v2.2.51 extension insertion, preserves real compiler diagnostics,
    doubles small custom UI fonts, and waits for GTD before running in Madium Autoexec.
]]

-- v2.2.53 Autoexec startup fix: Madium may run Autoexec before Roblox/GTD is ready.
-- Wait for any place inside the GTD universe, then continue with the full hub loader.
local __GTD_ENV = (type(getgenv) == "function" and getgenv()) or _G
local __GTD_GAME_ID = 7703614594
local function __GTD_WAIT_FOR_GAME()
    print("[GTD v2.2.53] Autoexec started; waiting for Garden Tower Defense...")
    while true do
        local loadedOk, loaded = pcall(function() return game:IsLoaded() end)
        if loadedOk and loaded and tonumber(game.GameId) == __GTD_GAME_ID then
            local placeId = tonumber(game.PlaceId) or 0
            local playersOk, player = pcall(function()
                return game:GetService("Players").LocalPlayer
            end)
            if playersOk and player then
                local guiOk, playerGui = pcall(function()
                    return player:FindFirstChildOfClass("PlayerGui")
                        or player:WaitForChild("PlayerGui", 2)
                end)
                if guiOk and playerGui then
                    return placeId
                end
            end
        end
        task.wait(1)
    end
end

local __GTD_PLACE_ID = __GTD_WAIT_FOR_GAME()
local __GTD_FLAG = "__GTD_CONTROL_HUB_2253_STARTED_" .. tostring(__GTD_PLACE_ID)
if __GTD_ENV[__GTD_FLAG] then
    print("[GTD v2.2.53] Already started in this place; skipping duplicate Autoexec.")
    return
end
__GTD_ENV[__GTD_FLAG] = true
task.wait(3) -- allow lobby/game UI and replicated objects to initialize
print("[GTD v2.2.53] GTD detected; loading the hub...")

local SOURCE_URL = "https://raw.githubusercontent.com/litvinovasez-eng/gtd-control-hub/main/GTD_Control_Hub_Delta_v2.2.51_PROFILE_AUTOQUEUE.lua"
local compiler = loadstring or load
if type(compiler) ~= "function" then
    error("GTD v2.2.53: executor compiler unavailable")
end

local downloaded, source = pcall(function()
    return game:HttpGet(SOURCE_URL)
end)
if not downloaded or type(source) ~= "string" or #source < 1000 then
    error("GTD v2.2.53: could not download v2.2.51: " .. tostring(source))
end

-- Fix the v2.2.51 extension: remove its orphaned delimiter and append the
-- extension to the existing Survival patch, so it runs in the correct scope.
local openToken = "local extension = [==============["
local closeToken = "]==============]"
local openStart, openEnd = string.find(source, openToken, 1, true)
if not openStart then
    error("GTD v2.2.53: extension start marker not found")
end
if string.find(source, openToken, openEnd + 1, true) then
    error("GTD v2.2.53: extension start marker is ambiguous")
end
local closeStart, closeEnd = string.find(source, closeToken, openEnd + 1, true)
if not closeStart then
    error("GTD v2.2.53: extension end marker not found")
end

local extensionBody = string.sub(source, openEnd + 1, closeStart - 1)
local orphan = "\n]=============]\n"
local badStart, badEnd = string.find(extensionBody, orphan, 1, true)
if not badStart then
    error("GTD v2.2.53: expected invalid v2.2.51 delimiter was not found")
end
if string.find(extensionBody, orphan, badEnd + 1, true) then
    error("GTD v2.2.53: multiple invalid extension delimiters found")
end
extensionBody = string.sub(extensionBody, 1, badStart - 1)
    .. "\n"
    .. string.sub(extensionBody, badEnd + 1)

[============[local function replaceExtensionOnce(oldText, newText, label)
    local first, last = string.find(extensionBody, oldText, 1, true)
    if not first then
        error("GTD v2.2.53: missing lobby patch anchor: " .. tostring(label))
    end
    if string.find(extensionBody, oldText, last + 1, true) then
        error("GTD v2.2.53: ambiguous lobby patch anchor: " .. tostring(label))
    end
    extensionBody = string.sub(extensionBody, 1, first - 1)
        .. newText
        .. string.sub(extensionBody, last + 1)
end

-- Use Radioactive Rampage as the new default, and migrate the old unmodified Dojo default.
replaceExtensionOnce('QueueMap = "Dojo Dynasty",', 'QueueMap = "Radioactive Rampage",', "profile default map")
replaceExtensionOnce('or "Dojo Dynasty"', 'or "Radioactive Rampage"', "state default map")
replaceExtensionOnce('local loaderUrl = "https://raw.githubusercontent.com/litvinovasez-eng/gtd-control-hub/main/GTD_Control_Hub_Delta_v2.2.51_PROFILE_AUTOQUEUE.lua"',
    'local loaderUrl = "https://raw.githubusercontent.com/litvinovasez-eng/gtd-control-hub/main/GTD_Control_Hub_Delta_v2.2.53_AUTOEXEC_FIXED.lua"',
    "queue-on-teleport loader URL")
replaceExtensionOnce('"Uses visible GTD lobby buttons; selection labels must match the game UI"',
    '"Teleports onto the selected mode pad, then selects the map and difficulty"',
    "auto queue description")
replaceExtensionOnce('"Auto-join armed • waiting for lobby selection buttons"',
    '"Auto-join armed • locating the Classic Mode pad"',
    "auto queue armed status")

-- Keep old account profiles on the requested map if they still contain the original default.
local migrationPatch = [=======[
source = plainReplace(source,
[[loadAccountProfile()
ensureAccountFolders()]],
[[loadAccountProfile()
if AccountProfile.QueueMap == nil or AccountProfile.QueueMap == "Dojo Dynasty" then
    AccountProfile.QueueMap = "Radioactive Rampage"
end
ensureAccountFolders()]],
"migrate old account profile to Radioactive Rampage", 1)
]=======]
extensionBody = extensionBody .. "\n" .. migrationPatch

-- Replace the button-only search. It now resolves actual GuiButtons first, then
-- falls back to visible text labels (whose clickable parent may be a sibling/overlay).
local oldFindLobbyButton = [==========[
local function findLobbyButton(candidates)
    local ok, descendants = pcall(function() return PlayerGui:GetDescendants() end)
    if not ok or type(descendants) ~= "table" then return nil end
    for _, object in ipairs(descendants) do
        if object:IsA("GuiButton") and guiObjectVisible(object) then
            local texts = guiButtonTexts(object)
            for _, candidate in ipairs(candidates) do
                for _, textValue in ipairs(texts) do
                    if queueTextMatches(textValue, candidate) then return object, textValue end
                end
            end
        end
    end
    return nil
end
]==========]

local newFindLobbyButton = [==========[
local function findLobbyButton(candidates)
    local ok, descendants = pcall(function() return PlayerGui:GetDescendants() end)
    if not ok or type(descendants) ~= "table" then return nil end

    -- Pass one: real clickable controls, including text from nested labels.
    for _, object in ipairs(descendants) do
        if object:IsA("GuiButton") and guiObjectVisible(object) then
            local texts = guiButtonTexts(object)
            for _, candidate in ipairs(candidates) do
                for _, textValue in ipairs(texts) do
                    if queueTextMatches(textValue, candidate) then return object, textValue end
                end
            end
        end
    end

    -- Pass two: visible text may be rendered in a separate TextLabel over an ImageButton.
    -- Walk upward to a GuiButton; if the UI has no button ancestor, click the label center.
    for _, object in ipairs(descendants) do
        if object:IsA("GuiObject") and guiObjectVisible(object)
            and (object:IsA("TextLabel") or object:IsA("TextButton") or object:IsA("TextBox")) then
            local textValue = object.Text
            if type(textValue) == "string" and textValue ~= "" then
                for _, candidate in ipairs(candidates) do
                    if queueTextMatches(textValue, candidate) then
                        local node = object
                        while node and node ~= PlayerGui do
                            if node:IsA("GuiButton") and guiObjectVisible(node) then
                                return node, textValue
                            end
                            node = node.Parent
                        end
                        return object, textValue
                    end
                end
            end
        end
    end
    return nil
end
]==========]
replaceExtensionOnce(oldFindLobbyButton, newFindLobbyButton, "robust lobby GUI target finder")

-- Add a world-station locator before QueueLastClick. GTD's lobby flow uses a mode
-- station/pad first, then the map picker. Match the station by billboard/prompt/model
-- text rather than assuming a screen button named "Select Mode" exists.
local modeStationPatch = [==========[
local ModeStationCache = {}

local function modeStationBlob(object)
    local values = {}
    local node = object
    local depth = 0
    while node and node ~= Workspace and depth < 8 do
        if node.Name and node.Name ~= "" then table.insert(values, node.Name) end
        if node:IsA("TextLabel") or node:IsA("TextButton") or node:IsA("TextBox") then
            if node.Text and node.Text ~= "" then table.insert(values, node.Text) end
        elseif node:IsA("ProximityPrompt") then
            if node.ObjectText and node.ObjectText ~= "" then table.insert(values, node.ObjectText) end
            if node.ActionText and node.ActionText ~= "" then table.insert(values, node.ActionText) end
        end
        for _, attributeName in ipairs({"Mode", "GameMode", "DisplayName", "Label", "Title"}) do
            local value = node:GetAttribute(attributeName)
            if type(value) == "string" and value ~= "" then table.insert(values, value) end
        end
        node = node.Parent
        depth = depth + 1
    end
    return table.concat(values, " ")
end

local function modePartFromObject(object)
    local directPart, model = nil, nil
    local node = object
    while node and node ~= Workspace do
        if not directPart and node:IsA("BasePart") then directPart = node end
        if not model and node:IsA("Model") then model = node end
        node = node.Parent
    end
    if model then
        local fallback, preferred = nil, nil
        for _, descendant in ipairs(model:GetDescendants()) do
            if descendant:IsA("BasePart") then
                if not fallback or (descendant.CanTouch and not fallback.CanTouch) then
                    fallback = descendant
                end
                local partName = normalizeQueueText(descendant.Name)
                if partName:find("pad", 1, true) or partName:find("touch", 1, true)
                    or partName:find("join", 1, true) or partName:find("teleport", 1, true)
                    or partName:find("trigger", 1, true) or partName:find("enter", 1, true) then
                    preferred = descendant
                    break
                end
            end
        end
        return preferred or directPart or model.PrimaryPart or fallback, model
    end
    return directPart, directPart and directPart.Parent or nil
end

local function modeInteractionFor(part, model)
    local container = model or part
    local prompt, detector = nil, nil
    if not container then return nil, nil end
    for _, descendant in ipairs(container:GetDescendants()) do
        if not prompt and descendant:IsA("ProximityPrompt") then prompt = descendant end
        if not detector and descendant:IsA("ClickDetector") then detector = descendant end
        if prompt and detector then break end
    end
    return prompt, detector
end

local function findModeStationPad(mode)
    local key = normalizeQueueText(mode)
    local shortName = key:gsub("%s+mode$", "")
    local cached = ModeStationCache[key]
    if cached and cached.part and cached.part.Parent and os.clock() - cached.at < 12 then
        return cached.part, cached.model, cached.label
    end

    local ok, descendants = pcall(function() return Workspace:GetDescendants() end)
    if not ok or type(descendants) ~= "table" then
        return nil, nil, "Workspace scan failed"
    end

    local bestPart, bestModel, bestLabel, bestScore = nil, nil, nil, -1
    local seenParts = {}
    for _, object in ipairs(descendants) do
        if object:IsA("BasePart") or object:IsA("Model") or object:IsA("TextLabel")
            or object:IsA("TextButton") or object:IsA("ProximityPrompt") then
            local blob = modeStationBlob(object)
            local normalized = normalizeQueueText(blob)
            local fullMatch = normalized:find(key, 1, true) ~= nil
            local shortMatch = normalized:find(shortName, 1, true) ~= nil
            if fullMatch or shortMatch then
                local part, model = modePartFromObject(object)
                if part and part.Parent and not seenParts[part] then
                    seenParts[part] = true
                    local score = fullMatch and 100 or 70
                    local partName = normalizeQueueText(part.Name)
                    for _, hint in ipairs({"pad", "touch", "join", "teleport", "trigger", "enter", "player"}) do
                        if partName:find(hint, 1, true) then score = score + 35 break end
                    end
                    if part.CanTouch then score = score + 8 end
                    local prompt, detector = modeInteractionFor(part, model)
                    if prompt then score = score + 20 end
                    if detector then score = score + 10 end
                    if model and model.PrimaryPart == part then score = score + 3 end
                    if score > bestScore then
                        bestPart, bestModel, bestLabel, bestScore = part, model, blob, score
                    end
                end
            end
        end
    end

    if bestPart then
        ModeStationCache[key] = {part = bestPart, model = bestModel, label = bestLabel, at = os.clock()}
        return bestPart, bestModel, bestLabel
    end
    return nil, nil, "no Workspace station matched '" .. tostring(mode) .. "'"
end

local function queueTeleportToModeStation(mode)
    local part, model, labelText = findModeStationPad(mode)
    if not part then return false, labelText or "mode station not found", false end

    local character = LocalPlayer.Character
    if not character then return false, "character is not loaded", false end
    local root = character:FindFirstChild("HumanoidRootPart")
    if not root then return false, "HumanoidRootPart not found", false end

    -- Queue this fixed loader before touching the mode pad: GTD may teleport the
    -- client into its map-selection place and end the current Lua session.
    local queued, queueReason = false, "queue_on_teleport unavailable"
    if type(queueHubAfterTeleport) == "function" then
        local queueCallOk, queueResult, queueError = pcall(queueHubAfterTeleport)
        queued = queueCallOk and queueResult == true
        if not queued then queueReason = tostring(queueError or queueResult) end
    end

    local height = math.max(3, (part.Size.Y * 0.5) + 2.5)
    local moved, moveError = pcall(function()
        root.CFrame = CFrame.new(part.Position + Vector3.new(0, height, 0))
    end)
    if not moved then return false, "teleport to mode pad failed: " .. tostring(moveError), queued end
    task.wait(0.25)

    local prompt, detector = modeInteractionFor(part, model)
    local activated = false
    if prompt and type(fireproximityprompt) == "function" then
        local promptOk = pcall(fireproximityprompt, prompt)
        activated = promptOk
    end
    if not activated and detector and type(fireclickdetector) == "function" then
        local clickOk = pcall(fireclickdetector, detector)
        activated = clickOk
    end
    if not activated and type(firetouchinterest) == "function" then
        local touchOk = pcall(function()
            firetouchinterest(root, part, 0)
            task.wait(0.12)
            firetouchinterest(root, part, 1)
        end)
        activated = touchOk
    end
    if not activated then
        local humanoid = character:FindFirstChildOfClass("Humanoid")
        if humanoid then pcall(function() humanoid:MoveTo(part.Position) end) end
    end

    return true, tostring(labelText or part:GetFullName()), queued, queueReason
end
]==========]
replaceExtensionOnce("local QueueLastClick = 0", modeStationPatch .. "\nlocal QueueLastClick = 0", "world mode station auto-teleport")

-- Entry: if the map picker is not already open, enter the selected mode station first.
local oldEntry = [==========[
    if phase == "entry" then
        if queueTryClick("mode", {State.QueueMode, queueModeShort}) then
            State.__GTDCH_QueuePhase = "map"
        elseif queueTryClick("open mode selector", {"Select Mode", "Choose Mode", "Game Modes", "Modes"}) then
            State.__GTDCH_QueuePhase = "mode"
        else
            LobbyQueueStatus.Text = "Queue: waiting for mode button in lobby"
        end
        return
    end
]==========]
local newEntry = [==========[
    if phase == "entry" then
        if queueTryClick("open map selector", {"Select Map", "Choose Map", "Maps"}) then
            State.__GTDCH_QueuePhase = "map"
        elseif queueTryClick("mode", {State.QueueMode, queueModeShort}) then
            State.__GTDCH_QueuePhase = "map"
        else
            local entered, detail, teleportQueued, queueReason = queueTeleportToModeStation(State.QueueMode)
            if entered then
                State.__GTDCH_QueuePhase = "map"
                QueueLastClick = os.clock()
                LobbyQueueStatus.Text = "Queue: entered " .. tostring(detail) .. " • waiting for map picker"
                if not teleportQueued then
                    LobbyQueueStatus.Text = LobbyQueueStatus.Text .. " • teleport reload unavailable: " .. tostring(queueReason)
                end
                setStatus("Lobby auto-join: moved to " .. tostring(State.QueueMode) .. " station", Theme.accent2)
            elseif queueTryClick("open mode selector", {"Select Mode", "Choose Mode", "Game Modes", "Modes"}) then
                State.__GTDCH_QueuePhase = "mode"
            else
                LobbyQueueStatus.Text = "Queue: mode station unavailable • " .. tostring(detail)
            end
        end
        return
    end
]==========]
replaceExtensionOnce(oldEntry, newEntry, "automatic mode pad entry")

-- If the mode selector was opened but has no matching text button, retry via the world pad.
local oldMode = [==========[
    if phase == "mode" then
        if queueTryClick("mode", {State.QueueMode, queueModeShort}) then
            State.__GTDCH_QueuePhase = "map"
        elseif queueTryClick("open mode selector", {"Select Mode", "Choose Mode", "Game Modes", "Modes"}) then
            State.__GTDCH_QueuePhase = "mode"
        else
            LobbyQueueStatus.Text = "Queue: mode button not found • " .. tostring(State.QueueMode)
        end
        return
    end
]==========]
local newMode = [==========[
    if phase == "mode" then
        if queueTryClick("mode", {State.QueueMode, queueModeShort}) then
            State.__GTDCH_QueuePhase = "map"
        else
            local entered, detail, teleportQueued, queueReason = queueTeleportToModeStation(State.QueueMode)
            if entered then
                State.__GTDCH_QueuePhase = "map"
                QueueLastClick = os.clock()
                LobbyQueueStatus.Text = "Queue: entered " .. tostring(detail) .. " • waiting for map picker"
                if not teleportQueued then
                    LobbyQueueStatus.Text = LobbyQueueStatus.Text .. " • teleport reload unavailable: " .. tostring(queueReason)
                end
            elseif queueTryClick("open mode selector", {"Select Mode", "Choose Mode", "Game Modes", "Modes"}) then
                State.__GTDCH_QueuePhase = "mode"
            else
                LobbyQueueStatus.Text = "Queue: mode station unavailable • " .. tostring(detail)
            end
        end
        return
    end
]==========]
replaceExtensionOnce(oldMode, newMode, "mode page fallback to pad")

replaceExtensionOnce('if queueTryClick("map", {State.QueueMap}) then',
    'if queueTryClick("map", {State.QueueMap, State.QueueMap == "Radioactive Rampage" and "Radioactive" or State.QueueMap}) then',
    "Radioactive Rampage map label fallback")
replaceExtensionOnce('{"Create Match", "Start Match", "Start Game", "Start", "Join"}',
    '{"Create Match", "Create Lobby", "Create", "Start Match", "Start Game", "Start", "Join", "Play", "Teleport", "Continue", "Confirm"}',
    "start lobby button aliases")
replaceExtensionOnce('local queueModeShort = State.QueueMode:gsub(" Mode$", "")',
    'local queueModeShort = State.QueueMode:gsub(" Mode$", "")\n    if State.QueueMap == "Radioactive Rampage" and State.QueueMode ~= "Classic Mode" then\n        State.QueueMode = "Classic Mode"\n        queueModeShort = "Classic"\n        saveAccountProfile()\n    end',
    "force Classic Mode for Radioactive Rampage")
]============]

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
    error("GTD v2.2.53: nested extension delimiter collision")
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
    error("GTD v2.2.53: v2.2.50 insertion marker not found in v2.2.51")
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
    error("GTD v2.2.53: v2.2.50 compiler diagnostic block not found")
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
    error("GTD v2.2.53: extended loader compiler raised: " .. tostring(runBase))
end
if type(runBase) ~= "function" then
    error("GTD v2.2.53: extended loader compile failed: "
        .. tostring(outerCompileError or runBase or "compiler returned no function"))
end
]====]
local outerStart, outerEnd = string.find(source, oldOuter, 1, true)
if not outerStart then
    error("GTD v2.2.53: outer compiler diagnostic block not found")
end
source = string.sub(source, 1, outerStart - 1)
    .. newOuter
    .. string.sub(source, outerEnd + 1)

local compileOk, runLoader, compileError = pcall(compiler, source)
if not compileOk then
    error("GTD v2.2.53: loader compiler raised: " .. tostring(runLoader))
end
if type(runLoader) ~= "function" then
    error("GTD v2.2.53: loader compile failed: " .. tostring(compileError or runLoader or "no function returned"))
end

runLoader()
print("[GTD Control Hub v2.2.53] Fixed loader + double small UI text + Classic pad / Radioactive Rampage auto-queue loaded.")
