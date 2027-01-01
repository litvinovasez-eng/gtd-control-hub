--[[
    TTD Shadow-Style Macro Recorder v1.3
    Game: Toilet Tower Defense (PlaceId 13775256536 / UniverseId 4778845442)

    Features:
      - Dark, draggable UI with Recorder / Library / Settings tabs
      - Record / Pause / Resume / Stop / Playback
      - Keyboard, mouse-button and mouse-drag recording
      - Save, load and delete local JSON macros (executor file APIs required)
      - Playback speed and loop toggle
      - Optional Auto Play Again button detector
      - Optional Auto 1.5x / 2x Match Speed selector (visible GUI only)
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
    background = Color3.fromRGB(12, 12, 13),
    panel = Color3.fromRGB(17, 17, 19),
    panel2 = Color3.fromRGB(25, 25, 28),
    panel3 = Color3.fromRGB(34, 34, 38),
    accent = Color3.fromRGB(145, 91, 255),
    accent2 = Color3.fromRGB(126, 78, 239),
    text = Color3.fromRGB(238, 238, 242),
    muted = Color3.fromRGB(139, 139, 148),
    green = Color3.fromRGB(67, 201, 139),
    red = Color3.fromRGB(242, 91, 112),
    yellow = Color3.fromRGB(245, 190, 83),
    stroke = Color3.fromRGB(48, 48, 54),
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
local currentPage = "MAIN"
local statusText = "Ready"
local inputConnections = {}
local macroInfoEvents
local macroInfoDuration
local macroNameBox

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

-- UI helpers: Arc/Shadow-style two-column hub layout.
local function create(className, properties, parent)
    local object = Instance.new(className)
    for key, value in pairs(properties or {}) do
        object[key] = value
    end
    object.Parent = parent
    return object
end

local function corner(parent, radius)
    create("UICorner", { CornerRadius = UDim.new(0, radius or 5) }, parent)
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
        Font = bold and Enum.Font.GothamSemibold or Enum.Font.Gotham,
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
        Font = Enum.Font.GothamSemibold,
        TextSize = 11,
        TextColor3 = COLORS.text,
    }, parent)
    corner(button, 5)
    stroke(button, COLORS.stroke, 1, 0.45)
    button.MouseButton1Click:Connect(function()
        local ok, err = pcall(callback)
        if not ok then setStatus("UI error: " .. tostring(err), COLORS.red) end
    end)
    return button
end

local function makeInput(parent, placeholder, initial, position, size)
    local box = create("TextBox", {
        BackgroundColor3 = Color3.fromRGB(14, 14, 16),
        BorderSizePixel = 0,
        ClearTextOnFocus = false,
        Text = initial or "",
        PlaceholderText = placeholder or "",
        TextColor3 = COLORS.text,
        PlaceholderColor3 = COLORS.muted,
        Font = Enum.Font.Gotham,
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left,
        Position = position,
        Size = size,
    }, parent)
    corner(box, 4)
    stroke(box, COLORS.stroke, 1, 0.55)
    create("UIPadding", { PaddingLeft = UDim.new(0, 9), PaddingRight = UDim.new(0, 7) }, box)
    return box
end

local function makeCard(parent, title, icon, x, y, width, height)
    local card = create("Frame", {
        Name = string.gsub(title, "%W", "") .. "Card",
        BackgroundColor3 = Color3.fromRGB(15, 15, 17),
        BorderSizePixel = 0,
        Position = UDim2.fromOffset(x, y),
        Size = UDim2.fromOffset(width, height),
    }, parent)
    corner(card, 5)
    stroke(card, Color3.fromRGB(46, 46, 52), 1, 0.2)
    makeLabel(card, (icon or "") .. "  " .. title, UDim2.new(1, -35, 0, 30), UDim2.fromOffset(10, 0), 11, COLORS.text, true)
    makeLabel(card, "⌄", UDim2.fromOffset(18, 26), UDim2.new(1, -25, 0, 1), 15, COLORS.muted, false).TextXAlignment = Enum.TextXAlignment.Center
    create("Frame", {
        BackgroundColor3 = Color3.fromRGB(43, 43, 48),
        BorderSizePixel = 0,
        Position = UDim2.fromOffset(0, 30),
        Size = UDim2.new(1, 0, 0, 1),
    }, card)
    return card
end

