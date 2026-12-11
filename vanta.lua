local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local Lighting = game:GetService("Lighting")
local Stats = game:GetService("Stats")
local CoreGui = game:GetService("CoreGui")

local Player = Players.LocalPlayer
local VERSION = "8.4"
local GAME_ID = 994732206
local BLOX_FRUITS_PLACES = {
    [2753915549] = true,
    [4442272183] = true,
    [7449423635] = true
}

local Config = {
    Profile = "Balanced",
    FPSMode = "Default",
    Effects = 50,
    Shadows = 50,
    Textures = 50,
    Particles = 50,
    Adaptive = true,
    EngineEnabled = true,
    NetworkMonitor = true,
    MonitorVisible = true,
    MainVisible = true
}

if game.GameId == GAME_ID or BLOX_FRUITS_PLACES[game.PlaceId] == true then
    Config.Profile = "BloxFruits"
    Config.Effects = 25
    Config.Shadows = 20
    Config.Textures = 30
    Config.Particles = 15
end

local Runtime = {
    Alive = true,
    FPS = 0,
    FrameInterval = 0,
    Ping = nil,
    Jitter = nil,
    AveragePing = nil,
    ReceiveKbps = nil,
    SendKbps = nil,
    PingSamples = {},
    LastPing = nil,
    AdaptiveLevel = 0,
    AdaptiveCandidate = nil,
    AdaptiveCandidateCount = 0,
    LastAdaptiveTransition = 0,
    ObjectQueue = {},
    QueueHead = 1,
    QueueTail = 0,
    Queued = setmetatable({}, {__mode = "k"}),
    Original = setmetatable({}, {__mode = "k"}),
    Connections = {},
    RefreshRevision = 0,
    FPSCapOriginal = nil,
    FPSCapCaptured = false,
    FPSCapWasModified = false,
    MainWindow = nil,
    Rayfield = nil,
    MonitorGui = nil,
    MonitorFrame = nil,
    MonitorLabels = {},
    MainVisible = true
}

local function safeCall(callback, ...)
    local ok, result = pcall(callback, ...)
    if ok then
        return true, result
    end
    return false, result
end

local function connect(signal, callback)
    local ok, connection = safeCall(function()
        return signal:Connect(callback)
    end)
    if ok and connection then
        table.insert(Runtime.Connections, connection)
        return connection
    end
    return nil
end

local function notify(title, message, duration)
    if Runtime.Rayfield and type(Runtime.Rayfield.Notify) == "function" then
        safeCall(function()
            Runtime.Rayfield:Notify({
                Title = title,
                Content = message,
                Duration = duration or 4
            })
        end)
    end
end

local function getBloxFruits()
    return game.GameId == GAME_ID or BLOX_FRUITS_PLACES[game.PlaceId] == true
end

local function remember(instance, property)
    if not instance then
        return
    end
    local ok, value = safeCall(function()
        return instance[property]
    end)
    if not ok then
        return
    end
    local properties = Runtime.Original[instance]
    if not properties then
        properties = {}
        Runtime.Original[instance] = properties
    end
    if properties[property] == nil then
        properties[property] = {
            Value = value,
            Captured = true
        }
    end
end

local function setProperty(instance, property, value)
    if not instance then
        return
    end
    remember(instance, property)
    safeCall(function()
        instance[property] = value
    end)
end

local function restoreInstance(instance)
    local properties = Runtime.Original[instance]
    if not properties then
        return
    end
    for property, record in pairs(properties) do
        if record.Captured then
            safeCall(function()
                instance[property] = record.Value
            end)
        end
    end
    Runtime.Original[instance] = nil
end

