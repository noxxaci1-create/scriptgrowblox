-- Growblox FULL SUITE + PROXY MENU by Fines
-- Compatible: Delta (Recommended), Krnl, Fluxus, Solara, dll

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local VirtualInputManager = game:GetService("VirtualInputManager")
local CoreGui = game:GetService("CoreGui")
local TweenService = game:GetService("TweenService")

local LocalPlayer = Players.LocalPlayer
local Mouse = LocalPlayer:GetMouse()
local Camera = workspace.CurrentCamera

-- ==================== CONFIG ====================
local Config = {
    AutoFarm = true,
    AutoHarvest = true,
    AutoPlant = false,
    AutoPunch = true,
    AutoCollect = true,
    AutoClear = false,
    Noclip = false,
    Fly = false,
    ESP = true,
    WalkSpeed = 32,
    FlySpeed = 55,
    FarmDelay = 0.12,
    HarvestRange = 14,
    CollectRange = 18,
    ClearRange = 25,
    CurrentProxy = "None", -- BJ / CSN / Reme / Leme / BTK
}

-- ==================== STATE ====================
local Character, Humanoid, RootPart
local farming = false
local flying = false
local bodyVelocity, bodyGyro
local ESPFolder = Instance.new("Folder")
ESPFolder.Name = "FinesESP"
ESPFolder.Parent = CoreGui

local function refreshChar()
    Character = LocalPlayer.Character or LocalPlayer.CharacterAdded:Wait()
    Humanoid = Character:WaitForChild("Humanoid")
    RootPart = Character:WaitForChild("HumanoidRootPart")
    return RootPart
end
refreshChar()
LocalPlayer.CharacterAdded:Connect(function()
    task.wait(0.6)
    refreshChar()
    if Config.Noclip then startNoclip() end
    if Config.Fly then startFly() end
end)

-- ==================== UTILS ====================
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
        or n:find("block") or n:find("stone") or n:find("sand")
end

local function isCollectable(obj)
    local n = string.lower(obj.Name)
    return n:find("gem") or n:find("seed") or n:find("drop") or n:find("item") or n:find("orb")
end

-- ==================== ESP ====================
local function clearESP()
    ESPFolder:ClearAllChildren()
end

local function createESP(part, color, text)
    if not part or not part:IsA("BasePart") then return end
    local bill = Instance.new("BillboardGui")
    bill.Adornee = part
    bill.Size = UDim2.new(0, 90, 0, 28)
    bill.StudsOffset = Vector3.new(0, 2.4, 0)
    bill.AlwaysOnTop = true
    bill.Parent = ESPFolder

    local label = Instance.new("TextLabel")
    label.Size = UDim2.new(1, 0, 1, 0)
    label.BackgroundTransparency = 1
    label.Text = text
    label.TextColor3 = color
    label.TextStrokeTransparency = 0.35
    label.Font = Enum.Font.GothamBold
    label.TextSize = 11
    label.Parent = bill
end

local function updateESP()
    clearESP()
    if not Config.ESP then return end
    local root = refreshChar()
    if not root then return end
    for _, obj in ipairs(workspace:GetDescendants()) do
        local part = obj:IsA("BasePart") and obj or (obj:IsA("Model") and obj:FindFirstChildWhichIsA("BasePart"))
        if part and (part.Position - root.Position).Magnitude < 75 then
            if isTree(obj) then
                createESP(part, Color3.fromRGB(0, 255, 120), "TREE")
            elseif isBlock(obj) then
                createESP(part, Color3.fromRGB(255, 170, 40), "BLOCK")
            end
        end
    end
end

-- ==================== NOCLIP & FLY ====================
local noclipConn
function startNoclip()
    if noclipConn then noclipConn:Disconnect() end
    noclipConn = RunService.Stepped:Connect(function()
        if not Config.Noclip then return end
        local char = LocalPlayer.Character
        if char then
            for _, p in ipairs(char:GetDescendants()) do
                if p:IsA("BasePart") then p.CanCollide = false end
            end
        end
    end)
end

function stopNoclip()
    if noclipConn then noclipConn:Disconnect() noclipConn = nil end
end

