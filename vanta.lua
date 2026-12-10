
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local Lighting = game:GetService("Lighting")
local Stats = game:GetService("Stats")
local CoreGui = game:GetService("CoreGui")

local Player = Players.LocalPlayer
local PlayerGui = Player:WaitForChild("PlayerGui")
local ENV = (getgenv and getgenv()) or _G

if ENV.OBSIDIAN_CLEANUP then
    pcall(ENV.OBSIDIAN_CLEANUP)
end

local IsBloxFruits =
    game.GameId == 994732206
    or game.PlaceId == 2753915549
    or game.PlaceId == 4442272183
    or game.PlaceId == 7449423635

local Profiles = {
    Universal = {
        Effects = 65,
        Shadows = 60,
        Textures = 65,
        Particles = 60
    },

    BloxFruits = {
        Effects = 30,
        Shadows = 20,
        Textures = 40,
        Particles = 25
    },

    Strong = {
        Effects = 35,
        Shadows = 25,
        Textures = 35,
        Particles = 25
    },

    Maximum = {
        Effects = 15,
        Shadows = 10,
        Textures = 20,
        Particles = 10
    }
}

local Config = {
    Profile = IsBloxFruits and "BloxFruits" or "Universal",
    Effects = 0,
    Shadows = 0,
    Textures = 0,
    Particles = 0,
    EngineEnabled = true,
    Adaptive = true,
    NetworkMonitor = true,
    FPSMode = "120",
    MonitorVisible = true,
    AdaptiveScale = 1,
    MinScale = 0.45,
    BatchSize = 150,
    AdaptiveInterval = 6
}

local Runtime = {
    Alive = true,
    Connections = {},
    Original = setmetatable({}, {__mode = "k"}),
    Tracked = setmetatable({}, {__mode = "k"}),
    FPS = 0,
    Ping = "N/A",
    PingNumber = nil,
    FrameTime = 0,
    NetworkStatus = "Checking",
    LastAdaptive = 0,
    Rayfield = nil,
    Window = nil,
    RayfieldVisible = true,
    InitialScanComplete = false,
    RefreshRunning = false,
    RefreshPending = false
}

local function cleanupConnections()
    for _, connection in ipairs(Runtime.Connections) do
        pcall(function()
            connection:Disconnect()
        end)
    end

    table.clear(Runtime.Connections)
end

local function restoreObject(object)
    local properties = Runtime.Original[object]

    if not properties then
        return
    end

    for property, entry in pairs(properties) do
        pcall(function()
            object[property] = entry.Value
        end)
    end

    Runtime.Original[object] = nil
end

local function restoreAll()
    for object in pairs(Runtime.Original) do
        restoreObject(object)
    end
end

local function cleanup()
    if not Runtime.Alive then
        return
    end

    Runtime.Alive = false
    Config.EngineEnabled = false

    cleanupConnections()
    restoreAll()

    pcall(function()
        if Runtime.Rayfield then
            Runtime.Rayfield:Destroy()
        end
    end)

    pcall(function()
        local gui = PlayerGui:FindFirstChild("OBSIDIAN_MAIN")
        if gui then
            gui:Destroy()
        end
    end)

    pcall(function()
        local gui = PlayerGui:FindFirstChild("OBSIDIAN_MONITOR")
        if gui then
            gui:Destroy()
        end
    end)

    ENV.OBSIDIAN_CLEANUP = nil
end

ENV.OBSIDIAN_CLEANUP = cleanup

local function safe(callback, ...)
    local args = {...}

    local ok, result = pcall(function()
        return callback(table.unpack(args))
    end)

    if not ok then
        warn("[OBSIDIAN] " .. tostring(result))
    end

    return ok, result
end

local function connect(signal, callback)
    local ok, connection = pcall(function()
        return signal:Connect(callback)
    end)

    if ok and connection then
        table.insert(Runtime.Connections, connection)
    end

    return connection
end

local function clamp(value, minimum, maximum)
    return math.max(minimum, math.min(maximum, value))
end

local function scaled(value)
    return clamp(value * Config.AdaptiveScale, 0, 100)
