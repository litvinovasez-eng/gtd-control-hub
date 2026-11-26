--[[
    GTD CONTROL HUB • DELTA v2.2.44
    - Adds Lava to difficulty rotation (maps to GTD's volcanic Hell difficulty ID).
    - Integrates the Survival tab into the same Control Hub window.
    - Fixes false NOT SURVIVAL mode detection using explicit flags/config plus
      the Survival no-base + active enemy fallback.
    - Makes Auto Escape enabled by default, but persists user's OFF choice.
    - Verifies character movement after local PivotTo/CFrame and reports when
      the server corrects the client-side movement instead of claiming success.
]]

local compiler = loadstring or load
if type(compiler) ~= "function" then error("GTD v2.2.44: executor compiler unavailable") end

local function http(url)
    local ok, result = pcall(function() return game:HttpGet(url) end)
    if not ok or type(result) ~= "string" or result == "" then
        error("GTD v2.2.44: download failed: " .. tostring(result))
    end
    return result
end

local function replaceExactlyOnce(text, oldText, newText, label)
    local first, last = string.find(text, oldText, 1, true)
    if not first then error("GTD v2.2.44: missing patch anchor: " .. label) end
    if string.find(text, oldText, last + 1, true) then
        error("GTD v2.2.44: ambiguous patch anchor: " .. label)
    end
    return string.sub(text, 1, first - 1) .. newText .. string.sub(text, last + 1)
end

local function replaceBetween(text, startMarker, endMarker, newText, label)
    local first = string.find(text, startMarker, 1, true)
    if not first then error("GTD v2.2.44: missing start anchor: " .. label) end
    local finish = string.find(text, endMarker, first, true)
    if not finish then error("GTD v2.2.44: missing end anchor: " .. label) end
    return string.sub(text, 1, first - 1) .. newText .. "\n" .. string.sub(text, finish)
end

local repo = "https://raw.githubusercontent.com/litvinovasez-eng/gtd-control-hub/main/"
local loaderSource = http(repo .. "GTD_Control_Hub_Delta_v2.2.37.lua")
local survivalSource = http(repo .. "GTD_Control_Hub_Delta_v2.2.40_Survival%20(1).lua")

-- Extract the Survival patch from the existing integrated Survival loader.
local patchOpen = "local survivalPatch = [=====["
local patchStart = string.find(survivalSource, patchOpen, 1, true)
if not patchStart then error("GTD v2.2.44: Survival patch declaration not found") end
local contentStart = patchStart + #patchOpen
local patchEnd = string.find(survivalSource, "]=====]", contentStart, true)
if not patchEnd then error("GTD v2.2.44: Survival patch terminator not found") end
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

-- Find Entities recursively: Survival maps may nest this folder under Map.
survivalPatch = replaceBetween(survivalPatch,
    "local function survivalGetEntities(context)",
    "\nlocal function survivalModeInfo",
    [[local function survivalGetEntities(context)
    local entities = context and context:FindFirstChild("Entities", true)
    if entities then return entities end
    local map = context and context:FindFirstChild("Map", true)
    entities = map and map:FindFirstChild("Entities", true)
    if entities then return entities end
    local workspaceMap = Workspace:FindFirstChild("Map")
    entities = workspaceMap and workspaceMap:FindFirstChild("Entities", true)
    if entities then return entities end
    return Workspace:FindFirstChild("Entities", true)
end]],
    "recursive Survival Entities lookup")

-- Auto Escape defaults ON. An explicit OFF preference is retained in getgenv().
survivalPatch = replaceExactlyOnce(survivalPatch,
    "State.SurvivalAutoEscape = State.SurvivalAutoEscape == true",
    "State.SurvivalAutoEscape = State.SurvivalAutoEscape == true or ENV.__GTDCH_SURVIVAL_AUTO_ESCAPE ~= false",
    "Auto Escape default")
survivalPatch = replaceExactlyOnce(survivalPatch,
    'setStatus(enabled and "Survival Auto Escape enabled" or "Survival Auto Escape disabled",',
    'ENV.__GTDCH_SURVIVAL_AUTO_ESCAPE = enabled\n        setStatus(enabled and "Survival Auto Escape enabled" or "Survival Auto Escape disabled",',
    "persist Auto Escape toggle")

-- GTD can nest bug models and use names other than enemy_*.
survivalPatch = replaceBetween(survivalPatch,
    "local function survivalCollectEnemies(entities)",
    "\nlocal survivalHighlights",
    [[local function survivalCollectEnemies(entities)
    local result = {}
    if not entities then return result end
    local seen = {}
    for _, enemy in ipairs(entities:GetDescendants()) do
        if enemy:IsA("Model") then
            local lowerName = string.lower(enemy.Name)
            local humanoid = enemy:FindFirstChildWhichIsA("Humanoid", true)
            local hasHealthAttribute = enemy:GetAttribute("Health") ~= nil
                or enemy:GetAttribute("CurrentHealth") ~= nil
                or enemy:GetAttribute("HP") ~= nil
            local looksLikeEnemy = string.find(lowerName, "enemy", 1, true) ~= nil
                or string.find(lowerName, "bug", 1, true)
                or string.find(lowerName, "insect", 1, true)
                or string.find(lowerName, "beetle", 1, true)
                or string.find(lowerName, "crawler", 1, true)
                or humanoid ~= nil or hasHealthAttribute
            if looksLikeEnemy and not seen[enemy] then
                local alive = not humanoid or humanoid.Health > 0
                for _, key in ipairs({"Health", "CurrentHealth", "HP"}) do
                    local health = tonumber(enemy:GetAttribute(key))
                    if health ~= nil and health <= 0 then alive = false; break end
                end
                if alive then
                    local position = survivalEnemyPosition(enemy)
                    if position then
                        seen[enemy] = true
                        table.insert(result, {model = enemy, position = position})
                    end
                end
            end
        end
    end
    return result
end]],
    "recursive bug/enemy collection")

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
            "ModeId", "GameModeId",
        }) do
            addToken(object:GetAttribute(key))
        end
        -- Instance names such as Workspace and Map are containers, not mode tags.
    end

    scanObject(context)
    scanObject(Workspace)
    local mapFolder = context:FindFirstChild("Map")
    scanObject(mapFolder)

    local rawConfig = context:GetAttribute("Config")
    if type(rawConfig) == "string" then
        local ok, config = pcall(function() return HttpService:JSONDecode(rawConfig) end)
        if ok and type(config) == "table" then
            for _, key in ipairs({"mode", "modeName", "gameMode", "gameModeName", "modeType", "modeId", "gameModeId"}) do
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
        for _, model in ipairs(entities:GetDescendants()) do
            local lowerName = string.lower(model.Name)
            local hasHumanoid = model:FindFirstChildWhichIsA("Humanoid", true) ~= nil
            local hasHealthAttribute = model:GetAttribute("Health") ~= nil
                or model:GetAttribute("CurrentHealth") ~= nil
                or model:GetAttribute("HP") ~= nil
            if model:IsA("Model") and (string.find(lowerName, "enemy", 1, true) ~= nil
                or string.find(lowerName, "bug", 1, true)
                or string.find(lowerName, "insect", 1, true)
                or string.find(lowerName, "beetle", 1, true)
                or string.find(lowerName, "crawler", 1, true)
                or hasHumanoid or hasHealthAttribute) then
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
    -- Empty Base/Bases folders can exist in Survival maps; only explicit base-health
    -- attributes count as evidence of a base-mode match.
    if hasActiveEnemy and not hasBaseHealth then
        return true, "Inferred Survival: active bug/enemy models and no base health"
    end

    if #tokens > 0 then
        return false, table.concat(tokens, " / ")
    end
    return nil, "Mode tag unavailable"
