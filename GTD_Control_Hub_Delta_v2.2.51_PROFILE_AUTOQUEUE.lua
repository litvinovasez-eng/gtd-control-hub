--[[
    GTD CONTROL HUB • DELTA v2.2.51 PROFILE + AUTO QUEUE
    Adds per-UserId profiles and macro folders, auto-load after teleport,
    optional selected-macro auto-play, and lobby mode/map/difficulty selection.
    Base: v2.2.50 (performance controls + macro save/index fixes).
]]

local SOURCE_URL = "https://raw.githubusercontent.com/litvinovasez-eng/gtd-control-hub/main/GTD_Control_Hub_Delta_v2.2.50_PERFORMANCE_15FPS.lua"
local compiler = loadstring or load
if type(compiler) ~= "function" then error("GTD v2.2.51: executor compiler unavailable") end

local downloaded, baseSource = pcall(function() return game:HttpGet(SOURCE_URL) end)
if not downloaded or type(baseSource) ~= "string" or baseSource == "" then
    error("GTD v2.2.51: could not download v2.2.50: " .. tostring(baseSource))
end

local marker = "]==========]\n\nlocal patchedSource"
local markerStart, markerEnd = string.find(baseSource, marker, 1, true)
if not markerStart then error("GTD v2.2.51: v2.2.50 macro patch insertion marker not found") end
if string.find(baseSource, marker, markerEnd + 1, true) then
    error("GTD v2.2.51: v2.2.50 macro patch insertion marker is ambiguous")
end

