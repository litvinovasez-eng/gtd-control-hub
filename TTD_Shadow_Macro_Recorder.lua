--[[
    TTD Shadow-Style Macro Recorder v1.0
    Game: Toilet Tower Defense (PlaceId 13775256536 / UniverseId 4778845442)

    Features:
      - Dark, draggable UI with Recorder / Library / Settings tabs
      - Record / Pause / Resume / Stop / Playback
      - Keyboard, mouse-button and mouse-drag recording
      - Save, load and delete local JSON macros (executor file APIs required)
      - Playback speed and loop toggle
      - Hotkeys: F6 record, F7 pause/resume, F8 stop, F9 playback, RightShift show/hide UI
      - Duplicate-run guard for executor autoexec

    Notes:
      - This records and replays your own input events; it does not call game remotes,
        inspect protected game state, randomize inputs to evade detection, or bypass bans.
      - Playback requires executor input APIs such as mousemoveabs / mousemoverel,
        mouse1press / mouse1release (or mouse1click), and keypress / keyrelease.
      - Keep the same screen resolution and Roblox window size between recording and playback.
      - Local macro files are stored in TTD_ShadowMacros when writefile/readfile are available.
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local HttpService = game:GetService("HttpService")
local LocalPlayer = Players.LocalPlayer

local EXPECTED_PLACE_ID = 13775256536
local EXPECTED_UNIVERSE_ID = 4778845442
local MACRO_FOLDER = "TTD_ShadowMacros"
local MAX_EVENTS = 50000

if not LocalPlayer then
    warn("[TTD Macro] LocalPlayer unavailable; script stopped.")
    return
end

if game.GameId ~= EXPECTED_UNIVERSE_ID then
    warn("[TTD Macro] This script is intended for Toilet Tower Defense. Current UniverseId: " .. tostring(game.GameId))
    return
end

local env = _G
if type(getgenv) == "function" then
    local ok, result = pcall(getgenv)
    if ok and type(result) == "table" then
        env = result
    end
end

if env.__TTD_SHADOW_MACRO_RUNNING then
    warn("[TTD Macro] Already running; duplicate instance skipped.")
    return
end
env.__TTD_SHADOW_MACRO_RUNNING = true

local function getExecFunction(name)
    local ok, value = pcall(function() return env[name] end)
    if ok and type(value) == "function" then return value end
    ok, value = pcall(function() return _G[name] end)
    if ok and type(value) == "function" then return value end
    return nil
end

local function safeCall(fn, ...)
    if type(fn) ~= "function" then return false, "function unavailable" end
    return pcall(fn, ...)
end

local COLORS = {
    background = Color3.fromRGB(15, 16, 23),
    panel = Color3.fromRGB(23, 24, 34),
    panel2 = Color3.fromRGB(30, 31, 44),
    panel3 = Color3.fromRGB(38, 39, 55),
    accent = Color3.fromRGB(145, 92, 255),
    accent2 = Color3.fromRGB(104, 71, 220),
    text = Color3.fromRGB(241, 241, 248),
    muted = Color3.fromRGB(153, 154, 174),
    green = Color3.fromRGB(67, 201, 139),
    red = Color3.fromRGB(242, 91, 112),
    yellow = Color3.fromRGB(245, 190, 83),
    stroke = Color3.fromRGB(65, 58, 91),
}

local state = "IDLE" -- IDLE, RECORDING, PAUSED, PLAYING
local events = {}
local activeHeld = {}
local playbackHeld = {}
local recordStartedAt = 0
local recordFinishedElapsed = nil
local pauseStartedAt = nil
local totalPaused = 0
local lastMoveRecordAt = 0
local playbackStopRequested = false
local playbackTaskActive = false
local playbackSpeed = 1.0
local loopPlayback = false
local loadedMacroName = "Untitled"
local currentMacroPath = nil
local screenGui
local mainFrame
local statusLabel
local eventCountLabel
local durationLabel
local nameBox
local speedBox
local loopButton
local pageFrames = {}
local libraryList
local currentPage = "RECORDER"
local statusText = "Ready"
local inputConnections = {}

local function nowElapsed()
    if recordFinishedElapsed ~= nil then return recordFinishedElapsed end
    if pauseStartedAt then
        return math.max(0, pauseStartedAt - recordStartedAt - totalPaused)
    end
    if recordStartedAt == 0 then return 0 end
    return math.max(0, os.clock() - recordStartedAt - totalPaused)
end

local function setStatus(message, color)
    statusText = tostring(message)
    if statusLabel then
        statusLabel.Text = "●  " .. statusText
        statusLabel.TextColor3 = color or COLORS.muted
    end
end

local function updateStats()
    if eventCountLabel then
        eventCountLabel.Text = tostring(#events) .. " events"
    end
    if durationLabel then
        local duration = nowElapsed()
        if state == "IDLE" or state == "PLAYING" then
            duration = (#events > 0 and tonumber(events[#events].t)) or 0
        end
        durationLabel.Text = string.format("%.2f sec", duration)
    end
end

local function addEvent(event)
    if #events >= MAX_EVENTS then
        setStatus("Event limit reached; stop recording", COLORS.red)
        return
    end
    event.t = nowElapsed()
    table.insert(events, event)
    updateStats()
end

local function buttonMap(inputType)
    if inputType == Enum.UserInputType.MouseButton1 then return 1 end
    if inputType == Enum.UserInputType.MouseButton2 then return 2 end
    if inputType == Enum.UserInputType.MouseButton3 then return 3 end
    return nil
end

local function mousePosition()
    local p = UserInputService:GetMouseLocation()
    return math.floor(p.X), math.floor(p.Y)
end

local function isOverOurGui(x, y)
    if mainFrame then
        local p = mainFrame.AbsolutePosition
        local s = mainFrame.AbsoluteSize
        if x >= p.X and x <= p.X + s.X and y >= p.Y and y <= p.Y + s.Y then
            return true
        end
    end
    local ok, objects = pcall(function()
        return GuiService:GetGuiObjectsAtPosition(x, y)
    end)
    if ok and type(objects) == "table" then
        for _, object in ipairs(objects) do
            if screenGui and object:IsDescendantOf(screenGui) then
                return true
            end
        end
    end
    return false
end

local function releaseRecordedInputs()
    for key, info in pairs(activeHeld) do
        if info.kind == "mouse" then
            addEvent({ kind = "mouse_up", button = info.button, x = info.x, y = info.y, synthetic = true })
        elseif info.kind == "key" then
            addEvent({ kind = "key_up", key = info.key, keyCode = info.keyCode, synthetic = true })
        end
        activeHeld[key] = nil
    end
end

local function startRecording()
    if state == "PLAYING" or playbackTaskActive then
        setStatus("Wait for playback to stop before recording", COLORS.yellow)
        return
    end
    if state == "RECORDING" or state == "PAUSED" then
        setStatus("Already recording — use F8 or Stop", COLORS.yellow)
        return
    end
    events = {}
    activeHeld = {}
    recordStartedAt = os.clock()
    recordFinishedElapsed = nil
    pauseStartedAt = nil
    totalPaused = 0
    lastMoveRecordAt = 0
    state = "RECORDING"
    setStatus("Recording input…", COLORS.red)
    updateStats()
end

local function pauseRecording()
    if state == "RECORDING" then
        -- Close any currently held inputs at the pause boundary so playback cannot get stuck.
        releaseRecordedInputs()
        pauseStartedAt = os.clock()
        state = "PAUSED"
        setStatus("Recording paused", COLORS.yellow)
    elseif state == "PAUSED" then
        totalPaused = totalPaused + (os.clock() - pauseStartedAt)
        pauseStartedAt = nil
        state = "RECORDING"
        setStatus("Recording resumed", COLORS.red)
    end
    updateStats()
end

local function stopRecording()
    if state == "RECORDING" then
        releaseRecordedInputs()
    elseif state == "PAUSED" then
        totalPaused = totalPaused + (os.clock() - pauseStartedAt)
        pauseStartedAt = nil
        releaseRecordedInputs()
    else
        return
    end
    recordFinishedElapsed = nowElapsed()
    state = "IDLE"
    setStatus("Recording stopped", COLORS.green)
    updateStats()
end

local function getInputApis()
    return {
        mousemoveabs = getExecFunction("mousemoveabs"),
        mousemoverel = getExecFunction("mousemoverel"),
        mouse1press = getExecFunction("mouse1press"),
        mouse1release = getExecFunction("mouse1release"),
        mouse1click = getExecFunction("mouse1click"),
        mouse2press = getExecFunction("mouse2press"),
        mouse2release = getExecFunction("mouse2release"),
        mouse2click = getExecFunction("mouse2click"),
        mouse3press = getExecFunction("mouse3press"),
        mouse3release = getExecFunction("mouse3release"),
        mouse3click = getExecFunction("mouse3click"),
        keypress = getExecFunction("keypress"),
        keyrelease = getExecFunction("keyrelease"),
        mousescroll = getExecFunction("mousescroll"),
    }
end

local function moveMouse(x, y, apis)
    if apis.mousemoveabs then
        local ok, err = safeCall(apis.mousemoveabs, math.floor(x), math.floor(y))
        if not ok then error("mousemoveabs failed: " .. tostring(err)) end
        return
    end
    if apis.mousemoverel then
        local currentX, currentY = mousePosition()
        local ok, err = safeCall(apis.mousemoverel, math.floor(x - currentX), math.floor(y - currentY))
        if not ok then error("mousemoverel failed: " .. tostring(err)) end
        return
    end
    error("Executor has no mousemoveabs or mousemoverel API")
end

local function mouseFunctions(button, apis)
    local prefix = "mouse" .. tostring(button)
    return apis[prefix .. "press"], apis[prefix .. "release"], apis[prefix .. "click"]
end

local function sendMouseDown(button, apis)
    local pressFn, releaseFn, clickFn = mouseFunctions(button, apis)
    if pressFn and releaseFn then
        local ok, err = safeCall(pressFn)
        if not ok then error("Mouse press failed: " .. tostring(err)) end
        playbackHeld["mouse" .. button] = { release = releaseFn }
    elseif clickFn then
        -- Fallback: click on recorded mouse_up so the cursor has reached its final position.
        playbackHeld["mouse" .. button] = { click = clickFn }
    else
        error("Executor lacks mouse" .. button .. " input APIs")
    end
end

local function sendMouseUp(button)
    local held = playbackHeld["mouse" .. button]
    if not held then return end
    if held.release then
        local ok, err = safeCall(held.release)
        if not ok then error("Mouse release failed: " .. tostring(err)) end
    elseif held.click then
        local ok, err = safeCall(held.click)
        if not ok then error("Mouse click failed: " .. tostring(err)) end
    end
    playbackHeld["mouse" .. button] = nil
end

local function toVirtualKey(event)
    local name = tostring(event.key or "")
    if #name == 1 then
        local byte = string.byte(string.upper(name))
        if byte then return byte end
    end
    local digits = { Zero = 0x30, One = 0x31, Two = 0x32, Three = 0x33, Four = 0x34,
        Five = 0x35, Six = 0x36, Seven = 0x37, Eight = 0x38, Nine = 0x39 }
    if digits[name] then return digits[name] end
    local keys = {
        Backspace = 0x08, Tab = 0x09, Return = 0x0D, Enter = 0x0D, Escape = 0x1B,
        Space = 0x20, PageUp = 0x21, PageDown = 0x22, End = 0x23, Home = 0x24,
        Left = 0x25, Up = 0x26, Right = 0x27, Down = 0x28, Insert = 0x2D,
        Delete = 0x2E, LeftShift = 0xA0, RightShift = 0xA1,
        LeftControl = 0xA2, RightControl = 0xA3, LeftAlt = 0xA4, RightAlt = 0xA5,
        CapsLock = 0x14, NumLock = 0x90, ScrollLock = 0x91,
        Minus = 0xBD, Equals = 0xBB, LeftBracket = 0xDB, RightBracket = 0xDD,
        BackSlash = 0xDC, Semicolon = 0xBA, Quote = 0xDE, Comma = 0xBC,
        Period = 0xBE, Slash = 0xBF, Backquote = 0xC0,
    }
    if keys[name] then return keys[name] end
    local functionKey = tonumber(string.match(name, "^F(%d+)$"))
    if functionKey and functionKey >= 1 and functionKey <= 24 then return 0x70 + functionKey - 1 end
    return tonumber(event.keyCode)
end

local function sendKeyDown(event, apis)
    if not apis.keypress then error("Executor has no keypress API") end
    local code = toVirtualKey(event)
    if not code then error("Macro contains invalid key code") end
    local ok, err = safeCall(apis.keypress, code)
    if not ok then error("Key press failed: " .. tostring(err)) end
    playbackHeld["key" .. tostring(code)] = { code = code }
end

local function sendKeyUp(event, apis)
    if not apis.keyrelease then error("Executor has no keyrelease API") end
    local code = toVirtualKey(event)
    if not code then return end
    local ok, err = safeCall(apis.keyrelease, code)
    if not ok then error("Key release failed: " .. tostring(err)) end
    playbackHeld["key" .. tostring(code)] = nil
end

local function releasePlaybackInputs(apis)
    for key, info in pairs(playbackHeld) do
        if string.sub(key, 1, 3) == "key" and apis.keyrelease then
            pcall(apis.keyrelease, info.code)
        elseif info.release then
            pcall(info.release)
        end
        playbackHeld[key] = nil
    end
end

local function dispatchEvent(event, apis)
    if event.kind == "mouse_move" then
        moveMouse(event.x, event.y, apis)
    elseif event.kind == "mouse_down" then
        moveMouse(event.x, event.y, apis)
        sendMouseDown(event.button, apis)
    elseif event.kind == "mouse_up" then
        moveMouse(event.x, event.y, apis)
        sendMouseUp(event.button)
    elseif event.kind == "key_down" then
        sendKeyDown(event, apis)
    elseif event.kind == "key_up" then
        sendKeyUp(event, apis)
    elseif event.kind == "wheel" then
        if apis.mousescroll then
            local ok, err = safeCall(apis.mousescroll, tonumber(event.delta) or 0)
            if not ok then error("Mouse scroll failed: " .. tostring(err)) end
        end
    end
end

local function stopPlayback()
    playbackStopRequested = true
    releasePlaybackInputs(getInputApis())
    if state == "PLAYING" then
        state = "IDLE"
        setStatus("Playback stopped", COLORS.yellow)
    end
end

local function startPlayback()
    if state == "PLAYING" then
        stopPlayback()
        return
    end
    if playbackTaskActive then
        setStatus("Playback is stopping; try again in a moment", COLORS.yellow)
        return
    end
    if state == "RECORDING" or state == "PAUSED" then
        setStatus("Stop recording before playback", COLORS.yellow)
        return
    end
    if #events == 0 then
        setStatus("No events to play", COLORS.yellow)
        return
    end
    local apis = getInputApis()
    if not apis.mousemoveabs and not apis.mousemoverel then
        setStatus("Executor missing mousemove API", COLORS.red)
        return
    end
    state = "PLAYING"
    playbackStopRequested = false
    playbackTaskActive = true
    setStatus("Playing macro…", COLORS.green)

    task.spawn(function()
        local ok, err = pcall(function()
            repeat
                local previousTime = 0
                for _, event in ipairs(events) do
                    if playbackStopRequested then break end
                    local eventTime = math.max(0, tonumber(event.t) or 0)
                    local delayTime = math.max(0, (eventTime - previousTime) / math.max(0.1, playbackSpeed))
                    if delayTime > 0 then task.wait(delayTime) end
                    if playbackStopRequested then break end
                    dispatchEvent(event, apis)
                    previousTime = eventTime
                end
                if not loopPlayback then break end
                if not playbackStopRequested then task.wait(0.25) end
            until playbackStopRequested
        end)
        releasePlaybackInputs(apis)
        if state == "PLAYING" then state = "IDLE" end
        playbackTaskActive = false
        if not ok then
            setStatus("Playback error: " .. tostring(err), COLORS.red)
        elseif playbackStopRequested then
            setStatus("Playback stopped", COLORS.yellow)
        else
            setStatus("Playback finished", COLORS.green)
        end
        playbackStopRequested = false
    end)
end

local function sanitizeName(name)
    name = tostring(name or "Untitled")
    name = string.gsub(name, "%s+", "_")
    name = string.gsub(name, "[^%w_%-]", "")
    if name == "" then name = "Untitled" end
    return string.sub(name, 1, 48)
end

local function getMacroData(name)
    local camera = workspace.CurrentCamera
    local viewport = camera and camera.ViewportSize or Vector2.new(0, 0)
    return {
        format = "TTD_SHADOW_MACRO",
        version = 1,
        name = sanitizeName(name),
        placeId = game.PlaceId,
        universeId = game.GameId,
        createdAt = os.date("!%Y-%m-%dT%H:%M:%SZ"),
        viewport = { x = viewport.X, y = viewport.Y },
        events = events,
    }
end

local function ensureMacroFolder()
    local makefolderFn = getExecFunction("makefolder")
    if makefolderFn then pcall(makefolderFn, MACRO_FOLDER) end
end

local function saveMacro(name)
    local writeFn = getExecFunction("writefile")
    if not writeFn then
        setStatus("Executor does not support writefile", COLORS.red)
        return false
    end
    if state == "RECORDING" or state == "PAUSED" then
        stopRecording()
    end
    name = sanitizeName(name)
    local path = MACRO_FOLDER .. "/" .. name .. ".json"
    local data = getMacroData(name)
    local okEncode, encoded = pcall(function() return HttpService:JSONEncode(data) end)
    if not okEncode then
        setStatus("Could not encode macro: " .. tostring(encoded), COLORS.red)
        return false
    end
    ensureMacroFolder()
    local okWrite, err = safeCall(writeFn, path, encoded)
    if not okWrite then
        setStatus("Save failed: " .. tostring(err), COLORS.red)
        return false
    end
    currentMacroPath = path
    loadedMacroName = name
    setStatus("Saved " .. name .. " (" .. tostring(#events) .. " events)", COLORS.green)
    return true
end

local function validateMacro(data)
    if type(data) ~= "table" or data.format ~= "TTD_SHADOW_MACRO" or data.version ~= 1 then
        return false, "Unsupported macro format"
    end
    if tonumber(data.universeId) ~= EXPECTED_UNIVERSE_ID then
        return false, "This macro was not recorded in Toilet Tower Defense"
    end
    if type(data.events) ~= "table" or #data.events > MAX_EVENTS then
        return false, "Invalid event list"
    end
    for _, event in ipairs(data.events) do
        if type(event) ~= "table" or type(event.kind) ~= "string" or tonumber(event.t) == nil then
            return false, "Macro contains an invalid event"
        end
        if event.kind == "mouse_down" or event.kind == "mouse_up" or event.kind == "mouse_move" then
            if tonumber(event.x) == nil or tonumber(event.y) == nil then
                return false, "Macro contains invalid mouse coordinates"
            end
        end
    end
    return true
end

local function loadMacro(path)
    local readFn = getExecFunction("readfile")
    if not readFn then
        setStatus("Executor does not support readfile", COLORS.red)
        return false
    end
    local okRead, raw = safeCall(readFn, path)
    if not okRead or type(raw) ~= "string" then
        setStatus("Could not read macro file", COLORS.red)
        return false
    end
    local okDecode, data = pcall(function() return HttpService:JSONDecode(raw) end)
    if not okDecode then
        setStatus("Invalid JSON macro", COLORS.red)
        return false
    end
    local valid, reason = validateMacro(data)
    if not valid then
        setStatus(reason, COLORS.red)
        return false
    end
    if state == "PLAYING" then stopPlayback() end
    if state == "RECORDING" or state == "PAUSED" then stopRecording() end
    events = data.events
    recordFinishedElapsed = nil
    loadedMacroName = tostring(data.name or "LoadedMacro")
    currentMacroPath = path
    if nameBox then nameBox.Text = loadedMacroName end
    state = "IDLE"
    updateStats()
    setStatus("Loaded " .. loadedMacroName .. " (" .. tostring(#events) .. " events)", COLORS.green)
    return true
end

local function listMacroFiles()
    local listFn = getExecFunction("listfiles")
    if not listFn then return {} end
    ensureMacroFolder()
    local ok, files = safeCall(listFn, MACRO_FOLDER)
    if not ok or type(files) ~= "table" then return {} end
    local result = {}
    for _, path in ipairs(files) do
        if type(path) == "string" and string.match(string.lower(path), "%.json$") then
            table.insert(result, path)
        end
    end
    table.sort(result)
    return result
end

local function deleteMacro(path)
    local deleteFn = getExecFunction("delfile")
    if not deleteFn then
        setStatus("Executor does not support delfile", COLORS.red)
        return false
    end
    local ok, err = safeCall(deleteFn, path)
    if not ok then
        setStatus("Delete failed: " .. tostring(err), COLORS.red)
        return false
    end
    setStatus("Macro deleted", COLORS.green)
    return true
end

-- UI helpers
local function create(className, properties, parent)
    local object = Instance.new(className)
    for key, value in pairs(properties or {}) do
        object[key] = value
    end
    object.Parent = parent
    return object
end

local function corner(parent, radius)
    create("UICorner", { CornerRadius = UDim.new(0, radius or 10) }, parent)
end

local function stroke(parent, color, thickness, transparency)
    create("UIStroke", {
        Color = color or COLORS.stroke,
        Thickness = thickness or 1,
        Transparency = transparency or 0,
    }, parent)
end

local function makeLabel(parent, text, size, position, fontSize, color, bold)
    return create("TextLabel", {
        BackgroundTransparency = 1,
        Text = text,
        Size = size,
        Position = position,
        Font = bold and Enum.Font.GothamBold or Enum.Font.Gotham,
        TextSize = fontSize or 13,
        TextColor3 = color or COLORS.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextWrapped = true,
    }, parent)
end

local function makeButton(parent, text, position, size, callback, color)
    local button = create("TextButton", {
        AutoButtonColor = true,
        BackgroundColor3 = color or COLORS.panel3,
        BorderSizePixel = 0,
        Text = text,
        Position = position,
        Size = size,
        Font = Enum.Font.GothamBold,
        TextSize = 13,
        TextColor3 = COLORS.text,
    }, parent)
    corner(button, 8)
    stroke(button, COLORS.stroke, 1, 0.35)
    button.MouseButton1Click:Connect(function()
        local ok, err = pcall(callback)
        if not ok then setStatus("UI error: " .. tostring(err), COLORS.red) end
    end)
    return button
end

local function makePage(name)
    local page = create("Frame", {
        Name = name,
        BackgroundTransparency = 1,
        Position = UDim2.new(0, 16, 0, 112),
        Size = UDim2.new(1, -32, 1, -150),
        Visible = false,
    }, mainFrame)
    pageFrames[name] = page
    return page
end

local function showPage(name)
    currentPage = name
    for pageName, page in pairs(pageFrames) do
        page.Visible = pageName == name
    end
    for _, child in ipairs(mainFrame:GetChildren()) do
        if child:IsA("TextButton") and child:GetAttribute("TabName") then
            local selected = child:GetAttribute("TabName") == name
            child.BackgroundColor3 = selected and COLORS.accent2 or COLORS.panel2
        end
    end
end

-- Build GUI parent
local function chooseGuiParent()
    local gethuiFn = getExecFunction("gethui")
    if gethuiFn then
        local ok, result = safeCall(gethuiFn)
        if ok and result then return result end
    end
    local ok, coreGui = pcall(function() return game:GetService("CoreGui") end)
    if ok and coreGui then return coreGui end
    return LocalPlayer:WaitForChild("PlayerGui")
end

screenGui = create("ScreenGui", {
    Name = "TTD_ShadowMacroRecorder",
    ResetOnSpawn = false,
    IgnoreGuiInset = true,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, chooseGuiParent())

mainFrame = create("Frame", {
    Name = "Main",
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.new(0.5, 0, 0.5, 0),
    Size = UDim2.fromOffset(610, 510),
    BackgroundColor3 = COLORS.background,
    BorderSizePixel = 0,
    ClipsDescendants = true,
}, screenGui)
corner(mainFrame, 14)
stroke(mainFrame, COLORS.accent, 1.5, 0.12)

local topBar = create("Frame", {
    Name = "TopBar",
    Size = UDim2.new(1, 0, 0, 54),
    BackgroundColor3 = COLORS.panel,
    BorderSizePixel = 0,
}, mainFrame)
corner(topBar, 14)
create("Frame", {
    BackgroundColor3 = COLORS.panel,
    BorderSizePixel = 0,
    Position = UDim2.new(0, 0, 1, -12),
    Size = UDim2.new(1, 0, 0, 12),
}, topBar)

local accentBar = create("Frame", {
    BackgroundColor3 = COLORS.accent,
    BorderSizePixel = 0,
    Position = UDim2.new(0, 17, 0, 15),
    Size = UDim2.fromOffset(4, 25),
}, topBar)
corner(accentBar, 3)
makeLabel(topBar, "NIGHTFALL  /  TTD MACRO", UDim2.new(0, 300, 0, 24), UDim2.new(0, 31, 0, 8), 16, COLORS.text, true)
makeLabel(topBar, "RECORDER  •  LOCAL MACRO WORKSPACE", UDim2.new(0, 320, 0, 16), UDim2.new(0, 32, 0, 31), 9, COLORS.muted, false)

statusLabel = makeLabel(topBar, "●  Ready", UDim2.new(0, 175, 0, 24), UDim2.new(1, -235, 0, 15), 11, COLORS.green, true)
statusLabel.TextXAlignment = Enum.TextXAlignment.Right
local closeButton = makeButton(topBar, "×", UDim2.new(1, -45, 0, 10), UDim2.fromOffset(30, 30), function()
    if state == "RECORDING" or state == "PAUSED" then stopRecording() end
    if state == "PLAYING" then stopPlayback() end
    for _, connection in ipairs(inputConnections) do
        pcall(function() connection:Disconnect() end)
    end
    state = "IDLE"
    screenGui:Destroy()
    env.__TTD_SHADOW_MACRO_RUNNING = nil
end, COLORS.panel3)
closeButton.TextSize = 20

local tabY = 65
local tabNames = { "RECORDER", "LIBRARY", "SETTINGS" }
for index, tabName in ipairs(tabNames) do
    local tabKey = tabName
    local tab = makeButton(mainFrame, tabKey, UDim2.new(0, 16 + (index - 1) * 132, 0, tabY), UDim2.fromOffset(122, 34), function()
        showPage(tabKey)
        if tabKey == "LIBRARY" and libraryList then
            -- Rebuild on every visit to show newly saved files.
            for _, child in ipairs(libraryList:GetChildren()) do
                if not child:IsA("UICorner") and not child:IsA("UIStroke") then child:Destroy() end
            end
            local files = listMacroFiles()
            if #files == 0 then
                makeLabel(libraryList, "No saved macros yet. Record and save one first.", UDim2.new(1, -12, 0, 34), UDim2.new(0, 6, 0, 4), 12, COLORS.muted, false)
            else
                for i, path in ipairs(files) do
                    local macroPath = path
                    local row = create("Frame", {
                        BackgroundColor3 = COLORS.panel2,
                        BorderSizePixel = 0,
                        Position = UDim2.new(0, 4, 0, (i - 1) * 48),
                        Size = UDim2.new(1, -8, 0, 42),
                    }, libraryList)
                    corner(row, 8)
                    local shortName = string.match(path, "([^/\\]+)%.json$") or path
                    makeLabel(row, shortName, UDim2.new(1, -250, 1, 0), UDim2.new(0, 10, 0, 0), 12, COLORS.text, true)
                    makeButton(row, "LOAD", UDim2.new(1, -230, 0, 6), UDim2.fromOffset(64, 30), function()
                        loadMacro(macroPath)
                        showPage("RECORDER")
                    end, COLORS.accent2)
                    makeButton(row, "PLAY", UDim2.new(1, -158, 0, 6), UDim2.fromOffset(64, 30), function()
                        if loadMacro(macroPath) then startPlayback() end
                    end, COLORS.panel3)
                    makeButton(row, "DELETE", UDim2.new(1, -86, 0, 6), UDim2.fromOffset(76, 30), function()
                        if deleteMacro(macroPath) then
                            row:Destroy()
                        end
                    end, Color3.fromRGB(91, 42, 57))
                end
                libraryList.CanvasSize = UDim2.new(0, 0, 0, #files * 48 + 8)
            end
        end
    end, COLORS.panel2)
    tab:SetAttribute("TabName", tabKey)
end

-- Recorder page
local recorderPage = makePage("RECORDER")
local infoCard = create("Frame", {
    BackgroundColor3 = COLORS.panel,
    BorderSizePixel = 0,
    Size = UDim2.new(1, 0, 0, 66),
}, recorderPage)
corner(infoCard, 10)
makeLabel(infoCard, "MACRO STATUS", UDim2.new(0, 160, 0, 18), UDim2.new(0, 14, 0, 9), 10, COLORS.muted, true)
eventCountLabel = makeLabel(infoCard, "0 events", UDim2.new(0, 150, 0, 24), UDim2.new(0, 14, 0, 30), 17, COLORS.text, true)
durationLabel = makeLabel(infoCard, "0.00 sec", UDim2.new(0, 140, 0, 24), UDim2.new(1, -154, 0, 30), 15, COLORS.accent, true)
durationLabel.TextXAlignment = Enum.TextXAlignment.Right

makeLabel(recorderPage, "MACRO FILE NAME", UDim2.new(0, 200, 0, 18), UDim2.new(0, 2, 0, 78), 10, COLORS.muted, true)
nameBox = create("TextBox", {
    BackgroundColor3 = COLORS.panel2,
    BorderSizePixel = 0,
    ClearTextOnFocus = false,
    Text = "TTD_Run_01",
    PlaceholderText = "Enter macro name",
    TextColor3 = COLORS.text,
    PlaceholderColor3 = COLORS.muted,
    Font = Enum.Font.Gotham,
    TextSize = 13,
    TextXAlignment = Enum.TextXAlignment.Left,
    Position = UDim2.new(0, 0, 0, 99),
    Size = UDim2.new(1, 0, 0, 36),
}, recorderPage)
corner(nameBox, 8)
stroke(nameBox, COLORS.stroke, 1, 0.4)
create("UIPadding", { PaddingLeft = UDim.new(0, 11), PaddingRight = UDim.new(0, 8) }, nameBox)

local buttonWidth = 136
local gap = 14
local startX = 0
local row1Y = 150
makeButton(recorderPage, "●  RECORD", UDim2.new(0, startX, 0, row1Y), UDim2.fromOffset(buttonWidth, 48), startRecording, Color3.fromRGB(111, 42, 64))
makeButton(recorderPage, "Ⅱ  PAUSE / RESUME", UDim2.new(0, startX + buttonWidth + gap, 0, row1Y), UDim2.fromOffset(buttonWidth + 18, 48), pauseRecording, COLORS.panel3)
makeButton(recorderPage, "■  STOP", UDim2.new(0, startX + (buttonWidth + gap) * 2 + 18, 0, row1Y), UDim2.fromOffset(buttonWidth, 48), stopRecording, COLORS.panel3)
local row2Y = 211
makeButton(recorderPage, "▶  PLAY", UDim2.new(0, startX, 0, row2Y), UDim2.fromOffset(buttonWidth, 44), startPlayback, COLORS.accent2)
makeButton(recorderPage, "SAVE MACRO", UDim2.new(0, startX + buttonWidth + gap, 0, row2Y), UDim2.fromOffset(buttonWidth + 18, 44), function()
    saveMacro(nameBox.Text)
end, COLORS.panel3)
makeButton(recorderPage, "OPEN LIBRARY", UDim2.new(0, startX + (buttonWidth + gap) * 2 + 18, 0, row2Y), UDim2.fromOffset(buttonWidth, 44), function()
    showPage("LIBRARY")
end, COLORS.panel3)

local hotkeyCard = create("Frame", {
    BackgroundColor3 = COLORS.panel,
    BorderSizePixel = 0,
    Position = UDim2.new(0, 0, 0, 270),
    Size = UDim2.new(1, 0, 0, 54),
}, recorderPage)
corner(hotkeyCard, 9)
makeLabel(hotkeyCard, "HOTKEYS", UDim2.new(0, 78, 1, 0), UDim2.new(0, 12, 0, 0), 10, COLORS.muted, true)
makeLabel(hotkeyCard, "F6 Record     F7 Pause     F8 Stop     F9 Play     RightShift Hide UI", UDim2.new(1, -100, 1, 0), UDim2.new(0, 92, 0, 0), 10, COLORS.text, false)
makeLabel(recorderPage, "Records keyboard + mouse input while the game is focused. UI clicks on this recorder are ignored.", UDim2.new(1, -4, 0, 28), UDim2.new(0, 2, 0, 331), 10, COLORS.muted, false)

-- Library page
local libraryPage = makePage("LIBRARY")
makeLabel(libraryPage, "SAVED MACROS", UDim2.new(0, 200, 0, 22), UDim2.new(0, 2, 0, 0), 12, COLORS.text, true)
makeLabel(libraryPage, "Files are stored locally in " .. MACRO_FOLDER, UDim2.new(1, -4, 0, 20), UDim2.new(0, 2, 0, 22), 10, COLORS.muted, false)
libraryList = create("ScrollingFrame", {
    BackgroundColor3 = COLORS.panel,
    BorderSizePixel = 0,
    Position = UDim2.new(0, 0, 0, 50),
    Size = UDim2.new(1, 0, 1, -50),
    CanvasSize = UDim2.new(0, 0, 0, 0),
    ScrollBarThickness = 5,
    ScrollBarImageColor3 = COLORS.accent,
}, libraryPage)
corner(libraryList, 10)

-- Settings page
local settingsPage = makePage("SETTINGS")
makeLabel(settingsPage, "PLAYBACK SPEED", UDim2.new(0, 200, 0, 20), UDim2.new(0, 2, 0, 8), 11, COLORS.muted, true)
speedBox = create("TextBox", {
    BackgroundColor3 = COLORS.panel2,
    BorderSizePixel = 0,
    ClearTextOnFocus = false,
    Text = "1.0",
    TextColor3 = COLORS.text,
    Font = Enum.Font.GothamBold,
    TextSize = 14,
    Position = UDim2.new(0, 0, 0, 34),
    Size = UDim2.fromOffset(110, 36),
}, settingsPage)
corner(speedBox, 8)
stroke(speedBox, COLORS.stroke, 1, 0.4)
speedBox.FocusLost:Connect(function()
    local value = tonumber(speedBox.Text)
    if not value then value = 1 end
    playbackSpeed = math.clamp(value, 0.25, 3)
    speedBox.Text = string.format("%.2f", playbackSpeed)
    setStatus("Playback speed: " .. speedBox.Text .. "x", COLORS.green)
end)

makeLabel(settingsPage, "LOOP PLAYBACK", UDim2.new(0, 200, 0, 20), UDim2.new(0, 0, 0, 91), 11, COLORS.muted, true)
loopButton = makeButton(settingsPage, "LOOP: OFF", UDim2.new(0, 0, 0, 118), UDim2.fromOffset(150, 38), function()
    loopPlayback = not loopPlayback
    loopButton.Text = loopPlayback and "LOOP: ON" or "LOOP: OFF"
    loopButton.BackgroundColor3 = loopPlayback and COLORS.accent2 or COLORS.panel3
end, COLORS.panel3)

local compatibilityCard = create("Frame", {
    BackgroundColor3 = COLORS.panel,
    BorderSizePixel = 0,
    Position = UDim2.new(0, 0, 0, 180),
    Size = UDim2.new(1, 0, 0, 140),
}, settingsPage)
corner(compatibilityCard, 10)
makeLabel(compatibilityCard, "EXECUTOR COMPATIBILITY", UDim2.new(1, -24, 0, 22), UDim2.new(0, 12, 0, 8), 11, COLORS.text, true)
makeLabel(compatibilityCard,
    "Playback checks for mousemoveabs / mousemoverel, mouse button input APIs, and keypress / keyrelease. Saving requires writefile; loading requires readfile; the library requires listfiles. If an API is missing, the script reports it instead of silently pretending playback worked.",
    UDim2.new(1, -24, 1, -40), UDim2.new(0, 12, 0, 34), 10, COLORS.muted, false)

-- Footer
local footer = makeLabel(mainFrame, "TTD  •  LOCAL MACRO RECORDER  •  v1.0", UDim2.new(1, -32, 0, 20), UDim2.new(0, 16, 1, -25), 9, COLORS.muted, false)
footer.TextXAlignment = Enum.TextXAlignment.Right

-- Drag window from header only
local dragging = false
local dragInput = nil
local dragStart = nil
local startPosition = nil

topBar.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        dragging = true
        dragStart = input.Position
        startPosition = mainFrame.Position
        input.Changed:Connect(function()
            if input.UserInputState == Enum.UserInputState.End then dragging = false end
        end)
    end
end)

topBar.InputChanged:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
        dragInput = input
    end
end)

table.insert(inputConnections, UserInputService.InputChanged:Connect(function(input)
    if dragging and dragInput and input == dragInput then
        local delta = input.Position - dragStart
        mainFrame.Position = UDim2.new(
            startPosition.X.Scale,
            startPosition.X.Offset + delta.X,
            startPosition.Y.Scale,
            startPosition.Y.Offset + delta.Y
        )
    end
end))

-- Hotkeys and user input capture
local hotkeys = {
    F6 = true,
    F7 = true,
    F8 = true,
    F9 = true,
    RightShift = true,
}

local function handleHotkey(input)
    if input.UserInputType ~= Enum.UserInputType.Keyboard then return false end
    local key = input.KeyCode.Name
    if not hotkeys[key] then return false end
    if key == "F6" then
        if state == "RECORDING" or state == "PAUSED" then stopRecording() else startRecording() end
    elseif key == "F7" then
        pauseRecording()
    elseif key == "F8" then
        if state == "PLAYING" then stopPlayback() else stopRecording() end
    elseif key == "F9" then
        if state == "PLAYING" then stopPlayback() else startPlayback() end
    elseif key == "RightShift" then
        if screenGui then screenGui.Enabled = not screenGui.Enabled end
    end
    return true
end

table.insert(inputConnections, UserInputService.InputBegan:Connect(function(input, gameProcessed)
    if handleHotkey(input) then return end
    if state ~= "RECORDING" then return end
    if UserInputService:GetFocusedTextBox() then return end

    local x, y = mousePosition()
    if isOverOurGui(x, y) then return end

    local button = buttonMap(input.UserInputType)
    if button then
        local key = "mouse" .. tostring(button)
        addEvent({ kind = "mouse_down", button = button, x = x, y = y })
        activeHeld[key] = { kind = "mouse", button = button, x = x, y = y }
        return
    end

    if input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode ~= Enum.KeyCode.Unknown then
        local keyName = input.KeyCode.Name
        local keyCode = input.KeyCode.Value
        local key = "key" .. tostring(keyCode)
        addEvent({ kind = "key_down", key = keyName, keyCode = keyCode })
        activeHeld[key] = { kind = "key", key = keyName, keyCode = keyCode }
    end
end))

table.insert(inputConnections, UserInputService.InputEnded:Connect(function(input)
    if state ~= "RECORDING" then return end

    local x, y = mousePosition()
    local button = buttonMap(input.UserInputType)
    if button then
        local key = "mouse" .. tostring(button)
        if activeHeld[key] then
            addEvent({ kind = "mouse_up", button = button, x = x, y = y })
            activeHeld[key] = nil
            return
        end
        if isOverOurGui(x, y) then return end
        return
    end

    if input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode ~= Enum.KeyCode.Unknown then
        local keyCode = input.KeyCode.Value
        local key = "key" .. tostring(keyCode)
        if activeHeld[key] then
            addEvent({ kind = "key_up", key = input.KeyCode.Name, keyCode = keyCode })
            activeHeld[key] = nil
        end
    end
end))

table.insert(inputConnections, UserInputService.InputChanged:Connect(function(input)
    if state ~= "RECORDING" then return end
    if UserInputService:GetFocusedTextBox() then return end

    if input.UserInputType == Enum.UserInputType.MouseMovement then
        local anyMouseHeld = activeHeld.mouse1 or activeHeld.mouse2 or activeHeld.mouse3
        if not anyMouseHeld then return end
        local clock = os.clock()
        if clock - lastMoveRecordAt < 0.035 then return end
        local x, y = mousePosition()
        if isOverOurGui(x, y) then return end
        lastMoveRecordAt = clock
        addEvent({ kind = "mouse_move", x = x, y = y })
    elseif input.UserInputType == Enum.UserInputType.MouseWheel then
        local x, y = mousePosition()
        if not isOverOurGui(x, y) then
            addEvent({ kind = "wheel", delta = input.Position.Z })
        end
    end
end))

-- Refresh status duration while recording.
task.spawn(function()
    while screenGui and screenGui.Parent do
        if state == "RECORDING" or state == "PAUSED" then
            updateStats()
        end
        task.wait(0.25)
    end
end)

showPage("RECORDER")
setStatus("Ready — F6 to record", COLORS.green)
updateStats()
warn("[TTD Macro] Shadow-style macro recorder loaded. F6 record, F7 pause, F8 stop, F9 play, RightShift hide UI.")