local function restoreAll()
    local instances = {}
    for instance in pairs(Runtime.Original) do
        instances[#instances + 1] = instance
    end
    for _, instance in ipairs(instances) do
        restoreInstance(instance)
    end
end

local function qualityFactor(value)
    return math.clamp(value / 100, 0, 1)
end

local function applyObject(instance)
    if not Runtime.Alive or not Config.EngineEnabled or not instance then
        return
    end
    local checkOk, isDescendant = safeCall(function()
        return instance:IsDescendantOf(Workspace)
    end)
    if not checkOk or isDescendant ~= true then
        return
    end

    local effects = qualityFactor(Config.Effects)
    local shadows = qualityFactor(Config.Shadows)
    local textures = qualityFactor(Config.Textures)
    local adaptiveReduction = Runtime.AdaptiveLevel * 0.12

    if instance:IsA("ParticleEmitter") or instance:IsA("Trail") or instance:IsA("Beam") then
        local current = Config.Particles
        local factor = math.clamp(qualityFactor(current) - adaptiveReduction, 0, 1)
        if instance:IsA("ParticleEmitter") then
            local ok, rate = safeCall(function()
                return instance.Rate
            end)
            if ok then
                remember(instance, "Rate")
                local properties = Runtime.Original[instance]
                local originalRate = rate
                if properties and properties.Rate and properties.Rate.Captured then
                    originalRate = properties.Rate.Value
                end
                safeCall(function()
                    instance.Rate = originalRate * factor
                end)
            end
        elseif instance:IsA("Trail") or instance:IsA("Beam") then
            remember(instance, "Enabled")
            local properties = Runtime.Original[instance]
            local originalEnabled = true
            if properties and properties.Enabled and properties.Enabled.Captured then
                originalEnabled = properties.Enabled.Value == true
            end
            safeCall(function()
                instance.Enabled = originalEnabled and factor > 0.08
            end)
        end
    elseif instance:IsA("BasePart") then
        if shadows < 0.35 or Runtime.AdaptiveLevel >= 2 then
            setProperty(instance, "CastShadow", false)
        end
        if textures < 0.25 and instance:IsA("MeshPart") then
            setProperty(instance, "RenderFidelity", Enum.RenderFidelity.Performance)
        end
    elseif instance:IsA("Decal") or instance:IsA("Texture") then
        if textures < 0.2 then
            setProperty(instance, "Transparency", 1)
        end
    elseif instance:IsA("PostEffect") then
        if effects < 0.25 or Runtime.AdaptiveLevel >= 3 then
            setProperty(instance, "Enabled", false)
        end
     end
end

local function resetObjectQueue()
    Runtime.ObjectQueue = {}
    Runtime.QueueHead = 1
    Runtime.QueueTail = 0
    Runtime.Queued = setmetatable({}, {__mode = "k"})
end

local function queueObject(instance, revision)
    if not Runtime.Alive or not Config.EngineEnabled or not instance then
        return
    end
    revision = revision or Runtime.RefreshRevision
    if Runtime.Queued[instance] == revision then
        return
    end
    Runtime.Queued[instance] = revision
    Runtime.QueueTail = Runtime.QueueTail + 1
    Runtime.ObjectQueue[Runtime.QueueTail] = {
        Instance = instance,
        Revision = revision
    }
end

local function processQueue(limit)
    local processed = 0
    while Runtime.QueueHead <= Runtime.QueueTail and processed < limit do
        local entry = Runtime.ObjectQueue[Runtime.QueueHead]
        Runtime.ObjectQueue[Runtime.QueueHead] = nil
        Runtime.QueueHead = Runtime.QueueHead + 1

        if entry and entry.Instance then
            local instance = entry.Instance
            if Runtime.Queued[instance] == entry.Revision then
                Runtime.Queued[instance] = nil
            end
            if Runtime.Alive and Config.EngineEnabled and entry.Revision == Runtime.RefreshRevision then
                applyObject(instance)
            end
        end
        processed = processed + 1
    end
    if Runtime.QueueHead > Runtime.QueueTail then
        resetObjectQueue()
    end
end

local function refreshAll()
    if not Runtime.Alive or not Config.EngineEnabled then
        return
    end
    Runtime.RefreshRevision = Runtime.RefreshRevision + 1
    local revision = Runtime.RefreshRevision
    resetObjectQueue()
    task.spawn(function()
        local descendants = Workspace:GetDescendants()
        for _, instance in ipairs(descendants) do
            if not Runtime.Alive or not Config.EngineEnabled or revision ~= Runtime.RefreshRevision then
                return
            end
            queueObject(instance, revision)
            if Runtime.QueueTail - Runtime.QueueHead > 400 then
                task.wait()
            end
        end
    end)
end

local function applyLighting()
    if not Config.EngineEnabled then
        return
    end
    local shadowFactor = qualityFactor(Config.Shadows)
    if shadowFactor < 0.3 or Runtime.AdaptiveLevel >= 2 then
        remember(Lighting, "GlobalShadows")
        safeCall(function()
            Lighting.GlobalShadows = false
        end)
    end
    if Config.Effects < 20 or Runtime.AdaptiveLevel >= 3 then
        remember(Lighting, "FogEnd")
        safeCall(function()
            Lighting.FogEnd = 100000
        end)
    end
end

local function setEngine(enabled)
    Config.EngineEnabled = enabled
    Runtime.AdaptiveCandidate = nil
    Runtime.AdaptiveCandidateCount = 0
    Runtime.LastAdaptiveTransition = os.clock()

    if enabled then
        Runtime.AdaptiveLevel = 0
        applyLighting()
        refreshAll()
        notify("OBSIDIAN", "Performance engine enabled.")
    else
        Runtime.RefreshRevision = Runtime.RefreshRevision + 1
        resetObjectQueue()
        restoreAll()
        Runtime.AdaptiveLevel = 0
        notify("OBSIDIAN", "Original visual settings restored.")
    end
end

local function applyFPSMode(mode)
    Config.FPSMode = mode
    if not Runtime.FPSCapCaptured and not Runtime.FPSCapWasModified and type(getfpscap) == "function" then
        local ok, value = safeCall(getfpscap)
        if ok and type(value) == "number" then
            Runtime.FPSCapOriginal = value
            Runtime.FPSCapCaptured = true
        end
    end

    if type(setfpscap) ~= "function" then
        notify("FPS", "This executor does not expose setfpscap.")
        return
    end

    local cap
    if mode == "90" then
        cap = 90
    elseif mode == "120" then
        cap = 120
    elseif mode == "Unlimited" then
        cap = 999
    elseif mode == "Default" then
        cap = Runtime.FPSCapOriginal
    end

    if cap then
        if mode ~= "Default" and not Runtime.FPSCapCaptured then
            notify("FPS", "Original cap unavailable; this change may not be restorable automatically.")
        end
        local ok = safeCall(setfpscap, cap)
        if not ok then
            notify("FPS", "The executor rejected the FPS cap.")
        elseif mode ~= "Default" then
            Runtime.FPSCapWasModified = true
        end
    elseif mode == "Default" then
        notify("FPS", "Original FPS cap could not be read; no change was made.")
    end
end

local function readPing()
    local ok, seconds = safeCall(function()
        return Player:GetNetworkPing()
    end)
    if ok and type(seconds) == "number" then
        return math.max(0, seconds * 1000)
    end
    return nil
end

local function readStat(path)
    local current = Stats
    for part in string.gmatch(path, "[^%.]+") do
        local ok, nextValue = safeCall(function()
            return current:FindFirstChild(part)
        end)
        if not ok or not nextValue then
            return nil
        end
        current = nextValue
    end
    local ok, value = safeCall(function()
        return current:GetValue()
    end)
    if ok and type(value) == "number" then
        return value
    end
    local okString, stringValue = safeCall(function()
        return current:GetValueString()
    end)
    if okString and type(stringValue) == "string" then
        return tonumber(string.match(stringValue, "[%d%.]+"))
    end
    return nil
end

local function updateNetwork()
    if not Config.NetworkMonitor then
        Runtime.Ping = nil
        Runtime.Jitter = nil
        Runtime.AveragePing = nil
        Runtime.ReceiveKbps = nil
        Runtime.SendKbps = nil
        Runtime.LastPing = nil
        Runtime.PingSamples = {}
        return
    end

    local ping = readPing()
    Runtime.Ping = ping
    if ping then
        if Runtime.LastPing then
            Runtime.Jitter = math.abs(ping - Runtime.LastPing)
        end
        Runtime.LastPing = ping
        table.insert(Runtime.PingSamples, ping)
        if #Runtime.PingSamples > 12 then
            table.remove(Runtime.PingSamples, 1)
        end
        local total = 0
        for _, sample in ipairs(Runtime.PingSamples) do
            total = total + sample
        end
        Runtime.AveragePing = total / #Runtime.PingSamples
    end

    Runtime.ReceiveKbps = readStat("Network.ServerStatsItem.DataReceiveKbps")
    Runtime.SendKbps = readStat("Network.ServerStatsItem.DataSendKbps")
end

local function formatNumber(value, suffix)
    if type(value) ~= "number" then
        return "--"
    end
    return string.format("%.1f%s", value, suffix or "")
end

local function createMonitor()
    local gui = Instance.new("ScreenGui")
    gui.Name = "OBSIDIAN_Monitor"
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = false
    gui.DisplayOrder = 999
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

    local parent
    local ok = pcall(function()
        parent = gethui()
    end)
    if not ok or not parent then
        parent = CoreGui
    end
    gui.Parent = parent

    local frame = Instance.new("Frame")
    frame.Name = "Monitor"
    frame.Size = UDim2.fromOffset(218, 158)
    frame.Position = UDim2.new(0, 12, 0, 48)
    frame.BackgroundColor3 = Color3.fromRGB(12, 12, 14)
    frame.BackgroundTransparency = 0.24
    frame.BorderSizePixel = 0
    frame.Parent = gui

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 9)
    corner.Parent = frame

    local stroke = Instance.new("UIStroke")
    stroke.Color = Color3.fromRGB(235, 235, 235)
    stroke.Transparency = 0.72
    stroke.Thickness = 1
    stroke.Parent = frame

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, -16, 0, 24)
    title.Position = UDim2.fromOffset(8, 5)
    title.BackgroundTransparency = 1
    title.Text = "OBSIDIAN  /  MONITOR"
    title.TextColor3 = Color3.fromRGB(245, 245, 245)
    title.TextSize = 11
    title.Font = Enum.Font.GothamBold
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.Parent = frame

    local function makeLine(name, y)
        local label = Instance.new("TextLabel")
        label.Name = name
        label.Size = UDim2.new(1, -16, 0, 19)
        label.Position = UDim2.fromOffset(8, y)
        label.BackgroundTransparency = 1
        label.Text = name .. ": --"
        label.TextColor3 = Color3.fromRGB(215, 215, 215)
        label.TextSize = 11
        label.Font = Enum.Font.GothamMedium
        label.TextXAlignment = Enum.TextXAlignment.Left
        label.Parent = frame
        Runtime.MonitorLabels[name] = label
    end

    makeLine("FPS", 32)
    makeLine("Frame Interval", 53)
    makeLine("Ping", 74)
    makeLine("Jitter", 95)
    makeLine("Receive", 116)
    makeLine("Send", 137)

    Runtime.MonitorGui = gui
    Runtime.MonitorFrame = frame