local extension = [==============[
-- ============================================================================
-- v2.2.51: account profiles, per-account macro storage, auto-load, lobby queue.
-- This is injected into the v2.2.45 survivalPatch before the final core compile.

-- Add account-scoped profile storage before the core State table is created.
source = plainReplace(source,
    'local ENV = (type(getgenv) == "function" and getgenv()) or _G\n',
    'local ENV = (type(getgenv) == "function" and getgenv()) or _G\n'
    .. [====[
local State
local AccountProfileRoot = "GTDControlHub/Accounts/" .. tostring(LocalPlayer.UserId)
local AccountMacroRoot = AccountProfileRoot .. "/Macros"
local AccountProfilePath = AccountProfileRoot .. "/settings.json"
local AccountProfile = {
    AutoLoadEnabled = false,
    AutoPlaySelectedMacro = false,
    AutoQueueEnabled = false,
    QueueMode = "Classic Mode",
    QueueMap = "Dojo Dynasty",
    QueueDifficulty = "Impossible",
    SelectedMacro = nil,
    FPSCap = 60,
}

local function ensureAccountFolders()
    if type(isfolder) ~= "function" or type(makefolder) ~= "function" then return false end
    for _, folder in ipairs({"GTDControlHub", "GTDControlHub/Accounts", AccountProfileRoot, AccountMacroRoot}) do
        local ok, exists = pcall(isfolder, folder)
        if not ok or not exists then
            local made = pcall(makefolder, folder)
            if not made then return false end
        end
    end
    return true
end

local function loadAccountProfile()
    if type(readfile) ~= "function" then return end
    local ok, raw = pcall(readfile, AccountProfilePath)
    if not ok or type(raw) ~= "string" or raw == "" then return end
    local decodedOk, decoded = pcall(function() return HttpService:JSONDecode(raw) end)
    if decodedOk and type(decoded) == "table"
        and tostring(decoded.userId or LocalPlayer.UserId) == tostring(LocalPlayer.UserId) then
        for key, value in pairs(decoded) do AccountProfile[key] = value end
    end
end

local function saveAccountProfile()
    if not State or type(writefile) ~= "function" then return false end
    ensureAccountFolders()
    local selectedMacro = AccountProfile.SelectedMacro
    if not State.MacroIsDraft then
        local selected = State.SelectedMacroSlotName or State.MacroName
        if type(selected) == "string" and selected ~= "" then selectedMacro = selected end
    end
    local data = {
        version = 1,
        userId = tostring(LocalPlayer.UserId),
        AutoLoadEnabled = State.AutoLoadEnabled == true,
        AutoPlaySelectedMacro = State.AutoPlaySelectedMacro == true,
        AutoQueueEnabled = State.AutoQueueEnabled == true,
        QueueMode = State.QueueMode,
        QueueMap = State.QueueMap,
        QueueDifficulty = State.QueueDifficulty,
        SelectedMacro = selectedMacro,
        Loop = State.Loop == true,
        AutoSkip = State.AutoSkip == true,
        AutoSpeed = State.AutoSpeed == true,
        AutoReplay = State.AutoReplay == true,
        AutoSelectDifficulty = State.AutoSelectDifficulty == true,
        SelectedSpeed = tonumber(State.SelectedSpeed) or 3,
        DesiredDifficulty = State.DesiredDifficulty,
        RandomizedPlacement = State.RandomizedPlacement == true,
        RandomizedPlacementPixels = tonumber(State.RandomizedPlacementPixels) or 2,
        AntiAFK = State.AntiAFK == true,
        AllowRecordedSales = State.AllowRecordedSales == true,
        LowGraphics = State.LowGraphics == true,
        FPSCap = tonumber(ENV.__GTDCH_FPS_CAP),
        SurvivalAutoEscape = ENV.__GTDCH_SURVIVAL_AUTO_ESCAPE ~= false,
        SurvivalBugESP = State.SurvivalBugESP == true,
    }
    local encodedOk, encoded = pcall(function() return HttpService:JSONEncode(data) end)
    if not encodedOk or type(encoded) ~= "string" then return false end
    local wrote = pcall(writefile, AccountProfilePath, encoded)
    if wrote then
        AccountProfile = data
        return true
    end
    return false
end

loadAccountProfile()
ensureAccountFolders()
]====],
    "account-specific profile bootstrap", 1)

-- Forward-declare State and apply the loaded account values after the table.
source = plainReplace(source, "local State = {", "State = {", "forward-declared account State", 1)
source = plainReplace(source,
[[    AllowRecordedSales = true, -- recorded Sell/SellAll actions replay by default; can be disabled in the macro page
}

local Connections = {}]],
[[    AllowRecordedSales = AccountProfile.AllowRecordedSales ~= false,
}

-- Restore per-account settings before the UI and automation workers are created.
State.Loop = AccountProfile.Loop ~= false
State.AutoSkip = AccountProfile.AutoSkip == true
State.AutoSpeed = AccountProfile.AutoSpeed == true
State.AutoReplay = AccountProfile.AutoReplay == true
State.AutoSelectDifficulty = AccountProfile.AutoSelectDifficulty ~= false
State.SelectedSpeed = tonumber(AccountProfile.SelectedSpeed) or State.SelectedSpeed
State.DesiredDifficulty = type(AccountProfile.DesiredDifficulty) == "string"
    and AccountProfile.DesiredDifficulty or State.DesiredDifficulty
State.RandomizedPlacement = AccountProfile.RandomizedPlacement ~= false
State.RandomizedPlacementPixels = math.clamp(tonumber(AccountProfile.RandomizedPlacementPixels) or 2, 1, 5)
State.AntiAFK = AccountProfile.AntiAFK ~= false
State.AutoLoadEnabled = AccountProfile.AutoLoadEnabled == true
State.AutoPlaySelectedMacro = AccountProfile.AutoPlaySelectedMacro == true
State.AutoQueueEnabled = AccountProfile.AutoQueueEnabled == true
State.QueueMode = type(AccountProfile.QueueMode) == "string" and AccountProfile.QueueMode or "Classic Mode"
State.QueueMap = type(AccountProfile.QueueMap) == "string" and AccountProfile.QueueMap or "Dojo Dynasty"
State.QueueDifficulty = type(AccountProfile.QueueDifficulty) == "string"
    and AccountProfile.QueueDifficulty or State.DesiredDifficulty
State.LowGraphics = AccountProfile.LowGraphics == true
State.SurvivalBugESP = AccountProfile.SurvivalBugESP == true
State.AccountUserId = tostring(LocalPlayer.UserId)
State.AccountProfilePath = AccountProfilePath
ENV.__GTDCH_MACRO_LOOP = State.Loop
ENV.__GTDCH_RANDOMIZED_PLACEMENT = State.RandomizedPlacement
ENV.__GTDCH_RANDOMIZED_PLACEMENT_PIXELS = State.RandomizedPlacementPixels
ENV.__GTDCH_ANTI_AFK = State.AntiAFK
ENV.__GTDCH_FPS_CAP = tonumber(AccountProfile.FPSCap)
ENV.__GTDCH_SURVIVAL_AUTO_ESCAPE = AccountProfile.SurvivalAutoEscape ~= false

local Connections = {}]],
    "restore account settings", 1)

