
--[[
========================================================
             OBSIDIAN DELTA v2.2
       Adaptive Performance & Network Monitor
========================================================

Features:
- Balanced / Strong / Maximum profiles
- Gradual workspace optimization
- FPS and frame-time monitoring
- Roblox ping monitoring (when available)
- Lag spike detection
- Public server finder
- Network Saver for script HTTP activity
- Dark draggable mobile-friendly UI
- Restore original properties

Important:
This script cannot increase ISP bandwidth or force
a lower ping. It can monitor connection quality and
search public servers, but cannot guarantee the
lowest-latency server.

Not runtime-tested in Delta.
========================================================
]]

--======================================================
-- 1. SERVICES
--======================================================

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local Lighting = game:GetService("Lighting")
local HttpService = game:GetService("HttpService")
local TeleportService = game:GetService("TeleportService")
local UserInputService = game:GetService("UserInputService")
local Stats = game:GetService("Stats")

local LocalPlayer = Players.LocalPlayer

--======================================================
-- 2. CONFIGURATION
--======================================================

local CONFIG = {
    Version = "2.2",

    BatchSize = 35,
    FPSInterval = 0.5,
    AdaptiveInterval = 4,

    ServerPages = 5,
    ServerPageSize = 25,
    ServerDelay = 0.5,

    SaverPages = 2,
    SaverDelay = 1.0,

    PingInterval = 1,
    LagSpikeThreshold = 180,

    Colors = {
        Background = Color3.fromRGB(9, 10, 13),
        Panel = Color3.fromRGB(17, 19, 24),
        Secondary = Color3.fromRGB(26, 29, 35),
        Accent = Color3.fromRGB(190, 190, 200),
        White = Color3.fromRGB(240, 240, 245),
        Muted = Color3.fromRGB(125, 130, 140),
        Green = Color3.fromRGB(90, 200, 135),
        Red = Color3.fromRGB(220, 90, 90),
        Yellow = Color3.fromRGB(225, 185, 90),
    }
}

--======================================================
-- 3. STATE
--======================================================

local State = {
    Running = true,

    Enabled = false,
    Adaptive = true,
    Monitor = true,
    NetworkSaver = false,

    Mode = "BALANCED",

    FPS = 0,
    FrameTime = 0,

    Ping = nil,
    PingStatus = "READING",
    LagSpike = false,

    Scanned = 0,
    Optimized = 0,

    Queue = {},
    QueueIndex = 1,

    Tracked = {},
    Ledger = {},

    Connections = {},

    LastServerMessage = "READY",
}

local Profiles = {
    BALANCED = {
        GlobalShadows = false,
        PartShadows = false,
        ParticleMultiplier = 0.65,
        DisableEffects = false,
        HideTextures = false,
    },

    STRONG = {
        GlobalShadows = false,
        PartShadows = false,
        ParticleMultiplier = 0.30,
        DisableEffects = true,
        HideTextures = false,
    },

    MAXIMUM = {
        GlobalShadows = false,
        PartShadows = false,
        ParticleMultiplier = 0,
        DisableEffects = true,
        HideTextures = true,
    }
}

--======================================================
-- 4. SAFE PROPERTY MANAGER
--======================================================

local function safeGet(object, property)
    local ok, value = pcall(function()
        return object[property]
    end)

    if ok then
        return value
    end

    return nil
end

local function safeSet(object, property, value)
    return pcall(function()
        object[property] = value
    end)
end

local function remember(object, property)
    State.Ledger[object] = State.Ledger[object] or {}

    if State.Ledger[object][property] == nil then
        local original = safeGet(object, property)

        if original ~= nil then
            State.Ledger[object][property] = original
        end
    end
end

local function change(object, property, value)
    remember(object, property)
    safeSet(object, property, value)
end

local function restoreObject(object)
    local saved = State.Ledger[object]

    if not saved then
        return
    end

    for property, original in pairs(saved) do
        safeSet(object, property, original)
    end

    State.Ledger[object] = nil
end