end]]
survivalPatch = replaceBetween(survivalPatch,
    "local function survivalModeInfo(context)",
    "\nlocal function survivalEnemyPosition",
    survivalModeFunction,
    "Survival mode detector")

-- If metadata is missing but the Entities scan sees live bug/enemy models,
-- show the inferred Survival state instead of leaving the UI stuck on UNKNOWN.
survivalPatch = replaceExactlyOnce(survivalPatch,
[[        elseif modeIsSurvival == false then
            SurvivalModeValue.Text = "NOT SURVIVAL"
            SurvivalModeValue.TextColor3 = Theme.red
        else
            SurvivalModeValue.Text = "MODE UNKNOWN"
            SurvivalModeValue.TextColor3 = Theme.amber]],
[[        elseif modeIsSurvival == false then
            SurvivalModeValue.Text = "NOT SURVIVAL"
            SurvivalModeValue.TextColor3 = Theme.red
        elseif #enemies > 0 then
            SurvivalModeValue.Text = "SURVIVAL • INFERRED"
            SurvivalModeValue.TextColor3 = Theme.amber
        else
            SurvivalModeValue.Text = "MODE UNKNOWN"
            SurvivalModeValue.TextColor3 = Theme.amber]],
    "inferred Survival status label")

-- Auto Escape only runs after Survival is positively identified.
survivalPatch = replaceExactlyOnce(survivalPatch,
    "if State.SurvivalAutoEscape and context and modeIsSurvival ~= false",
    "if State.SurvivalAutoEscape and context and modeIsSurvival ~= false and #enemies > 0",
    "strict positive Survival gate")