-- Move the macro library into a per-account folder; migrate the old shared library once.
source = plainReplace(source,
    'State.MacroIndexPath = "GTDControlHub/Macros/index.json"',
    'State.MacroRootFolder = AccountMacroRoot\nState.MacroIndexPath = State.MacroRootFolder .. "/index.json"',
    "per-account macro index path", 1)
source = plainReplace(source,
    'return "GTDControlHub/Macros/" .. safe .. ".json"',
    'return State.MacroRootFolder .. "/" .. safe .. ".json"',
    "per-account macro file path", 1)
source = replaceBetween(source,
    "State.EnsureMacroFolders = function()",
    "\nState.AddMacroSlotName = function",
    [[State.EnsureMacroFolders = function()
    ensureAccountFolders()
    if type(isfolder) == "function" and type(makefolder) == "function" then
        local ok, exists = pcall(isfolder, State.MacroRootFolder)
        if not ok or not exists then pcall(makefolder, State.MacroRootFolder) end
    end
end

-- Copy legacy shared JSON macros into this account exactly once. Source files are
-- left untouched; new saves/deletes are isolated under the current UserId.
do
    local markerPath = AccountProfileRoot .. "/legacy-macros-migrated.flag"
    local alreadyMigrated = false
    if type(isfile) == "function" then
        local ok, exists = pcall(isfile, markerPath)
        alreadyMigrated = ok and exists == true
    end
    if not alreadyMigrated and type(listfiles) == "function"
        and type(readfile) == "function" and type(writefile) == "function" then
        local legacyFolder = "GTDControlHub" .. "/Macros"
        local ok, files = pcall(listfiles, legacyFolder)
        if ok and type(files) == "table" then
            State.EnsureMacroFolders()
            for _, oldPath in ipairs(files) do
                local normalized = tostring(oldPath):gsub("\\", "/")
                local base = normalized:match("([^/]+%.json)$")
                if base and string.lower(base) ~= "index.json" then
                    local target = State.MacroRootFolder .. "/" .. base
                    local targetExists = false
                    if type(isfile) == "function" then
                        local checkOk, exists = pcall(isfile, target)
                        targetExists = checkOk and exists == true
                    end
                    if not targetExists then
                        local readOk, raw = pcall(readfile, tostring(oldPath))
                        if readOk and type(raw) == "string" then pcall(writefile, target, raw) end
                    end
                end
            end
            pcall(writefile, markerPath, "done")
        end
    end
end]],
    "account macro folder + one-time legacy migration")

-- Redirect every macro folder scan from the shared path to this account's folder.
source = plainReplace(source,
    'pcall(listfiles, "GTDControlHub/Macros")',
    'pcall(listfiles, State.MacroRootFolder)',
    "account macro folder enumeration", 2)

-- Add the Lobby Setup tab to the sidebar.
source = plainReplace(source,
    '    {name="Settings", icon="⚙"},',
    '    {name="Settings", icon="⚙"},\n    {name="Lobby Setup", icon="⌖"},',
    "Lobby Setup navigation tab", 1)