end

local function applyProfileValues(name)
    local profile = Profiles[name]

    if not profile then
        return false
    end

    Config.Profile = name
    Config.Effects = profile.Effects
    Config.Shadows = profile.Shadows
    Config.Textures = profile.Textures
    Config.Particles = profile.Particles
    Config.AdaptiveScale = 1

    return true
end

applyProfileValues(Config.Profile)

local function getOriginal(object, property)
    if not object then
        return nil
    end

    local properties = Runtime.Original[object]

    if not properties then
        properties = {}
        Runtime.Original[object] = properties
    end

    if properties[property] == nil then
        local ok, value = pcall(function()
            return object[property]
        end)

        if not ok then
            return nil
        end

        properties[property] = {
            Value = value
        }
    end

    return properties[property].Value
end

local function optimizeObject(object)
    if not Runtime.Alive or not Config.EngineEnabled or not object then
        return
    end

    local effects = scaled(Config.Effects)
    local shadows = scaled(Config.Shadows)
    local textures = scaled(Config.Textures)
    local particles = scaled(Config.Particles)

    if object:IsA("PostEffect") then
        local original = getOriginal(object, "Enabled")

        if original ~= nil then
            pcall(function()
                object.Enabled = original and effects >= 10
            end)
        end
    end

    if object:IsA("ParticleEmitter") then
        local originalRate = getOriginal(object, "Rate")
        local originalEnabled = getOriginal(object, "Enabled")

        if originalRate ~= nil then
            pcall(function()
                object.Rate = originalRate * particles / 100
            end)
        end

        if originalEnabled ~= nil then
            pcall(function()
                object.Enabled = originalEnabled and particles >= 5
            end)
        end
    end

    if object:IsA("Trail") or object:IsA("Beam") then
        local original = getOriginal(object, "Enabled")

        if original ~= nil then
            pcall(function()
                object.Enabled = original and effects >= 10
            end)
        end
    end

    if object:IsA("PointLight")
        or object:IsA("SpotLight")
        or object:IsA("SurfaceLight") then

        local original = getOriginal(object, "Enabled")

        if original ~= nil then
            pcall(function()
                object.Enabled = original and effects >= 10
            end)
        end
    end

    if object:IsA("BasePart") then
        local original = getOriginal(object, "CastShadow")

        if original ~= nil then
            pcall(function()
                object.CastShadow = original and shadows >= 25
            end)
        end
    end

    if object:IsA("MeshPart") then
        local original = getOriginal(object, "RenderFidelity")

        if original ~= nil then
            pcall(function()
                if textures < 25 then
                    object.RenderFidelity = Enum.RenderFidelity.Performance
                else
                    object.RenderFidelity = original
                end
            end)
        end
    end
end

local function optimizeLighting()
    if not Config.EngineEnabled then
        return
    end

    local original = getOriginal(Lighting, "GlobalShadows")

    if original ~= nil then
        pcall(function()
            Lighting.GlobalShadows =
                original and scaled(Config.Shadows) >= 25
        end)
    end
end

local function refreshTracked()
    if not Runtime.Alive or not Config.EngineEnabled then
        return
    end

    if Runtime.RefreshRunning then
        Runtime.RefreshPending = true
        return
    end

    Runtime.RefreshRunning = true

    task.spawn(function()
        repeat
            Runtime.RefreshPending = false

            local count = 0

            for object in pairs(Runtime.Tracked) do
                if not Runtime.Alive or not Config.EngineEnabled then
                    break
                end

                if object and object.Parent then
                    safe(optimizeObject, object)
                else
                    Runtime.Tracked[object] = nil
                end

                count += 1

                if count % Config.BatchSize == 0 then
                    task.wait()
                end
            end

            optimizeLighting()

        until not Runtime.RefreshPending
            or not Runtime.Alive
            or not Config.EngineEnabled

        Runtime.RefreshRunning = false
    end)
end

