-- Growblox FULL SUITE by Fines
-- Executor Required | Client-Side

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local VirtualInputManager = game:GetService("VirtualInputManager")
local TweenService = game:GetService("TweenService")
local CoreGui = game:GetService("CoreGui")

local LocalPlayer = Players.LocalPlayer
local Mouse = LocalPlayer:GetMouse()
local Camera = workspace.CurrentCamera

-- ==================== CONFIG ====================
local Config = {
    AutoFarm = true,
    AutoHarvest = true,
    AutoPlant = true,
    AutoPunch = true,
    AutoCollect = true,
    AutoClear = false,
    Noclip = false,
    Fly = false,
    ESP = true,
    ESPTree = true,
    ESPBlock = true,
    WalkSpeed = 32,
    FlySpeed = 55,
    FarmDelay = 0.12,
    HarvestRange = 14,
    PlantRange = 12,
    CollectRange = 18,
    ClearRange = 25,
}

-- ==================== STATE ====================
local Character, Humanoid, RootPart
local farming = false
local flying = false
local bodyVelocity, bodyGyro
local ESPFolder = Instance.new("Folder")
ESPFolder.Name = "FinesESP"
ESPFolder.Parent = CoreGui

-- ==================== UTILS ====================
local function refreshChar()
    Character = LocalPlayer.Character or LocalPlayer.CharacterAdded:Wait()
    Humanoid = Character:WaitForChild("Humanoid")
    RootPart = Character:WaitForChild("HumanoidRootPart")
    return RootPart
end

refreshChar()
LocalPlayer.CharacterAdded:Connect(function()
    task.wait(0.5)
    refreshChar()
    if Config.Noclip then startNoclip() end
    if Config.Fly then startFly() end
end)

local function punch()
    pcall(function()
        VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.F, false, game)
        task.wait(0.04)
        VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.F, false, game)
    end)
    pcall(function()
        VirtualInputManager:SendMouseButtonEvent(Mouse.X, Mouse.Y, 0, true, game, 1)
        task.wait(0.03)
        VirtualInputManager:SendMouseButtonEvent(Mouse.X, Mouse.Y, 0, false, game, 1)
    end)
end

local function tp(pos)
    local root = refreshChar()
    if root then
        root.CFrame = CFrame.new(pos + Vector3.new(0, 3.2, 0))
    end
end

local function isTree(obj)
    local n = string.lower(obj.Name)
    return n:find("tree") or n:find("plant") or n:find("crop") or n:find("bush")
end

local function isBlock(obj)
    local n = string.lower(obj.Name)
    return n:find("dirt") or n:find("rock") or n:find("wood") or n:find("grass") 
        or n:find("block") or n:find("stone") or n:find("sand") or n:find("lava")
end

local function isCollectable(obj)
    local n = string.lower(obj.Name)
    return n:find("gem") or n:find("seed") or n:find("drop") or n:find("item") 
        or n:find("coin") or n:find("orb")
end

-- ==================== ESP ====================
local function clearESP()
    ESPFolder:ClearAllChildren()
end

local function createESP(part, color, text)
    if not part or not part:IsA("BasePart") then return end
    local bill = Instance.new("BillboardGui")
    bill.Adornee = part
    bill.Size = UDim2.new(0, 100, 0, 40)
    bill.StudsOffset = Vector3.new(0, 2.5, 0)
    bill.AlwaysOnTop = true
    bill.Parent = ESPFolder

    local label = Instance.new("TextLabel")
    label.Size = UDim2.new(1, 0, 1, 0)
    label.BackgroundTransparency = 1
    label.Text = text
    label.TextColor3 = color
    label.TextStrokeTransparency = 0.4
    label.Font = Enum.Font.GothamBold
    label.TextSize = 12
    label.Parent = bill

    local box = Instance.new("BoxHandleAdornment")
    box.Adornee = part
    box.AlwaysOnTop = true
    box.ZIndex = 5
    box.Size = part.Size + Vector3.new(0.15, 0.15, 0.15)
    box.Transparency = 0.55
    box.Color3 = color
    box.Parent = ESPFolder
end

local function updateESP()
    clearESP()
    if not Config.ESP then return end
    local root = refreshChar()
    if not root then return end

    for _, obj in ipairs(workspace:GetDescendants()) do
        local part = obj:IsA("BasePart") and obj or (obj:IsA("Model") and obj:FindFirstChildWhichIsA("BasePart"))
        if part and (part.Position - root.Position).Magnitude < 80 then
            if Config.ESPTree and isTree(obj) then
                createESP(part, Color3.fromRGB(0, 255, 100), "TREE")
            elseif Config.ESPBlock and isBlock(obj) then
                createESP(part, Color3.fromRGB(255, 170, 0), "BLOCK")
            end
        end
    end