end

local function updateMonitor()
    if not Runtime.MonitorGui or not Runtime.MonitorGui.Parent then
        return
    end
    local labels = Runtime.MonitorLabels
    if labels.FPS then
        labels.FPS.Text = "FPS: " .. tostring(math.floor(Runtime.FPS + 0.5))
    end
    if labels["Frame Interval"] then
        labels["Frame Interval"].Text = "Frame Interval: " .. formatNumber(Runtime.FrameInterval, " ms")
    end
    if labels.Ping then
        labels.Ping.Text = "Ping: " .. formatNumber(Runtime.Ping, " ms")
    end
    if labels.Jitter then
        labels.Jitter.Text = "Jitter: " .. formatNumber(Runtime.Jitter, " ms")
    end
    if labels.Receive then
        labels.Receive.Text = "Receive: " .. formatNumber(Runtime.ReceiveKbps, " kbps")
    end
    if labels.Send then
        labels.Send.Text = "Send: " .. formatNumber(Runtime.SendKbps, " kbps")
    end
    local frame = Runtime.MonitorFrame
    if frame and frame.Parent then
        safeCall(function()
            frame.Visible = Config.MonitorVisible == true
        end)
    end
    safeCall(function()
        Runtime.MonitorGui.Enabled = true
    end)
end