local function initialScan()
    if Runtime.InitialScanComplete or not Config.EngineEnabled then
        refreshTracked()
        return
    end

    Runtime.InitialScanComplete = true

    task.spawn(function()
        local ok, descendants = pcall(function()
            return Workspace:GetDescendants()
        end)

        if not ok then
            warn("[OBSIDIAN] Workspace scan unavailable.")
            return
        end

        local count = 0

        for _, object in ipairs(descendants) do
            if not Runtime.Alive or not Config.EngineEnabled then
                break
            end

            if not Runtime.Tracked[object] then
                Runtime.Tracked[object] = true
                safe(optimizeObject, object)
            end

            count += 1

            if count % Config.BatchSize == 0 then
                task.wait()
            end
        end

        optimizeLighting()
    end)
end

local function setProfile(name)
    if not applyProfileValues(name) then
        return
    end

    refreshTracked()
end

local function setFPS(mode)
    Config.FPSMode = tostring(mode)

    if type(setfpscap) ~= "function" then
        warn("[OBSIDIAN] FPS cap API unavailable.")
        return
    end

    local cap = Config.FPSMode == "Unlimited"
        and 999
        or tonumber(Config.FPSMode)

    if cap then
        safe(setfpscap, cap)
    end
end

local function readPing()
    local ok, value = pcall(function()
        return Stats.Network.ServerStatsItem["Data Ping"]:GetValueString()
    end)

    if not ok or not value then
        return "N/A", nil
    end

    local textValue = tostring(value)
    local number = tonumber(textValue:match("[%d%.]+"))

    return textValue, number
end

local function updateNetwork()
    if not Config.NetworkMonitor then
        Runtime.NetworkStatus = "Disabled"
        return
    end

    Runtime.Ping, Runtime.PingNumber = readPing()

    local ping = Runtime.PingNumber

    if not ping then
        Runtime.NetworkStatus = "Unavailable"
    elseif ping < 100 then
        Runtime.NetworkStatus = "Good"
    elseif ping < 180 then
        Runtime.NetworkStatus = "Moderate"
    elseif ping < 300 then
        Runtime.NetworkStatus = "High"
    else
        Runtime.NetworkStatus = "Very High"
    end
end

local function adaptiveUpdate()
    if not Config.Adaptive or not Config.EngineEnabled then
        return
    end

    local now = os.clock()

    if now - Runtime.LastAdaptive < Config.AdaptiveInterval then
        return
    end

    Runtime.LastAdaptive = now

    local previous = Config.AdaptiveScale

    if Runtime.FPS > 0 then
        if Runtime.FPS < 25 then
            Config.AdaptiveScale -= 0.10
        elseif Runtime.FPS < 35 then
            Config.AdaptiveScale -= 0.06
        elseif Runtime.FPS < 45 then
            Config.AdaptiveScale -= 0.03
        elseif Runtime.FPS > 58 then
            Config.AdaptiveScale += 0.025
        end
    end

    Config.AdaptiveScale = clamp(
        Config.AdaptiveScale,
        Config.MinScale,
        1
    )

    if math.abs(previous - Config.AdaptiveScale) >= 0.025 then
        refreshTracked()
    end
end

local function removeOldGui(name)
    for _, root in ipairs({PlayerGui, CoreGui}) do
        pcall(function()
            local old = root:FindFirstChild(name)
            if old then
                old:Destroy()
            end
        end)
    end
end

removeOldGui("OBSIDIAN_MAIN")
removeOldGui("OBSIDIAN_MONITOR")

local function createGui(name, order)
    local gui = Instance.new("ScreenGui")
    gui.Name = name
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = false
    gui.DisplayOrder = order
    gui.Parent = PlayerGui
    return gui
end

local function addCorner(object, radius)
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, radius)
    corner.Parent = object
end

local MonitorGui = createGui("OBSIDIAN_MONITOR", 900)

local Monitor = Instance.new("Frame")
Monitor.Name = "Monitor"
Monitor.Size = UDim2.fromOffset(165, 103)
Monitor.Position = UDim2.fromOffset(10, 80)
Monitor.BackgroundColor3 = Color3.fromRGB(5, 5, 5)
Monitor.BackgroundTransparency = 0.2
Monitor.BorderSizePixel = 0
Monitor.Parent = MonitorGui