local function makeToggle(parent, text, y, initialValue, callback)
    local row = create("Frame", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(8, y),
        Size = UDim2.new(1, -16, 0, 24),
    }, parent)
    makeLabel(row, text, UDim2.new(1, -55, 1, 0), UDim2.fromOffset(0, 0), 10, COLORS.text, false)
    local switch = create("TextButton", {
        BackgroundColor3 = initialValue and COLORS.accent2 or Color3.fromRGB(65, 65, 69),
        BorderSizePixel = 0,
        Text = "",
        Position = UDim2.new(1, -35, 0.5, -8),
        Size = UDim2.fromOffset(34, 16),
        AutoButtonColor = false,
    }, row)
    corner(switch, 10)
    local knob = create("Frame", {
        BackgroundColor3 = Color3.fromRGB(248, 248, 250),
        BorderSizePixel = 0,
        Position = initialValue and UDim2.new(1, -14, 0, 2) or UDim2.fromOffset(2, 2),
        Size = UDim2.fromOffset(12, 12),
    }, switch)
    corner(knob, 10)
    local value = initialValue and true or false
    local function setValue(nextValue, silent)
        value = nextValue and true or false
        switch.BackgroundColor3 = value and COLORS.accent2 or Color3.fromRGB(65, 65, 69)
        knob.Position = value and UDim2.new(1, -14, 0, 2) or UDim2.fromOffset(2, 2)
        if not silent and callback then callback(value) end
    end
    switch.MouseButton1Click:Connect(function() setValue(not value, false) end)
    return switch, setValue
end

local function makePage(name)
    local page = create("ScrollingFrame", {
        Name = name,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Position = UDim2.new(0, 204, 0, 45),
        Size = UDim2.new(1, -204, 1, -68),
        CanvasSize = UDim2.new(0, 0, 0, 500),
        ScrollBarThickness = 3,
        ScrollBarImageColor3 = COLORS.accent,
        Visible = false,
    }, mainFrame)
    pageFrames[name] = page
    return page
end

local navButtons = {}
local function showPage(name)
    currentPage = name
    for pageName, page in pairs(pageFrames) do
        page.Visible = pageName == name
    end
    for pageName, button in pairs(navButtons) do
        local selected = pageName == name
        button.BackgroundColor3 = selected and Color3.fromRGB(32, 29, 43) or COLORS.panel
        button.TextColor3 = selected and COLORS.text or COLORS.muted
        button:SetAttribute("Selected", selected)
    end
end

local function clearScrollingFrame(frame)
    for _, child in ipairs(frame:GetChildren()) do
        if not child:IsA("UICorner") and not child:IsA("UIStroke") then
            child:Destroy()
        end
    end
end

local function refreshLibrary()
    if not libraryList then return end
    clearScrollingFrame(libraryList)
    local files = listMacroFiles()
    if #files == 0 then
        makeLabel(libraryList, "No saved macros yet. Record one from the Macro page.", UDim2.new(1, -18, 0, 38), UDim2.fromOffset(9, 8), 11, COLORS.muted, false)
        libraryList.CanvasSize = UDim2.new(0, 0, 0, 48)
        return
    end
    for i, path in ipairs(files) do
        local macroPath = path
        local y = 8 + (i - 1) * 46
        local row = create("Frame", {
            BackgroundColor3 = COLORS.panel2,
            BorderSizePixel = 0,
            Position = UDim2.fromOffset(7, y),
            Size = UDim2.new(1, -14, 0, 39),
        }, libraryList)
        corner(row, 4)
        local shortName = string.match(path, "([^/\\]+)%.json$") or path
        makeLabel(row, shortName, UDim2.new(1, -220, 1, 0), UDim2.fromOffset(9, 0), 10, COLORS.text, true)
        makeButton(row, "LOAD", UDim2.new(1, -207, 0, 6), UDim2.fromOffset(58, 27), function()
            if loadMacro(macroPath) then showPage("Macro") end
        end, COLORS.panel3)
        makeButton(row, "PLAY", UDim2.new(1, -143, 0, 6), UDim2.fromOffset(58, 27), function()
            if loadMacro(macroPath) then startPlayback() end
        end, COLORS.accent2)
        makeButton(row, "DEL", UDim2.new(1, -79, 0, 6), UDim2.fromOffset(68, 27), function()
            if deleteMacro(macroPath) then refreshLibrary() end
        end, Color3.fromRGB(75, 38, 49))
    end
    libraryList.CanvasSize = UDim2.new(0, 0, 0, #files * 46 + 16)
end

-- GUI parent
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
    Name = "ShadowHubWindow",
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.new(0.5, 0, 0.5, 0),
    Size = UDim2.fromOffset(678, 552),
    BackgroundColor3 = COLORS.background,
    BorderSizePixel = 0,
    ClipsDescendants = true,
}, screenGui)
corner(mainFrame, 5)
stroke(mainFrame, Color3.fromRGB(56, 56, 62), 1, 0.12)

-- Header: application title + search field + drag handle.
local topBar = create("Frame", {
    Name = "TopBar",
    Size = UDim2.new(1, 0, 0, 45),
    BackgroundColor3 = Color3.fromRGB(11, 11, 12),
    BorderSizePixel = 0,
}, mainFrame)
makeLabel(topBar, "Arc Hub", UDim2.fromOffset(175, 45), UDim2.fromOffset(70, 0), 13, COLORS.text, false)

