--[[
    TTD Pro Trading Plaza Hopper
    Version: 1.0

    What it does:
      * Only runs inside the Toilet Tower Defense universe.
      * Finds public Pro Trading Plaza servers with free slots.
      * Chooses the available server with the highest current player count.
      * Tries other candidates if a server fills before teleport completes.
      * Hops again 20 minutes after arriving in a Pro Trading Plaza server.

    Install this file in your executor's global Auto Execute / autoexec folder.
    Executor APIs differ; this script supports common request and teleport APIs,
    but cannot guarantee compatibility with every executor.
]]

local Players = game:GetService("Players")
local TeleportService = game:GetService("TeleportService")
local HttpService = game:GetService("HttpService")
local LocalPlayer = Players.LocalPlayer

-- Current Toilet Tower Defense universe and place IDs.
local TTD_UNIVERSE_ID = 4778845442
local PRO_TRADING_PLAZA_PLACE_ID = 78131544126864

-- Settings
local HOP_INTERVAL_SECONDS = 20 * 60
local RETRY_INTERVAL_SECONDS = 10
local TELEPORT_WAIT_SECONDS = 25
local API_LIMIT = 100

if game.GameId ~= TTD_UNIVERSE_ID then
    warn("[TTD Hopper] Not inside Toilet Tower Defense. Script stopped.")
    return
end

if not LocalPlayer then
    warn("[TTD Hopper] LocalPlayer is unavailable.")
    return
end

-- Prevent duplicate copies if Auto Execute fires more than once.
local env = _G
if type(getgenv) == "function" then
    local ok, result = pcall(getgenv)
    if ok and type(result) == "table" then
        env = result
    end
end

if env.__TTD_PRO_PLAZA_HOPPER_RUNNING then
    warn("[TTD Hopper] Already running; duplicate instance skipped.")
    return
end
env.__TTD_PRO_PLAZA_HOPPER_RUNNING = true

local function getRequestFunction()
    if type(request) == "function" then
        return request
    end
    if type(http_request) == "function" then
        return http_request
    end
    if type(syn) == "table" and type(syn.request) == "function" then
        return syn.request
    end
    if type(http) == "table" and type(http.request) == "function" then
        return http.request
    end
    return nil
end

local function httpGet(url)
    local requestFunction = getRequestFunction()
    if requestFunction then
        local ok, response = pcall(requestFunction, {
            Url = url,
            Method = "GET",
            Headers = { ["Accept"] = "application/json" }
        })

        if ok and type(response) == "table" then
            local status = tonumber(response.StatusCode or response.Status)
            if status and status >= 400 then
                error("Roblox server API returned HTTP " .. tostring(status))
            end
            local body = response.Body or response.body
            if type(body) == "string" and #body > 0 then
                return body
            end
        elseif not ok then
            warn("[TTD Hopper] HTTP request failed: " .. tostring(response))
        end
    end

    -- Some executors expose game:HttpGet instead of request().
    local ok, body = pcall(function()
        return game:HttpGet(url)
    end)
    if ok and type(body) == "string" and #body > 0 then
        return body
    end

    error("No working HTTP method found. Check executor HTTP request support.")
end

local function fetchServerPage(limit)
    local url = string.format(
        "https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Desc&limit=%d&excludeFullGames=true",
        PRO_TRADING_PLAZA_PLACE_ID,
        limit
    )

    local body = httpGet(url)
    local decoded = HttpService:JSONDecode(body)
    if type(decoded) ~= "table" or type(decoded.data) ~= "table" then
        error("Unexpected server API response")
    end
    return decoded.data
end