local function setMainVisible(visible)
    visible = visible == true

    local library = Runtime.Rayfield
    local window = Runtime.MainWindow
    if not library then
        notify("OBSIDIAN", "Rayfield is not available.")
        return
    end

    if type(library.IsVisible) == "function" then
        local stateOk, currentState = safeCall(function()
            return library:IsVisible()
        end)
        if stateOk and type(currentState) == "boolean" then
            Runtime.MainVisible = currentState
        end
    end

    if Runtime.MainVisible == visible then
        return
    end

    local methods = {
        {object = library, name = "SetVisibility"},
        {object = window, name = "SetVisibility"}
    }

    for _, entry in ipairs(methods) do
        if entry.object and type(entry.object[entry.name]) == "function" then
            local ok = safeCall(function()
                entry.object[entry.name](entry.object, visible)
            end)
            if ok then
                Runtime.MainVisible = visible
                return
            end
        end
    end

    notify("OBSIDIAN", "This Rayfield build does not expose a working visibility method. Use its K keybind.")
end

local function createFloatingButton()
    local gui = Runtime.MonitorGui
    if not gui then
        return
    end

    local button = Instance.new("TextButton")
    button.Name = "OBSIDIAN_Toggle"
    button.Size = UDim2.fromOffset(38, 38)
    button.Position = UDim2.new(0, 12, 0, 220)
    button.BackgroundColor3 = Color3.fromRGB(15, 15, 17)
    button.BackgroundTransparency = 0.12
    button.BorderSizePixel = 0
    button.Text = "O"
    button.TextColor3 = Color3.fromRGB(255, 255, 255)
    button.TextSize = 18
    button.Font = Enum.Font.GothamBold
    button.Parent = gui

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(1, 0)
    corner.Parent = button

    local stroke = Instance.new("UIStroke")
    stroke.Color = Color3.fromRGB(240, 240, 240)
    stroke.Transparency = 0.55
    stroke.Parent = button

    connect(button.Activated, function()
        setMainVisible(not Runtime.MainVisible)
    end)