end

-- ==================== NOCLIP ====================
local noclipConn
local function startNoclip()
    if noclipConn then noclipConn:Disconnect() end
    noclipConn = RunService.Stepped:Connect(function()
        if not Config.Noclip then return end
        local char = LocalPlayer.Character
        if char then
            for _, part in ipairs(char:GetDescendants()) do
                if part:IsA("BasePart") then
                    part.CanCollide = false
                end
            end
        end
    end)
end

local function stopNoclip()
    if noclipConn then noclipConn:Disconnect() noclipConn = nil end
end

-- ==================== FLY ====================
local function startFly()
    local root = refreshChar()
    if not root then return end
    flying = true

    bodyVelocity = Instance.new("BodyVelocity")
    bodyVelocity.MaxForce = Vector3.new(9e9, 9e9, 9e9)
    bodyVelocity.Velocity = Vector3.zero
    bodyVelocity.Parent = root

    bodyGyro = Instance.new("BodyGyro")
    bodyGyro.MaxTorque = Vector3.new(9e9, 9e9, 9e9)
    bodyGyro.P = 9e4
    bodyGyro.Parent = root

    RunService:BindToRenderStep("FinesFly", Enum.RenderPriority.Camera.Value, function()
        if not flying or not Config.Fly then return end
        local camCF = Camera.CFrame
        local move = Vector3.zero
        if UserInputService:IsKeyDown(Enum.KeyCode.W) then move = move + camCF.LookVector end
        if UserInputService:IsKeyDown(Enum.KeyCode.S) then move = move - camCF.LookVector end
        if UserInputService:IsKeyDown(Enum.KeyCode.A) then move = move - camCF.RightVector end
        if UserInputService:IsKeyDown(Enum.KeyCode.D) then move = move + camCF.RightVector end
        if UserInputService:IsKeyDown(Enum.KeyCode.Space) then move = move + Vector3.new(0, 1, 0) end
        if UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) then move = move - Vector3.new(0, 1, 0) end

        if bodyVelocity then
            bodyVelocity.Velocity = move.Magnitude > 0 and move.Unit * Config.FlySpeed or Vector3.zero
        end
        if bodyGyro then
            bodyGyro.CFrame = camCF
        end
    end)
end

local function stopFly()
    flying = false
    RunService:UnbindFromRenderStep("FinesFly")
    if bodyVelocity then bodyVelocity:Destroy() bodyVelocity = nil end
    if bodyGyro then bodyGyro:Destroy() bodyGyro = nil end
end

-- ==================== FARM LOGIC ====================
local function getNearby(filterFn, range)
    local list = {}
    local root = refreshChar()
    if not root then return list end
    for _, obj in ipairs(workspace:GetDescendants()) do
        local part = obj:IsA("BasePart") and obj or (obj:IsA("Model") and obj:FindFirstChildWhichIsA("BasePart"))
        if part and filterFn(obj) then
            local dist = (part.Position - root.Position).Magnitude
            if dist <= range and dist > 1.2 then
                table.insert(list, {part = part, dist = dist, obj = obj})
            end
        end
    end
    table.sort(list, function(a, b) return a.dist < b.dist end)
    return list
end

local function farmLoop()
    while farming do
        task.wait(Config.FarmDelay)
        if not Config.AutoFarm then continue end
        local root = refreshChar()
        if not root then continue end

        -- 1. Auto Collect
        if Config.AutoCollect then
            local items = getNearby(isCollectable, Config.CollectRange)
            if #items > 0 then
                tp(items[1].part.Position)
                task.wait(0.06)
                continue
            end
        end

        -- 2. Auto Harvest Tree
        if Config.AutoHarvest then
            local trees = getNearby(isTree, Config.HarvestRange)
            if #trees > 0 then
                tp(trees[1].part.Position)
                task.wait(0.07)
                punch()
                continue
            end
        end

        -- 3. Auto Punch / Break
        if Config.AutoPunch then
            local blocks = getNearby(isBlock, Config.HarvestRange)
            if #blocks > 0 then
                tp(blocks[1].part.Position)
                task.wait(0.07)
                punch()
                continue
            end
        end

        -- 4. Auto Clear (lebih agresif)
        if Config.AutoClear then
            local anything = getNearby(function(o) return isTree(o) or isBlock(o) end, Config.ClearRange)
            if #anything > 0 then
                tp(anything[1].part.Position)
                task.wait(0.05)
                punch()
            end
        end
    end
end

-- ==================== GUI ====================
local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "FinesGrowbloxFull"
ScreenGui.ResetOnSpawn = false
ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
ScreenGui.Parent = CoreGui