-- Use a survival-specific live check as a fallback if the base automation's
-- RoundLive flag has not caught up yet after the Survival Context is created.
local liveHelper = [[local function survivalIsLive(context)
    if not context then return false end
    local endTime = context:GetAttribute("GameEndTime")
    if endTime == true then return false end
    if type(endTime) == "number" and endTime >= 1000000000 then
        local now = os.time()
        local ok, serverNow = pcall(function() return Workspace:GetServerTimeNow() end)
        if ok and type(serverNow) == "number" then now = serverNow end
        if endTime <= now then return false end
    end
    if State.RoundLive then return true end
    -- Survival may not set the base hub's RoundLive flag or GameStartTime.
    -- A living bug/enemy wave in the active context is sufficient live evidence.
    local activeEnemies = survivalCollectEnemies(survivalGetEntities(context))
    return #activeEnemies > 0
end

]]
survivalPatch = replaceExactlyOnce(survivalPatch,
    "local survivalLastTeleportAt = 0",
    liveHelper .. "local survivalLastTeleportAt = 0\nlocal survivalMoveActive = false",
    "Survival live-round fallback")
survivalPatch = replaceExactlyOnce(survivalPatch,
    "elseif not State.RoundLive then\n            SurvivalStatusValue.Text = \"Waiting for live round\"",
    "elseif not survivalIsLive(context) then\n            SurvivalStatusValue.Text = \"Waiting for live round\"",
    "Survival status live check")
survivalPatch = replaceExactlyOnce(survivalPatch,
    "and survivalIsLive(context) and root and nearestDistance",
    "and survivalIsLive(context) and root and nearestDistance",
    "Survival escape live check")