local searchBox = makeInput(topBar, "Search", "", UDim2.fromOffset(204, 7), UDim2.new(1, -290, 0, 30))
searchBox.Name = "Search"
local searchPadding = searchBox:FindFirstChildOfClass("UIPadding")
if searchPadding then searchPadding.PaddingLeft = UDim.new(0, 29) end
makeLabel(topBar, "⌕", UDim2.fromOffset(20, 28), UDim2.fromOffset(213, 7), 18, COLORS.muted, false)
local closeButton = makeButton(topBar, "×", UDim2.new(1, -72, 0, 7), UDim2.fromOffset(27, 30), function()
    if state == "RECORDING" or state == "PAUSED" then stopRecording() end
    if state == "PLAYING" then stopPlayback() end
    for _, connection in ipairs(inputConnections) do
        pcall(function() connection:Disconnect() end)
    end
    state = "IDLE"
    screenGui:Destroy()
    env.__TTD_SHADOW_MACRO_RUNNING = nil
end, COLORS.panel)
closeButton.TextSize = 18
local dragHandle = makeButton(topBar, "✥", UDim2.new(1, -39, 0, 7), UDim2.fromOffset(29, 30), function() end, COLORS.panel)
dragHandle.TextSize = 16

-- Left navigation rail matching the reference composition.
local sidebar = create("Frame", {
    Name = "Sidebar",
    BackgroundColor3 = Color3.fromRGB(14, 14, 15),
    BorderSizePixel = 0,
    Position = UDim2.fromOffset(0, 45),
    Size = UDim2.new(0, 204, 1, -68),
}, mainFrame)
create("Frame", {
    BackgroundColor3 = Color3.fromRGB(45, 45, 49),
    BorderSizePixel = 0,
    Position = UDim2.new(1, -1, 0, 0),
    Size = UDim2.new(0, 1, 1, 0),
}, sidebar)

local navSpecs = {
    { "Main", "⌂" },
    { "Auto Mode", "◉" },
    { "Shop", "▣" },
    { "Macro", "⌘" },
    { "Anti Ban", "⬡" },
    { "Webhook", "♧" },
    { "Settings", "⚙" },
}
for index, spec in ipairs(navSpecs) do
    local name, glyph = spec[1], spec[2]
    local button = create("TextButton", {
        Name = "Nav_" .. string.gsub(name, "%W", ""),
        BackgroundColor3 = COLORS.panel,
        BorderSizePixel = 0,
        Position = UDim2.fromOffset(7, 8 + (index - 1) * 37),
        Size = UDim2.new(1, -15, 0, 32),
        Text = "",
        AutoButtonColor = false,
    }, sidebar)
    corner(button, 4)
    makeLabel(button, glyph, UDim2.fromOffset(24, 32), UDim2.fromOffset(7, 0), 15, COLORS.accent, true)
    local textLabel = makeLabel(button, name, UDim2.new(1, -40, 1, 0), UDim2.fromOffset(34, 0), 11, COLORS.muted, false)
    button.MouseButton1Click:Connect(function()
        showPage(name)
        if name == "Library" then refreshLibrary() end
    end)
    navButtons[name] = button
end

-- Footer bar.
local footer = create("Frame", {
    Name = "Footer",
    BackgroundColor3 = Color3.fromRGB(12, 12, 13),
    BorderSizePixel = 0,
    Position = UDim2.new(0, 0, 1, -23),
    Size = UDim2.new(1, 0, 0, 23),
}, mainFrame)
create("Frame", {
    BackgroundColor3 = Color3.fromRGB(43, 43, 48), BorderSizePixel = 0,
    Size = UDim2.new(1, 0, 0, 1),
}, footer)
statusLabel = makeLabel(footer, "●  Ready", UDim2.new(0, 190, 1, 0), UDim2.fromOffset(10, 0), 9, COLORS.green, false)
local footerText = makeLabel(footer, "Toilet Tower Defense  |  Macro Recorder  |  by Shadow", UDim2.new(1, -205, 1, 0), UDim2.new(0, 195, 0, 0), 9, COLORS.muted, false)
footerText.TextXAlignment = Enum.TextXAlignment.Center

-- Pages are separate scrollable workspaces in the right-hand panel.
local mainPage = makePage("Main")
local autoPage = makePage("Auto Mode")
local shopPage = makePage("Shop")
local macroPage = makePage("Macro")
local antiPage = makePage("Anti Ban")
local webhookPage = makePage("Webhook")
local settingsPage = makePage("Settings")
local libraryPage = makePage("Library")