local function restoreAll()
    for object in pairs(State.Ledger) do
        restoreObject(object)
    end

    State.Ledger = {}
    State.Tracked = {}
    State.Queue = {}
    State.QueueIndex = 1
end

--======================================================
-- 5. PROTECTED OBJECTS
--======================================================

local function isProtected(object)
    local character = LocalPlayer.Character

    if character and object:IsDescendantOf(character) then
        return true
    end

    local current = object

    while current and current ~= Workspace do
        if current:IsA("Tool") then
            return true
        end

        current = current.Parent
    end

    return false
end

--======================================================
-- 6. VISUAL OPTIMIZER
--======================================================

local function optimizeInstance(object)
    if not State.Enabled then
        return
    end

    if not object or not object.Parent then
        return
    end

    if isProtected(object) then
        return
    end

    local profile = Profiles[State.Mode]

    if not profile then
        return
    end

    local didChange = false

    if object:IsA("BasePart") then

        if profile.PartShadows then
            change(object, "CastShadow", false)
            didChange = true
        end

        if object:IsA("MeshPart") then
            remember(object, "RenderFidelity")

            safeSet(
                object,
                "RenderFidelity",
                Enum.RenderFidelity.Performance
            )

            didChange = true
        end

    elseif object:IsA("ParticleEmitter") then

        local rate = safeGet(object, "Rate")

        if rate ~= nil then
            remember(object, "Rate")

            local originalRate = State.Ledger[object].Rate

            safeSet(
                object,
                "Rate",
                originalRate * profile.ParticleMultiplier
            )

            didChange = true
        end

    elseif object:IsA("Trail") or object:IsA("Beam") then

        if profile.DisableEffects then
            change(object, "Enabled", false)
            didChange = true
        end

    elseif object:IsA("Decal") or object:IsA("Texture") then

        if profile.HideTextures then
            change(object, "Transparency", 1)
            didChange = true
        end

    elseif object:IsA("PointLight")
        or object:IsA("SpotLight")
        or object:IsA("SurfaceLight") then

        change(object, "Shadows", false)
        didChange = true

    elseif object:IsA("PostEffect") then

        if profile.DisableEffects then
            change(object, "Enabled", false)
            didChange = true
        end
    end

    if didChange then
        State.Optimized = State.Optimized + 1
    end
end

--======================================================
-- 7. GRADUAL WORLD SCANNER
--======================================================

local function addToQueue(object)
    if object then
        table.insert(State.Queue, object)
    end
end

local function seedScanner()
    State.Queue = {}
    State.QueueIndex = 1

    for _, object in ipairs(Workspace:GetChildren()) do
        addToQueue(object)
    end
end

local function processQueue()
    if not State.Enabled then
        return
    end

    local processed = 0

    while State.QueueIndex <= #State.Queue
        and processed < CONFIG.BatchSize do

        local object = State.Queue[State.QueueIndex]

        State.QueueIndex = State.QueueIndex + 1
        processed = processed + 1

        if object and object.Parent then

            State.Scanned = State.Scanned + 1

            if not isProtected(object) then

                table.insert(State.Tracked, object)

                optimizeInstance(object)

                for _, child in ipairs(object:GetChildren()) do
                    addToQueue(child)
                end
            end
        end
    end

    if State.QueueIndex > #State.Queue then
        State.Queue = {}
        State.QueueIndex = 1
    end
end

local function startScanner()
    seedScanner()

    if State.Connections.Scanner then
        State.Connections.Scanner:Disconnect()
    end

    State.Connections.Scanner =
        RunService.Heartbeat:Connect(processQueue)
end

--======================================================
-- 8. LIGHTING OPTIMIZER
--======================================================

local function optimizeLighting()
    if not State.Enabled then
        return
    end

    local profile = Profiles[State.Mode]

    change(
        Lighting,
        "GlobalShadows",
        profile.GlobalShadows
    )

    pcall(function()
        change(Lighting, "EnvironmentDiffuseScale", 0)
        change(Lighting, "EnvironmentSpecularScale", 0)
    end)

    local terrain = Workspace:FindFirstChildOfClass("Terrain")

    if terrain and State.Mode == "MAXIMUM" then
        change(terrain, "Decoration", false)
    end