-- Build a profile-aware lobby selector page. The queue driver clicks only visible
-- buttons whose text exactly matches the selected mode/map/difficulty or action.
local lobbyPageSource = [====[
local LobbyPage = createPage("Lobby Setup")
pageTitle(LobbyPage, "Lobby Setup", "Per-account profile • map selection • auto queue")

local LobbySelectCard = card(LobbyPage, UDim2.fromOffset(24, 91), UDim2.new(1, -48, 0, 248), Theme.accent2)
label(LobbySelectCard, "MATCH CONFIGURATION", 10, Theme.accent2, Enum.Font.GothamBold, {
    Position = UDim2.fromOffset(15, 11), Size = UDim2.new(1, -30, 0, 18),
    TextXAlignment = Enum.TextXAlignment.Left,
})

local QueueModes = {
    "Classic Mode", "Endless Mode", "Survival Mode", "PvP Mode",
    "Story Mode", "Mystery Hunt", "Elf Mode",
}
local QueueMaps = {
    "Aqua Ambush", "Cave", "Dojo Dynasty", "Enchanted Encounter", "Fantasy Frontier",
    "Farm Frenzy", "Garden Grind", "Graveyard Gauntlet", "Maze Massacre",
    "Radioactive Rampage", "Santa's Showdown", "Space Showdown", "Tropical Takedown",
    "Volcanic Vengeance", "Winter Wonderland",
}
local QueueDifficulties = {"Easy", "Normal", "Hard", "Insane", "Impossible", "Apocalypse", "Lava"}

local function cycleValue(values, current, direction)
    local index = 1
    for i, value in ipairs(values) do if value == current then index = i break end end
    index = ((index - 1 + direction) % #values) + 1
    return values[index]
end

local function makeQueuePicker(y, captionText, getter, setter, values)
    label(LobbySelectCard, captionText, 9, Theme.text, Enum.Font.GothamSemibold, {
        Position = UDim2.fromOffset(16, y + 7), Size = UDim2.fromOffset(150, 26),
        TextXAlignment = Enum.TextXAlignment.Left,
    })
    local valueLabel = label(LobbySelectCard, tostring(getter()), 9, Theme.accent2, Enum.Font.GothamBold, {
        Position = UDim2.new(0, 170, 0, y + 7), Size = UDim2.new(1, -340, 0, 26),
        TextXAlignment = Enum.TextXAlignment.Center, TextTruncate = Enum.TextTruncate.AtEnd,
    })
    local previous = secondaryButton(LobbySelectCard, "‹", UDim2.new(1, -154, 0, y + 3), UDim2.fromOffset(54, 30), function()
        setter(cycleValue(values, getter(), -1))
        valueLabel.Text = tostring(getter())
        saveAccountProfile()
    end)
    local nextButton = secondaryButton(LobbySelectCard, "›", UDim2.new(1, -91, 0, y + 3), UDim2.fromOffset(54, 30), function()
        setter(cycleValue(values, getter(), 1))
        valueLabel.Text = tostring(getter())
        saveAccountProfile()
    end)
    previous.TextSize = 17
    nextButton.TextSize = 17
    return valueLabel
end

makeQueuePicker(38, "MODE", function() return State.QueueMode end, function(value)
    State.QueueMode = value
end, QueueModes)
makeQueuePicker(84, "MAP", function() return State.QueueMap end, function(value)
    State.QueueMap = value
end, QueueMaps)
makeQueuePicker(130, "DIFFICULTY", function() return State.QueueDifficulty end, function(value)
    State.QueueDifficulty = value
    State.DesiredDifficulty = value
    if modeBox then modeBox.Text = value end
end, QueueDifficulties)

local LobbyProfileCard = card(LobbyPage, UDim2.fromOffset(24, 351), UDim2.new(1, -48, 0, 246), Theme.accent)
label(LobbyProfileCard, "AUTOMATION & ACCOUNT PROFILE", 10, Theme.accent2, Enum.Font.GothamBold, {
    Position = UDim2.fromOffset(15, 11), Size = UDim2.new(1, -30, 0, 18),
    TextXAlignment = Enum.TextXAlignment.Left,
})
label(LobbyProfileCard, "Separate settings and macro library for Roblox UserId " .. tostring(LocalPlayer.UserId), 8, Theme.muted, Enum.Font.Gotham, {
    Position = UDim2.fromOffset(15, 31), Size = UDim2.new(1, -30, 0, 15),
    TextXAlignment = Enum.TextXAlignment.Left,
})

local AutoLoadToggle = createToggle(LobbyProfileCard, "AUTO-LOAD AFTER TELEPORT",
    "Queues this hub to execute again when Roblox teleports to another place",
    "AutoLoadEnabled", UDim2.fromOffset(14, 53), function(enabled)
        saveAccountProfile()
        if enabled then
            local ok, reason = queueHubAfterTeleport()
            if ok then
                setStatus("Auto-load queued for the next teleport", Theme.green)
            else
                setStatus("Auto-load saved, but this executor has no queue_on_teleport: " .. tostring(reason), Theme.amber)
            end
        else
            setStatus("Auto-load disabled for future teleports", Theme.amber)
        end
    end)
local AutoMacroToggle = createToggle(LobbyProfileCard, "AUTO-PLAY ACCOUNT MACRO",
    "Load this account's selected macro and arm it when the hub starts",
    "AutoPlaySelectedMacro", UDim2.fromOffset(14, 116), function(enabled)
        saveAccountProfile()
        setStatus(enabled and "Account macro auto-play enabled" or "Account macro auto-play disabled", Theme.accent2)
    end)
local AutoQueueToggle = createToggle(LobbyProfileCard, "AUTO-JOIN SELECTED MODE / MAP",
    "Uses visible GTD lobby buttons; selection labels must match the game UI",
    "AutoQueueEnabled", UDim2.fromOffset(14, 179), function(enabled)
        if enabled then
            State.DesiredDifficulty = State.QueueDifficulty
            State.AutoSelectDifficulty = true
            State.__DifficultyNeedsApply = true
            State.__GTDCH_QueuePhase = "entry"
            setStatus("Auto-join armed • waiting for lobby selection buttons", Theme.green)
        else
            State.__GTDCH_QueuePhase = "stopped"
            setStatus("Auto-join stopped", Theme.amber)
        end
        saveAccountProfile()
    end)

local LobbyActionCard = card(LobbyPage, UDim2.fromOffset(24, 612), UDim2.new(1, -48, 0, 102), Theme.green)
local QueueRunButton = primaryButton(LobbyActionCard, "RUN NEXT LOBBY STEP", UDim2.fromOffset(14, 14), UDim2.new(0.5, -21, 0, 34), Theme.accent, function() end)
local ProfileSaveButton = secondaryButton(LobbyActionCard, "SAVE ACCOUNT PROFILE", UDim2.new(0.5, 7, 0, 14), UDim2.new(0.5, -21, 0, 34), function() end)
local LobbyQueueStatus = label(LobbyActionCard, "Queue: idle • Profile: " .. tostring(LocalPlayer.UserId), 8, Theme.muted, Enum.Font.Gotham, {
    Position = UDim2.fromOffset(15, 57), Size = UDim2.new(1, -30, 0, 17),
    TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
})

local function normalizeQueueText(value)
    return string.lower(tostring(value or "")):gsub("[%c%p]", " "):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
end

local function guiObjectVisible(object)
    local node = object
    while node and node ~= PlayerGui do
        if node:IsA("GuiObject") and not node.Visible then return false end
        if node:IsA("ScreenGui") and not node.Enabled then return false end
        node = node.Parent
    end
    return true
end

local function guiButtonTexts(button)
    local values = {}
    if button.Name and button.Name ~= "" then table.insert(values, button.Name) end
    if button:IsA("TextButton") and button.Text and button.Text ~= "" then table.insert(values, button.Text) end
    for _, child in ipairs(button:GetDescendants()) do
        if child:IsA("TextLabel") or child:IsA("TextButton") then
            if child.Text and child.Text ~= "" then table.insert(values, child.Text) end
        end
    end
    return values
end

local function queueTextMatches(buttonText, target)
    local actual = normalizeQueueText(buttonText)
    local wanted = normalizeQueueText(target)
    if actual == wanted or actual == wanted .. " mode" or actual == wanted .. " map" then return true end
    -- GTD buttons may append a short subtitle such as a wave count or "selected".
    return actual:sub(1, #wanted + 20):find(wanted, 1, true) == 1 and #actual - #wanted <= 20
end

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

local function clickLobbyButton(button)
    if not button or not button.Parent then return false end
    local activated = pcall(function() button:Activate() end)
    if activated then return true end
    if type(firesignal) == "function" then
        local fired = pcall(firesignal, button.Activated)
        if fired then return true end
    end
    local inputOk, input = pcall(function() return game:GetService("VirtualInputManager") end)
    if inputOk and input then
        local pos = button.AbsolutePosition + button.AbsoluteSize / 2
        local sent = pcall(function()
            input:SendMouseButtonEvent(pos.X, pos.Y, 0, true, game, 0)
            task.wait(0.05)
            input:SendMouseButtonEvent(pos.X, pos.Y, 0, false, game, 0)
        end)
        return sent
    end
    return false
end

local QueueLastClick = 0
local QueueWasLive = false
local function queueTryClick(phase, candidates)
    local button, labelText = findLobbyButton(candidates)
    if not button then return false end
    local clicked = clickLobbyButton(button)
    if clicked then
        QueueLastClick = os.clock()
        LobbyQueueStatus.Text = "Queue: " .. tostring(phase) .. " • clicked " .. tostring(labelText)
        setStatus("Lobby auto-join: " .. tostring(phase) .. " → " .. tostring(labelText), Theme.accent2)
    end
    return clicked
end

local function runQueueStep()
    if State.RoundLive then
        LobbyQueueStatus.Text = "Queue: match already active"
        return
    end
    if os.clock() - QueueLastClick < 1.15 then return end
    local phase = State.__GTDCH_QueuePhase or "entry"
    local queueModeShort = State.QueueMode:gsub(" Mode$", "")
    if phase == "stopped" or phase == "waitMatch" then return end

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

    if phase == "map" then
        if queueTryClick("map", {State.QueueMap}) then
            State.__GTDCH_QueuePhase = "difficulty"
            State.__GTDCH_DifficultyWaits = 0
        elseif queueTryClick("open map selector", {"Select Map", "Choose Map", "Maps"}) then
            State.__GTDCH_QueuePhase = "map"
        else
            LobbyQueueStatus.Text = "Queue: map button not found • " .. tostring(State.QueueMap)
        end
        return
    end

    if phase == "difficulty" then
        if queueTryClick("difficulty", {State.QueueDifficulty, State.QueueDifficulty == "Lava" and "Hell" or State.QueueDifficulty}) then
            State.__GTDCH_QueuePhase = "start"
        elseif queueTryClick("open difficulty selector", {"Select Difficulty", "Choose Difficulty", "Difficulty"}) then
            State.__GTDCH_DifficultyWaits = (State.__GTDCH_DifficultyWaits or 0) + 1
        else
            State.__GTDCH_DifficultyWaits = (State.__GTDCH_DifficultyWaits or 0) + 1
            if State.__GTDCH_DifficultyWaits >= 5 then
                -- Some modes choose difficulty only in the match vote UI. Keep the
                -- configured difficulty armed for the existing PlaceDifficultyVote.
                State.DesiredDifficulty = State.QueueDifficulty
                State.AutoSelectDifficulty = true
                State.__GTDCH_QueuePhase = "start"
                LobbyQueueStatus.Text = "Queue: no lobby difficulty button • auto-vote will apply in match"
            else
                LobbyQueueStatus.Text = "Queue: waiting for difficulty button • " .. tostring(State.QueueDifficulty)
            end
        end
        return
    end

    if phase == "start" then
        State.DesiredDifficulty = State.QueueDifficulty
        State.AutoSelectDifficulty = true
        if modeBox then modeBox.Text = State.QueueDifficulty end
        if queueTryClick("start match", {"Create Match", "Start Match", "Start Game", "Start", "Join"}) then
            State.__GTDCH_QueuePhase = "waitMatch"
            State.__GTDCH_QueueStartAt = os.clock()
            saveAccountProfile()
        else
            LobbyQueueStatus.Text = "Queue: waiting for Create / Start / Join button"
        end
    end
end

connect(QueueRunButton.Activated, runQueueStep)
connect(ProfileSaveButton.Activated, function()
    local ok = saveAccountProfile()
    setStatus(ok and "Account profile saved • UserId " .. tostring(LocalPlayer.UserId)
        or "Could not save account profile • check executor file APIs", ok and Theme.green or Theme.red)
end)

-- Auto-run the queue driver only while enabled; GUI scanning happens once per second.
task.spawn(function()
    while Gui and Gui.Parent do
        if State.AutoQueueEnabled then
            if State.RoundLive then
                QueueWasLive = true
                State.__GTDCH_QueuePhase = "waitMatch"
                LobbyQueueStatus.Text = "Queue: match active • selected macro/profile kept for this account"
            elseif QueueWasLive then
                QueueWasLive = false
                State.__GTDCH_QueuePhase = "entry"
                LobbyQueueStatus.Text = "Queue: returned from match • selecting next run"
            else
                runQueueStep()
            end
        end
        task.wait(1)
    end
end)

-- Auto-load applies to Roblox teleports. A full client restart still needs the
-- executor's own Auto Execute setting because queue_on_teleport cannot survive exit.
local function applyProfileQueueState()
    if State.AutoLoadEnabled then
        local ok, reason = queueHubAfterTeleport()
        if not ok then
            LobbyQueueStatus.Text = "Auto-load saved • executor queue API unavailable"
        else
            LobbyQueueStatus.Text = "Auto-load armed for the next teleport"
        end
    end
    if State.AutoQueueEnabled then State.__GTDCH_QueuePhase = "entry" end
end
applyProfileQueueState()
]====]

source = plainReplace(source,
    "-- Helpers: macro state and persistence.",
    lobbyPageSource .. "\n-- Helpers: macro state and persistence.",
    "Lobby Setup page", 1)

-- Persist changes made through every generic toggle without needing per-control patches.
source = plainReplace(source,
[[        if onChanged then
            local ok, err = pcall(onChanged, State[key])
            if not ok then setStatus(titleText .. " error: " .. tostring(err), Theme.red) end
        end
    end)]],
[[        if onChanged then
            local ok, err = pcall(onChanged, State[key])
            if not ok then setStatus(titleText .. " error: " .. tostring(err), Theme.red) end
        end
        if type(saveAccountProfile) == "function" then pcall(saveAccountProfile) end
    end)]],
    "save account profile after generic toggle", 1)