function startFly()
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
        local cam = Camera.CFrame
        local move = Vector3.zero
        if UserInputService:IsKeyDown(Enum.KeyCode.W) then move = move + cam.LookVector end
        if UserInputService:IsKeyDown(Enum.KeyCode.S) then move = move - cam.LookVector end
        if UserInputService:IsKeyDown(Enum.KeyCode.A) then move = move - cam.RightVector end
        if UserInputService:IsKeyDown(Enum.KeyCode.D) then move = move + cam.RightVector end
        if UserInputService:IsKeyDown(Enum.KeyCode.Space) then move = move + Vector3.new(0,1,0) end
        if UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) then move = move - Vector3.new(0,1,0) end
        if bodyVelocity then
            bodyVelocity.Velocity = move.Magnitude > 0 and move.Unit * Config.FlySpeed or Vector3.zero
        end
        if bodyGyro then bodyGyro.CFrame = cam end
    end)
end

function stopFly()
    flying = false
    pcall(function() RunService:UnbindFromRenderStep("FinesFly") end)
    if bodyVelocity then bodyVelocity:Destroy() bodyVelocity = nil end
    if bodyGyro then bodyGyro:Destroy() bodyGyro = nil end
end

-- ==================== FARM ====================
local function getNearby(filterFn, range)
    local list = {}
    local root = refreshChar()
    if not root then return list end
    for _, obj in ipairs(workspace:GetDescendants()) do
        local part = obj:IsA("BasePart") and obj or (obj:IsA("Model") and obj:FindFirstChildWhichIsA("BasePart"))
        if part and filterFn(obj) then
            local dist = (part.Position - root.Position).Magnitude
            if dist <= range and dist > 1.3 then
                table.insert(list, {part = part, dist = dist})
            end
        end
    end
    table.sort(list, function(a,b) return a.dist < b.dist end)
    return list
end

local function farmLoop()
    while farming do
        task.wait(Config.FarmDelay)
        if not Config.AutoFarm then continue end
        local root = refreshChar()
        if not root then continue end

        if Config.AutoCollect then
            local items = getNearby(isCollectable, Config.CollectRange)
            if #items > 0 then
                tp(items[1].part.Position)
                task.wait(0.05)
                continue
            end
        end

        if Config.AutoHarvest then
            local trees = getNearby(isTree, Config.HarvestRange)
            if #trees > 0 then
                tp(trees[1].part.Position)
                task.wait(0.06)
                punch()
                continue
            end
        end

        if Config.AutoPunch then
            local blocks = getNearby(isBlock, Config.HarvestRange)
            if #blocks > 0 then
                tp(blocks[1].part.Position)
                task.wait(0.06)
                punch()
                continue
            end
        end

        if Config.AutoClear then
            local all = getNearby(function(o) return isTree(o) or isBlock(o) end, Config.ClearRange)
            if #all > 0 then
                tp(all[1].part.Position)
                task.wait(0.05)
                punch()
            end
        end
    end
end

-- ==================== GUI ====================
local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "FinesGrowbloxProxy"
ScreenGui.ResetOnSpawn = false
ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
ScreenGui.Parent = CoreGui

local Main = Instance.new("Frame")
Main.Size = UDim2.new(0, 260, 0, 480)
Main.Position = UDim2.new(0, 12, 0.22, 0)
Main.BackgroundColor3 = Color3.fromRGB(14, 14, 18)
Main.BorderSizePixel = 0
Main.Active = true
Main.Draggable = true
Main.Parent = ScreenGui
Instance.new("UICorner", Main).CornerRadius = UDim.new(0, 10)

-- Title
local Title = Instance.new("TextLabel")
Title.Size = UDim2.new(1, 0, 0, 34)
Title.BackgroundColor3 = Color3.fromRGB(22, 22, 28)
Title.Text = "FINES | GROWBLOX + PROXY"
Title.TextColor3 = Color3.fromRGB(0, 255, 150)
Title.Font = Enum.Font.GothamBold
Title.TextSize = 13
Title.Parent = Main
Instance.new("UICorner", Title).CornerRadius = UDim.new(0, 10)

