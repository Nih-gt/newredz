--[[
    VANTA | Blox Fruits Lag Killer  (audited build v2)
    Executor : Delta (PC / Mobile)
    Game     : Blox Fruits
    Modes    : Balanced / Aggressive / PvP Clarity / Selective / Restore
    All changes are client-side only.
--]]

--=====================================================================
-- SERVICES
--=====================================================================
local Players          = game:GetService("Players")
local Workspace        = game:GetService("Workspace")
local Lighting         = game:GetService("Lighting")
local RunService       = game:GetService("RunService")
local TweenService     = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local LocalPlayer = Players.LocalPlayer

--=====================================================================
-- STATE
--=====================================================================
local originalProps   = setmetatable({}, { __mode = "k" })
local originalQuality = nil
local optimizedCount  = 0
local currentOpts     = nil
local currentMode     = "none"
local connections     = {}
local statusLabel, statsLabel
local Window, windowGui, toggleGui, toggleBtn
local isWindowVisible = true
local toggleRefs      = {}
local suppressToggleCallbacks = false

--=====================================================================
-- OPTIONS
--=====================================================================
local function newOptions()
    return {
        particles          = true,
        textures           = false,
        materials          = false,
        meshTextures       = false,
        lighting           = true,
        postFX             = true,
        atmosphere         = true,
        terrain            = false,
        water              = false,
        clouds             = false,
        lights             = false,
        surfaceGuis        = false,
        otherAccessories   = false,
        realtime           = true,
        qualityLevel       = false,
        animatorThrottling = false,
        characterFX        = true,
        skipLocalCharacter = true,
    }
end

--=====================================================================
-- VALIDITY
--=====================================================================
local function canTouch(inst)
    if not inst then return false end
    if inst == Workspace or inst == game then return true end
    local ok, parent = pcall(function() return inst.Parent end)
    if not ok or parent == nil then return false end
    local ok2, desc = pcall(function() return inst:IsDescendantOf(game) end)
    return ok2 and desc == true
end

--=====================================================================
-- PROPERTY STORE / RESTORE
--=====================================================================
local function setProp(inst, prop, value, hidden)
    if not canTouch(inst) then return end

    local ok, current = pcall(function() return inst[prop] end)
    if not ok then return end

    originalProps[inst] = originalProps[inst] or {}
    if originalProps[inst][prop] == nil then
        originalProps[inst][prop] = {
            has    = true,
            value  = current,
            hidden = hidden or false,
        }
    end
    if current == value then return end

    local success
    if hidden and sethiddenproperty then
        success = pcall(function() sethiddenproperty(inst, prop, value) end)
    else
        success = pcall(function() inst[prop] = value end)
    end
    if success then
        optimizedCount = optimizedCount + 1
    end
end