end

--======================================================
-- 9. ENGINE CONTROLS
--======================================================

local function enableEngine()
    if State.Enabled then
        return
    end

    State.Enabled = true

    State.Scanned = 0
    State.Optimized = 0

    optimizeLighting()
    startScanner()

    State.Connections.NewDescendant =
        Workspace.DescendantAdded:Connect(function(object)

            if State.Enabled then
                addToQueue(object)
            end
        end)
end

local function disableEngine()
    State.Enabled = false

    if State.Connections.Scanner then
        State.Connections.Scanner:Disconnect()
        State.Connections.Scanner = nil
    end

    if State.Connections.NewDescendant then
        State.Connections.NewDescendant:Disconnect()
        State.Connections.NewDescendant = nil
    end

    restoreAll()
end

local function applyMode(mode)
    if not Profiles[mode] then
        return
    end

    State.Mode = mode

    if State.Enabled then
        disableEngine()
        enableEngine()
    end
end

local function toggleEngine()
    if State.Enabled then
        disableEngine()
    else
        enableEngine()
    end
end

--======================================================
-- 10. FPS MONITOR
--======================================================

local frameTotal = 0
local frameCount = 0
local smoothedDelta = 1 / 60

State.Connections.FPS =
    RunService.Heartbeat:Connect(function(delta)

        smoothedDelta =
            smoothedDelta * 0.90 + delta * 0.10

        frameTotal = frameTotal + delta
        frameCount = frameCount + 1

        if frameTotal >= CONFIG.FPSInterval then

            State.FPS =
                math.floor(frameCount / frameTotal + 0.5)

            State.FrameTime = smoothedDelta * 1000

            frameTotal = 0
            frameCount = 0
        end
    end)

--======================================================
-- 11. NETWORK MONITOR
--======================================================

local function readRobloxPing()

    local ok, value = pcall(function()

        return Stats.Network.ServerStatsItem["Data Ping"]:GetValue()
    end)

    if ok and tonumber(value) then
        return tonumber(value)
    end

    local ok2, value2 = pcall(function()

        return Stats.PerformanceStats.Ping:GetValue()
    end)

    if ok2 and tonumber(value2) then
        return tonumber(value2)
    end

    return nil
end

task.spawn(function()

    while State.Running do

        local ping = readRobloxPing()

        if ping then

            State.Ping = math.floor(ping + 0.5)

            State.PingStatus = "LIVE"

            State.LagSpike =
                ping >= CONFIG.LagSpikeThreshold

        else

            State.Ping = nil
            State.PingStatus = "UNAVAILABLE"
            State.LagSpike = false
        end

        task.wait(CONFIG.PingInterval)
    end
end)

--======================================================
-- 12. ADAPTIVE ENGINE
--======================================================

local function adaptiveUpdate()

    if not State.Enabled or not State.Adaptive then
        return
    end

    if State.FPS > 0 and State.FPS < 25 then

        if State.Mode == "BALANCED" then
            applyMode("STRONG")

        elseif State.Mode == "STRONG" then
            applyMode("MAXIMUM")
        end

    elseif State.FPS >= 55 then

        if State.Mode == "MAXIMUM" then
            applyMode("STRONG")

        elseif State.Mode == "STRONG" then
            applyMode("BALANCED")
        end
    end
end

task.spawn(function()

    while State.Running do

        task.wait(CONFIG.AdaptiveInterval)

        pcall(adaptiveUpdate)
    end
end)

--======================================================
-- 13. NETWORK SAVER
--======================================================

local function toggleNetworkSaver()

    State.NetworkSaver = not State.NetworkSaver

    State.LastServerMessage =
        State.NetworkSaver
        and "NETWORK SAVER ON"
        or "NETWORK SAVER OFF"
end

-- This only reduces this script's own HTTP activity.
-- It does not throttle or accelerate Roblox gameplay traffic.

--======================================================
-- 14. HTTP REQUEST SUPPORT
--======================================================