addCorner(Monitor, 9)

local MonitorStroke = Instance.new("UIStroke")
MonitorStroke.Color = Color3.fromRGB(180, 180, 180)
MonitorStroke.Transparency = 0.55
MonitorStroke.Parent = Monitor

local function createMonitorLabel(name, value, y, size)
    local label = Instance.new("TextLabel")
    label.Name = name
    label.BackgroundTransparency = 1
    label.Position = UDim2.fromOffset(9, y)
    label.Size = UDim2.new(1, -18, 0, 17)
    label.Font = Enum.Font.GothamMedium
    label.TextColor3 = Color3.fromRGB(245, 245, 245)
    label.TextSize = size or 11
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.Text = value
    label.Parent = Monitor
    return label
end

createMonitorLabel("Title", "OBSIDIAN / LIVE", 5, 10)

local FPSLabel = createMonitorLabel("FPS", "FPS: --", 25)
local PingLabel = createMonitorLabel("PING", "PING: --", 43)
local FrameLabel = createMonitorLabel("FRAME", "FRAME: -- ms", 61)
local NetworkLabel = createMonitorLabel("NETWORK", "NET: CHECKING", 81, 10)

local function setMonitorVisible(value)
    Config.MonitorVisible = value
    Monitor.Visible = value
end

local MainGui = createGui("OBSIDIAN_MAIN", 1000)

local OButton = Instance.new("TextButton")
OButton.Name = "OBSIDIAN_O"
OButton.Size = UDim2.fromOffset(44, 44)
OButton.Position = UDim2.new(0, 10, 0, 190)
OButton.BackgroundColor3 = Color3.fromRGB(5, 5, 5)
OButton.Text = "O"
OButton.TextColor3 = Color3.fromRGB(255, 255, 255)
OButton.TextSize = 23
OButton.Font = Enum.Font.GothamBold
OButton.BorderSizePixel = 0
OButton.Parent = MainGui

addCorner(OButton, 12)

local OStroke = Instance.new("UIStroke")
OStroke.Color = Color3.fromRGB(200, 200, 200)
OStroke.Transparency = 0.3
OStroke.Parent = OButton

local function toggleMain()
    if not Runtime.Rayfield then
        return
    end

    Runtime.RayfieldVisible = not Runtime.RayfieldVisible

    local ok = pcall(function()
        Runtime.Rayfield:SetVisibility(Runtime.RayfieldVisible)
    end)

    if not ok then
        Runtime.RayfieldVisible = not Runtime.RayfieldVisible
        warn("[OBSIDIAN] Rayfield visibility API failed.")
    end
end

connect(OButton.Activated, toggleMain)