local function restoreAll()
    local failed = {}

    for inst, props in pairs(originalProps) do
        if canTouch(inst) then
            for prop, data in pairs(props) do
                if data.has then
                    local ok
                    if data.hidden and sethiddenproperty then
                        ok = pcall(function() sethiddenproperty(inst, prop, data.value) end)
                    else
                        ok = pcall(function() inst[prop] = data.value end)
                    end
                    if not ok then
                        table.insert(failed, tostring(inst) .. "." .. prop)
                    end
                end
            end
        end
    end

    if originalQuality ~= nil then
        pcall(function() settings().Rendering.QualityLevel = originalQuality end)
        originalQuality = nil
    end

    if #failed > 0 then
        warn("[VANTA] Could not restore " .. #failed .. " property/properties:")
        for i = 1, math.min(#failed, 10) do
            warn("  - " .. failed[i])
        end
    end

    originalProps  = setmetatable({}, { __mode = "k" })
    optimizedCount = 0
end

--=====================================================================
-- HELPERS
--=====================================================================
local function isLocalCharacter(inst)
    local char = LocalPlayer and LocalPlayer.Character
    return char ~= nil and inst:IsDescendantOf(char)
end

local function clearConnections()
    for _, c in ipairs(connections) do
        pcall(function() c:Disconnect() end)
    end
    connections = {}
end

--=====================================================================
-- OBJECT OPTIMIZATION
--=====================================================================
local function optimizeObject(obj, opts)
    if not obj or not obj.Parent or not opts then return end
    if opts.skipLocalCharacter and isLocalCharacter(obj) then return end

    if opts.particles then
        if obj:IsA("ParticleEmitter")
            or obj:IsA("Smoke")
            or obj:IsA("Fire")
            or obj:IsA("Sparkles")
            or obj:IsA("Trail")
            or obj:IsA("Beam")
        then
            setProp(obj, "Enabled", false)
        elseif obj:IsA("Explosion") then
            setProp(obj, "Visible", false)
        end
    end

    if opts.textures and (obj:IsA("Decal") or obj:IsA("Texture")) then
        setProp(obj, "Transparency", 1)
    end

    if opts.meshTextures and obj:IsA("MeshPart") then
        setProp(obj, "TextureID", "")
    end

    if opts.materials and obj:IsA("BasePart") then
        setProp(obj, "Material", Enum.Material.SmoothPlastic)
        setProp(obj, "Reflectance", 0)
        setProp(obj, "CastShadow", false)
    end

    if opts.lights then
        if obj:IsA("PointLight")
            or obj:IsA("SpotLight")
            or obj:IsA("SurfaceLight")
        then
            setProp(obj, "Enabled", false)
        end
    end

    if opts.surfaceGuis and obj:IsA("SurfaceGui") then
        setProp(obj, "Enabled", false)
    end
end

--=====================================================================
-- LIGHTING
--=====================================================================
local function optimizeLighting(opts)
    if not opts then return end

    if opts.lighting then
        setProp(Lighting, "GlobalShadows", false)
        setProp(Lighting, "FogEnd", 9e9)
        setProp(Lighting, "Brightness", 1)
        setProp(Lighting, "EnvironmentDiffuseScale", 0)
        setProp(Lighting, "EnvironmentSpecularScale", 0)
    end

    if opts.postFX then
        for _, v in ipairs(Lighting:GetChildren()) do
            if v:IsA("BlurEffect")
                or v:IsA("BloomEffect")
                or v:IsA("ColorCorrectionEffect")
                or v:IsA("DepthOfFieldEffect")
                or v:IsA("SunRaysEffect")
            then
                setProp(v, "Enabled", false)
            end
        end
    end

    if opts.atmosphere then
        for _, v in ipairs(Lighting:GetChildren()) do
            if v:IsA("Atmosphere") then
                setProp(v, "Density", 0)
                setProp(v, "Haze", 0)
                setProp(v, "Glare", 0)
            end
        end
    end
end

--=====================================================================
-- TERRAIN
--=====================================================================
local function optimizeTerrain(opts)
    if not opts then return end
    local terrain = Workspace:FindFirstChildOfClass("Terrain")
    if not terrain then return end

    if opts.terrain then
        pcall(function() setProp(terrain, "Decoration", false) end)
    end
    if opts.water then
        setProp(terrain, "WaterWaveSize", 0)
        setProp(terrain, "WaterWaveSpeed", 0)
        setProp(terrain, "WaterReflectance", 0)
        setProp(terrain, "WaterTransparency", 1)
    end
    if opts.clouds then
        local clouds = terrain:FindFirstChildOfClass("Clouds")
        if clouds then
            setProp(clouds, "Enabled", false)
        end
    end
end

--=====================================================================
-- CLIENT SETTINGS
--=====================================================================
local function optimizeClientSettings(opts)
    if not opts then return end

    if opts.qualityLevel then
        pcall(function()
            if originalQuality == nil then
                originalQuality = settings().Rendering.QualityLevel
            end
            settings().Rendering.QualityLevel = Enum.QualityLevel.Level01
        end)
    end

    -- Prefer the public property; fall back to hidden property only if needed.
    if opts.animatorThrottling then
        local done = pcall(function()
            local original = Workspace.ClientAnimatorThrottling
            originalProps[Workspace] = originalProps[Workspace] or {}
            originalProps[Workspace]["ClientAnimatorThrottling"] = {
                has    = true,
                value  = original,
                hidden = false,
            }
            Workspace.ClientAnimatorThrottling = Enum.ClientAnimatorThrottlingMode.Disabled
        end)

        if not done and sethiddenproperty and gethiddenproperty then
            pcall(function()
                local original = gethiddenproperty(Workspace, "ClientAnimatorThrottling")
                originalProps[Workspace] = originalProps[Workspace] or {}
                originalProps[Workspace]["ClientAnimatorThrottling"] = {
                    has    = true,
                    value  = original,
                    hidden = true,
                }
                sethiddenproperty(
                    Workspace,
                    "ClientAnimatorThrottling",
                    Enum.ClientAnimatorThrottlingMode.Disabled
                )
            end)
        end
    end
end

--=====================================================================
-- CHARACTERS
--=====================================================================
local function cleanCharacter(char, opts)
    if not char or not opts then return end

    for _, obj in ipairs(char:GetDescendants()) do
        optimizeObject(obj, opts)
    end

    if opts.otherAccessories and char ~= LocalPlayer.Character then
        for _, acc in ipairs(char:GetChildren()) do
            if acc:IsA("Accessory") then
                for _, part in ipairs(acc:GetDescendants()) do
                    if part:IsA("BasePart") then
                        setProp(part, "Transparency", 1)
                        setProp(part, "LocalTransparencyModifier", 1)
                    end
                end
            end
        end
    end
end

--=====================================================================
-- WORKSPACE SCAN
--=====================================================================
local function scanWorkspace(opts)
    if not opts then return end
    local list = Workspace:GetDescendants()
    for i = 1, #list do
        optimizeObject(list[i], opts)
        if i % 100 == 0 then task.wait() end
    end
end

--=====================================================================
-- REALTIME CLEANUP (race-safe)
--=====================================================================
local function setupRealtime(opts)
    clearConnections()
    if not opts or not opts.realtime then return end

    local pending = {}
    local head    = 1
    local draining = false

    local function drain()
        if draining then return end
        draining = true

        task.spawn(function()
            while true do
                while head <= #pending do
                    local o = pending[head]
                    head = head + 1
                    if currentOpts and o and o.Parent then
                        optimizeObject(o, currentOpts)
                    end
                    if (head - 1) % 100 == 0 then task.wait() end
                end
                -- Fully drained at this point (no yields between loop exit and here).
                pending = {}
                head    = 1
                draining = false
                return
            end
        end)
    end

    local function enqueue(obj)
        if not obj then return end
        table.insert(pending, obj)
        drain()
    end

    table.insert(connections, Workspace.DescendantAdded:Connect(enqueue))

    if opts.lighting then
        table.insert(connections, Lighting:GetPropertyChangedSignal("GlobalShadows"):Connect(function()
            if currentOpts and currentOpts.lighting and Lighting.GlobalShadows then
                setProp(Lighting, "GlobalShadows", false)
            end
        end))
    end

    if opts.characterFX then
        local function watchCharacter(char)
            if not char then return end
            task.defer(function()
                if currentOpts then cleanCharacter(char, currentOpts) end
            end)
            table.insert(connections, char.DescendantAdded:Connect(enqueue))
        end

        for _, plr in ipairs(Players:GetPlayers()) do
            if plr.Character then watchCharacter(plr.Character) end
            table.insert(connections, plr.CharacterAdded:Connect(watchCharacter))
        end

        table.insert(connections, Players.PlayerAdded:Connect(function(plr)
            table.insert(connections, plr.CharacterAdded:Connect(watchCharacter))
        end))
    end
end

--=====================================================================
-- STATUS + NOTIFY
--=====================================================================
local function updateStatus()
    if statusLabel then
        pcall(function()
            statusLabel:SetDesc(
                "Mode: " .. tostring(currentMode)
                .. "   |   Optimized objects: " .. tostring(optimizedCount)
            )
        end)
    end
    if statsLabel then
        pcall(function()
            statsLabel:SetDesc(currentOpts and "Optimization active" or "No optimization active")
        end)
    end
end

local function notify(title, content)
    if not Window then return end
    pcall(function()
        Window:Notify({ Title = title, Content = content, Duration = 3 })
    end)
end

--=====================================================================
-- TOGGLE SYNC
--=====================================================================
local function syncToggles(opts)
    suppressToggleCallbacks = true
    local defaults = newOptions()
    for key, toggle in pairs(toggleRefs) do
        local value = defaults[key]
        if opts and opts[key] ~= nil then value = opts[key] end
        pcall(function() toggle:SetValue(value) end)
    end
    suppressToggleCallbacks = false
end

--=====================================================================
-- APPLY / RESTORE
--=====================================================================
local function applyOptions(opts, modeName)
    if not opts then return end

    restoreAll()
    currentOpts = opts
    currentMode = modeName or "custom"

    optimizeLighting(opts)
    optimizeTerrain(opts)
    optimizeClientSettings(opts)
    scanWorkspace(opts)

    for _, plr in ipairs(Players:GetPlayers()) do
        if plr.Character then cleanCharacter(plr.Character, opts) end
    end

    setupRealtime(opts)
    syncToggles(opts)
    updateStatus()
    notify("VANTA", "Mode applied: " .. tostring(currentMode))
end

local function applyPreset(name)
    if name == "restore" then
        clearConnections()
        restoreAll()
        currentOpts = nil
        currentMode = "restored"
        syncToggles(nil)
        updateStatus()
        notify("VANTA", "All changes restored.")
        return
    end

    local preset = {}

    if name == "balanced" then
        preset = {
            particles = true, textures = false, materials = false, meshTextures = false,
            lighting = true, postFX = true, atmosphere = true,
            terrain = false, water = false, clouds = false,
            lights = false, surfaceGuis = false,
            otherAccessories = false, realtime = true,
            qualityLevel = false, animatorThrottling = false,
            characterFX = true, skipLocalCharacter = true,
        }
    elseif name == "aggressive" then
        preset = {
            particles = true, textures = true, materials = true, meshTextures = true,
            lighting = true, postFX = true, atmosphere = true,
            terrain = true, water = true, clouds = true,
            lights = true, surfaceGuis = true,
            otherAccessories = false, realtime = true,
            qualityLevel = true, animatorThrottling = true,
            characterFX = true, skipLocalCharacter = false,
        }
    elseif name == "pvp" then
        preset = {
            particles = true, textures = false, materials = false, meshTextures = false,
            lighting = true, postFX = true, atmosphere = true,
            terrain = false, water = false, clouds = false,
            lights = false, surfaceGuis = false,
            otherAccessories = true, realtime = true,
            qualityLevel = false, animatorThrottling = false,
            characterFX = true, skipLocalCharacter = true,
        }
    else
        return
    end

    local opts = newOptions()
    for k, v in pairs(preset) do opts[k] = v end
    applyOptions(opts, name)
end

local function reapplyCustom()
    if not currentOpts then
        currentOpts = newOptions()
    end
    applyOptions(currentOpts, "custom")
end

--=====================================================================
-- GUI PARENT DISCOVERY
--=====================================================================
local function getGuiParents()
    local list = {}
    local ok, hui = pcall(function() return gethui and gethui() end)
    if ok and hui then table.insert(list, hui) end

    local ok2, core = pcall(function() return game:GetService("CoreGui") end)
    if ok2 and core then table.insert(list, core) end

    local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if pg then table.insert(list, pg) end

    return list
end

local function collectScreenGuis()
    local set = {}
    for _, parent in ipairs(getGuiParents()) do
        for _, obj in ipairs(parent:GetChildren()) do
            if obj:IsA("ScreenGui") then
                set[obj] = true
            end
        end
    end
    return set
end

-- Verify by looking for the window title inside the new ScreenGui,
-- not just by name. Falls back to Fluent's known name.
local function detectWindowGui(before, timeout)
    timeout = timeout or 4
    local t0 = os.clock()

    repeat
        for _, parent in ipairs(getGuiParents()) do
            for _, obj in ipairs(parent:GetChildren()) do
                if obj:IsA("ScreenGui")
                    and obj.Name ~= "VantaToggle"
                    and not before[obj]
                then
                    for _, d in ipairs(obj:GetDescendants()) do
                        if d:IsA("TextLabel") and d.Text
                            and d.Text:find("VANTA", 1, true)
                        then
                            return obj
                        end
                    end
                end
            end
        end
        task.wait(0.05)
    until os.clock() - t0 > timeout

    for _, parent in ipairs(getGuiParents()) do
        local fluent = parent:FindFirstChild("Fluent")
        if fluent and fluent:IsA("ScreenGui") then
            return fluent
        end
    end

    return nil
end

--=====================================================================
-- FLUENT LOADER (cached + hash-logged)
--=====================================================================
local FLUENT_URL   = "https://github.com/dawid-scripts/Fluent/releases/latest/download/main.lua"
local FLUENT_CACHE = "vanta_fluent.lua"

local function hashSource(src)
    if crypt and crypt.hash then
        local ok, h = pcall(function() return crypt.hash(src, "sha256") end)
        if ok and h then return h end
    end
    if syn and syn.crypt and syn.crypt.hash then
        local ok, h = pcall(function() return syn.crypt.hash(src) end)
        if ok and h then return h end
    end
    return nil
end

local function getFluentSource()
    -- 1) Cached copy (offline / repeated runs)
    local cached
    pcall(function()
        if isfile and readfile and isfile(FLUENT_CACHE) then
            cached = readfile(FLUENT_CACHE)
        end
    end)
    if cached and #cached > 1000 then
        local h = hashSource(cached)
        print("[VANTA] Fluent source loaded from cache."
            .. (h and ("  SHA256: " .. h) or ("  length: " .. #cached)))
        return cached
    end

    -- 2) Download and cache
    local ok, src = pcall(function() return game:HttpGet(FLUENT_URL) end)
    if not ok or not src or #src < 1000 then
        warn("[VANTA] Failed to download Fluent UI library.")
        return nil
    end

    local h = hashSource(src)
    print("[VANTA] Fluent source downloaded."
        .. (h and ("  SHA256: " .. h) or ("  length: " .. #src)))

    pcall(function()
        if writefile then writefile(FLUENT_CACHE, src) end
    end)

    return src
end

local function loadFluent()
    local src = getFluentSource()
    if not src then return nil end
    local fn, err = loadstring(src)
    if not fn then
        warn("[VANTA] Fluent failed to compile: " .. tostring(err))
        return nil
    end
    local ok, res = pcall(fn)
    if not ok or not res then
        warn("[VANTA] Fluent runtime error: " .. tostring(res))
        return nil
    end
    return res
end

--=====================================================================
-- BUILD UI
--=====================================================================
local Fluent = loadFluent()
if not Fluent then
    warn("[VANTA] Aborting: UI library unavailable.")
    return
end

local beforeGuis = collectScreenGuis()

Window = Fluent:CreateWindow({
    Title    = "VANTA | Blox Fruits Lag Killer",
    SubTitle = "Delta Executor  •  Multi-Mode Optimizer",
    TabWidth = 160,
    Size     = UDim2.fromOffset(540, 420),
    Acrylic  = true,
    Theme    = "Dark",
})

windowGui = detectWindowGui(beforeGuis)

--=====================================================================
-- FLOATING ANIMATED TOGGLE BUTTON
--=====================================================================
local guiParent
do
    local ok, hui = pcall(function() return gethui and gethui() end)
    if ok and hui then
        guiParent = hui
    else
        local ok2, core = pcall(function() return game:GetService("CoreGui") end)
        guiParent = (ok2 and core) or LocalPlayer:WaitForChild("PlayerGui")
    end
end

toggleGui = Instance.new("ScreenGui")
toggleGui.Name             = "VantaToggle"
toggleGui.ResetOnSpawn     = false
toggleGui.IgnoreGuiInset   = true
toggleGui.DisplayOrder     = 999
toggleGui.Parent           = guiParent

toggleBtn = Instance.new("TextButton")
toggleBtn.Name             = "VantaToggleBtn"
toggleBtn.AnchorPoint      = Vector2.new(0.5, 0.5)
toggleBtn.Size             = UDim2.fromOffset(52, 52)
toggleBtn.Position         = UDim2.new(1, -34, 0.5, 0)
toggleBtn.BackgroundColor3 = Color3.fromRGB(22, 22, 28)
toggleBtn.Text             = ""
toggleBtn.AutoButtonColor  = false
toggleBtn.BorderSizePixel  = 0
toggleBtn.ClipsDescendants = true
toggleBtn.Parent           = toggleGui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(1, 0)
corner.Parent       = toggleBtn

local gradient = Instance.new("UIGradient")
gradient.Color = ColorSequence.new({
    ColorSequenceKeypoint.new(0.00, Color3.fromRGB(120, 40, 200)),
    ColorSequenceKeypoint.new(0.50, Color3.fromRGB(200, 40, 90)),
    ColorSequenceKeypoint.new(1.00, Color3.fromRGB(120, 40, 200)),
})
gradient.Rotation = 0
gradient.Parent   = toggleBtn

local stroke = Instance.new("UIStroke")
stroke.Color        = Color3.fromRGB(200, 200, 220)
stroke.Thickness    = 1.5
stroke.Transparency = 0.15
stroke.Parent       = toggleBtn

local label = Instance.new("TextLabel")
label.Size                   = UDim2.fromScale(1, 1)
label.BackgroundTransparency = 1
label.Text                   = "X"
label.TextColor3             = Color3.fromRGB(245, 245, 250)
label.Font                   = Enum.Font.GothamBold
label.TextSize               = 20
label.Parent                 = toggleBtn

local uiScale = Instance.new("UIScale")
uiScale.Scale  = 0
uiScale.Parent = toggleBtn

TweenService:Create(
    uiScale,
    TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
    { Scale = 1 }
):Play()

RunService.RenderStepped:Connect(function(dt)
    if not toggleGui or not toggleGui.Parent then return end
    gradient.Rotation = (gradient.Rotation + dt * 45) % 360
end)

task.spawn(function()
    while toggleGui and toggleGui.Parent do
        local ti = TweenInfo.new(1.4, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
        TweenService:Create(stroke, ti, { Transparency = 0.65 }):Play()
        task.wait(1.4)
        if not (toggleGui and toggleGui.Parent) then break end
        TweenService:Create(stroke, ti, { Transparency = 0.05 }):Play()
        task.wait(1.4)
    end
end)

--=====================================================================
-- HIDE / SHOW
--=====================================================================
local function applyButtonState()
    label.Text = isWindowVisible and "X" or "V"
end

local function setWindowVisible(visible)
    isWindowVisible = visible

    if not windowGui then
        windowGui = detectWindowGui({ [toggleGui] = true }, 1)
    end
    if windowGui then
        pcall(function() windowGui.Enabled = visible end)
    end

    applyButtonState()

    TweenService:Create(
        uiScale,
        TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
        { Scale = 1.15 }
    ):Play()
    task.delay(0.18, function()
        if not toggleBtn or not toggleBtn.Parent then return end
        TweenService:Create(
            uiScale,
            TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
            { Scale = 1 }
        ):Play()
    end)

    notify(
        "VANTA",
        visible and "Interface restored."
            or "Interface hidden. Tap the floating button to restore."
    )
end

--=====================================================================
-- DRAG / CLICK / HOVER
--=====================================================================
local dragging    = false
local moved       = false
local dragStart   = nil
local startCenter = nil

toggleBtn.InputBegan:Connect(function(input)
    if input.UserInputType ~= Enum.UserInputType.MouseButton1
        and input.UserInputType ~= Enum.UserInputType.Touch
    then
        return
    end

    dragging    = true
    moved       = false
    dragStart   = Vector2.new(input.Position.X, input.Position.Y)
    startCenter = toggleBtn.AbsolutePosition + toggleBtn.AbsoluteSize / 2

    TweenService:Create(
        uiScale,
        TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
        { Scale = 0.9 }
    ):Play()

    local conn
    conn = input.Changed:Connect(function()
        if input.UserInputState ~= Enum.UserInputState.End then return end

        dragging = false
        conn:Disconnect()

        if toggleBtn and toggleBtn.Parent then
            TweenService:Create(
                uiScale,
                TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
                { Scale = 1 }
            ):Play()
        end

        if not moved then
            setWindowVisible(not isWindowVisible)
        end
    end)
end)

UserInputService.InputChanged:Connect(function(input)
    if not dragging then return end
    if input.UserInputType ~= Enum.UserInputType.MouseMovement
        and input.UserInputType ~= Enum.UserInputType.Touch
    then
        return
    end
    if not toggleBtn or not toggleBtn.Parent then return end

    local current = Vector2.new(input.Position.X, input.Position.Y)
    local delta   = current - dragStart
    if math.abs(delta.X) > 8 or math.abs(delta.Y) > 8 then
        moved = true
    end

    local cam = Workspace.CurrentCamera
    local vp  = cam and cam.ViewportSize or Vector2.new(1280, 720)
    local half = toggleBtn.AbsoluteSize / 2

    local target = startCenter + delta
    target = Vector2.new(
        math.clamp(target.X, half.X + 4, vp.X - half.X - 4),
        math.clamp(target.Y, half.Y + 4, vp.Y - half.Y - 4)
    )

    toggleBtn.Position = UDim2.fromOffset(target.X, target.Y)
end)

toggleBtn.MouseEnter:Connect(function()
    if dragging or not toggleBtn or not toggleBtn.Parent then return end
    TweenService:Create(
        uiScale,
        TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
        { Scale = 1.12 }
    ):Play()
end)

toggleBtn.MouseLeave:Connect(function()
    if dragging or not toggleBtn or not toggleBtn.Parent then return end
    TweenService:Create(
        uiScale,
        TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
        { Scale = 1 }
    ):Play()
end)

applyButtonState()

--=====================================================================
-- TABS
--=====================================================================
local Tabs = {
    Modes     = Window:AddTab({ Title = "Modes",     Icon = "zap" }),
    Selective = Window:AddTab({ Title = "Selective", Icon = "settings" }),
    Status    = Window:AddTab({ Title = "Status",    Icon = "activity" }),
    About     = Window:AddTab({ Title = "About",     Icon = "info" }),
}

--=====================================================================
-- MODES TAB
--=====================================================================
Tabs.Modes:AddParagraph({
    Title   = "Performance Modes",
    Content = "Pick a preset. Use Restore to undo every change.",
})

Tabs.Modes:AddButton({
    Title       = "Balanced",
    Description = "Removes heavy FX only. Keeps textures and materials.",
    Callback    = function() applyPreset("balanced") end,
})

Tabs.Modes:AddButton({
    Title       = "Aggressive",
    Description = "Maximum performance: textures, shadows, terrain, water and post-FX removed.",
    Callback    = function() applyPreset("aggressive") end,
})

Tabs.Modes:AddButton({
    Title       = "PvP Clarity",
    Description = "Clears other players' FX and accessories. Your character stays visible.",
    Callback    = function() applyPreset("pvp") end,
})

Tabs.Modes:AddButton({
    Title       = "Restore",
    Description = "Restores every modified property to its original value.",
    Callback    = function() applyPreset("restore") end,
})

--=====================================================================
-- SELECTIVE TAB
--=====================================================================
currentOpts = newOptions()

local function addToggle(title, desc, key, default)
    local toggle = Tabs.Selective:AddToggle({
        Title       = title,
        Description = desc,
        Default     = default,
        Callback    = function(v)
            if suppressToggleCallbacks then return end
            if not currentOpts then currentOpts = newOptions() end
            currentOpts[key] = v
            reapplyCustom()
        end,
    })
    toggleRefs[key] = toggle
end

Tabs.Selective:AddParagraph({
    Title   = "Effects",
    Content = "Visual effect cleanup.",
})

addToggle("Particles & FX", "ParticleEmitter, Smoke, Fire, Trail, Beam, Explosion", "particles", currentOpts.particles)
addToggle("Textures & Decals", "Hide all decals and textures", "textures", currentOpts.textures)
addToggle("Mesh Textures", "Clear MeshPart TextureID", "meshTextures", currentOpts.meshTextures)
addToggle("Dynamic Lights", "Disable PointLight, SpotLight, SurfaceLight", "lights", currentOpts.lights)
addToggle("SurfaceGui", "Disable SurfaceGui rendering", "surfaceGuis", currentOpts.surfaceGuis)

Tabs.Selective:AddParagraph({
    Title   = "World",
    Content = "Environment and lighting cleanup.",
})

addToggle("Materials & Shadows", "SmoothPlastic, no reflectance, no shadows", "materials", currentOpts.materials)
addToggle("Lighting", "Disable global shadows, fog and environment scale", "lighting", currentOpts.lighting)
addToggle("Post-Processing", "Disable Blur, Bloom, DOF, SunRays, ColorCorrection", "postFX", currentOpts.postFX)
addToggle("Atmosphere", "Remove atmospheric density, haze and glare", "atmosphere", currentOpts.atmosphere)
addToggle("Terrain Detail", "Disable terrain decoration and grass", "terrain", currentOpts.terrain)
addToggle("Water", "Freeze waves and remove water reflection", "water", currentOpts.water)
addToggle("Clouds", "Disable terrain clouds", "clouds", currentOpts.clouds)

Tabs.Selective:AddParagraph({
    Title   = "Character & Network",
    Content = "Player and animation optimization.",
})

addToggle("Other Players' Accessories", "PvP: hide other players' accessories", "otherAccessories", currentOpts.otherAccessories)
addToggle("Character FX", "Clean effects on characters", "characterFX", currentOpts.characterFX)
addToggle("Skip Local Character", "Keep your own character's visuals", "skipLocalCharacter", currentOpts.skipLocalCharacter)
addToggle("Realtime Cleanup", "Clean newly spawned effects automatically", "realtime", currentOpts.realtime)
addToggle("Force Quality Level 1", "Force Roblox lowest render quality", "qualityLevel", currentOpts.qualityLevel)
addToggle("Animator Throttling", "Reduce client animation physics cost", "animatorThrottling", currentOpts.animatorThrottling)

--=====================================================================
-- STATUS TAB
--=====================================================================
statusLabel = Tabs.Status:AddParagraph({
    Title   = "Status",
    Content = "Mode: none   |   Optimized objects: 0",
})

statsLabel = Tabs.Status:AddParagraph({
    Title   = "Optimization",
    Content = "No optimization active",
})

Tabs.Status:AddButton({
    Title       = "Re-scan Workspace",
    Description = "Run a full optimization scan again.",
    Callback    = function()
        if currentOpts then
            scanWorkspace(currentOpts)
            updateStatus()
            notify("VANTA", "Workspace re-scanned.")
        else
            notify("VANTA", "No optimization active.")
        end
    end,
})

Tabs.Status:AddButton({
    Title       = "Restore All",
    Description = "Undo every change and disconnect realtime cleanup.",
    Callback    = function() applyPreset("restore") end,
})

--=====================================================================
-- ABOUT TAB
--=====================================================================
Tabs.About:AddParagraph({
    Title   = "VANTA | Blox Fruits Lag Killer",
    Content = "Built for Delta Executor (PC + Mobile).\n"
        .. "Tuned for Blox Fruits: Sea 3 effects, fruit auras, awakening FX, "
        .. "Castle on the Sea, Haunted Castle and Kitsune island particles.\n\n"
        .. "All changes are client-side only. No server modification. "
        .. "Use Restore to return everything to its original state.",
})

Tabs.About:AddParagraph({
    Title   = "Controls",
    Content = "Tap the floating VANTA button to hide or restore this interface.\n"
        .. "Drag the floating button anywhere on screen.",
})

Tabs.About:AddParagraph({
    Title   = "Note on Fluent source",
    Content = "The UI library is fetched once and cached to 'vanta_fluent.lua'. "
        .. "The SHA256 of the loaded source is printed to the console so you can "
        .. "detect any change between runs. For maximum safety, pin FLUENT_URL "
        .. "to a specific release tag or inline the source.",
})

--=====================================================================
-- INIT
--=====================================================================
updateStatus()
task.delay(0.4, function()
    notify("VANTA", "Ready. Choose a mode or tap the floating button.")
end)