-- MAIN page: two columns and compact cards like the reference screenshot.
local matchCard = makeCard(mainPage, "Match", "⚔", 7, 7, 220, 230)
makeLabel(matchCard, "MACRO RECORDER", UDim2.new(1, -16, 0, 17), UDim2.fromOffset(8, 36), 9, COLORS.muted, true)
eventCountLabel = makeLabel(matchCard, "0 events", UDim2.new(0.55, -8, 0, 28), UDim2.fromOffset(8, 53), 17, COLORS.text, true)
durationLabel = makeLabel(matchCard, "0.00 sec", UDim2.new(0.45, -8, 0, 28), UDim2.new(0.55, 0, 0, 53), 13, COLORS.accent, true)
durationLabel.TextXAlignment = Enum.TextXAlignment.Right
makeButton(matchCard, "●  RECORD", UDim2.fromOffset(8, 91), UDim2.new(1, -16, 0, 31), startRecording, Color3.fromRGB(91, 38, 53))
makeButton(matchCard, "Ⅱ  PAUSE / RESUME", UDim2.fromOffset(8, 129), UDim2.new(1, -16, 0, 31), pauseRecording, COLORS.panel3)
makeButton(matchCard, "■  STOP RECORDING", UDim2.fromOffset(8, 167), UDim2.new(1, -16, 0, 31), stopRecording, COLORS.panel3)

local playerCard = makeCard(mainPage, "Player", "♙", 235, 7, 220, 180)
makeButton(playerCard, "▶  PLAY MACRO", UDim2.fromOffset(8, 40), UDim2.new(1, -16, 0, 31), startPlayback, COLORS.accent2)
makeButton(playerCard, "■  STOP PLAYBACK", UDim2.fromOffset(8, 78), UDim2.new(1, -16, 0, 31), stopPlayback, COLORS.panel3)
loopButton = makeToggle(playerCard, "Loop Playback", 116, loopPlayback, function(value)
    loopPlayback = value
end)
makeLabel(playerCard, "Speed", UDim2.fromOffset(70, 24), UDim2.fromOffset(8, 144), 10, COLORS.text, false)
speedBox = makeInput(playerCard, "1.00", "1.00", UDim2.new(1, -82, 0, 143), UDim2.fromOffset(72, 24))
speedBox.FocusLost:Connect(function()
    local value = tonumber(speedBox.Text)
    if not value then value = 1 end
    playbackSpeed = math.clamp(value, 0.25, 3)
    speedBox.Text = string.format("%.2f", playbackSpeed)
    setStatus("Playback speed: " .. speedBox.Text .. "x", COLORS.green)
end)

local performanceCard = makeCard(mainPage, "Performance", "◉", 235, 197, 220, 143)
makeLabel(performanceCard, "Input capture", UDim2.new(1, -16, 0, 21), UDim2.fromOffset(8, 39), 10, COLORS.text, false)
makeLabel(performanceCard, "Keyboard + mouse buttons + held mouse drags", UDim2.new(1, -16, 0, 34), UDim2.fromOffset(8, 59), 9, COLORS.muted, false)
makeLabel(performanceCard, "Max events per macro", UDim2.new(1, -16, 0, 20), UDim2.fromOffset(8, 98), 9, COLORS.muted, false)
makeLabel(performanceCard, tostring(MAX_EVENTS), UDim2.new(1, -16, 0, 20), UDim2.fromOffset(8, 116), 11, COLORS.text, true)

local overviewCard = makeCard(mainPage, "Macro", "⌘", 7, 249, 220, 155)
makeLabel(overviewCard, "Current file name", UDim2.new(1, -16, 0, 18), UDim2.fromOffset(8, 38), 9, COLORS.muted, false)
nameBox = makeInput(overviewCard, "Macro name", "TTD_Run_01", UDim2.fromOffset(8, 58), UDim2.new(1, -16, 0, 29))
makeButton(overviewCard, "SAVE CURRENT MACRO", UDim2.fromOffset(8, 96), UDim2.new(1, -16, 0, 29), function()
    saveMacro(nameBox.Text)
end, COLORS.panel3)
makeButton(overviewCard, "OPEN LIBRARY", UDim2.fromOffset(8, 130), UDim2.new(1, -16, 0, 20), function()
    refreshLibrary()
    showPage("Library")
end, COLORS.panel2)

