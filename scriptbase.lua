--[[
    Fines | GrowBlox AutoFarm — DELTA MOBILE COMPAT
    Gak pakai getgc / debug.getconstants
    Pakai remote langsung + fallback
--]]

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local LP = Players.LocalPlayer
local PG = LP:WaitForChild("PlayerGui")
local VIM = game:GetService("VirtualInputManager")
local UIS = game:GetService("UserInputService")

local function log(msg)
    print("[Fines] " .. tostring(msg))
end
log("=== BOOT ===")
log("Executor: " .. tostring(identifyexecutor and identifyexecutor() or "?"))

-- ============ STEP 1: CEK GAME ============
local okShared, Shared = pcall(function()
    return RS:WaitForChild("Shared", 5)
end)

if not okShared or not Shared then
    warn("[Fines] Shared tidak ada. Pastikan sudah masuk WORLD GrowBlox (bukan lobby).")
    -- tetap bikin GUI biar keliatan script jalan
    local g = Instance.new("ScreenGui", PG)
    g.Name = "FinesFail"
    local f = Instance.new("Frame", g)
    f.Size = UDim2.new(0, 300, 0, 80)
    f.Position = UDim2.new(0.5, -150, 0, 80)
    f.BackgroundColor3 = Color3.fromRGB(30, 30, 40)
    local l = Instance.new("TextLabel", f)
    l.Size = UDim2.new(1, -10, 1, -10)
    l.Position = UDim2.new(0, 5, 0, 5)
    l.BackgroundTransparency = 1
    l.TextColor3 = Color3.fromRGB(255, 100, 100)
    l.Font = Enum.Font.Code
    l.TextSize = 14
    l.TextWrapped = true
    l.Text = "[Fines] ERROR: Shared tidak ada.\nBos belum masuk WORLD GrowBlox.\nMasuk world dulu, lalu execute ulang."
    return
end

log("Shared OK")

local okDB, ItemDB = pcall(require, Shared:FindFirstChild("ItemDB"))
local okInv, InventoryModule = pcall(require, Shared:FindFirstChild("Inventory"))
local okNet, Net = pcall(require, Shared:FindFirstChild("Net"))

log("ItemDB=" .. tostring(okDB) .. " Inv=" .. tostring(okInv) .. " Net=" .. tostring(okNet))

local WorldRemotes = RS:FindFirstChild("WorldRemotes")
local SetTileRemote = WorldRemotes and WorldRemotes:FindFirstChild("SetTile")

-- ============ STEP 2: CARI REMOTE ============
log("=== Scanning remotes ===")
local remoteCache = {}
local function scanRemotes()
    remoteCache = {}
    local function walk(parent, depth)
        if depth > 4 then return end
        for _, obj in ipairs(parent:GetChildren()) do
            local n = obj.Name:lower()
            if obj:IsA("RemoteEvent") or obj:IsA("RemoteFunction") then
                remoteCache[n] = obj
            end
            if obj:IsA("Folder") then walk(obj, depth + 1) end
        end
    end
    walk(RS, 0)
    walk(WorldRemotes or RS, 0)
    local count = 0
    for _ in pairs(remoteCache) do count += 1 end
    log("Found " .. count .. " remotes")
    return count
end
scanRemotes()

-- ============ STEP 3: CONFIG ============
local CONFIG = {
    AutoPlant = true,
    AutoHarvest = true,
    AutoCollect = true,
    SeedId = nil,
    PlaceMs = 300,
    BreakMs = 250,
    CollectRadius = 3,
    AutoPickTile = true,
}
local State = {
    Running = true,
    Placed = 0, Broken = 0, Collected = 0,
    Status = "Init",
}
local Tiles = {}

local function invCount(id)
    if not okInv then return 0 end
    local ok, inv = pcall(function() return require(Shared.Inventory) end)
    -- fallback: cek via player backpack
    return 0
end

-- ============ STEP 4: GUI ============
local gui = Instance.new("ScreenGui")
gui.Name = "FinesGrowBlox"
gui.ResetOnSpawn = false
gui.Parent = PG

local frame = Instance.new("Frame")
frame.Size = UDim2.new(0, 280, 0, 160)
frame.Position = UDim2.new(0, 10, 0, 60)
frame.BackgroundColor3 = Color3.fromRGB(18, 18, 22)
frame.BorderSizePixel = 0
frame.Parent = gui

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, 0, 0, 24)
title.BackgroundColor3 = Color3.fromRGB(30, 30, 38)
title.BorderSizePixel = 0
title.Text = "FINES | GrowBlox"
title.TextColor3 = Color3.fromRGB(0, 255, 170)
title.Font = Enum.Font.Code
title.TextSize = 14
title.Parent = frame

local info = Instance.new("TextLabel")
info.Size = UDim2.new(1, -10, 0, 130)
info.Position = UDim2.new(0, 5, 0, 28)
info.BackgroundTransparency = 1
info.TextColor3 = Color3.fromRGB(220, 220, 220)
info.Font = Enum.Font.Code
info.TextSize = 11
info.TextXAlignment = Enum.TextXAlignment.Left
info.TextYAlignment = Enum.TextYAlignment.Top
info.Text = "Running..."
info.Parent = frame

log("GUI dibuat")

-- ============ STEP 5: LOOP SEDERHANA ============
-- Karena gak bisa akses internal game (no getgc), kita pakai remote keyword
-- + auto-click tile di sekitar karakter

local function fireRemote(kw)
    for name, r in pairs(remoteCache) do
        if name:find(kw) then
            local ok = pcall(function()
                if r:IsA("RemoteEvent") then
                    r:FireServer()
                else
                    r:InvokeServer()
                end
            end)
            if ok then return r.Name end
        end
    end
    return nil
end

-- Plant
task.spawn(function()
    while State.Running do
        if CONFIG.AutoPlant then
            local fired = fireRemote("plant") or fireRemote("seed")
            if fired then
                State.Placed += 1
                State.Status = "Fire: " .. fired
            else
                State.Status = "No plant remote"
            end
        end
        task.wait(CONFIG.PlaceMs / 1000)
    end
end)

-- Harvest
task.spawn(function()
    while State.Running do
        if CONFIG.AutoHarvest then
            local fired = fireRemote("harvest") or fireRemote("punch") or fireRemote("hit") or fireRemote("break")
            if fired then
                State.Broken += 1
                State.Status = "Fire: " .. fired
            else
                State.Status = "No harvest remote"
            end
        end
        task.wait(CONFIG.BreakMs / 1000)
    end
end)

-- Collect
task.spawn(function()
    while State.Running do
        if CONFIG.AutoCollect then
            local fired = fireRemote("drop") or fireRemote("collect") or fireRemote("pickup") or fireRemote("take")
            if fired then State.Status = "Fire: " .. fired end
        end
        task.wait(0.3)
    end
end)

-- ============ STEP 6: HUD ============
task.spawn(function()
    while true do
        local remoteCount = 0
        for _ in pairs(remoteCache) do remoteCount += 1 end
        info.Text = string.format(
            "Status: %s\nPlaced: %d | Broken: %d\nRemotes: %d\n[RightShift] Toggle",
            State.Status, State.Placed, State.Broken, remoteCount
        )
        task.wait(0.3)
    end
end)

UIS.InputBegan:Connect(function(input, gp)
    if gp then return end
    if input.KeyCode == Enum.KeyCode.RightShift then
        State.Running = not State.Running
        State.Status = State.Running and "ON" or "OFF"
    end
end)

log("=== LOADED OK ===")
log("Jika GUI muncul tapi console kosong, cek 'Delta Console' atau aktifkan log di Delta settings.")