-- Store macro files and index separately for each Roblox UserId.
source = plainReplace(source,
    "-- Populate saved macro names from the index and legacy JSON files on startup.\nState.RefreshMacroSlotSelector(State.MacroName)",
    [[-- Populate this account's saved macros, then restore its last selected macro.
State.EnsureMacroFolders()
State.RefreshMacroSlotSelector(State.MacroName)
local profileMacroLoaded = false
if type(AccountProfile.SelectedMacro) == "string" and AccountProfile.SelectedMacro ~= ""
    and State.SelectMacroFile then
    local selectOk, selectResult = pcall(State.SelectMacroFile, AccountProfile.SelectedMacro)
    profileMacroLoaded = selectOk and selectResult == true
    if not profileMacroLoaded then
        setStatus("Saved macro for this account was not found: " .. AccountProfile.SelectedMacro, Theme.amber)
    end
end
if State.AutoPlaySelectedMacro and profileMacroLoaded then
    task.defer(function()
        task.wait(0.8)
        if Gui and Gui.Parent and not State.Playing then playMacro() end
    end)
end
]],
    "restore this account's selected macro and auto-play", 1)

-- Keep the macro name per account immediately after a successful manual selection.
source = plainReplace(source,
[[    if loaded then
        State.MacroDropdownPanel.Visible = false
        State.RefreshMacroSlotSelector(State.MacroName)
    else]],
[[    if loaded then
        AccountProfile.SelectedMacro = State.MacroName
        saveAccountProfile()
        State.MacroDropdownPanel.Visible = false
        State.RefreshMacroSlotSelector(State.MacroName)
    else]],
    "save per-account selected macro", 1)