end

local function setProfile(profile)
    Config.Profile = profile
    local profiles = {
        Universal = {Effects = 55, Shadows = 55, Textures = 55, Particles = 55},
        Balanced = {Effects = 45, Shadows = 45, Textures = 50, Particles = 45},
        Strong = {Effects = 30, Shadows = 25, Textures = 35, Particles = 25},
        Maximum = {Effects = 10, Shadows = 0, Textures = 10, Particles = 5},
        BloxFruits = {Effects = 25, Shadows = 20, Textures = 30, Particles = 15}
    }
    local selected = profiles[profile] or profiles.Balanced
    Config.Effects = selected.Effects
    Config.Shadows = selected.Shadows
    Config.Textures = selected.Textures
    Config.Particles = selected.Particles
    if Config.EngineEnabled then
        restoreAll()
        applyLighting()
        refreshAll()
    end
    notify("Profile", profile .. " profile applied.")
end

local function updateAdaptive()
    if not Config.Adaptive or not Config.EngineEnabled or Runtime.FPS <= 0 then
        Runtime.AdaptiveCandidate = nil
        Runtime.AdaptiveCandidateCount = 0
        return
    end

    local fps = Runtime.FPS
    local current = Runtime.AdaptiveLevel
    local target = current

    if current == 0 then
        if fps < 50 then
            target = 1
        end
    elseif current == 1 then
        if fps < 35 then
            target = 2
        elseif fps > 62 then
            target = 0
        end
    elseif current == 2 then
        if fps < 20 then
            target = 3
        elseif fps > 46 then
            target = 1
        end
    elseif current == 3 then
        if fps > 29 then
            target = 2
        end
    end

    if target == current then
        Runtime.AdaptiveCandidate = nil
        Runtime.AdaptiveCandidateCount = 0
        return
    end

    if Runtime.AdaptiveCandidate ~= target then
        Runtime.AdaptiveCandidate = target
        Runtime.AdaptiveCandidateCount = 1
        return
    end

    Runtime.AdaptiveCandidateCount = Runtime.AdaptiveCandidateCount + 1
    local now = os.clock()
    if Runtime.AdaptiveCandidateCount >= 3 and now - Runtime.LastAdaptiveTransition >= 4 then
        Runtime.AdaptiveLevel = target
        Runtime.LastAdaptiveTransition = now
        Runtime.AdaptiveCandidate = nil
        Runtime.AdaptiveCandidateCount = 0
        restoreAll()
        applyLighting()
        refreshAll()
    end