local Main = Instance.new("Frame")
Main.Size = UDim2.new(0, 240, 0, 420)
Main.Position = UDim2.new(0, 15, 0.25, 0)
Main.BackgroundColor3 = Color3.fromRGB(16, 16, 20)
Main.BorderSizePixel = 0
Main.Active = true
Main.Draggable = true
Main.Parent = ScreenGui

Instance.new("UICorner", Main).CornerRadius = UDim.new(0, 10)

local Title = Instance.new("TextLabel")
Title.Size = UDim2.new(1, 0, 0, 36)
Title.BackgroundColor3 = Color3.fromRGB(25, 25, 32)
Title.Text = "FINES | GROWBLOX FULL"
Title.TextColor3 = Color3.fromRGB(0, 255, 150)
Title.Font = Enum.Font.GothamBold
Title.TextSize = 14
Title.Parent = Main
Instance.new("UICorner", Title).CornerRadius = UDim.new(0, 10)

local function makeToggle(text, y, default, callback)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(0.9, 0, 0, 28)
    btn.Position = UDim2.new(0.05, 0, 0, y)
    btn.BackgroundColor3 = default and Color3.fromRGB(0, 170, 90) or Color3.fromRGB(45, 45, 55)
    btn.Text = text .. (default and "  [ON]" or "  [OFF]")
    btn.TextColor3 = Color3.new(1, 1, 1)
    btn.Font = Enum.Font.Gotham
    btn.TextSize = 12
    btn.Parent = Main
    Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 6)

    local state = default
    btn.MouseButton1Click:Connect(function()
        state = not state
        btn.BackgroundColor3 = state and Color3.fromRGB(0, 170, 90) or Color3.fromRGB(45, 45, 55)
        btn.Text = text .. (state and "  [ON]" or "  [OFF]")
        callback(state)
    end)
end

-- Toggles
makeToggle("Auto Farm", 45, true, function(v)
    Config.AutoFarm = v
    farming = v
    if v then task.spawn(farmLoop) end
end)

makeToggle("Auto Harvest", 78, true, function(v) Config.AutoHarvest = v end)
makeToggle("Auto Punch", 111, true, function(v) Config.AutoPunch = v end)
makeToggle("Auto Collect", 144, true, function(v) Config.AutoCollect = v end)
makeToggle("Auto Clear World", 177, false, function(v) Config.AutoClear = v end)
makeToggle("ESP Tree + Block", 210, true, function(v)
    Config.ESP = v
    if not v then clearESP() end
end)
makeToggle("Noclip", 243, false, function(v)
    Config.Noclip = v
    if v then startNoclip() else stopNoclip() end
end)
makeToggle("Fly (WASD + Space)", 276, false, function(v)
    Config.Fly = v
    if v then startFly() else stopFly() end
end)

-- Speed label
local SpeedLabel = Instance.new("TextLabel")
SpeedLabel.Size = UDim2.new(0.9, 0, 0, 22)
SpeedLabel.Position = UDim2.new(0.05, 0, 0, 315)
SpeedLabel.BackgroundTransparency = 1
SpeedLabel.Text = "WalkSpeed: " .. Config.WalkSpeed .. " | Fly: " .. Config.FlySpeed
SpeedLabel.TextColor3 = Color3.fromRGB(160, 160, 160)
SpeedLabel.Font = Enum.Font.Gotham
SpeedLabel.TextSize = 11
SpeedLabel.Parent = Main

local Info = Instance.new("TextLabel")
Info.Size = UDim2.new(0.9, 0, 0, 40)
Info.Position = UDim2.new(0.05, 0, 0, 345)
Info.BackgroundTransparency = 1
Info.Text = "Drag GUI • Prioritas: Collect > Harvest > Punch\nESP update tiap 2 detik"
Info.TextColor3 = Color3.fromRGB(120, 120, 130)
Info.Font = Enum.Font.Gotham
Info.TextSize = 10
Info.TextWrapped = true
Info.Parent = Main

-- ==================== LOOPS ====================
-- WalkSpeed
task.spawn(function()
    while task.wait(1) do
        pcall(function()
            local hum = refreshChar() and Humanoid
            if hum and not Config.Fly then
                hum.WalkSpeed = Config.WalkSpeed
            end
        end)
    end
end)

-- ESP Update
task.spawn(function()
    while task.wait(2) do
        if Config.ESP then
            pcall(updateESP)
        end
    end
end)

-- Start Farm
farming = Config.AutoFarm
if farming then
    task.spawn(farmLoop)
end

print("[Fines] Growblox FULL SUITE loaded.")
print("Fitur: AutoFarm | Harvest | Punch | Collect | Clear | ESP | Noclip | Fly")