-- Profile save loop catches non-toggle controls (difficulty, speed, loop, FPS, etc.).
source = plainReplace(source,
    'showPage("Overview")\nsetStatus("Ready • direct GTD remote mode", Theme.accent2)',
    'showPage("Overview")\n'
    .. [====[
-- Save any setting changed by buttons/text boxes, keyed to this Roblox account.
task.spawn(function()
    local lastEncoded = nil
    while Gui and Gui.Parent do
        local ok, encoded = pcall(function()
            return HttpService:JSONEncode({
                AutoLoadEnabled = State.AutoLoadEnabled == true,
                AutoPlaySelectedMacro = State.AutoPlaySelectedMacro == true,
                AutoQueueEnabled = State.AutoQueueEnabled == true,
                QueueMode = State.QueueMode, QueueMap = State.QueueMap,
                QueueDifficulty = State.QueueDifficulty,
                SelectedMacro = (not State.MacroIsDraft and (State.SelectedMacroSlotName or State.MacroName)) or AccountProfile.SelectedMacro,
                Loop = State.Loop == true, AutoSkip = State.AutoSkip == true,
                AutoSpeed = State.AutoSpeed == true, AutoReplay = State.AutoReplay == true,
                AutoSelectDifficulty = State.AutoSelectDifficulty == true,
                SelectedSpeed = tonumber(State.SelectedSpeed) or 3,
                DesiredDifficulty = State.DesiredDifficulty,
                RandomizedPlacement = State.RandomizedPlacement == true,
                RandomizedPlacementPixels = tonumber(State.RandomizedPlacementPixels) or 2,
                AntiAFK = State.AntiAFK == true,
                AllowRecordedSales = State.AllowRecordedSales == true,
                LowGraphics = State.LowGraphics == true,
                FPSCap = tonumber(ENV.__GTDCH_FPS_CAP),
                SurvivalAutoEscape = ENV.__GTDCH_SURVIVAL_AUTO_ESCAPE ~= false,
                SurvivalBugESP = State.SurvivalBugESP == true,
            })
        end)
        if ok and type(encoded) == "string" and encoded ~= lastEncoded then
            if saveAccountProfile() then lastEncoded = encoded end
        end
        task.wait(2)
    end
end)
]====]
    .. '\nsetStatus("Ready • account profile loaded for UserId " .. tostring(LocalPlayer.UserId), Theme.accent2)',
    "start account profile persistence loop", 1)