-- MACRO page: larger controls and library shortcuts.
local macroRecorderCard = makeCard(macroPage, "Macro Recorder", "⌘", 7, 7, 220, 275)
makeLabel(macroRecorderCard, "FILE NAME", UDim2.new(1, -16, 0, 18), UDim2.fromOffset(8, 38), 9, COLORS.muted, true)
macroNameBox = makeInput(macroRecorderCard, "Macro name", "TTD_Run_01", UDim2.fromOffset(8, 58), UDim2.new(1, -16, 0, 29))
makeButton(macroRecorderCard, "●  RECORD", UDim2.fromOffset(8, 98), UDim2.new(1, -16, 0, 32), startRecording, Color3.fromRGB(91, 38, 53))
makeButton(macroRecorderCard, "Ⅱ  PAUSE / RESUME", UDim2.fromOffset(8, 137), UDim2.new(1, -16, 0, 32), pauseRecording, COLORS.panel3)
makeButton(macroRecorderCard, "■  STOP", UDim2.fromOffset(8, 176), UDim2.new(1, -16, 0, 32), stopRecording, COLORS.panel3)
makeButton(macroRecorderCard, "SAVE MACRO", UDim2.fromOffset(8, 215), UDim2.new(1, -16, 0, 32), function()
    nameBox.Text = macroNameBox.Text
    saveMacro(macroNameBox.Text)
end, COLORS.accent2)
makeLabel(macroRecorderCard, "F6 Record  •  F7 Pause  •  F8 Stop", UDim2.new(1, -16, 0, 17), UDim2.fromOffset(8, 251), 8, COLORS.muted, false)

local macroPlaybackCard = makeCard(macroPage, "Playback", "▶", 235, 7, 220, 180)
makeButton(macroPlaybackCard, "▶  PLAY", UDim2.fromOffset(8, 40), UDim2.new(1, -16, 0, 32), startPlayback, COLORS.accent2)
makeButton(macroPlaybackCard, "■  STOP PLAYBACK", UDim2.fromOffset(8, 79), UDim2.new(1, -16, 0, 32), stopPlayback, COLORS.panel3)
makeToggle(macroPlaybackCard, "Loop Playback", 119, loopPlayback, function(value) loopPlayback = value end)
makeLabel(macroPlaybackCard, "F9 Play / Stop", UDim2.new(1, -16, 0, 17), UDim2.fromOffset(8, 151), 9, COLORS.muted, false)

local macroInfoCard = makeCard(macroPage, "Recording Info", "◉", 235, 197, 220, 160)
makeLabel(macroInfoCard, "Events", UDim2.new(0.5, -12, 0, 18), UDim2.fromOffset(8, 40), 9, COLORS.muted, false)
makeLabel(macroInfoCard, "Duration", UDim2.new(0.5, -12, 0, 18), UDim2.new(0.5, 0, 0, 40), 9, COLORS.muted, false)
macroInfoEvents = makeLabel(macroInfoCard, "0", UDim2.new(0.5, -12, 0, 25), UDim2.fromOffset(8, 57), 16, COLORS.text, true)
macroInfoDuration = makeLabel(macroInfoCard, "0.00s", UDim2.new(0.5, -12, 0, 25), UDim2.new(0.5, 0, 0, 57), 14, COLORS.accent, true)
makeLabel(macroInfoCard, "Playback uses executor input APIs. Keep the same screen resolution and window size.", UDim2.new(1, -16, 0, 51), UDim2.fromOffset(8, 94), 9, COLORS.muted, false)
makeButton(macroPage, "OPEN MACRO LIBRARY", UDim2.fromOffset(7, 366), UDim2.fromOffset(448, 32), function()
    refreshLibrary()
    showPage("Library")
end, COLORS.panel3)

-- LIBRARY page.
makeLabel(libraryPage, "SAVED MACROS", UDim2.new(1, -20, 0, 22), UDim2.fromOffset(8, 8), 12, COLORS.text, true)
makeLabel(libraryPage, "Local files in " .. MACRO_FOLDER, UDim2.new(1, -20, 0, 18), UDim2.fromOffset(8, 30), 9, COLORS.muted, false)
local refreshButton = makeButton(libraryPage, "↻ REFRESH", UDim2.new(1, -102, 0, 8), UDim2.fromOffset(91, 27), refreshLibrary, COLORS.panel3)
libraryList = create("ScrollingFrame", {
    BackgroundColor3 = COLORS.panel,
    BorderSizePixel = 0,
    Position = UDim2.fromOffset(7, 58),
    Size = UDim2.new(1, -14, 1, -70),
    CanvasSize = UDim2.new(0, 0, 0, 0),
    ScrollBarThickness = 3,
    ScrollBarImageColor3 = COLORS.accent,
}, libraryPage)
corner(libraryList, 5)