-- Tabs
local TabFarm = Instance.new("TextButton")
TabFarm.Size = UDim2.new(0.5, -4, 0, 26)
TabFarm.Position = UDim2.new(0, 4, 0, 38)
TabFarm.BackgroundColor3 = Color3.fromRGB(0, 140, 80)
TabFarm.Text = "FARM"
TabFarm.TextColor3 = Color3.new(1,1,1)
TabFarm.Font = Enum.Font.GothamBold
TabFarm.TextSize = 12
TabFarm.Parent = Main
Instance.new("UICorner", TabFarm).CornerRadius = UDim.new(0, 6)

local TabProxy = Instance.new("TextButton")
TabProxy.Size = UDim2.new(0.5, -4, 0, 26)
TabProxy.Position = UDim2.new(0.5, 0, 0, 38)
TabProxy.BackgroundColor3 = Color3.fromRGB(40, 40, 50)
TabProxy.Text = "PROXY"
TabProxy.TextColor3 = Color3.new(1,1,1)
TabProxy.Font = Enum.Font.GothamBold
TabProxy.TextSize = 12
TabProxy.Parent = Main
Instance.new("UICorner", TabProxy).CornerRadius = UDim.new(0, 6)

-- Containers
local FarmFrame = Instance.new("Frame")
FarmFrame.Size = UDim2.new(1, -8, 1, -70)
FarmFrame.Position = UDim2.new(0, 4, 0, 68)
FarmFrame.BackgroundTransparency = 1
FarmFrame.Parent = Main

local ProxyFrame = Instance.new("Frame")
ProxyFrame.Size = UDim2.new(1, -8, 1, -70)
ProxyFrame.Position = UDim2.new(0, 4, 0, 68)
ProxyFrame.BackgroundTransparency = 1
ProxyFrame.Visible = false
ProxyFrame.Parent = Main

-- Toggle helper
local function makeToggle(parent, text, y, default, callback)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, 0, 0, 27)
    btn.Position = UDim2.new(0, 0, 0, y)
    btn.BackgroundColor3 = default and Color3.fromRGB(0, 160, 85) or Color3.fromRGB(42, 42, 52)
    btn.Text = text .. (default and "  [ON]" or "  [OFF]")
    btn.TextColor3 = Color3.new(1,1,1)
    btn.Font = Enum.Font.Gotham
    btn.TextSize = 12
    btn.Parent = parent
    Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 6)

    local state = default
    btn.MouseButton1Click:Connect(function()
        state = not state
        btn.BackgroundColor3 = state and Color3.fromRGB(0, 160, 85) or Color3.fromRGB(42, 42, 52)
        btn.Text = text .. (state and "  [ON]" or "  [OFF]")
        callback(state)
    end)
end

-- Farm Toggles
makeToggle(FarmFrame, "Auto Farm", 0, true, function(v)
    Config.AutoFarm = v
    farming = v
    if v then task.spawn(farmLoop) end
end)
makeToggle(FarmFrame, "Auto Harvest", 32, true, function(v) Config.AutoHarvest = v end)
makeToggle(FarmFrame, "Auto Punch", 64, true, function(v) Config.AutoPunch = v end)
makeToggle(FarmFrame, "Auto Collect", 96, true, function(v) Config.AutoCollect = v end)
makeToggle(FarmFrame, "Auto Clear", 128, false, function(v) Config.AutoClear = v end)
makeToggle(FarmFrame, "ESP", 160, true, function(v)
    Config.ESP = v
    if not v then clearESP() end
end)
makeToggle(FarmFrame, "Noclip", 192, false, function(v)
    Config.Noclip = v
    if v then startNoclip() else stopNoclip() end
end)
makeToggle(FarmFrame, "Fly (WASD)", 224, false, function(v)
    Config.Fly = v
    if v then startFly() else stopFly() end
end)

local StatusLabel = Instance.new("TextLabel")
StatusLabel.Size = UDim2.new(1, 0, 0, 40)
StatusLabel.Position = UDim2.new(0, 0, 0, 265)
StatusLabel.BackgroundTransparency = 1
StatusLabel.Text = "Proxy Aktif: None\nDrag GUI untuk pindah posisi"
StatusLabel.TextColor3 = Color3.fromRGB(140, 140, 150)
StatusLabel.Font = Enum.Font.Gotham
StatusLabel.TextSize = 11
StatusLabel.TextWrapped = true
StatusLabel.Parent = FarmFrame