-- Queue loader URL for the next game teleport. Full Roblox exit/relaunch is an
-- executor Auto Execute feature, not something a running Lua thread can keep alive.
source = plainReplace(source,
    'local function saveAccountProfile()\n',
    'local function queueHubAfterTeleport()\n'
    .. [====[
    local queue = queue_on_teleport or queueonteleport
        or (type(syn) == "table" and syn.queue_on_teleport)
        or (type(fluxus) == "table" and fluxus.queue_on_teleport)
    if type(queue) ~= "function" then return false, "queue_on_teleport not exposed" end
    local loaderUrl = "https://raw.githubusercontent.com/litvinovasez-eng/gtd-control-hub/main/GTD_Control_Hub_Delta_v2.2.51_PROFILE_AUTOQUEUE.lua"
    local code = 'if game.GameId == 7703614594 then loadstring(game:HttpGet("' .. loaderUrl .. '"))() end'
    local ok, err = pcall(queue, code)
    if not ok then return false, tostring(err) end
    return true
end

local function saveAccountProfile()
]====],
    "account teleport auto-load helper", 1)

-- Restore Low Graphics state and profile FPS preference from the account profile.
source = plainReplace(source,
    "if not selectedFPSCap then\n        selectedFPSCap = tonumber(ENV.__GTDCH_FPS_CAP)\n    end",
    "if not selectedFPSCap then\n        selectedFPSCap = tonumber(ENV.__GTDCH_FPS_CAP)\n    end\n    if tonumber(AccountProfile.FPSCap) then selectedFPSCap = tonumber(AccountProfile.FPSCap) end",
    "load per-account FPS cap", 1)
