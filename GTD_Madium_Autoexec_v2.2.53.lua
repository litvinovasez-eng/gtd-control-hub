-- GTD Control Hub • Madium Autoexec v2.2.53
-- Put this file in Madium/workspace/autoexec and enable Auto Execute.
-- Waits for Roblox/GTD to load, then starts the hub once.

local ENV = (type(getgenv) == "function" and getgenv()) or _G
local FLAG = "__GTD_MADIUM_AUTOSTART_2253"

if ENV[FLAG] then
    return
end
ENV[FLAG] = true

local GAME_ID = 7703614594
local ALLOWED_PLACES = {
    [108533757090220] = true, -- GTD lobby
    [123516946198836] = true, -- GTD match
}
local HUB_URL = "https://raw.githubusercontent.com/litvinovasez-eng/gtd-control-hub/main/GTD_Control_Hub_Delta_v2.2.50_PERFORMANCE_15FPS.lua"

local function log(message)
    print("[GTD Autoexec] " .. tostring(message))
end

local function waitForGTD()
    log("Waiting for Roblox and Garden Tower Defense...")
    while true do
        local ok, loaded = pcall(function()
            return game:IsLoaded()
        end)
        if ok and loaded then
            local gameId = tonumber(game.GameId) or 0
            local placeId = tonumber(game.PlaceId) or 0
            if gameId == GAME_ID and ALLOWED_PLACES[placeId] then
                local playersOk, player = pcall(function()
                    return game:GetService("Players").LocalPlayer
                end)
                if playersOk and player then
                    local guiOk, playerGui = pcall(function()
                        return player:FindFirstChildOfClass("PlayerGui")
                            or player:WaitForChild("PlayerGui", 2)
                    end)
                    if guiOk and playerGui then
                        return true
                    end
                end
            end
        end
        task.wait(1)
    end
end

local ok, err = pcall(waitForGTD)
if not ok then
    ENV[FLAG] = nil
    warn("[GTD Autoexec] Wait failed: " .. tostring(err))
    return
end

-- Let GTD's lobby/game UI and replicated objects initialize.
task.wait(3)

local downloaded, source = pcall(function()
    return game:HttpGet(HUB_URL)
end)
if not downloaded or type(source) ~= "string" or #source < 10000 then
    ENV[FLAG] = nil
    warn("[GTD Autoexec] Hub download failed: " .. tostring(source))
    return
end

local compiler = loadstring or load
if type(compiler) ~= "function" then
    ENV[FLAG] = nil
    warn("[GTD Autoexec] Executor compiler unavailable")
    return
end

local compiled, runHub, compileError = pcall(compiler, source)
if not compiled or type(runHub) ~= "function" then
    ENV[FLAG] = nil
    warn("[GTD Autoexec] Hub compile failed: " .. tostring(compileError or runHub))
    return
end

local ran, runError = pcall(runHub)
if not ran then
    ENV[FLAG] = nil
    warn("[GTD Autoexec] Hub runtime error: " .. tostring(runError))
    return
end

log("GTD Control Hub started successfully.")