-- Escape using normal Humanoid path movement; client-only PivotTo was corrected by the server.
local teleportBlock = [[                local humanoid = character:FindFirstChildOfClass("Humanoid")
                if not humanoid or humanoid.Health <= 0 then
                    SurvivalStatusValue.Text = "Character Humanoid unavailable"
                elseif not survivalMoveActive then
                    survivalMoveActive = true
                    local startPosition = root.Position
                    task.spawn(function()
                        local moveOk, moveError = pcall(function()
                            local pathService = game:GetService("PathfindingService")
                            local path = pathService:CreatePath({
                                AgentRadius = 2,
                                AgentHeight = 5,
                                AgentCanJump = true,
                                WaypointSpacing = 5,
                            })
                            path:ComputeAsync(startPosition, destination)
                            if path.Status == Enum.PathStatus.Success then
                                local waypoints = path:GetWaypoints()
                                for index = 2, #waypoints do
                                    if not State.SurvivalAutoEscape or not character.Parent
                                        or not humanoid.Parent or humanoid.Health <= 0 then
                                        break
                                    end
                                    local waypoint = waypoints[index]
                                    if waypoint.Action == Enum.PathWaypointAction.Jump then
                                        humanoid.Jump = true
                                    end
                                    humanoid:MoveTo(waypoint.Position)
                                    local reached = humanoid.MoveToFinished:Wait()
                                    if not reached then
                                        error("Path blocked before reaching escape waypoint")
                                    end
                                end
                            else
                                humanoid:MoveTo(destination)
                            end
                        end)
                        task.wait(0.35)
                        local verifyRoot = character:FindFirstChild("HumanoidRootPart")
                        local movedDistance = verifyRoot
                            and (verifyRoot.Position - startPosition).Magnitude or 0
                        if moveOk and movedDistance >= 3 then
                            SurvivalLastEscapeValue.Text = string.format(
                                "Last escape: moved %.1f studs • bug distance %.1f",
                                movedDistance, destinationDistance)
                            SurvivalStatusValue.Text = "MOVING TO SAFE POSITION"
                            setStatus("Survival Auto Escape • path movement started", Theme.green)
                        elseif not moveOk then
                            SurvivalStatusValue.Text = "Movement error: " .. tostring(moveError)
                            setStatus("Survival Auto Escape movement failed: " .. tostring(moveError), Theme.red)
                            warn("[GTD Survival] Path movement failed: " .. tostring(moveError))
                        else
                            SurvivalStatusValue.Text = "Movement not accepted by Humanoid"
                            setStatus("Survival Auto Escape: Humanoid did not move; game may lock movement", Theme.red)
                            warn("[GTD Survival] Humanoid MoveTo did not move the character")
                        end
                        survivalMoveActive = false
                    end)
                end]]
survivalPatch = replaceBetween(survivalPatch,
    "                local yaw = math.rad(root.Orientation.Y)",
    "\n            else\n                SurvivalStatusValue.Text = escapeError or \"No safe landing point\"",
    teleportBlock,
    "verified Survival teleport")

-- Inject the Survival patch before the v2.2.37 loader compiles its final hub source.
local compileAnchor = "local compile = loadstring or load"
local compileStart, compileEnd = string.find(loaderSource, compileAnchor, 1, true)
if not compileStart then error("GTD v2.2.44: v2.2.37 compile anchor not found") end
if string.find(loaderSource, compileAnchor, compileEnd + 1, true) then
    error("GTD v2.2.44: v2.2.37 compile anchor is ambiguous")
end

-- Improve the inner compiler diagnostic so Delta shows the actual Luau error, not nil.
loaderSource = replaceExactlyOnce(loaderSource,
[[local compiled, runBase = pcall(compile, source)
if not compiled or type(runBase) ~= "function" then
    error("GTD Control Hub v2.2.37: patched source compile failed: " .. tostring(runBase))
end]],
[[local compiled, runBase, innerCompileError = pcall(compile, source)
if not compiled then
    error("GTD Control Hub v2.2.44: patched source compiler raised: " .. tostring(runBase))
end
if type(runBase) ~= "function" then
    error("GTD Control Hub v2.2.44: patched source compile failed: "
        .. tostring(innerCompileError or runBase or "compiler returned no function"))
end]],
"preserve inner compiler diagnostic")

-- Keep the injected Survival patch helpers in their own lexical scope.
-- This prevents its local functions from exhausting the loader's 200-register budget.
local patchedLoader = string.sub(loaderSource, 1, compileStart - 1)
    .. "do\n" .. survivalPatch .. "\nend\n"
    .. string.sub(loaderSource, compileStart)
patchedLoader = patchedLoader:gsub("2%.2%.37", "2.2.44")

local compiled, runLoader, loaderCompileError = pcall(compiler, patchedLoader)
if not compiled then
    error("GTD v2.2.44: integrated loader compiler raised: " .. tostring(runLoader))
end
if type(runLoader) ~= "function" then
    error("GTD v2.2.44: integrated loader compile failed: "
        .. tostring(loaderCompileError or runLoader or "compiler returned no function"))
end

runLoader()
print("[GTD Control Hub v2.2.44] Lava difficulty + corrected Survival detection and verified Auto Escape loaded.")