local function getHttpRequest()

    local requestFunction

    pcall(function()
        if syn and type(syn.request) == "function" then
            requestFunction = syn.request
        end
    end)

    if requestFunction then
        return requestFunction
    end

    pcall(function()
        if type(http_request) == "function" then
            requestFunction = http_request
        end
    end)

    if requestFunction then
        return requestFunction
    end

    pcall(function()
        if type(request) == "function" then
            requestFunction = request
        end
    end)

    return requestFunction
end

local function httpGet(url)

    local requestFunction = getHttpRequest()

    if requestFunction then

        local ok, response = pcall(function()

            return requestFunction({
                Url = url,
                Method = "GET",
                Headers = {
                    Accept = "application/json"
                }
            })
        end)

        if ok and response then

            local status = tonumber(response.StatusCode)

            if status and status ~= 200 then
                return nil, "HTTP " .. tostring(status)
            end

            return response.Body
        end
    end

    local ok, body = pcall(function()
        return game:HttpGet(url)
    end)

    if ok then
        return body
    end

    return nil, tostring(body)
end

--======================================================
-- 15. SERVER FINDER
--======================================================

local ServerFinder = {
    Running = false,
    BestServer = nil,
}

local function fetchServerPage(cursor)

    local url =
        "https://games.roblox.com/v1/games/"
        .. tostring(game.PlaceId)
        .. "/servers/Public?sortOrder=Asc&limit="
        .. tostring(CONFIG.ServerPageSize)
        .. "&excludeFullGames=true"

    if cursor and cursor ~= "" then

        url = url
            .. "&cursor="
            .. HttpService:UrlEncode(cursor)
    end

    local body, err = httpGet(url)

    if not body then
        return nil, err
    end

    local ok, data = pcall(function()
        return HttpService:JSONDecode(body)
    end)

    if not ok or type(data) ~= "table" then
        return nil, "INVALID JSON"
    end

    return data
end

local function isBetterServer(candidate, current)

    if not current then
        return true
    end

    local candidatePlayers =
        tonumber(candidate.playing) or math.huge

    local currentPlayers =
        tonumber(current.playing) or math.huge

    return candidatePlayers < currentPlayers
end

local function findBestServer()

    if ServerFinder.Running then
        State.LastServerMessage = "SEARCH ALREADY RUNNING"
        return
    end

    ServerFinder.Running = true
    ServerFinder.BestServer = nil

    State.LastServerMessage = "SEARCHING SERVERS"

    task.spawn(function()

        local cursor = nil
        local best = nil

        local maxPages = State.NetworkSaver
            and CONFIG.SaverPages
            or CONFIG.ServerPages

        local delayTime = State.NetworkSaver
            and CONFIG.SaverDelay
            or CONFIG.ServerDelay

        for page = 1, maxPages do

            if not ServerFinder.Running then
                break
            end

            local data, err = fetchServerPage(cursor)

            if not data or type(data.data) ~= "table" then

                State.LastServerMessage =
                    "API ERROR: " .. tostring(err or "UNKNOWN")

                break
            end

            for _, server in ipairs(data.data) do

                local playing = tonumber(server.playing)
                local maximum = tonumber(server.maxPlayers)

                if server.id
                    and server.id ~= game.JobId
                    and playing
                    and maximum
                    and playing < maximum then

                    if isBetterServer(server, best) then
                        best = server
                    end
                end
            end

            cursor = data.nextPageCursor

            if not cursor then
                break
            end

            if best and tonumber(best.playing) == 0 then
                break
            end

            task.wait(delayTime)
        end

        ServerFinder.Running = false

        if not best then

            if State.LastServerMessage == "SEARCHING SERVERS" then
                State.LastServerMessage = "NO SERVER FOUND"
            end

            return
        end

        ServerFinder.BestServer = best

        State.LastServerMessage =
            "FOUND: "
            .. tostring(best.playing)
            .. "/"
            .. tostring(best.maxPlayers)

        task.wait(0.4)

        local ok, err = pcall(function()

            TeleportService:TeleportToPlaceInstance(
                game.PlaceId,
                best.id,
                LocalPlayer
            )
        end)

        if not ok then
            State.LastServerMessage =
                "TELEPORT ERROR: " .. tostring(err)
        end
    end)