end

local function createRayfield()
    local commit = "a2c3063cc1e54db522dac4ab837b0a35a0da5ed0"
    local source = "https://raw.githubusercontent.com/SiriusSoftwareLtd/Rayfield/" .. commit .. "/source.lua"

    if type(loadstring) ~= "function" then
        error("This executor does not provide loadstring.")
    end

    if type(getgenv) == "function" then
        local envOk, env = safeCall(getgenv)
        if envOk and type(env) == "table" then
            env.DISABLE_RAYFIELD_REQUESTS = true
            env.RAYFIELD_ANALYTICS = false
        end
    end

    local fetchOk, sourceCode = safeCall(function()
        return game:HttpGet(source)
    end)

    if not fetchOk or type(sourceCode) ~= "string" or #sourceCode < 1000 then
        error("Rayfield source download failed or returned invalid content.")
    end

    local compileOk, loader = safeCall(function()
        return loadstring(sourceCode)
    end)

    if not compileOk or type(loader) ~= "function" then
        error("Rayfield source compilation failed.")
    end

    local executeOk, library = safeCall(loader)
    if not executeOk or type(library) ~= "table" or type(library.CreateWindow) ~= "function" then
        error("Rayfield initialization failed or returned an incompatible library.")
    end

    Runtime.Rayfield = library
    local window = library:CreateWindow({
        Name = "OBSIDIAN",
        LoadingTitle = "OBSIDIAN",
        LoadingSubtitle = "Performance Suite " .. VERSION,
        ConfigurationSaving = {
            Enabled = false
        },
        Discord = {
            Enabled = false
        },
        KeySystem = false,
        ShowText = "O",
        ToggleUIKeybind = "K",
        Theme = "Default",
        DisableRayfieldPrompts = true,
        DisableBuildWarnings = true
    })
    if not window then
        error("Rayfield CreateWindow returned no window.")
    end
    Runtime.MainWindow = window

    local home = window:CreateTab("Home", 4483362458)
    local performance = window:CreateTab("Performance", 7733960981)
    local network = window:CreateTab("Network", 7734053495)
    local monitor = window:CreateTab("Monitor", 7734053495)
    local diagnostics = window:CreateTab("Diagnostics", 7734053495)
    local settings = window:CreateTab("Settings", 7734053495)

    if not home or not performance or not network or not monitor or not diagnostics or not settings then
        error("Rayfield failed to create one or more tabs.")
    end

    home:CreateSection("OBSIDIAN")
    home:CreateLabel("Version " .. VERSION)
    home:CreateLabel(getBloxFruits() and "Blox Fruits detected" or "Universal mode")
    home:CreateToggle({
        Name = "Performance Engine",
        CurrentValue = Config.EngineEnabled,
        Flag = "EngineEnabled",
        Callback = function(value)
            setEngine(value)
        end
    })
    home:CreateButton({
        Name = "Re-scan Workspace",
        Callback = function()
            if Config.EngineEnabled then
                refreshAll()
            end
        end
    })

    performance:CreateSection("Profiles")
    performance:CreateDropdown({
        Name = "Optimization Profile",
        Options = {"Universal", "Balanced", "Strong", "Maximum", "BloxFruits"},
        CurrentOption = {Config.Profile},
        MultipleOptions = false,
        Flag = "Profile",
        Callback = function(value)
            local selected = type(value) == "table" and value[1] or value
            if selected then
                setProfile(selected)
            end
        end
    })
    performance:CreateDropdown({
        Name = "FPS Limit",
        Options = {"Default", "90", "120", "Unlimited"},
        CurrentOption = {Config.FPSMode},
        MultipleOptions = false,
        Flag = "FPSMode",
        Callback = function(value)
            local selected = type(value) == "table" and value[1] or value
            if selected then
                applyFPSMode(selected)
            end
        end
    })
    performance:CreateSlider({
        Name = "Effects",
        Range = {0, 100},
        Increment = 5,
        Suffix = "%",
        CurrentValue = Config.Effects,
        Flag = "Effects",
        Callback = function(value)
            Config.Effects = value
            if Config.EngineEnabled then
                restoreAll()
                applyLighting()
                refreshAll()
            end
        end
    })
    performance:CreateSlider({
        Name = "Shadows",
        Range = {0, 100},
        Increment = 5,
        Suffix = "%",
        CurrentValue = Config.Shadows,
        Flag = "Shadows",
        Callback = function(value)
            Config.Shadows = value
            if Config.EngineEnabled then
                restoreAll()
                applyLighting()
                refreshAll()
            end
        end
    })
    performance:CreateSlider({
        Name = "Textures",
        Range = {0, 100},
        Increment = 5,
        Suffix = "%",
        CurrentValue = Config.Textures,
        Flag = "Textures",
        Callback = function(value)
            Config.Textures = value
            if Config.EngineEnabled then
                restoreAll()
                applyLighting()
                refreshAll()
            end
        end
    })
    performance:CreateSlider({
        Name = "Particles",
        Range = {0, 100},
        Increment = 5,
        Suffix = "%",
        CurrentValue = Config.Particles,
        Flag = "Particles",
        Callback = function(value)
            Config.Particles = value
            if Config.EngineEnabled then
                restoreAll()
                applyLighting()
                refreshAll()
            end
        end
    })
    performance:CreateToggle({
        Name = "Hybrid Adaptive Optimization",
        CurrentValue = Config.Adaptive,
        Flag = "Adaptive",
        Callback = function(value)
            Config.Adaptive = value
            Runtime.AdaptiveCandidate = nil
            Runtime.AdaptiveCandidateCount = 0
            Runtime.LastAdaptiveTransition = os.clock()
            if not value then
                Runtime.AdaptiveLevel = 0
                if Config.EngineEnabled then
                    restoreAll()
                    applyLighting()
                    refreshAll()
                end
            end
        end
    })

    network:CreateSection("Network Monitor")
    network:CreateToggle({
        Name = "Enable Network Monitor",
        CurrentValue = Config.NetworkMonitor,
        Flag = "NetworkMonitor",
        Callback = function(value)
            Config.NetworkMonitor = value
            if not value then
                updateNetwork()
            end
        end
    })
    network:CreateLabel("Monitoring only. It cannot change ISP routing or guarantee lower ping.")
    network:CreateLabel("Receive/Send rates depend on available Roblox Stats counters.")

    monitor:CreateSection("Overlay")
    monitor:CreateToggle({
        Name = "Show Monitor",
        CurrentValue = Config.MonitorVisible,
        Flag = "MonitorVisible",
        Callback = function(value)
            Config.MonitorVisible = value
            updateMonitor()
        end
    })
    monitor:CreateLabel("The O button toggles the main Rayfield window.")

    diagnostics:CreateSection("Session Diagnostics")
    diagnostics:CreateButton({
        Name = "Refresh Diagnostics",
        Callback = function()
            notify("Diagnostics", "FPS " .. tostring(math.floor(Runtime.FPS)) .. " | Ping " .. formatNumber(Runtime.Ping, " ms"))
        end
    })
    diagnostics:CreateButton({
        Name = "Restore Visual Settings",
        Callback = function()
            restoreAll()
            if Config.EngineEnabled then
                refreshAll()
                notify("Diagnostics", "Original values restored, then current profile reapplied.")
            else
                notify("Diagnostics", "Captured visual settings restored.")
            end
        end
    })

    settings:CreateSection("Session")
    settings:CreateButton({
        Name = "Reset Profile",
        Callback = function()
            setProfile("Balanced")
        end
    })
    settings:CreateLabel("Settings are session-only. No configuration is saved.")
    return window
