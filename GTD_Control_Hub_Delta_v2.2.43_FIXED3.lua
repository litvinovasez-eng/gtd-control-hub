--[[
    GTD CONTROL HUB • DELTA v2.2.43
    - Adds Lava to difficulty rotation (maps to GTD's volcanic Hell difficulty ID).
    - Integrates the Survival tab into the same Control Hub window.
    - Fixes false NOT SURVIVAL mode detection using explicit flags/config plus
      the Survival no-base + active enemy fallback.
    - Makes Auto Escape enabled by default, but persists user's OFF choice.
    - Verifies character movement after local PivotTo/CFrame and reports when
      the server corrects the client-side movement instead of claiming success.
]]

local compiler = loadstring or load
if type(compiler) ~= "function" then error("GTD v2.2.43: executor compiler unavailable") end

local function http(url)
    local ok, result = pcall(function() return game:HttpGet(url) end)
    if not ok or type(result) ~= "string" or result == "" then
        error("GTD v2.2.43: download failed: " .. tostring(result))
    end
    return result
end

local function replaceExactlyOnce(text, oldText, newText, label)
    local first, last = string.find(text, oldText, 1, true)
    if not first then error("GTD v2.2.43: missing patch anchor: " .. label) end
    if string.find(text, oldText, last + 1, true) then
        error("GTD v2.2.43: ambiguous patch anchor: " .. label)
    end
    return string.sub(text, 1, first - 1) .. newText .. string.sub(text, last + 1)
end

local function replaceBetween(text, startMarker, endMarker, newText, label)
    local first = string.find(text, startMarker, 1, true)
    if not first then error("GTD v2.2.43: missing start anchor: " .. label) end
    local finish = string.find(text, endMarker, first, true)
    if not finish then error("GTD v2.2.43: missing end anchor: " .. label) end
    return string.sub(text, 1, first - 1) .. newText .. "\n" .. string.sub(text, finish)
end

local repo = "https://raw.githubusercontent.com/litvinovasez-eng/gtd-control-hub/main/"
local loaderSource = http(repo .. "GTD_Control_Hub_Delta_v2.2.37.lua")
local survivalSource = http(repo .. "GTD_Control_Hub_Delta_v2.2.40_Survival%20(1).lua")

-- Extract the Survival patch from the existing integrated Survival loader.
local patchOpen = "local survivalPatch = [=====["
local patchStart = string.find(survivalSource, patchOpen, 1, true)
if not patchStart then error("GTD v2.2.43: Survival patch declaration not found") end
local contentStart = patchStart + #patchOpen
local patchEnd = string.find(survivalSource, "]=====]", contentStart, true)
if not patchEnd then error("GTD v2.2.43: Survival patch terminator not found") end
local survivalPatch = string.sub(survivalSource, contentStart, patchEnd - 1)

-- Add Lava to the existing difficulty rotation. GTD's Volcanic Island map
-- documents this highest difficulty as HELL; use the matching dif_hell ID.
survivalPatch = replaceExactlyOnce(survivalPatch,
    "-- Add the Survival icon to the existing sidebar navigation.",
    [[-- Add the volcanic Lava/Hell difficulty to the existing auto-rotation and vote map.
source = plainReplace(source,
    'local DifficultyOptions = {"Easy", "Normal", "Hard", "Insane", "Impossible", "Apocalypse"}',
    'local DifficultyOptions = {"Easy", "Normal", "Hard", "Insane", "Impossible", "Apocalypse", "Lava"}',
    "Lava difficulty option", 1)
source = plainReplace(source,
    '    Apocalypse = "dif_apocalypse",',
    '    Apocalypse = "dif_apocalypse",\n    Lava = "dif_hell",',
    "Lava difficulty remote ID", 1)
source = plainReplace(source,
    "Unsupported difficulty name; choose Easy through Apocalypse",
    "Unsupported difficulty name; choose Easy through Lava",
    "Lava difficulty validation message", 1)

-- Add the Survival icon to the existing sidebar navigation.]],
    "Lava difficulty integration")

-- Put the entire Survival page in a nested do-scope so its local variables do
-- not inflate the main Control Hub chunk's local-register count.
survivalPatch = replaceExactlyOnce(survivalPatch,
    "local survivalPageSource = [====[\n",
    "local survivalPageSource = [====[\ndo\n",
    "isolate Survival page locals")
survivalPatch = replaceExactlyOnce(survivalPatch,
    "end)\n]====]\n\nsource = plainReplace(source,",
    "end)\nend -- isolated Survival page scope\n]====]\n\nsource = plainReplace(source,",
    "close Survival page local scope")

-- Compile the injected Survival page in its own function chunk. A do/end block
-- alone still shares the parent chunk's 200-register budget in this large hub.
survivalPatch = replaceExactlyOnce(survivalPatch,
    '    survivalPageSource .. "\\n-- Minimize, close, drag and page controls.",',
    [[    "local function __GTDCH_InitSurvivalPage()\n" .. survivalPageSource
        .. "\nend\n__GTDCH_InitSurvivalPage()\n"
        .. "-- Minimize, close, drag and page controls.",]],
    "isolate Survival page compiler chunk")

-- Auto Escape defaults ON. An explicit OFF preference is retained in getgenv().
survivalPatch = replaceExactlyOnce(survivalPatch,
    "State.SurvivalAutoEscape = State.SurvivalAutoEscape == true",
    "State.SurvivalAutoEscape = State.SurvivalAutoEscape == true or ENV.__GTDCH_SURVIVAL_AUTO_ESCAPE ~= false",
    "Auto Escape default")
survivalPatch = replaceExactlyOnce(survivalPatch,
    'setStatus(enabled and "Survival Auto Escape enabled" or "Survival Auto Escape disabled",',
    'ENV.__GTDCH_SURVIVAL_AUTO_ESCAPE = enabled\n        setStatus(enabled and "Survival Auto Escape enabled" or "Survival Auto Escape disabled",',
    "persist Auto Escape toggle")

-- Mode detection: do not treat generic attributes like Mode="Classic" as proof
-- that this is not Survival. Look for positive Survival flags/config first; when
-- tags are absent, infer Survival from active enemy_ entities and no BaseHP fields.
local survivalModeFunction = [[local function survivalModeInfo(context)
    if not context then return nil, "No active Context" end

    local tokens = {}
    local explicitSurvival = false
    local function addToken(value)
        if type(value) == "string" and value ~= "" then
            table.insert(tokens, value)
        end
    end
    local function scanObject(object)
        if not object then return end
        for _, key in ipairs({"IsSurvivalMode", "SurvivalMode", "IsSurvival"}) do
            if object:GetAttribute(key) == true then explicitSurvival = true end
        end
        for _, key in ipairs({
            "Mode", "ModeName", "GameMode", "GameModeName", "ModeType",
            "ModeId", "GameModeId", "Type", "MapName", "LevelName",
        }) do
            addToken(object:GetAttribute(key))
        end
        addToken(object.Name)
    end

    scanObject(context)
    scanObject(Workspace)
    local mapFolder = context:FindFirstChild("Map")
    scanObject(mapFolder)

    local rawConfig = context:GetAttribute("Config")
    if type(rawConfig) == "string" then
        local ok, config = pcall(function() return HttpService:JSONDecode(rawConfig) end)
        if ok and type(config) == "table" then
            for _, key in ipairs({"mode", "modeName", "gameMode", "gameModeName", "modeType", "modeId", "gameModeId", "type", "mapName", "levelName"}) do
                addToken(config[key])
            end
            if config.isSurvivalMode == true or config.survivalMode == true or config.isSurvival == true then
                explicitSurvival = true
            end
        end
    end
    local joined = string.lower(table.concat(tokens, " "))
    if explicitSurvival or string.find(joined, "survival", 1, true) then
        return true, "Survival flag/config"
    end

    local entities = survivalGetEntities(context)
    local hasActiveEnemy = false
    if entities then
        for _, model in ipairs(entities:GetChildren()) do
            if model.Name:match("^enemy_") then
                local hp = tonumber(model:GetAttribute("Health"))
                    or tonumber(model:GetAttribute("CurrentHealth"))
                    or tonumber(model:GetAttribute("HP"))
                local humanoid = model:FindFirstChildWhichIsA("Humanoid", true)
                if (hp == nil or hp > 0) and (not humanoid or humanoid.Health > 0) then
                    hasActiveEnemy = true
                    break
                end
            end
        end
    end

    local hasBaseHealth = false
    local function checkBaseAttributes(object)
        if not object then return end
        for key in pairs(object:GetAttributes()) do
            if string.match(key, "^BaseHP") or key == "BaseHealth" then
                hasBaseHealth = true
                return
            end
        end
    end
    checkBaseAttributes(context)
    checkBaseAttributes(Workspace)
    if context:FindFirstChild("Bases") or context:FindFirstChild("Base") then
        hasBaseHealth = true
    end

    -- GTD Survival has no bases: an active enemy wave with no base-health fields
    -- is the fallback signal when the game omits a SurvivalMode/Config attribute.
    if hasActiveEnemy and not hasBaseHealth then
        return true, "Inferred Survival: active enemies and no base health"
    end

    -- Unrecognized mode tags are UNKNOWN, not NOT SURVIVAL. This prevents generic
    -- map labels from disabling the Survival watcher by mistake.
    return nil, (#tokens > 0 and table.concat(tokens, " / ") or "Mode tag unavailable")
end]]
survivalPatch = replaceBetween(survivalPatch,
    "local function survivalModeInfo(context)",
    "\nlocal function survivalEnemyPosition",
    survivalModeFunction,
    "Survival mode detector")

-- Auto Escape only runs after Survival is positively identified.
survivalPatch = replaceExactlyOnce(survivalPatch,
    "if State.SurvivalAutoEscape and context and modeIsSurvival ~= false",
    "if State.SurvivalAutoEscape and context and modeIsSurvival == true",
    "strict positive Survival gate")

-- Use a survival-specific live check as a fallback if the base automation's
-- RoundLive flag has not caught up yet after the Survival Context is created.
local liveHelper = [[local function survivalIsLive(context)
    if State.RoundLive then return true end
    if not context then return false end
    local started = tonumber(context:GetAttribute("GameStartTime"))
        or tonumber(Workspace:GetAttribute("GameStartTime")) or 0
    if started <= 0 then return false end
    local endTime = context:GetAttribute("GameEndTime")
    if endTime == true then return false end
    if type(endTime) == "number" and endTime >= 1000000000 then
        local now = os.time()
        local ok, serverNow = pcall(function() return Workspace:GetServerTimeNow() end)
        if ok and type(serverNow) == "number" then now = serverNow end
        if endTime <= now then return false end
    end
    return true
end

]]
survivalPatch = replaceExactlyOnce(survivalPatch,
    "local survivalLastTeleportAt = 0",
    liveHelper .. "local survivalLastTeleportAt = 0",
    "Survival live-round fallback")
survivalPatch = replaceExactlyOnce(survivalPatch,
    "elseif not State.RoundLive then\n            SurvivalStatusValue.Text = \"Waiting for live round\"",
    "elseif not survivalIsLive(context) then\n            SurvivalStatusValue.Text = \"Waiting for live round\"",
    "Survival status live check")
survivalPatch = replaceExactlyOnce(survivalPatch,
    "and State.RoundLive and root and nearestDistance",
    "and survivalIsLive(context) and root and nearestDistance",
    "Survival escape live check")

-- Teleport with a post-move position check. PivotTo alone can return normally even
-- when the server immediately corrects the local character back to its old position.
local teleportBlock = [[                local beforePosition = root.Position
                local targetCFrame = CFrame.new(destination) * CFrame.Angles(0, math.rad(root.Orientation.Y), 0)
                local moved, teleportError = pcall(function()
                    character:PivotTo(targetCFrame)
                    local moveRoot = character:FindFirstChild("HumanoidRootPart")
                    if moveRoot then
                        moveRoot.CFrame = targetCFrame
                        moveRoot.AssemblyLinearVelocity = Vector3.zero
                        moveRoot.AssemblyAngularVelocity = Vector3.zero
                    end
                end)
                if moved then
                    task.wait(0.16)
                    local verifyRoot = character:FindFirstChild("HumanoidRootPart")
                    local didMove = verifyRoot and (verifyRoot.Position - beforePosition).Magnitude >= 8
                    local nearTarget = verifyRoot and (verifyRoot.Position - destination).Magnitude <= 16
                    if not (didMove and nearTarget) then
                        -- One controlled retry. If the server rejects client movement, report it clearly.
                        pcall(function()
                            character:PivotTo(targetCFrame)
                            local retryRoot = character:FindFirstChild("HumanoidRootPart")
                            if retryRoot then
                                retryRoot.CFrame = targetCFrame
                                retryRoot.AssemblyLinearVelocity = Vector3.zero
                                retryRoot.AssemblyAngularVelocity = Vector3.zero
                            end
                        end)
                        task.wait(0.18)
                        verifyRoot = character:FindFirstChild("HumanoidRootPart")
                        didMove = verifyRoot and (verifyRoot.Position - beforePosition).Magnitude >= 8
                        nearTarget = verifyRoot and (verifyRoot.Position - destination).Magnitude <= 16
                    end
                    if didMove and nearTarget then
                        SurvivalLastEscapeValue.Text = string.format(
                            "Last escape: moved %.1f studs • nearest bug %.1f", (verifyRoot.Position - beforePosition).Magnitude, destinationDistance)
                        SurvivalStatusValue.Text = "ESCAPED • scanning for next threat"
                        setStatus("Survival Auto Escape • character movement confirmed", Theme.green)
                    else
                        SurvivalStatusValue.Text = "Server corrected teleport"
                        setStatus("Client moved locally, but the server corrected the character position; server-side teleport is not exposed", Theme.red)
                        warn("[GTD Survival] PivotTo did not persist; server corrected the character position")
                    end
                else
                    SurvivalStatusValue.Text = "Teleport failed"
                    warn("[GTD Survival] Teleport failed: " .. tostring(teleportError))
                end]]
survivalPatch = replaceBetween(survivalPatch,
    "                local yaw = math.rad(root.Orientation.Y)",
    "\n            else\n                SurvivalStatusValue.Text = escapeError or \"No safe landing point\"",
    teleportBlock,
    "verified Survival teleport")

-- Inject the Survival patch before the v2.2.37 loader compiles its final hub source.
local compileAnchor = "local compile = loadstring or load"
local compileStart, compileEnd = string.find(loaderSource, compileAnchor, 1, true)
if not compileStart then error("GTD v2.2.43: v2.2.37 compile anchor not found") end
if string.find(loaderSource, compileAnchor, compileEnd + 1, true) then
    error("GTD v2.2.43: v2.2.37 compile anchor is ambiguous")
end

-- Improve the inner compiler diagnostic so Delta shows the actual Luau error, not nil.
loaderSource = replaceExactlyOnce(loaderSource,
[[local compiled, runBase = pcall(compile, source)
if not compiled or type(runBase) ~= "function" then
    error("GTD Control Hub v2.2.37: patched source compile failed: " .. tostring(runBase))
end]],
[[local compiled, runBase, innerCompileError = pcall(compile, source)
if not compiled then
    error("GTD Control Hub v2.2.43: patched source compiler raised: " .. tostring(runBase))
end
if type(runBase) ~= "function" then
    error("GTD Control Hub v2.2.43: patched source compile failed: "
        .. tostring(innerCompileError or runBase or "compiler returned no function"))
end]],
"preserve inner compiler diagnostic")

-- Keep the injected Survival patch helpers in their own lexical scope.
-- This prevents its local functions from exhausting the loader's 200-register budget.
local patchedLoader = string.sub(loaderSource, 1, compileStart - 1)
    .. "do\n" .. survivalPatch .. "\nend\n"
    .. string.sub(loaderSource, compileStart)
patchedLoader = patchedLoader:gsub("2%.2%.37", "2.2.43")

local compiled, runLoader, loaderCompileError = pcall(compiler, patchedLoader)
if not compiled then
    error("GTD v2.2.43: integrated loader compiler raised: " .. tostring(runLoader))
end
if type(runLoader) ~= "function" then
    error("GTD v2.2.43: integrated loader compile failed: "
        .. tostring(loaderCompileError or runLoader or "compiler returned no function"))
end

runLoader()
print("[GTD Control Hub v2.2.43] Lava difficulty + corrected Survival detection and verified Auto Escape loaded.")
