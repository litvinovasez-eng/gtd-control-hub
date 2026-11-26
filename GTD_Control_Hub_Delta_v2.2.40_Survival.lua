--[[
    GTD CONTROL HUB • DELTA v2.2.40 SURVIVAL INTEGRATION

    This is an additive loader for the existing gtd239.lua hub.
    It adds a dedicated Survival tab to the original window and keeps the
    existing Dashboard, Macro Recorder, Automation and Settings pages intact.

    Survival features:
      • Scans active GTD Context.Entities for enemy_ models.
      • Shows enemy count and nearest threat distance.
      • Optional Auto Escape: teleports to a grounded point farther from enemies.
      • Adjustable threat radius and desired safe distance.

    Auto Escape is OFF by default. Enable it from the Survival tab while in
    Survival Mode. It pauses when the context explicitly identifies another mode.
    This file has syntax validation only; live Roblox/Delta behavior is not tested.
]]

local SOURCE_LOADER_URL = "https://raw.githubusercontent.com/litvinovasez-eng/gtd-control-hub/main/gtd239.lua"
local compiler = loadstring or load
if type(compiler) ~= "function" then
    error("GTD Control Hub v2.2.40: executor compiler unavailable")
end

local fetched, wrapperSource = pcall(function()
    return game:HttpGet(SOURCE_LOADER_URL)
end)
if not fetched or type(wrapperSource) ~= "string" or wrapperSource == "" then
    error("GTD Control Hub v2.2.40: could not download existing gtd239.lua: " .. tostring(wrapperSource))
end

local function replaceExactlyOnce(haystack, needle, replacement, label)
    local first, last = string.find(haystack, needle, 1, true)
    if not first then
        error("GTD Control Hub v2.2.40: missing patch anchor: " .. tostring(label))
    end
    if string.find(haystack, needle, last + 1, true) then
        error("GTD Control Hub v2.2.40: ambiguous patch anchor: " .. tostring(label))
    end
    return string.sub(haystack, 1, first - 1) .. replacement .. string.sub(haystack, last + 1)
end