-- ==================== PROXY TAB ====================
local ProxyTitle = Instance.new("TextLabel")
ProxyTitle.Size = UDim2.new(1, 0, 0, 24)
ProxyTitle.BackgroundTransparency = 1
ProxyTitle.Text = "SELECT PROXY"
ProxyTitle.TextColor3 = Color3.fromRGB(0, 220, 140)
ProxyTitle.Font = Enum.Font.GothamBold
ProxyTitle.TextSize = 13
ProxyTitle.Parent = ProxyFrame

local ProxyList = {"BJ", "CSN", "Reme", "Leme", "BTK"}
local ProxyColors = {
    BJ = Color3.fromRGB(0, 140, 255),
    CSN = Color3.fromRGB(255, 80, 80),
    Reme = Color3.fromRGB(180, 80, 255),
    Leme = Color3.fromRGB(255, 180, 40),
    BTK = Color3.fromRGB(40, 200, 120),
}

local function setProxy(name)
    Config.CurrentProxy = name
    StatusLabel.Text = "Proxy Aktif: " .. name .. "\nDrag GUI untuk pindah posisi"
    -- Visual feedback
    for _, child in ipairs(ProxyFrame:GetChildren()) do
        if child:IsA("TextButton") and child.Name:find("ProxyBtn_") then
            local pname = child.Name:gsub("ProxyBtn_", "")
            if pname == name then
                child.BackgroundColor3 = ProxyColors[name] or Color3.fromRGB(0, 160, 85)
            else
                child.BackgroundColor3 = Color3.fromRGB(42, 42, 52)
            end
        end
    end
    print("[Fines] Proxy set to:", name)
end

for i, name in ipairs(ProxyList) do
    local btn = Instance.new("TextButton")
    btn.Name = "ProxyBtn_" .. name
    btn.Size = UDim2.new(1, 0, 0, 34)
    btn.Position = UDim2.new(0, 0, 0, 30 + (i-1)*40)
    btn.BackgroundColor3 = Color3.fromRGB(42, 42, 52)
    btn.Text = name
    btn.TextColor3 = Color3.new(1,1,1)
    btn.Font = Enum.Font.GothamBold
    btn.TextSize = 14
    btn.Parent = ProxyFrame
    Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 7)

    btn.MouseButton1Click:Connect(function()
        setProxy(name)
    end)
end

local ProxyInfo = Instance.new("TextLabel")
ProxyInfo.Size = UDim2.new(1, 0, 0, 50)
ProxyInfo.Position = UDim2.new(0, 0, 0, 240)
ProxyInfo.BackgroundTransparency = 1
ProxyInfo.Text = "Pilih proxy yang Bos pakai.\nStatus akan muncul di tab Farm.\n(Client-side label + quick switch)"
ProxyInfo.TextColor3 = Color3.fromRGB(130, 130, 140)
ProxyInfo.Font = Enum.Font.Gotham
ProxyInfo.TextSize = 11
ProxyInfo.TextWrapped = true
ProxyInfo.Parent = ProxyFrame

-- Tab Switching
TabFarm.MouseButton1Click:Connect(function()
    FarmFrame.Visible = true
    ProxyFrame.Visible = false
    TabFarm.BackgroundColor3 = Color3.fromRGB(0, 140, 80)
    TabProxy.BackgroundColor3 = Color3.fromRGB(40, 40, 50)
end)

TabProxy.MouseButton1Click:Connect(function()
    FarmFrame.Visible = false
    ProxyFrame.Visible = true
    TabFarm.BackgroundColor3 = Color3.fromRGB(40, 40, 50)
    TabProxy.BackgroundColor3 = Color3.fromRGB(0, 140, 80)
end)

-- ==================== LOOPS ====================
task.spawn(function()
    while task.wait(1.2) do
        pcall(function()
            local hum = refreshChar() and Humanoid
            if hum and not Config.Fly then
                hum.WalkSpeed = Config.WalkSpeed
            end
        end)
    end
end)

task.spawn(function()
    while task.wait(2.2) do
        if Config.ESP then pcall(updateESP) end
    end
end)

farming = Config.AutoFarm
if farming then task.spawn(farmLoop) end

print("[Fines] Growblox FULL + PROXY MENU loaded")
print("Proxy tersedia: BJ | CSN | Reme | Leme | BTK")