-- SETTINGS page.
local settingsPlaybackCard = makeCard(settingsPage, "Playback", "▶", 7, 7, 220, 165)
makeLabel(settingsPlaybackCard, "PLAYBACK SPEED", UDim2.new(1, -16, 0, 18), UDim2.fromOffset(8, 40), 9, COLORS.muted, true)
local settingsSpeedBox = makeInput(settingsPlaybackCard, "1.00", "1.00", UDim2.fromOffset(8, 60), UDim2.fromOffset(90, 28))
settingsSpeedBox.FocusLost:Connect(function()
    local value = tonumber(settingsSpeedBox.Text) or 1
    playbackSpeed = math.clamp(value, 0.25, 3)
    settingsSpeedBox.Text = string.format("%.2f", playbackSpeed)
    speedBox.Text = settingsSpeedBox.Text
    setStatus("Playback speed: " .. settingsSpeedBox.Text .. "x", COLORS.green)
end)
makeToggle(settingsPlaybackCard, "Loop Playback", 101, loopPlayback, function(value) loopPlayback = value end)

local settingsKeysCard = makeCard(settingsPage, "Hotkeys", "⌨", 235, 7, 220, 165)
makeLabel(settingsKeysCard, "F6  Start / stop recording", UDim2.new(1, -16, 0, 22), UDim2.fromOffset(8, 42), 9, COLORS.text, false)
makeLabel(settingsKeysCard, "F7  Pause / resume recording", UDim2.new(1, -16, 0, 22), UDim2.fromOffset(8, 66), 9, COLORS.text, false)
makeLabel(settingsKeysCard, "F8  Stop recording", UDim2.new(1, -16, 0, 22), UDim2.fromOffset(8, 90), 9, COLORS.text, false)
makeLabel(settingsKeysCard, "F9  Play / stop macro", UDim2.new(1, -16, 0, 22), UDim2.fromOffset(8, 114), 9, COLORS.text, false)
makeLabel(settingsKeysCard, "RightShift  Hide / show hub", UDim2.new(1, -16, 0, 22), UDim2.fromOffset(8, 138), 9, COLORS.text, false)

local settingsCompatCard = makeCard(settingsPage, "Executor Compatibility", "⚙", 7, 184, 448, 160)
makeLabel(settingsCompatCard,
    "Playback needs mousemoveabs or mousemoverel, mouse button input APIs, and keypress / keyrelease. Saving needs writefile; loading needs readfile; the library needs listfiles. Missing APIs are reported instead of silently pretending playback worked.",
    UDim2.new(1, -18, 0, 80), UDim2.fromOffset(9, 43), 9, COLORS.muted, false)

-- Other sidebar sections are included to match the supplied hub layout, but remain clearly informational.
local function makeInfoPage(page, title, body)
    local card = makeCard(page, title, "◈", 7, 7, 448, 142)
    makeLabel(card, body, UDim2.new(1, -18, 0, 83), UDim2.fromOffset(9, 43), 10, COLORS.muted, false)
end
-- AUTO MODE page: choose one in-game match speed. The scanner only activates a
-- visible, unlocked GUI button; it never invokes game remotes or modifies game state.
local matchSpeedCard = makeCard(autoPage, "Match Speed", "⚡", 7, 7, 448, 160)
makeLabel(matchSpeedCard, "Automatically select the chosen speed when its in-game button appears.",
    UDim2.new(1, -16, 0, 30), UDim2.fromOffset(8, 36), 9, COLORS.muted, false)

local autoSpeedMode = nil
local autoSpeedAppliedButton = nil
local setAuto15UI, setAuto2UI

local function chooseAutoSpeed(mode)
    autoSpeedMode = mode
    autoSpeedAppliedButton = nil
    if mode == "1.5x" then
        if setAuto2UI then setAuto2UI(false, true) end
        setStatus("Auto 1.5x Speed enabled", COLORS.green)
    elseif mode == "2x" then
        if setAuto15UI then setAuto15UI(false, true) end
        setStatus("Auto 2x Speed enabled", COLORS.green)
    else
        setStatus("Auto Match Speed disabled", COLORS.muted)
    end
end

local _, auto15Setter = makeToggle(matchSpeedCard, "Auto 1.5x Speed", 75, false, function(value)
    if value then
        chooseAutoSpeed("1.5x")
    elseif autoSpeedMode == "1.5x" then
        chooseAutoSpeed(nil)
    end
end)
setAuto15UI = auto15Setter

local _, auto2Setter = makeToggle(matchSpeedCard, "Auto 2x Speed", 105, false, function(value)
    if value then
        chooseAutoSpeed("2x")
    elseif autoSpeedMode == "2x" then
        chooseAutoSpeed(nil)
    end
end)
setAuto2UI = auto2Setter

makeLabel(matchSpeedCard, "Only one speed can be selected. Locked speeds are skipped.",
    UDim2.new(1, -16, 0, 20), UDim2.fromOffset(8, 134), 8, COLORS.muted, false)