local function getBestAvailableServers()
    local servers
    local ok, result = pcall(fetchServerPage, API_LIMIT)

    if ok then
        servers = result
    else
        warn("[TTD Hopper] Server list request failed: " .. tostring(result))
        servers = {}
    end

    -- Some API responses have returned an empty page for limit=100;
    -- retry once with a smaller page before assuming there are no servers.
    if #servers == 0 then
        local retryOk, retryResult = pcall(fetchServerPage, 50)
        if retryOk then
            servers = retryResult
        else
            warn("[TTD Hopper] Second server list request failed: " .. tostring(retryResult))
        end
    end

    local candidates = {}
    for _, server in ipairs(servers) do
        local playing = tonumber(server.playing)
        local maxPlayers = tonumber(server.maxPlayers)
        local serverId = server.id

        if type(serverId) == "string"
            and serverId ~= ""
            and serverId ~= game.JobId
            and playing ~= nil
            and maxPlayers ~= nil
            and playing < maxPlayers then
            table.insert(candidates, {
                id = serverId,
                playing = playing,
                maxPlayers = maxPlayers
            })
        end
    end

    -- Highest population first, while still requiring at least one free slot.
    table.sort(candidates, function(a, b)
        if a.playing == b.playing then
            return (a.maxPlayers - a.playing) < (b.maxPlayers - b.playing)
        end
        return a.playing > b.playing
    end)

    return candidates
end

local teleportFailure = nil
local teleportFailureConnection

pcall(function()
    teleportFailureConnection = TeleportService.TeleportInitFailed:Connect(
        function(player, result, errorMessage, placeId)
            if player == LocalPlayer and placeId == PRO_TRADING_PLAZA_PLACE_ID then
                teleportFailure = tostring(result) .. ": " .. tostring(errorMessage)
            end
        end
    )
end)

local function tryTeleport(server)
    teleportFailure = nil
    local startingJobId = game.JobId

    warn(string.format(
        "[TTD Hopper] Trying server %s (%d/%d players)",
        server.id,
        server.playing,
        server.maxPlayers
    ))

    local ok, err = pcall(function()
        TeleportService:TeleportToPlaceInstance(
            PRO_TRADING_PLAZA_PLACE_ID,
            server.id,
            LocalPlayer
        )
    end)

    if not ok then
        warn("[TTD Hopper] Teleport call failed: " .. tostring(err))
        return false
    end

    local started = os.clock()
    while os.clock() - started < TELEPORT_WAIT_SECONDS do
        if teleportFailure then
            warn("[TTD Hopper] Server rejected teleport: " .. teleportFailure)
            return false
        end
        if game.JobId ~= startingJobId then
            return true
        end
        task.wait(0.25)
    end

    -- If the client is still in the same server after the timeout, refresh and retry.
    if game.JobId == startingJobId then
        warn("[TTD Hopper] Teleport did not complete in time; trying another server.")
        return false
    end

    return true
end

local function hopUntilJoined()
    while true do
        local candidates = getBestAvailableServers()

        if #candidates == 0 then
            warn("[TTD Hopper] No available Pro Plaza servers found. Retrying shortly...")
            task.wait(RETRY_INTERVAL_SECONDS)
        else
            local joinedOrPending = false

            for _, server in ipairs(candidates) do
                if tryTeleport(server) then
                    joinedOrPending = true
                    break
                end
                task.wait(2)
            end

            if joinedOrPending then
                return
            end

            warn("[TTD Hopper] All listed servers rejected or timed out. Refreshing server list...")
            task.wait(RETRY_INTERVAL_SECONDS)
        end
    end
end

-- If started in the main lobby or another TTD place, go to Pro Plaza immediately.
-- If started in Pro Plaza itself, wait 20 minutes before the first hop.
if game.PlaceId == PRO_TRADING_PLAZA_PLACE_ID then
    warn("[TTD Hopper] In Pro Trading Plaza. Next hop in 20 minutes.")
else
    warn("[TTD Hopper] Not in Pro Trading Plaza. Searching for the fullest available server now.")
    hopUntilJoined()
end

while true do
    task.wait(HOP_INTERVAL_SECONDS)
    warn("[TTD Hopper] 20 minutes passed. Searching for a busier available Pro Plaza server...")
    hopUntilJoined()
end