source = plainReplace(source,
[[    local function setLowGraphics(enabled)
        lowGraphicsGeneration = lowGraphicsGeneration + 1
        if enabled == lowGraphicsEnabled then return end]],
[[    local function setLowGraphics(enabled)
        lowGraphicsGeneration = lowGraphicsGeneration + 1
        State.LowGraphics = enabled == true
        if type(saveAccountProfile) == "function" then pcall(saveAccountProfile) end
        if enabled == lowGraphicsEnabled then return end]],
    "persist graphics toggle", 1)
source = plainReplace(source,
[[    connect(GraphicsButton.Activated, function()
        setLowGraphics(not lowGraphicsEnabled)
    end)

    local selectedFPSCap = nil]],
[[    connect(GraphicsButton.Activated, function()
        setLowGraphics(not lowGraphicsEnabled)
    end)
    if AccountProfile.LowGraphics == true then
        task.spawn(function()
            task.wait(0.2)
            if Gui and Gui.Parent then setLowGraphics(true) end
        end)
    end

    local selectedFPSCap = nil]],
    "apply saved low graphics at load", 1)
source = plainReplace(source,
[[    connect(FPS15Button.Activated, function() setFPSCap(15) end)

    State.__GTDCH_RESTORE_PERFORMANCE = function()]],
[[    connect(FPS15Button.Activated, function() setFPSCap(15) end)

    if tonumber(AccountProfile.FPSCap) then
        task.defer(function()
            task.wait(0.2)
            if Gui and Gui.Parent then setFPSCap(tonumber(AccountProfile.FPSCap)) end
        end)
    end

    State.__GTDCH_RESTORE_PERFORMANCE = function()]],
    "apply saved FPS cap on load", 1)

source = plainReplace(source,
[[        selectedFPSCap = cap
        ENV.__GTDCH_FPS_CAP = cap
        refreshFPSButtons()]],
[[        selectedFPSCap = cap
        ENV.__GTDCH_FPS_CAP = cap
        State.FPSCap = cap
        if type(saveAccountProfile) == "function" then pcall(saveAccountProfile) end
        refreshFPSButtons()]],
    "persist FPS cap selection", 1)

-- Update the page title and save status text.
source = plainReplace(source,
    'pageTitle(SettingsPage, "Settings", "Difficulty, performance, macro behavior and AFK protection")',
    'pageTitle(SettingsPage, "Settings", "Performance, account profile, difficulty and AFK protection")',
    "update Settings subtitle", 1)

]=============]

]==============]

local patchedBase = string.sub(baseSource, 1, markerStart - 1)
    .. extension .. "\n" .. string.sub(baseSource, markerStart)

local compiled, runBase = pcall(compiler, patchedBase)
if not compiled or type(runBase) ~= "function" then
    error("GTD v2.2.51: extended loader compile failed: " .. tostring(runBase))
end
runBase()
print("[GTD Control Hub v2.2.51] Account profiles + per-account macros + auto-load + lobby queue loaded.")