makeInfoPage(shopPage, "Shop", "Shop automation is not included in this recorder. Use the Macro page to record ordinary keyboard and mouse actions.")
makeInfoPage(antiPage, "Anti Ban", "No anti-ban, detection bypass, account masking, or telemetry spoofing features are included.")
makeInfoPage(webhookPage, "Webhook", "Webhook delivery is not included. Saved macros remain local in the executor's TTD_ShadowMacros folder.")

-- Search filters the sidebar entries by their visible page names.
searchBox:GetPropertyChangedSignal("Text"):Connect(function()
    local query = string.lower(searchBox.Text or "")
    for name, button in pairs(navButtons) do
        button.Visible = query == "" or string.find(string.lower(name), query, 1, true) ~= nil
    end
end)

-- Keep duplicate variable reference in sync when a macro is loaded from disk.
local originalLoadMacro = loadMacro
loadMacro = function(path)
    local ok = originalLoadMacro(path)
    if ok then
        if nameBox then nameBox.Text = loadedMacroName end
        if macroNameBox then macroNameBox.Text = loadedMacroName end
    end
    return ok
end

-- Drag window from the top strip. The search box itself remains editable.
local dragging = false
local dragInput = nil
local dragStart = nil
local startPosition = nil

dragHandle.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        if searchBox:IsFocused() then return end
        dragging = true
        dragStart = input.Position
        startPosition = mainFrame.Position
        input.Changed:Connect(function()
            if input.UserInputState == Enum.UserInputState.End then dragging = false end
        end)
    end
end)

dragHandle.InputChanged:Connect(function(input)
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

local dragging = false
local dragInput = nil
local dragStart = nil
local startPosition = nil

dragHandle.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        dragging = true
        dragStart = input.Position
        startPosition = mainFrame.Position
        input.Changed:Connect(function()
            if input.UserInputState == Enum.UserInputState.End then dragging = false end
        end)
    end
end)