end

local function cleanup()
    if not Runtime.Alive then
        return
    end
    Runtime.Alive = false
    Runtime.RefreshRevision = Runtime.RefreshRevision + 1
    resetObjectQueue()

    for _, connection in ipairs(Runtime.Connections) do
        safeCall(function()
            connection:Disconnect()
        end)
    end
    Runtime.Connections = {}

    restoreAll()

    if Runtime.FPSCapCaptured and Runtime.FPSCapWasModified and Runtime.FPSCapOriginal and type(setfpscap) == "function" then
        safeCall(setfpscap, Runtime.FPSCapOriginal)
    end

    if Runtime.MonitorGui then
        safeCall(function()
            Runtime.MonitorGui:Destroy()
        end)
    end
    Runtime.MonitorGui = nil
    Runtime.MonitorFrame = nil
    Runtime.MonitorLabels = {}

    if Runtime.Rayfield and type(Runtime.Rayfield.Destroy) == "function" then
        safeCall(function()
            Runtime.Rayfield:Destroy()
        end)
    end
    Runtime.MainWindow = nil
    Runtime.Rayfield = nil
end

local function start()
    createMonitor()
    createFloatingButton()
    createRayfield()

    local renderSignal
    local ok, signal = safeCall(function()
        return RunService.PreRender
    end)
    if ok and signal then
        renderSignal = signal
    else
        renderSignal = RunService.RenderStepped
    end

    connect(renderSignal, function(deltaTime)
        if deltaTime and deltaTime > 0 then
            Runtime.FrameInterval = deltaTime * 1000
            Runtime.FPS = 1 / deltaTime
        end
        updateMonitor()
    end)

    connect(Workspace.DescendantAdded, function(instance)
        if Config.EngineEnabled then
            queueObject(instance)
        end
    end)

    connect(Workspace.DescendantRemoving, function(instance)
        Runtime.Queued[instance] = nil
        restoreInstance(instance)
    end)

    task.spawn(function()
        while Runtime.Alive do
            processQueue(70)
            task.wait(0.08)
        end
    end)

    task.spawn(function()
        while Runtime.Alive do
            updateNetwork()
            updateAdaptive()
            updateMonitor()
            task.wait(1)
        end
    end)

    if Config.EngineEnabled then
        applyLighting()
        refreshAll()
    end

    notify("OBSIDIAN", "Version " .. VERSION .. " initialized.")
end

local ok, err = pcall(start)
if not ok then
    cleanup()
    warn("[OBSIDIAN] Initialization failed: " .. tostring(err))
end

safeCall(function()
    if type(getgenv) == "function" then
        getgenv().OBSIDIAN_Shutdown = cleanup
    end
end)