local function loadRayfield()
    local source = game:HttpGet("https://sirius.menu/rayfield")
    assert(type(source) == "string" and #source > 0, "Rayfield source is empty")

    local loader = loadstring(source)
    assert(type(loader) == "function", "loadstring unavailable")

    local library = loader()
    assert(type(library) == "table", "Rayfield failed to initialize")

    return library
end

local loadOk, Rayfield = pcall(loadRayfield)

if not loadOk or not Rayfield then
    cleanup()
    error("[OBSIDIAN] Rayfield load failed: " .. tostring(Rayfield))
end

Runtime.Rayfield = Rayfield

local windowOk, Window = pcall(function()
    return Rayfield:CreateWindow({
        Name = "OBSIDIAN",
        Icon = 0,
        LoadingTitle = "OBSIDIAN",
        LoadingSubtitle = "Performance Control System",
        ShowText = "O",
        Theme = "Dark",
        ToggleUIKeybind = "K",
        DisableRayfieldPrompts = true,
        DisableBuildWarnings = false,
        ConfigurationSaving = {
            Enabled = false
        }
    })
end)

if not windowOk or not Window then
    cleanup()
    error("[OBSIDIAN] Rayfield window creation failed: " .. tostring(Window))
end

Runtime.Window = Window

local function notify(title, content)
    pcall(function()
        Rayfield:Notify({
            Title = title,
            Content = content,
            Duration = 4
        })
    end)
end

local function createTab(name)
    local ok, tab = pcall(function()
        return Window:CreateTab(name)
    end)

    if not ok then
        warn("[OBSIDIAN] Tab creation failed: " .. name)
        return nil
    end

    return tab
end

local function createButton(tab, name, callback)
    if not tab then
        return
    end

    pcall(function()
        tab:CreateButton({
            Name = name,
            Callback = callback
        })
    end)
end

local function createLabel(tab, value)
    if not tab then
        return
    end

    pcall(function()
        tab:CreateLabel(value)
    end)
end

local function createSection(tab, value)
    if not tab then
        return
    end

    pcall(function()
        tab:CreateSection(value)
    end)
end

local Home = createTab("Home")
local Performance = createTab("Performance")
local Network = createTab("Network")
local FPSTab = createTab("FPS")
local MonitorTab = createTab("Monitor")
local Settings = createTab("Settings")

local sliders = {}

if Home then
    createSection(Home, "Game Detection")
    createLabel(Home, "Detected: " .. (IsBloxFruits and "Blox Fruits" or "Universal Roblox"))
    createLabel(Home, "Universe ID: " .. tostring(game.GameId))
    createLabel(Home, "Place ID: " .. tostring(game.PlaceId))
    createLabel(Home, "Profile: " .. Config.Profile)

    createSection(Home, "Profiles")

    createButton(Home, "Blox Fruits Profile", function()
        setProfile("BloxFruits")
        notify("OBSIDIAN", "Blox Fruits profile applied.")
    end)

    createButton(Home, "Universal Profile", function()
        setProfile("Universal")
        notify("OBSIDIAN", "Universal profile applied.")
    end)

    createButton(Home, "Strong Profile", function()
        setProfile("Strong")
    end)

    createButton(Home, "Maximum Profile", function()
        setProfile("Maximum")
    end)
end

if Performance then
    createSection(Performance, "Performance Engine")

    pcall(function()
        Performance:CreateToggle({
            Name = "Enable Engine",
            CurrentValue = true,
            Callback = function(value)
                Config.EngineEnabled = value

                if value then
                    if Runtime.InitialScanComplete then
                        refreshTracked()
                    else
                        initialScan()
                    end
                else
                    restoreAll()
                end
            end
        })
    end)

    pcall(function()
        Performance:CreateToggle({
            Name = "Adaptive Optimization",
            CurrentValue = true,
            Callback = function(value)
                Config.Adaptive = value

                if not value then
                    Config.AdaptiveScale = 1
                    refreshTracked()
                end
            end
        })
    end)

    createSection(Performance, "Quality Controls")

    local function makeSlider(name, initial, callback)
        local ok, slider = pcall(function()
            return Performance:CreateSlider({
                Name = name,
                Range = {0, 100},
                Increment = 5,
                CurrentValue = initial,
                Suffix = "%",
                Callback = callback
            })
        end)

        if ok then
            return slider
        end

        warn("[OBSIDIAN] Slider creation failed: " .. name)
        return nil
    end

    sliders.Effects = makeSlider("Effects", Config.Effects, function(value)
        Config.Effects = value
        refreshTracked()
    end)

    sliders.Shadows = makeSlider("Shadows", Config.Shadows, function(value)
        Config.Shadows = value
        refreshTracked()
    end)

    sliders.Textures = makeSlider("Textures", Config.Textures, function(value)
        Config.Textures = value
        refreshTracked()
    end)

    sliders.Particles = makeSlider("Particles", Config.Particles, function(value)
        Config.Particles = value
        refreshTracked()
    end)

    createButton(Performance, "Reset Game Profile", function()
        setProfile(IsBloxFruits and "BloxFruits" or "Universal")

        for name, slider in pairs(sliders) do
            local value = Config[name]

            if slider and type(slider.Set) == "function" then
                pcall(function()
                    slider:Set(value)
                end)
            end
        end
    end)
end

if Network then
    createSection(Network, "Network Diagnostics")

    pcall(function()
        Network:CreateToggle({
            Name = "Network Monitor",
            CurrentValue = true,
            Callback = function(value)
                Config.NetworkMonitor = value
                if not value then
                    Runtime.NetworkStatus = "Disabled"
                end
            end
        })
    end)

    createLabel(Network, "Measures Roblox connection latency.")
    createLabel(Network, "Does not generate artificial network traffic.")
    createLabel(Network, "Cannot change ISP routing or server distance.")
end

if FPSTab then
    createSection(FPSTab, "FPS Limit")

    pcall(function()
        FPSTab:CreateDropdown({
            Name = "FPS Mode",
            Options = {"90", "120", "Unlimited"},
            CurrentOption = {"120"},
            MultipleOptions = false,
            Callback = function(value)
                if type(value) == "table" then
                    value = value[1]
                end

                if value then
                    setFPS(value)
                end
            end
        })
    end)

    createLabel(FPSTab, "Unlimited requests a high cap, not guaranteed unlimited FPS.")
end

if MonitorTab then
    createSection(MonitorTab, "Live Monitor")

    pcall(function()
        MonitorTab:CreateToggle({
            Name = "Show Monitor",
            CurrentValue = true,
            Callback = setMonitorVisible
        })
    end)

    createLabel(MonitorTab, "Position: Fixed Top Left")
    createLabel(MonitorTab, "Main O icon is independent.")
end

if Settings then
    createSection(Settings, "System")

    createButton(Settings, "Restore Original Settings", function()
        Config.EngineEnabled = false
        restoreAll()
        notify("OBSIDIAN", "Original local properties restored.")
    end)

    createButton(Settings, "Re-enable Engine", function()
        Config.EngineEnabled = true

        if Runtime.InitialScanComplete then
            refreshTracked()
        else
            initialScan()
        end
    end)

    createButton(Settings, "Unload OBSIDIAN", cleanup)

    createLabel(Settings, "Session-only configuration")
    createLabel(Settings, "Automatic game detection enabled")
end

connect(Workspace.DescendantAdded, function(object)
    if not Runtime.Alive or not Config.EngineEnabled then
        return
    end

    if Runtime.Tracked[object] then
        return
    end

    Runtime.Tracked[object] = true

    task.defer(function()
        if Runtime.Alive and Config.EngineEnabled and object.Parent then
            safe(optimizeObject, object)
        end
    end)
end)

connect(Workspace.DescendantRemoving, function(object)
    Runtime.Tracked[object] = nil
    restoreObject(object)
end)

local frameCount = 0
local elapsed = 0
local frameSum = 0
local sampleCount = 0

local function updateOverlay()
    FPSLabel.Text = "FPS: " .. tostring(Runtime.FPS)
    PingLabel.Text = "PING: " .. tostring(Runtime.Ping)

    FrameLabel.Text = string.format(
        "FRAME: %.2f ms",
        Runtime.FrameTime
    )

    NetworkLabel.Text = "NET: " .. Runtime.NetworkStatus
end

connect(RunService.Heartbeat, function(dt)
    if not Runtime.Alive then
        return
    end

    frameCount += 1
    elapsed += dt
    frameSum += dt
    sampleCount += 1

    if elapsed >= 1 then
        Runtime.FPS = math.floor(frameCount / elapsed + 0.5)

        Runtime.FrameTime = sampleCount > 0
            and (frameSum / sampleCount) * 1000
            or 0

        frameCount = 0
        elapsed = 0
        frameSum = 0
        sampleCount = 0

        updateNetwork()
        adaptiveUpdate()
        updateOverlay()
    end
end)

setFPS(Config.FPSMode)
initialScan()

notify(
    "OBSIDIAN v6.0",
    (IsBloxFruits and "Blox Fruits" or "Universal Roblox")
        .. " profile loaded."
)

print("[OBSIDIAN] v6.0 initialized")
print("[OBSIDIAN] Profile: " .. Config.Profile)
print("[OBSIDIAN] Universe: " .. tostring(game.GameId))
print("[OBSIDIAN] Place: " .. tostring(game.PlaceId))