-- The existing loader is upgraded in-memory; the repository's gtd239.lua is not modified.
local oldVersionLine = 'loaderSource = loaderSource:gsub("2%.2%.37", "2.2.39")'
local newVersionLine = 'loaderSource = loaderSource:gsub("2%.2%.37", "2.2.40")'
local survivalIntegration = [====[
local survivalPatchCode = [=====[
-- Add a dedicated Survival navigation page to the existing hub.
source = plainReplace(source,
    '    {name="Settings", icon="⚙"},',
    '    {name="Settings", icon="⚙"},\n    {name="Survival", icon="☣"},',
    "Survival navigation item", 1)

local survivalPageSource = [==[
-- Page: Survival. These controls are independent from the normal macro / wave automation.
State.SurvivalAutoEscape = State.SurvivalAutoEscape == true
State.SurvivalBugESP = State.SurvivalBugESP == true
State.SurvivalThreatRadius = math.clamp(tonumber(State.SurvivalThreatRadius) or 48, 24, 80)
State.SurvivalSafeDistance = math.clamp(tonumber(State.SurvivalSafeDistance) or 58, 32, 100)

local SurvivalPage = createPage("Survival")
pageTitle(SurvivalPage, "Survival", "Player threat detection • automatic escape controls")

local SurvivalTelemetry = card(
    SurvivalPage,
    UDim2.fromOffset(24, 92),
    UDim2.new(1, -48, 0, 126),
    Theme.green
)
label(SurvivalTelemetry, "SURVIVAL TELEMETRY", 9, Theme.muted, Enum.Font.GothamBold, {
    Position = UDim2.fromOffset(18, 10), Size = UDim2.fromOffset(220, 16),
    TextXAlignment = Enum.TextXAlignment.Left,
})
label(SurvivalTelemetry, "MODE", 8, Theme.muted, Enum.Font.GothamBold, {
    Position = UDim2.fromOffset(18, 34), Size = UDim2.fromOffset(100, 13),
    TextXAlignment = Enum.TextXAlignment.Left,
})
local SurvivalModeValue = label(SurvivalTelemetry, "WAITING", 15, Theme.text, Enum.Font.GothamBold, {
    Position = UDim2.fromOffset(18, 50), Size = UDim2.fromOffset(220, 22),
    TextXAlignment = Enum.TextXAlignment.Left,
})
label(SurvivalTelemetry, "DETECTED BUGS", 8, Theme.muted, Enum.Font.GothamBold, {
    Position = UDim2.new(0.34, 0, 0, 34), Size = UDim2.fromOffset(150, 13),
    TextXAlignment = Enum.TextXAlignment.Left,
})
local SurvivalEnemyCountValue = label(SurvivalTelemetry, "0", 19, Theme.green, Enum.Font.GothamBold, {
    Position = UDim2.new(0.34, 0, 0, 49), Size = UDim2.fromOffset(100, 24),
    TextXAlignment = Enum.TextXAlignment.Left,
})
label(SurvivalTelemetry, "NEAREST THREAT", 8, Theme.muted, Enum.Font.GothamBold, {
    Position = UDim2.new(0.58, 0, 0, 34), Size = UDim2.fromOffset(150, 13),
    TextXAlignment = Enum.TextXAlignment.Left,
})
local SurvivalNearestValue = label(SurvivalTelemetry, "—", 15, Theme.text, Enum.Font.GothamBold, {
    Position = UDim2.new(0.58, 0, 0, 50), Size = UDim2.fromOffset(180, 22),
    TextXAlignment = Enum.TextXAlignment.Left,
})
local SurvivalLastEscapeValue = label(SurvivalTelemetry, "Last escape: never", 9, Theme.muted, Enum.Font.Gotham, {
    Position = UDim2.fromOffset(18, 91), Size = UDim2.new(1, -36, 0, 17),
    TextXAlignment = Enum.TextXAlignment.Left,
})
local SurvivalStatusValue = label(SurvivalTelemetry, "Waiting for a live Survival match", 9, Theme.muted, Enum.Font.Gotham, {
    Position = UDim2.new(0.58, 0, 0, 91), Size = UDim2.new(0.42, -24, 0, 17),
    TextXAlignment = Enum.TextXAlignment.Right,
    TextTruncate = Enum.TextTruncate.AtEnd,
})

local SurvivalControls = card(
    SurvivalPage,
    UDim2.fromOffset(24, 234),
    UDim2.new(1, -48, 0, 350),
    Theme.accent
)
label(SurvivalControls, "SURVIVAL FUNCTIONS", 9, Theme.muted, Enum.Font.GothamBold, {
    Position = UDim2.fromOffset(18, 12), Size = UDim2.fromOffset(220, 16),
    TextXAlignment = Enum.TextXAlignment.Left,
})
createToggle(
    SurvivalControls,
    "AUTO ESCAPE",
    "Teleport away when a bug enters the threat radius",
    "SurvivalAutoEscape",
    UDim2.fromOffset(14, 36),
    function(enabled)
        if enabled then
            setStatus("Survival Auto Escape enabled", Theme.green)
        else
            setStatus("Survival Auto Escape disabled", Theme.muted)
        end
    end
)
createToggle(
    SurvivalControls,
    "BUG ESP",
    "Outline detected bugs through the map",
    "SurvivalBugESP",
    UDim2.fromOffset(14, 102),
    function(enabled)
        setStatus(enabled and "Survival Bug ESP enabled" or "Survival Bug ESP disabled", enabled and Theme.green or Theme.muted)
    end
)

label(SurvivalControls, "THREAT RADIUS", 9, Theme.muted, Enum.Font.GothamBold, {
    Position = UDim2.fromOffset(20, 180), Size = UDim2.fromOffset(180, 20),
    TextXAlignment = Enum.TextXAlignment.Left,
})
local SurvivalRadiusValue = label(SurvivalControls, "48 studs", 10, Theme.text, Enum.Font.GothamBold, {
    Position = UDim2.new(1, -300, 0, 179), Size = UDim2.fromOffset(100, 22),
    TextXAlignment = Enum.TextXAlignment.Center,
})
label(SurvivalControls, "DESIRED SAFE DISTANCE", 9, Theme.muted, Enum.Font.GothamBold, {
    Position = UDim2.fromOffset(20, 239), Size = UDim2.fromOffset(220, 20),
    TextXAlignment = Enum.TextXAlignment.Left,
})
local SurvivalSafeValue = label(SurvivalControls, "58 studs", 10, Theme.text, Enum.Font.GothamBold, {
    Position = UDim2.new(1, -300, 0, 238), Size = UDim2.fromOffset(100, 22),
    TextXAlignment = Enum.TextXAlignment.Center,
})

local function refreshSurvivalSettings()
    SurvivalRadiusValue.Text = tostring(State.SurvivalThreatRadius) .. " studs"
    SurvivalSafeValue.Text = tostring(State.SurvivalSafeDistance) .. " studs"
end

secondaryButton(SurvivalControls, "−", UDim2.new(1, -184, 0, 176), UDim2.fromOffset(48, 28), function()
    State.SurvivalThreatRadius = math.clamp(State.SurvivalThreatRadius - 4, 24, 80)
    refreshSurvivalSettings()
end)
secondaryButton(SurvivalControls, "+", UDim2.new(1, -124, 0, 176), UDim2.fromOffset(48, 28), function()
    State.SurvivalThreatRadius = math.clamp(State.SurvivalThreatRadius + 4, 24, 80)
    refreshSurvivalSettings()
end)
secondaryButton(SurvivalControls, "−", UDim2.new(1, -184, 0, 235), UDim2.fromOffset(48, 28), function()
    State.SurvivalSafeDistance = math.clamp(State.SurvivalSafeDistance - 4, 32, 100)
    refreshSurvivalSettings()
end)
secondaryButton(SurvivalControls, "+", UDim2.new(1, -124, 0, 235), UDim2.fromOffset(48, 28), function()
    State.SurvivalSafeDistance = math.clamp(State.SurvivalSafeDistance + 4, 32, 100)
    refreshSurvivalSettings()
end)
label(SurvivalControls, "BUG ESP highlights detected bugs. AUTO ESCAPE only runs after you enable it.", 9, Theme.muted, Enum.Font.Gotham, {
    Position = UDim2.fromOffset(20, 294), Size = UDim2.new(1, -40, 0, 34),
    TextXAlignment = Enum.TextXAlignment.Left,
    TextWrapped = true,
})
refreshSurvivalSettings()

local function survivalGetContext()
    local current = State.ActiveContext
    if current and current.Parent then return current end
    local contexts = Workspace:FindFirstChild("Contexts")
    if not contexts then return nil end

    local best, bestScore = nil, -math.huge
    for _, context in ipairs(contexts:GetChildren()) do
        local entities = context:FindFirstChild("Entities")
        local contextMap = context:FindFirstChild("Map")
        if entities or (contextMap and contextMap:FindFirstChild("Entities")) then
            local startTime = tonumber(context:GetAttribute("GameStartTime")) or 0
            local suffix = tonumber(context.Name:match("(%d+)$")) or 0
            local score = startTime * 100000 + suffix
            if score > bestScore then
                best, bestScore = context, score
            end
        end
    end
    return best
end

local function survivalGetEntities(context)
    local entities = context and context:FindFirstChild("Entities")
    if entities then return entities end
    local contextMap = context and context:FindFirstChild("Map")
    entities = contextMap and contextMap:FindFirstChild("Entities")
    if entities then return entities end
    local map = Workspace:FindFirstChild("Map")
    entities = map and map:FindFirstChild("Entities")
    if entities then return entities end
    return Workspace:FindFirstChild("Entities")
end

local function survivalModeInfo(context)
    local tokens = {}
    local function addToken(value)
        if type(value) == "string" and value ~= "" then
            table.insert(tokens, value)
        end
    end
    local function scanObject(object)
        if not object then return false end
        local survivalFlag = object:GetAttribute("IsSurvivalMode")
        if survivalFlag == nil then survivalFlag = object:GetAttribute("SurvivalMode") end
        if survivalFlag == true then return true end
        for _, attributeName in ipairs({
            "Mode", "ModeName", "GameMode", "GameModeName",
            "ModeType", "ModeId", "GameModeId", "Type",
        }) do
            addToken(object:GetAttribute(attributeName))
        end
        return false
    end

    if scanObject(context) then return true, "Survival flag" end
    if scanObject(Workspace) then return true, "Survival flag" end

    local rawConfig = context and context:GetAttribute("Config")
    if type(rawConfig) == "string" then
        local ok, config = pcall(function() return HttpService:JSONDecode(rawConfig) end)
        if ok and type(config) == "table" then
            addToken(config.mode)
            addToken(config.modeName)
            addToken(config.gameMode)
            addToken(config.gameModeName)
            addToken(config.modeType)
            addToken(config.modeId)
            addToken(config.gameModeId)
            addToken(config.type)
            if config.isSurvivalMode == true or config.survivalMode == true then
                return true, "Config flag"
            end
        end
    end

    if #tokens == 0 then return nil, "Mode tag unavailable" end
    local combined = string.lower(table.concat(tokens, " "))
    if string.find(combined, "survival", 1, true) then
        return true, table.concat(tokens, " / ")
    end
    return false, table.concat(tokens, " / ")
end

local function survivalEnemyPosition(enemy)
    local ok, pivot = pcall(function() return enemy:GetPivot() end)
    if ok and typeof(pivot) == "CFrame" then return pivot.Position end
    local root = enemy:FindFirstChild("HumanoidRootPart", true)
        or enemy:FindFirstChild("RootPart", true)
        or enemy:FindFirstChildWhichIsA("BasePart", true)
    return root and root.Position or nil
end

local function survivalCollectEnemies(entities)
    local result = {}
    if not entities then return result end
    for _, enemy in ipairs(entities:GetChildren()) do
        if enemy.Name:match("^enemy_") then
            local alive = true
            local humanoid = enemy:FindFirstChildWhichIsA("Humanoid", true)
            if humanoid and humanoid.Health <= 0 then alive = false end
            for _, attributeName in ipairs({"Health", "CurrentHealth", "HP"}) do
                local health = tonumber(enemy:GetAttribute(attributeName))
                if health ~= nil and health <= 0 then
                    alive = false
                    break
                end
            end
            if alive then
                local position = survivalEnemyPosition(enemy)
                if position then
                    table.insert(result, {model = enemy, position = position})
                end
            end
        end
    end
    return result
end

local survivalHighlights = {}
local function survivalUpdateHighlights(enemies, modeIsSurvival)
    local seen = {}
    if State.SurvivalBugESP and modeIsSurvival ~= false then
        for _, enemy in ipairs(enemies) do
            seen[enemy.model] = true
            local highlight = survivalHighlights[enemy.model]
            if not highlight or not highlight.Parent then
                local created, object = pcall(function()
                    local h = Instance.new("Highlight")
                    h.Name = "GTD_Survival_Bug_Highlight"
                    h.Adornee = enemy.model
                    h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
                    h.FillColor = Color3.fromRGB(255, 75, 105)
                    h.OutlineColor = Color3.fromRGB(255, 220, 230)
                    h.FillTransparency = 0.78
                    h.OutlineTransparency = 0
                    h.Parent = enemy.model
                    return h
                end)
                if created then survivalHighlights[enemy.model] = object end
            end
        end
    end

    for model, highlight in pairs(survivalHighlights) do
        if not State.SurvivalBugESP or modeIsSurvival == false or not seen[model] or not model.Parent then
            pcall(function() highlight:Destroy() end)
            survivalHighlights[model] = nil
        end
    end
end

local function survivalFindEscapeDestination(character, root, enemies, currentNearest)
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.IgnoreWater = true
    local excluded = {character}
    for _, enemy in ipairs(enemies) do
        table.insert(excluded, enemy.model)
    end
    params.FilterDescendantsInstances = excluded

    local safe = State.SurvivalSafeDistance
    local rings = {
        math.clamp(safe * 0.45, 24, 48),
        math.clamp(safe * 0.65, 30, 60),
        math.clamp(safe * 0.85, 36, 72),
        math.clamp(safe * 1.05, 42, 80),
    }
    local bestPosition, bestDistance = nil, -math.huge

    for ringIndex, radius in ipairs(rings) do
        for step = 1, 16 do
            local angle = (step - 1) * (math.pi * 2 / 16) + (ringIndex % 2) * 0.11
            local x = root.Position.X + math.cos(angle) * radius
            local z = root.Position.Z + math.sin(angle) * radius
            local castOrigin = Vector3.new(x, root.Position.Y + 48, z)
            local castOk, hit = pcall(function()
                return Workspace:Raycast(castOrigin, Vector3.new(0, -150, 0), params)
            end)

            if castOk and hit and hit.Instance and hit.Instance.CanCollide then
                local candidate = hit.Position + Vector3.new(0, 3, 0)
                if math.abs(candidate.Y - root.Position.Y) <= 36 then
                    local nearestAtCandidate = math.huge
                    for _, enemy in ipairs(enemies) do
                        local distance = (candidate - enemy.position).Magnitude
                        if distance < nearestAtCandidate then
                            nearestAtCandidate = distance
                        end
                    end
                    if nearestAtCandidate > bestDistance then
                        bestDistance = nearestAtCandidate
                        bestPosition = candidate
                    end
                end
            end
        end
    end

    if not bestPosition then
        return nil, 0, "No walkable ground found nearby"
    end
    if bestDistance <= currentNearest + 5 then
        return nil, bestDistance, "No safer landing point found"
    end
    return bestPosition, bestDistance
end

local survivalLastTeleportAt = 0
local survivalTeleportCooldown = 1.25

task.spawn(function()
    while Gui and Gui.Parent do
        local context = survivalGetContext()
        local modeIsSurvival = survivalModeInfo(context)
        local entities = survivalGetEntities(context)
        local enemies = survivalCollectEnemies(entities)
        survivalUpdateHighlights(enemies, modeIsSurvival)
        local character = LocalPlayer.Character
        local root = character and character:FindFirstChild("HumanoidRootPart")
        local nearestDistance = nil

        if root then
            for _, enemy in ipairs(enemies) do
                local distance = (root.Position - enemy.position).Magnitude
                if nearestDistance == nil or distance < nearestDistance then
                    nearestDistance = distance
                end
            end
        end

        SurvivalEnemyCountValue.Text = tostring(#enemies)
        SurvivalNearestValue.Text = nearestDistance and string.format("%.1f studs", nearestDistance) or "—"
        if modeIsSurvival == true then
            SurvivalModeValue.Text = "SURVIVAL"
            SurvivalModeValue.TextColor3 = Theme.green
        elseif modeIsSurvival == false then
            SurvivalModeValue.Text = "NOT SURVIVAL"
            SurvivalModeValue.TextColor3 = Theme.red
        else
            SurvivalModeValue.Text = "MODE UNKNOWN"
            SurvivalModeValue.TextColor3 = Theme.amber
        end

        if not context then
            SurvivalStatusValue.Text = "Waiting for active match"
        elseif modeIsSurvival == false then
            SurvivalStatusValue.Text = "Survival functions paused"
        elseif not State.RoundLive then
            SurvivalStatusValue.Text = "Waiting for live round"
        elseif #enemies == 0 then
            SurvivalStatusValue.Text = "Scanning for enemy_ entities"
        elseif State.SurvivalAutoEscape then
            SurvivalStatusValue.Text = "AUTO ESCAPE • WATCHING"
        else
            SurvivalStatusValue.Text = "AUTO ESCAPE is OFF"
        end

        if State.SurvivalAutoEscape and context and modeIsSurvival ~= false
            and State.RoundLive and root and nearestDistance
            and nearestDistance <= State.SurvivalThreatRadius
            and os.clock() - survivalLastTeleportAt >= survivalTeleportCooldown then

            survivalLastTeleportAt = os.clock()
            local destination, destinationDistance, escapeError =
                survivalFindEscapeDestination(character, root, enemies, nearestDistance)

            if destination then
                local yaw = math.rad(root.Orientation.Y)
                local teleported, teleportError = pcall(function()
                    character:PivotTo(CFrame.new(destination) * CFrame.Angles(0, yaw, 0))
                    local newRoot = character:FindFirstChild("HumanoidRootPart")
                    if newRoot then
                        newRoot.AssemblyLinearVelocity = Vector3.zero
                        newRoot.AssemblyAngularVelocity = Vector3.zero
                    end
                end)
                if teleported then
                    SurvivalLastEscapeValue.Text = string.format(
                        "Last escape: landed %.1f studs from nearest bug", destinationDistance
                    )
                    SurvivalStatusValue.Text = "ESCAPED • scanning for next threat"
                    setStatus("Survival Auto Escape • teleported away from a nearby bug", Theme.green)
                else
                    SurvivalStatusValue.Text = "Teleport failed"
                    warn("[GTD Survival] Teleport failed: " .. tostring(teleportError))
                end
            else
                SurvivalStatusValue.Text = escapeError or "No safe landing point"
            end
        end

        task.wait(0.20)
    end

    for model, highlight in pairs(survivalHighlights) do
        pcall(function() highlight:Destroy() end)
        survivalHighlights[model] = nil
    end
end)

]==]

source = plainReplace(source,
    "-- Page: Dashboard. The layout follows the supplied reference while retaining GTD-specific controls.",
    survivalPageSource .. "\n-- Page: Dashboard. The layout follows the supplied reference while retaining GTD-specific controls.",
    "Survival page and auto escape feature", 1)
]=====]
local survivalCompileAnchor = "local compile = loadstring or load"
local survivalCompilePosition = string.find(loaderSource, survivalCompileAnchor, 1, true)
if not survivalCompilePosition then
    error("GTD Control Hub v2.2.40: could not locate the base-loader compile point")
end
loaderSource = string.sub(loaderSource, 1, survivalCompilePosition - 1)
    .. survivalPatchCode .. "\n"
    .. string.sub(loaderSource, survivalCompilePosition)
]====]

wrapperSource = replaceExactlyOnce(
    wrapperSource,
    oldVersionLine,
    newVersionLine .. "\n" .. survivalIntegration,
    "insert integrated Survival page"
)
wrapperSource = wrapperSource:gsub("2%.2%.39", "2.2.40")

local compiled, runUpdatedLoader = pcall(compiler, wrapperSource)
if not compiled or type(runUpdatedLoader) ~= "function" then
    error("GTD Control Hub v2.2.40: updated loader compilation failed: " .. tostring(runUpdatedLoader))
end
runUpdatedLoader()