dragHandle.InputChanged:Connect(function(input)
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
            if macroInfoEvents then macroInfoEvents.Text = tostring(#events) end
            if macroInfoDuration then macroInfoDuration.Text = string.format("%.2fs", nowElapsed()) end
        end
        task.wait(0.25)
    end
end)

showPage("Main")
setStatus("Ready — F6 to record", COLORS.green)
updateStats()


-- Optional Auto Play Again: watches the visible PlayerGui for an exact Play Again
-- button and activates that GUI button. No game remotes are fired.
local autoPlayAgainEnabled = false
local autoPlayAgainCard = makeCard(mainPage, "Auto Play Again", "↻", 7, 410, 448, 90)
makeLabel(autoPlayAgainCard, "Automatically activate the in-game Play Again button after a match.", UDim2.new(1, -16, 0, 18), UDim2.fromOffset(8, 34), 9, COLORS.muted, false)
makeToggle(autoPlayAgainCard, "Enable Auto Play Again", 58, false, function(value)
    autoPlayAgainEnabled = value
    setStatus(value and "Auto Play Again enabled" or "Auto Play Again disabled", value and COLORS.green or COLORS.muted)
end)

local function normalizePlayAgainText(value)
    local text = string.lower(tostring(value or ""))
    text = string.gsub(text, "[%p%c]", " ")
    text = string.gsub(text, "%s+", " ")
    text = string.gsub(text, "^%s+", "")
    text = string.gsub(text, "%s+$", "")
    return text
end

local function isVisibleThroughAncestors(object, root)
    local node = object
    while node and node ~= root do
        if node:IsA("GuiObject") and not node.Visible then return false end
        if node:IsA("ScreenGui") and not node.Enabled then return false end
        node = node.Parent
    end
    return true
end

local function hasPlayAgainLabel(button)
    local function isMatch(text)
        local normalized = normalizePlayAgainText(text)
        return normalized == "play again" or normalized == "playagain"
    end
    if button:IsA("TextButton") and isMatch(button.Text) then return true end
    if isMatch(button.Name) then return true end
    for _, child in ipairs(button:GetDescendants()) do
        if (child:IsA("TextLabel") or child:IsA("TextButton")) and isMatch(child.Text) then
            return true
        end
        if isMatch(child.Name) then return true end
    end
    return false
end

local function findVisiblePlayAgainButton()
    local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if not playerGui then return nil end
    for _, object in ipairs(playerGui:GetDescendants()) do
        if object:IsA("GuiButton")
            and isVisibleThroughAncestors(object, playerGui)
            and hasPlayAgainLabel(object) then
            local interactable = true
            pcall(function()
                if object.Interactable == false then interactable = false end
            end)
            if interactable then return object end
        end
    end
    return nil
end

task.spawn(function()
    local currentButton = nil
    local attempts = 0
    local lastAttempt = 0
    local missingSince = nil
    while screenGui and screenGui.Parent do
        if autoPlayAgainEnabled then
            local button = findVisiblePlayAgainButton()
            if button then
                missingSince = nil
                if button ~= currentButton then
                    currentButton = button
                    attempts = 0
                    lastAttempt = 0
                    -- A new Play Again button generally means a new match cycle.
                    autoSpeedAppliedButton = nil
                end
                -- Retry a button up to three times if the match UI does not close.
                if attempts < 3 and os.clock() - lastAttempt >= 3 then
                    attempts = attempts + 1
                    lastAttempt = os.clock()
                    local ok, err = pcall(function() button:Activate() end)
                    if ok then
                        setStatus("Auto Play Again: clicked (" .. tostring(attempts) .. "/3)", COLORS.green)
                    else
                        setStatus("Auto Play Again error: " .. tostring(err), COLORS.red)
                    end
                end
            elseif currentButton then
                missingSince = missingSince or os.clock()
                if os.clock() - missingSince >= 2 then
                    currentButton = nil
                    attempts = 0
                    lastAttempt = 0
                    missingSince = nil
                end
            end
        end
        task.wait(0.75)
    end
end)
-- Auto Match Speed: locate an unlocked, visible speed option in PlayerGui and
-- activate it once per match cycle. Button text/names are matched conservatively.
local function normalizeSpeedText(value)
    local text = string.lower(tostring(value or ""))
    text = string.gsub(text, "×", "x")
    text = string.gsub(text, "[%c]", " ")
    text = string.gsub(text, "%s+", " ")
    text = string.gsub(text, "^%s+", "")
    text = string.gsub(text, "%s+$", "")
    return text
end

local function containsTargetSpeed(value, target)
    local text = normalizeSpeedText(value)
    if target == "1.5x" then
        return text == "1.5x" or text == "1.5x speed" or text == "1.5x match speed"
            or text == "speed 1.5x" or text == "match speed 1.5x"
    elseif target == "2x" then
        return text == "2x" or text == "2x speed" or text == "2x match speed"
            or text == "speed 2x" or text == "match speed 2x"
    end
    return false
end

local function buttonHasLockedMarker(button)
    for _, node in ipairs(button:GetDescendants()) do
        if node:IsA("TextLabel") or node:IsA("TextButton") then
            local text = normalizeSpeedText(node.Text)
            if string.find(text, "locked", 1, true)
                or string.find(text, "unlock", 1, true)
                or string.find(text, "purchase", 1, true)
                or string.find(text, "gamepass", 1, true) then
                return true
            end
        end
    end
    return false
end

local function buttonMatchesTargetSpeed(button, target)
    if button:IsA("TextButton") and containsTargetSpeed(button.Text, target) then
        return true
    end
    if containsTargetSpeed(button.Name, target) then
        return true
    end
    for _, node in ipairs(button:GetDescendants()) do
        if (node:IsA("TextLabel") or node:IsA("TextButton")) and containsTargetSpeed(node.Text, target) then
            return true
        end
        if containsTargetSpeed(node.Name, target) then
            return true
        end
    end
    return false
end

local function findVisibleSpeedButton(target)
    local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if not playerGui then return nil end

    for _, object in ipairs(playerGui:GetDescendants()) do
        if object:IsA("GuiButton")
            and isVisibleThroughAncestors(object, playerGui)
            and buttonMatchesTargetSpeed(object, target)
            and not buttonHasLockedMarker(object) then
            local interactable = true
            pcall(function()
                if object.Interactable == false or object.Active == false then
                    interactable = false
                end
            end)
            if interactable then
                return object
            end
        end
    end
    return nil
end

task.spawn(function()
    local lastSeenAt = 0
    local lastAttemptAt = 0
    while screenGui and screenGui.Parent do
        local target = autoSpeedMode
        if target then
            local button = findVisibleSpeedButton(target)
            if button then
                lastSeenAt = os.clock()
                if button ~= autoSpeedAppliedButton and os.clock() - lastAttemptAt >= 2 then
                    lastAttemptAt = os.clock()
                    local ok, err = pcall(function()
                        button:Activate()
                    end)
                    if ok then
                        autoSpeedAppliedButton = button
                        setStatus("Auto " .. target .. " Speed: selected", COLORS.green)
                    else
                        setStatus("Auto Speed error: " .. tostring(err), COLORS.red)
                    end
                end
            elseif lastSeenAt > 0 and os.clock() - lastSeenAt >= 4 then
                -- The speed control disappeared; assume the next visible control
                -- belongs to a later match and allow one fresh activation.
                autoSpeedAppliedButton = nil
                lastSeenAt = 0
            end
        else
            autoSpeedAppliedButton = nil
            lastSeenAt = 0
        end
        task.wait(0.75)
    end
end)

warn("[TTD Macro] Arc Hub-style macro recorder v1.3 loaded. F6 record, F7 pause, F8 stop, F9 play, RightShift hide UI.")