end

local function cancelServerSearch()

    ServerFinder.Running = false

    State.LastServerMessage = "SEARCH CANCELLED"
end

State.Connections.TeleportFailed =
    TeleportService.TeleportInitFailed:Connect(
        function(player, result, message)

            if player == LocalPlayer then

                State.LastServerMessage =
                    "TELEPORT FAILED: " .. tostring(message)
            end
        end
    )

--======================================================
-- 16. GUI FRAMEWORK
--======================================================

local function create(className, properties, parent)

    local object = Instance.new(className)

    for property, value in pairs(properties or {}) do

        pcall(function()
            object[property] = value
        end)
    end

    object.Parent = parent

    return object
end

local function addCorner(object, radius)

    create("UICorner", {
        CornerRadius = UDim.new(0, radius or 8)
    }, object)
end

local function addStroke(object, color, transparency)

    create("UIStroke", {
        Color = color or CONFIG.Colors.Accent,
        Transparency = transparency or 0.75,
        Thickness = 1
    }, object)
end

local function getGuiParent()

    local parent

    pcall(function()

        if type(gethui) == "function" then
            parent = gethui()
        end
    end)

    if parent then
        return parent
    end

    local ok, coreGui = pcall(function()
        return game:GetService("CoreGui")
    end)

    if ok and coreGui then
        return coreGui
    end

    return LocalPlayer:WaitForChild("PlayerGui")
end

local GUI = create("ScreenGui", {
    Name = "OBSIDIAN_DELTA",
    ResetOnSpawn = false,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, getGuiParent())

--======================================================
-- 17. MAIN WINDOW
--======================================================

local Main = create("Frame", {
    Name = "Main",
    Size = UDim2.fromOffset(340, 470),
    Position = UDim2.new(0.5, -170, 0.5, -235),
    BackgroundColor3 = CONFIG.Colors.Background,
    BorderSizePixel = 0,
}, GUI)

addCorner(Main, 12)
addStroke(Main, CONFIG.Colors.Accent, 0.65)

local Header = create("Frame", {
    Size = UDim2.new(1, 0, 0, 55),
    BackgroundColor3 = CONFIG.Colors.Panel,
    BorderSizePixel = 0,
}, Main)

addCorner(Header, 12)

create("TextLabel", {
    Size = UDim2.new(1, -100, 0, 25),
    Position = UDim2.fromOffset(14, 6),
    BackgroundTransparency = 1,
    Text = "OBSIDIAN",
    TextColor3 = CONFIG.Colors.White,
    TextSize = 19,
    Font = Enum.Font.GothamBold,
    TextXAlignment = Enum.TextXAlignment.Left,
}, Header)

create("TextLabel", {
    Size = UDim2.new(1, -100, 0, 17),
    Position = UDim2.fromOffset(15, 30),
    BackgroundTransparency = 1,
    Text = "ADAPTIVE PERFORMANCE ENGINE // 2.2",
    TextColor3 = CONFIG.Colors.Muted,
    TextSize = 8,
    Font = Enum.Font.GothamMedium,
    TextXAlignment = Enum.TextXAlignment.Left,
}, Header)

local Minimize = create("TextButton", {
    Size = UDim2.fromOffset(32, 30),
    Position = UDim2.new(1, -42, 0, 12),
    BackgroundColor3 = CONFIG.Colors.Secondary,
    Text = "—",
    TextColor3 = CONFIG.Colors.White,
    TextSize = 18,
    Font = Enum.Font.GothamBold,
}, Header)

addCorner(Minimize, 7)

--======================================================
-- 18. SCROLLING CONTENT
--======================================================

local Content = create("ScrollingFrame", {
    Size = UDim2.new(1, -24, 1, -68),
    Position = UDim2.fromOffset(12, 61),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    CanvasSize = UDim2.new(0, 0, 0, 0),
    AutomaticCanvasSize = Enum.AutomaticSize.Y,
    ScrollingDirection = Enum.ScrollingDirection.Y,
    ScrollBarThickness = 3,
    ScrollBarImageColor3 = CONFIG.Colors.Accent,
}, Main)

create("UIListLayout", {
    Padding = UDim.new(0, 8),
    SortOrder = Enum.SortOrder.LayoutOrder,
}, Content)

local function makeLabel(text, color, height)

    return create("TextLabel", {
        Size = UDim2.new(1, 0, 0, height or 22),
        BackgroundTransparency = 1,
        Text = text,
        TextColor3 = color or CONFIG.Colors.Muted,
        TextSize = 10,
        Font = Enum.Font.GothamBold,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, Content)
end

local function makeButton(text, callback)

    local button = create("TextButton", {
        Size = UDim2.new(1, 0, 0, 38),
        BackgroundColor3 = CONFIG.Colors.Secondary,
        BorderSizePixel = 0,
        Text = text,
        TextColor3 = CONFIG.Colors.White,
        TextSize = 11,
        Font = Enum.Font.GothamBold,
        AutoButtonColor = true,
    }, Content)

    addCorner(button, 8)
    addStroke(button, CONFIG.Colors.Accent, 0.86)

    button.MouseButton1Click:Connect(function()

        local ok, err = pcall(callback)

        if not ok then
            State.LastServerMessage =
                "ACTION ERROR: " .. tostring(err)
        end
    end)

    return button
end

--======================================================
-- 19. STATUS PANEL
--======================================================

makeLabel("SYSTEM MONITOR")

local StatusLabel = create("TextLabel", {
    Size = UDim2.new(1, 0, 0, 82),
    BackgroundColor3 = CONFIG.Colors.Panel,
    BorderSizePixel = 0,
    Text = "ENGINE: OFF\nFPS: 0\nFRAME TIME: 0 ms\nPING: READING",
    TextColor3 = CONFIG.Colors.White,
    TextSize = 11,
    Font = Enum.Font.Code,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Center,
}, Content)

addCorner(StatusLabel, 8)

local ServerLabel = create("TextLabel", {
    Size = UDim2.new(1, 0, 0, 34),
    BackgroundColor3 = CONFIG.Colors.Panel,
    BorderSizePixel = 0,
    Text = "SERVER: READY",
    TextColor3 = CONFIG.Colors.Accent,
    TextSize = 10,
    Font = Enum.Font.Code,
    TextWrapped = true,
}, Content)

addCorner(ServerLabel, 8)

--======================================================
-- 20. PERFORMANCE BUTTONS
--======================================================

makeLabel("PERFORMANCE ENGINE")

local EngineButton
EngineButton = makeButton("ENABLE ENGINE", toggleEngine)

local ModeButton
ModeButton = makeButton("MODE: BALANCED", function()

    local modes = {
        "BALANCED",
        "STRONG",
        "MAXIMUM"
    }

    local index = table.find(modes, State.Mode) or 1

    index = index % #modes + 1

    applyMode(modes[index])

    ModeButton.Text = "MODE: " .. State.Mode
end)

local AdaptiveButton
AdaptiveButton = makeButton("ADAPTIVE: ON", function()

    State.Adaptive = not State.Adaptive

    AdaptiveButton.Text =
        State.Adaptive
        and "ADAPTIVE: ON"
        or "ADAPTIVE: OFF"
end)

local MonitorButton
MonitorButton = makeButton("MONITOR: ON", function()

    State.Monitor = not State.Monitor

    MonitorButton.Text =
        State.Monitor
        and "MONITOR: ON"
        or "MONITOR: OFF"
end)

makeButton("RESCAN WORLD", function()

    if State.Enabled then
        seedScanner()
    end
end)

makeButton("RESTORE ALL", function()

    disableEngine()

    State.Adaptive = false
    State.Mode = "BALANCED"

    EngineButton.Text = "ENABLE ENGINE"
    ModeButton.Text = "MODE: BALANCED"
    AdaptiveButton.Text = "ADAPTIVE: OFF"
end)

--======================================================
-- 21. NETWORK BUTTONS
--======================================================

makeLabel("NETWORK & SERVER")

local NetworkButton
NetworkButton = makeButton("NETWORK SAVER: OFF", function()

    toggleNetworkSaver()

    NetworkButton.Text =
        State.NetworkSaver
        and "NETWORK SAVER: ON"
        or "NETWORK SAVER: OFF"
end)

makeButton("FIND LOW-POPULATION SERVER", findBestServer)

makeButton("CANCEL SERVER SEARCH", cancelServerSearch)

--======================================================
-- 22. MINIMIZE / REOPEN
--======================================================

local Floating = create("TextButton", {
    Size = UDim2.fromOffset(48, 48),
    Position = UDim2.new(0, 18, 0.5, -24),
    BackgroundColor3 = CONFIG.Colors.Background,
    Text = "O",
    TextColor3 = CONFIG.Colors.White,
    TextSize = 20,
    Font = Enum.Font.GothamBold,
    Visible = false,
}, GUI)

addCorner(Floating, 24)
addStroke(Floating, CONFIG.Colors.Accent, 0.35)

Minimize.MouseButton1Click:Connect(function()

    Main.Visible = false
    Floating.Visible = true
end)

Floating.MouseButton1Click:Connect(function()

    Main.Visible = true
    Floating.Visible = false
end)

--======================================================
-- 23. DRAG SUPPORT
--======================================================

local dragging = false
local dragStart
local startPosition

Header.InputBegan:Connect(function(input)

    if input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch then

        dragging = true
        dragStart = input.Position
        startPosition = Main.Position
    end
end)

UserInputService.InputChanged:Connect(function(input)

    if dragging and (
        input.UserInputType == Enum.UserInputType.MouseMovement
        or input.UserInputType == Enum.UserInputType.Touch
    ) then

        local delta = input.Position - dragStart

        Main.Position = UDim2.new(
            startPosition.X.Scale,
            startPosition.X.Offset + delta.X,
            startPosition.Y.Scale,
            startPosition.Y.Offset + delta.Y
        )
    end
end)

UserInputService.InputEnded:Connect(function(input)

    if input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch then

        dragging = false
    end
end)

--======================================================
-- 24. LIVE UI UPDATE
--======================================================

task.spawn(function()

    while State.Running and GUI.Parent do

        task.wait(0.4)

        if State.Monitor then

            local pingText = State.Ping
                and (tostring(State.Ping) .. " ms")
                or State.PingStatus

            local spikeText =
                State.LagSpike and " [SPIKE]" or ""

            StatusLabel.Text =
                "ENGINE: "
                .. (State.Enabled and "ACTIVE" or "OFF")
                .. "\nFPS: "
                .. tostring(State.FPS)
                .. "\nFRAME TIME: "
                .. string.format("%.1f ms", State.FrameTime)
                .. "\nPING: "
                .. pingText
                .. spikeText
                .. "\nSCANNED: "
                .. tostring(State.Scanned)
                .. " | OPTIMIZED: "
                .. tostring(State.Optimized)

        else

            StatusLabel.Text =
                "ENGINE: "
                .. (State.Enabled and "ACTIVE" or "OFF")
                .. "\nMONITOR: PAUSED"
                .. "\nMODE: "
                .. State.Mode
        end

        ServerLabel.Text =
            "SERVER: " .. State.LastServerMessage

        EngineButton.Text =
            State.Enabled
            and "DISABLE ENGINE"
            or "ENABLE ENGINE"

        ModeButton.Text =
            "MODE: " .. State.Mode

        NetworkButton.Text =
            State.NetworkSaver
            and "NETWORK SAVER: ON"
            or "NETWORK SAVER: OFF"
    end
end)

--======================================================
-- 25. CLEANUP
--======================================================

local function cleanup()

    if not State.Running then
        return
    end

    State.Running = false
    ServerFinder.Running = false

    disableEngine()

    for _, connection in pairs(State.Connections) do

        if typeof(connection) == "RBXScriptConnection" then

            pcall(function()
                connection:Disconnect()
            end)
        end
    end

    State.Connections = {}
end

GUI.Destroying:Connect(cleanup)

print("OBSIDIAN DELTA v2.2 loaded successfully.")
