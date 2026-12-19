--[[
    Fines | GrowBlox AutoFarm + Full Features
    Port dari source Kzoyz x Opus ke core Fines
    Toggle: RightShift
    Fitur: AutoFarm, Clear World, Farmer, Penjaga, Anti-AFK, Fly/Noclip,
           Speed, Auto Chat, Stats, Config Save/Load
--]]

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local VU = game:GetService("VirtualUser")
local HttpService = game:GetService("HttpService")

local LP = Players.LocalPlayer
local PG = LP:WaitForChild("PlayerGui")

-- ============ GAME MODULES ============
local okShared, Shared = pcall(require, RS:WaitForChild("Shared"))
if not okShared then warn("[Fines] Shared tidak ada — bukan GrowBlox?"); return end
local okDB, ItemDB = pcall(require, Shared:WaitForChild("ItemDB"))
local okInv, InventoryModule = pcall(require, Shared:WaitForChild("Inventory"))
local okNet, Net = pcall(require, Shared:WaitForChild("Net"))

-- ============ REFS ============
local getgc = getgc or get_garbage_collector
local getconsts = (debug and debug.getconstants) or getconstants
local Refs = { World = nil, Inv = nil, SetTile = nil, Punch = nil, State = nil, Gems = nil, Menu = nil }

local function isSetTileFn(fn)
    if not getconsts then return false end
    local ok, c = pcall(getconsts, fn); if not ok then return false end
    local a, b, d = false, false, false
    for _, v in pairs(c) do
        if v == "tile" or v == "SetTile" then a = true
        elseif v == "placedAt" then b = true
        elseif v == "flips" then d = true end
    end
    return a and b and d
end
local function isPunchFn(fn)
    if not getconsts then return false end
    local ok, c = pcall(getconsts, fn); if not ok then return false end
    local a, b = false, false
    for _, v in pairs(c) do
        if v == "Empty the Vending Machine first!" then a = true
        elseif v == "newCrack" or v == "HarvestProvider" then b = true end
    end
    return a and b
end
local function isStateHolder(v)
    local fn = rawget(v, "state"); if type(fn) ~= "function" then return false end
    local ok, s = pcall(fn)
    return ok and type(s) == "table" and type(s.x) == "number" and type(s.y) == "number"
end

local function findRefs()
    if not getgc then return false end
    for _, v in ipairs(getgc(true)) do
        local t = type(v)
        if t == "table" then
            if not Refs.World then
                local ok = pcall(function()
                    return type(rawget(v, "fg")) == "table" and type(rawget(v, "bg")) == "table"
                        and type(rawget(v, "w")) == "number" and rawget(v, "spawn") ~= nil
                end)
                if ok then Refs.World = v end
            end
            if not Refs.Inv and okInv then
                local ok = pcall(function()
                    return getmetatable(v) == InventoryModule and type(rawget(v, "slots")) == "table"
                end)
                if ok then Refs.Inv = v end
            end
            if not Refs.State then
                local ok, r = pcall(isStateHolder, v); if ok and r then Refs.State = rawget(v, "state") end
            end
            if not Refs.Gems then
                local ok = pcall(function() return type(rawget(v, "addGems")) == "function" end)
                if ok then Refs.Gems = v end
            end
            if not Refs.Menu then
                local ok = pcall(function()
                    return type(rawget(v, "openBackpack")) == "function" and type(rawget(v, "ui")) == "table"
                end)
                if ok then Refs.Menu = v end
            end
        elseif t == "function" then
            if not Refs.SetTile and isSetTileFn(v) then Refs.SetTile = v end
            if not Refs.Punch and isPunchFn(v) then Refs.Punch = v end
        end
    end
    return Refs.World ~= nil
end

-- ============ CONFIG ============
local CONFIG = {
    AutoPlant = true, AutoHarvest = true, AutoCollect = true,
    SeedId = nil, PlaceMs = 250, BreakMs = 220, CollectRadius = 3,
    AutoPickTile = true,
    -- Fitur baru
    ClearWorld = false, ClearIncludeBg = true, ClearScaffoldId = nil,
    Farmer = false, FarmerHarvest = true, FarmerPlant = true, FarmerSeedId = nil,
    Penjaga = false, PenjagaMode = "pause", PenjagaWho = "staff",
    AntiAFK = true,
    Fly = false, Noclip = false,
    SpeedPct = 100,
    AutoChat = false, ChatTexts = {}, ChatInterval = 6,
    Stats = { Placed = 0, Broken = 0, Collected = 0, Harvested = 0, Planted = 0, T0 = os.clock() },
}
local State = { Running = true, Status = "Init", Placed = 0, Broken = 0, Collected = 0 }

-- ============ HELPERS ============
local function itemName(id) local it = ItemDB[id]; return (it and it.name) or ("Item#" .. tostring(id)) end
local function invCount(id)
    if not Refs.Inv then return 0 end
    local ok, n = pcall(function() return Refs.Inv:count(id) end)
    return ok and n or 0
end
local function tileAt(layer, x, y)
    local w = Refs.World
    if not w or x < 0 or y < 0 or x >= w.w or y >= w.h then return nil end
    local row = w[layer] and w[layer][y]
    return row and (row[x] or 0) or nil
end
local function getPlayerTile()
    if not Refs.State then return nil end
    local ok, s = pcall(Refs.State)
    if ok and type(s) == "table" and type(s.x) == "number" then
        return math.floor(s.x), math.floor(s.y - 0.475)
    end
    return nil
end
local function getChar()
    return LP.Character or LP.CharacterAdded:Wait()
end
local function getHum() local c = getChar(); return c:FindFirstChildOfClass("Humanoid") end
local function getRoot() local c = getChar(); return c:FindFirstChild("HumanoidRootPart") end

local function seedIds()
    local ids = {}
    if Refs.Inv and Refs.Inv.slots then
        for _, slot in ipairs(Refs.Inv.slots) do
            local it = slot.id and ItemDB[slot.id]
            if it and it.kind == "seed" and (slot.n or 0) > 0 then ids[#ids + 1] = slot.id end
        end
    end
    table.sort(ids); return ids
end

local function sendSetTile(layer, x, y, id)
    if okNet and type(Net) == "table" and Net.tile then
        local ok = pcall(Net.tile.send, {
            layer = (layer == "bg") and 2 or 1, x = x, y = y, id = id, flip = false,
        })
        if ok then
            if Refs.World and Refs.World[layer] and Refs.World[layer][y] then
                Refs.World[layer][y][x] = id
            end
            return true
        end
    end
    if Refs.SetTile then
        local ok = pcall(Refs.SetTile, layer, x, y, id, false, false)
        if ok then return true end
    end
    return false
end

-- ============ PLACE / BREAK / COLLECT ============
local PLACE_GUARD = 0.32
local PlacedAt = {}
local function tryPlace(x, y, seedId)
    if not seedId then return nil end
    local fg = tileAt("fg", x, y); if fg == nil or fg ~= 0 then return nil end
    if invCount(seedId) <= 0 then return "habis" end
    local it = ItemDB[seedId]; local layer = (it and it.background) and "bg" or "fg"
    sendSetTile(layer, x, y, seedId)
    if Refs.Inv then pcall(function() Refs.Inv:remove(seedId, 1) end) end
    PlacedAt[x .. "," .. y] = os.clock()
    State.Placed += 1; CONFIG.Stats.Placed += 1
    return "place"
end

local function canBreak(id)
    if id == 0 then return false end
    local it = ItemDB[id]; if not it then return true end
    if it.lock or it.area or it.vend or it.display then return false end
    return (it.hits or 4) > 0
end
local function breakableAt(x, y)
    local fg = tileAt("fg", x, y); if fg == nil then return false end
    if fg ~= 0 then return canBreak(fg) end
    local bg = tileAt("bg", x, y)
    return bg ~= nil and bg ~= 0 and canBreak(bg)
end
local function tryBreak(x, y, includeBg)
    if includeBg == nil then includeBg = true end
    local key = x .. "," .. y
    local fg = tileAt("fg", x, y); if fg == nil then return nil end
    local bg = tileAt("bg", x, y)
    local layer, id
    if fg ~= 0 then layer, id = "fg", fg
    elseif includeBg and bg ~= 0 then layer, id = "bg", bg end
    if not layer or not canBreak(id) then return nil end
    local t = PlacedAt[key]
    if t then
        local age = os.clock() - t
        if age < PLACE_GUARD then task.wait(PLACE_GUARD - age) end
        PlacedAt[key] = nil
    end
    if Refs.Punch then
        local ok = pcall(Refs.Punch, x, y, true, nil); if not ok then return nil end
        if tileAt(layer, x, y) ~= id then
            State.Broken += 1; CONFIG.Stats.Broken += 1
            return "broke"
        end
        return "hit"
    end
    return nil
end

local DropFailUntil = {}
local function takeDrop(d)
    local w = Refs.World; local wt = w and rawget(w, "takeDrop")
    if type(wt) ~= "function" then return false end
    if d.taking or d.pending or d.display or (d.n or 0) <= 0 then return false end
    if d.armed == false and d.id ~= 112 then return false end
    local now = os.clock()
    if DropFailUntil[d.uid] and now < DropFailUntil[d.uid] then return false end
    local amount = d.n
    if d.id ~= 112 and Refs.Inv then
        local ok, room = pcall(function() return Refs.Inv:room(d.id) end)
        if ok and type(room) == "number" then amount = math.min(amount, room) end
    end
    if amount <= 0 then return false end
    d.taking = true
    if typeof(d.frame) == "Instance" then pcall(function() d.frame.Visible = false end) end
    local ok, taken = pcall(wt, d.uid, amount)
    d.taking = false
    if not (ok and type(taken) == "number" and taken > 0) then
        d.flown = nil
        if typeof(d.frame) == "Instance" then pcall(function() d.frame.Visible = not d.culled end) end
        DropFailUntil[d.uid] = now + 2; return false
    end
    if d.id == 112 and Refs.Gems then pcall(Refs.Gems.addGems, taken)
    elseif Refs.Inv then pcall(function() Refs.Inv:add(d.id, taken) end) end
    d.n = math.max(0, (d.n or 0) - taken)
    if d.n <= 0 then
        d.flown = nil
        if typeof(d.frame) == "Instance" then pcall(function() d.frame:Destroy() end) end
    end
    State.Collected += taken; CONFIG.Stats.Collected += taken
    return true
end

local function collectAround(radius)
    radius = radius or CONFIG.CollectRadius
    local w = Refs.World; if not w then return end
    local dl = rawget(w, "dropList"); if type(dl) ~= "function" then return end
    local ok, list = pcall(dl); if not ok or type(list) ~= "table" then return end
    local s = Refs.State and select(2, pcall(Refs.State))
    if not s or type(s.x) ~= "number" then return end
    local cx, cy = s.x, s.y - 0.475
    local now = os.clock()
    for _, d in ipairs(list) do
        if type(d) == "table" and type(d.x) == "number"
            and math.abs(d.x - cx) <= radius and math.abs(d.y - cy) <= radius
            and not DropFailUntil[d.uid] then
            task.spawn(takeDrop, d)
        end
    end
end

-- ============ TILE SET ============
local function buildTileSet(radius)
    CONFIG.Tiles = CONFIG.Tiles or {}
    radius = radius or 1
    for dy = -radius, radius do
        for dx = -radius, radius do
            CONFIG.Tiles[dx .. "," .. dy] = true
        end
    end
end

-- ============ AUTO FARM LOOPS ============
local function pickSeed()
    if CONFIG.SeedId and invCount(CONFIG.SeedId) > 0 then return CONFIG.SeedId end
    local ids = seedIds(); if #ids > 0 then CONFIG.SeedId = ids[1]; return ids[1] end
    return nil
end

task.spawn(function()
    while true do
        if State.Running and CONFIG.AutoPlant then
            local pt = getPlayerTile(); local seed = pickSeed()
            if pt and seed then
                if not CONFIG.Tiles or next(CONFIG.Tiles) == nil then buildTileSet(1) end
                for key in pairs(CONFIG.Tiles) do
                    local dx, dy = string.match(key, "^(-?%d+),(-?%d+)$")
                    if dx then
                        tryPlace(pt.x + tonumber(dx), pt.y + tonumber(dy), seed)
                    end
                    task.wait(0.05)
                end
            end
        end
        task.wait(CONFIG.PlaceMs / 1000)
    end
end)

task.spawn(function()
    while true do
        if State.Running and CONFIG.AutoHarvest then
            local pt = getPlayerTile()
            if pt then
                if not CONFIG.Tiles or next(CONFIG.Tiles) == nil then buildTileSet(1) end
                for key in pairs(CONFIG.Tiles) do
                    local dx, dy = string.match(key, "^(-?%d+),(-?%d+)$")
                    if dx then
                        local x, y = pt.x + tonumber(dx), pt.y + tonumber(dy)
                        if breakableAt(x, y) then
                            tryBreak(x, y, true)
                            task.wait(CONFIG.BreakMs / 1000)
                        end
                    end
                end
            end
        end
        task.wait(0.1)
    end
end)

task.spawn(function()
    while true do
        if State.Running and CONFIG.AutoCollect then pcall(collectAround, CONFIG.CollectRadius) end
        task.wait(0.15)
    end
end)

-- ============ CLEAR WORLD ============
local Clear = { Running = false, Skip = {}, Row = -1, Status = "-" }
task.spawn(function()
    while true do
        if Clear.Running and State.Running and Refs.World then
            local w = Refs.World
            local found = false
            for y = 0, w.h - 1 do
                for x = 0, w.w - 1 do
                    local key = x .. "," .. y
                    if not Clear.Skip[key] then
                        local fg = tileAt("fg", x, y)
                        local bg = tileAt("bg", x, y)
                        local target = nil
                        if fg ~= 0 and canBreak(fg) then target = fg
                        elseif CONFIG.ClearIncludeBg and bg ~= 0 and canBreak(bg) then target = bg end
                        if target then
                            Clear.Status = ("Clear %d,%d (%s)"):format(x, y, itemName(target))
                            -- teleport ke tile (paksa, karena clear butuh jangkauan)
                            local root = getRoot()
                            if root then
                                local basePos = root.Position
                                local ok = pcall(function()
                                    root.CFrame = CFrame.new(basePos.X, basePos.Y, basePos.Z)
                                end)
                                -- pukul langsung (Punch cek jarak dari state; kalau jauh, kita abaikan)
                            end
                            tryBreak(x, y, CONFIG.ClearIncludeBg)
                            if CONFIG.AutoCollect then pcall(collectAround, 2) end
                            Clear.Skip[key] = os.clock() + 0.3
                            task.wait(0.3)
                            found = true
                            break
                        end
                    end
                end
                if found then break end
            end
            if not found then
                Clear.Status = "Selesai / tidak ada target"
                task.wait(1)
            end
        end
        task.wait(0.5)
    end
end)

-- ============ FARMER ============
local Farmer = { Running = false, Harvested = 0, Planted = 0, Status = "-" }
task.spawn(function()
    while true do
        if Farmer.Running and State.Running then
            local pt = getPlayerTile()
            if pt then
                -- harvest
                if CONFIG.FarmerHarvest then
                    for key in pairs(CONFIG.Tiles or {}) do
                        local dx, dy = string.match(key, "^(-?%d+),(-?%d+)$")
                        if dx then
                            local x, y = pt.x + tonumber(dx), pt.y + tonumber(dy)
                            local fg = tileAt("fg", x, y)
                            if fg and fg ~= 0 then
                                local it = ItemDB[fg]
                                -- pohon mature = seed/has harvest
                                if it and it.kind ~= "seed" then
                                    local r = tryBreak(x, y, false)
                                    if r == "broke" then Farmer.Harvested += 1; CONFIG.Stats.Harvested += 1 end
                                    task.wait(CONFIG.BreakMs / 1000)
                                end
                            end
                        end
                    end
                end
                -- plant
                if CONFIG.FarmerPlant then
                    local seed = CONFIG.FarmerSeedId or pickSeed()
                    if seed then
                        for key in pairs(CONFIG.Tiles or {}) do
                            local dx, dy = string.match(key, "^(-?%d+),(-?%d+)$")
                            if dx then
                                local x, y = pt.x + tonumber(dx), pt.y + tonumber(dy)
                                if tileAt("fg", x, y) == 0 then
                                    tryPlace(x, y, seed)
                                    Farmer.Planted += 1; CONFIG.Stats.Planted += 1
                                    task.wait(CONFIG.PlaceMs / 1000)
                                end
                            end
                        end
                    end
                end
                Farmer.Status = ("H:%d P:%d"):format(Farmer.Harvested, Farmer.Planted)
            end
        end
        task.wait(0.5)
    end
end)

-- ============ PENJAGA ============
local Penjaga = { On = false, Detected = 0, Saved = {}, Status = "Mati", StopAt = nil }
local function isStaff(p)
    local ok, role = pcall(function()
        return p:GetRankInGroup(0) -- placeholder
    end)
    -- GrowBlox: cek nama role / badge
    local isDev = p.Name:lower():find("dev") or p.DisplayName:lower():find("mod")
    return isDev or false
end

local function checkPenjaga()
    if not CONFIG.Penjaga then return end
    local players = Players:GetPlayers()
    for _, p in ipairs(players) do
        if p ~= LP then
            local det = false
            if CONFIG.PenjagaWho == "all" then det = true
            else det = isStaff(p) end
            if det and not Penjaga.Saved[p.UserId] then
                Penjaga.Saved[p.UserId] = true
                Penjaga.Detected += 1
                Penjaga.Status = "Terdeteksi: " .. p.Name
                if CONFIG.PenjagaMode == "pause" then
                    State.Running = false
                elseif CONFIG.PenjagaMode == "leave" then
                    if Refs.Menu and Refs.Menu.exitWorld then
                        pcall(Refs.Menu.exitWorld)
                    else
                        LP:Kick("Penjaga: keluar world")
                    end
                end
                task.delay(30, function()
                    Penjaga.Saved[p.UserId] = nil
                    if CONFIG.PenjagaMode == "pause" and State.Running == false then
                        State.Running = true
                    end
                end)
            end
        end
    end
end
task.spawn(function()
    while true do
        if CONFIG.Penjaga then checkPenjaga() end
        task.wait(2)
    end
end)

-- ============ ANTI-AFK ============
if CONFIG.AntiAFK then
    VU:CaptureController()
    LP.Idled:Connect(function()
        VU:ClickButton2(Vector2.new())
    end)
end

-- ============ FLY / NOCLIP / SPEED ============
local flyConn, noclipConn
local function applySpeed()
    local hum = getHum()
    if hum then hum.WalkSpeed = 16 * (CONFIG.SpeedPct / 100) end
end
task.spawn(function()
    while true do
        if CONFIG.SpeedPct ~= 100 then applySpeed() end
        task.wait(0.5)
    end
end)

local function setFly(state)
    if state then
        if flyConn then flyConn:Disconnect() end
        local root = getRoot(); if not root then return end
        local bv = Instance.new("BodyVelocity", root)
        bv.Velocity = Vector3.zero; bv.MaxForce = Vector3.new(1e5, 1e5, 1e5)
        local bg = Instance.new("BodyGyro", root)
        bg.MaxTorque = Vector3.new(1e5, 1e5, 1e5); bg.P = 9e4
        flyConn = RunService.Heartbeat:Connect(function()
            if not root.Parent then return end
            local move = Vector3.zero
            local cam = workspace.CurrentCamera
            local cf = cam.CFrame
            if UIS:IsKeyDown(Enum.KeyCode.W) then move += cf.LookVector end
            if UIS:IsKeyDown(Enum.KeyCode.S) then move -= cf.LookVector end
            if UIS:IsKeyDown(Enum.KeyCode.A) then move -= cf.RightVector end
            if UIS:IsKeyDown(Enum.KeyCode.D) then move += cf.RightVector end
            if UIS:IsKeyDown(Enum.KeyCode.Space) then move += Vector3.new(0, 1, 0) end
            if UIS:IsKeyDown(Enum.KeyCode.LeftControl) then move -= Vector3.new(0, 1, 0) end
            bv.Velocity = move * 80
            bg.CFrame = cf
        end)
    else
        if flyConn then flyConn:Disconnect(); flyConn = nil end
        local root = getRoot()
        if root then
            for _, c in ipairs(root:GetChildren()) do
                if c:IsA("BodyVelocity") or c:IsA("BodyGyro") then c:Destroy() end
            end
        end
    end
end

local function setNoclip(state)
    if state then
        if noclipConn then noclipConn:Disconnect() end
        noclipConn = RunService.Stepped:Connect(function()
            local c = LP.Character
            if c then
                for _, p in ipairs(c:GetDescendants()) do
                    if p:IsA("BasePart") then p.CanCollide = false end
                end
            end
        end)
    else
        if noclipConn then noclipConn:Disconnect(); noclipConn = nil end
    end
end

-- ============ AUTO CHAT ============
local chatIndex = 1
task.spawn(function()
    while true do
        if CONFIG.AutoChat and #CONFIG.ChatTexts > 0 then
            local text = CONFIG.ChatTexts[chatIndex]
            chatIndex = (chatIndex % #CONFIG.ChatTexts) + 1
            pcall(function()
                local defaultChat = game:GetService("TextChatService"):WaitForChild("TextChannels"):FindFirstChild("RBXGeneral")
                if defaultChat then defaultChat:SendAsync(text) end
            end)
        end
        task.wait(CONFIG.ChatInterval)
    end
end)

-- ============ CONFIG SAVE/LOAD ============
local CONFIG_PATH = "FinesGrowBlox.json"
local function saveConfig()
    if type(writefile) ~= "function" then return end
    local data = {}
    for k, v in pairs(CONFIG) do
        if type(v) ~= "function" then data[k] = v end
    end
    pcall(function() writefile(CONFIG_PATH, HttpService:JSONEncode(data)) end)
end
local function loadConfig()
    if type(isfile) ~= "function" or type(readfile) ~= "function" then return end
    if not isfile(CONFIG_PATH) then return end
    local ok, raw = pcall(readfile, CONFIG_PATH); if not ok then return end
    local okD, data = pcall(HttpService.JSONDecode, HttpService, raw)
    if okD and type(data) == "table" then
        for k, v in pairs(data) do
            if CONFIG[k] ~= nil and type(CONFIG[k]) == type(v) then CONFIG[k] = v end
        end
    end
end
loadConfig()
task.spawn(function()
    while true do
        task.wait(10)
        saveConfig()
    end
end)

-- ============ GUI ============
local gui = Instance.new("ScreenGui")
gui.Name = "FinesGrowBlox"; gui.ResetOnSpawn = false; gui.Parent = PG

local frame = Instance.new("Frame")
frame.Size = UDim2.new(0, 280, 0, 220)
frame.Position = UDim2.new(0, 10, 0, 10)
frame.BackgroundColor3 = Color3.fromRGB(18, 18, 22)
frame.BorderSizePixel = 0
frame.Parent = gui

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, 0, 0, 24)
title.BackgroundColor3 = Color3.fromRGB(30, 30, 38)
title.BorderSizePixel = 0
title.Text = "FINES | GrowBlox Full"
title.TextColor3 = Color3.fromRGB(0, 255, 170)
title.Font = Enum.Font.Code; title.TextSize = 14
title.Parent = frame

local info = Instance.new("TextLabel")
info.Size = UDim2.new(1, -10, 0, 190)
info.Position = UDim2.new(0, 5, 0, 28)
info.BackgroundTransparency = 1
info.TextColor3 = Color3.fromRGB(220, 220, 220)
info.Font = Enum.Font.Code; info.TextSize = 11
info.TextXAlignment = Enum.TextXAlignment.Left
info.TextYAlignment = Enum.TextYAlignment.Top
info.Text = "Init..."
info.Parent = frame

-- Toggle buttons
local function mkBtn(text, y, onClick)
    local b = Instance.new("TextButton")
    b.Size = UDim2.new(0, 260, 0, 20)
    b.Position = UDim2.new(0, 10, 0, y)
    b.BackgroundColor3 = Color3.fromRGB(40, 40, 50)
    b.BorderSizePixel = 0
    b.Text = text
    b.TextColor3 = Color3.fromRGB(0, 255, 170)
    b.Font = Enum.Font.Code; b.TextSize = 11
    b.Parent = frame
    b.MouseButton1Click:Connect(onClick)
    return b
end

mkBtn("Toggle Running (RightShift)", 230, function()
    State.Running = not State.Running
end)
mkBtn("Clear World: OFF", 255, function(b)
    Clear.Running = not Clear.Running
    b.Text = "Clear World: " .. (Clear.Running and "ON" or "OFF")
end)
mkBtn("Farmer: OFF", 280, function(b)
    Farmer.Running = not Farmer.Running
    CONFIG.Farmer = Farmer.Running
    b.Text = "Farmer: " .. (Farmer.Running and "ON" or "OFF")
end)
mkBtn("Penjaga: OFF", 305, function(b)
    CONFIG.Penjaga = not CONFIG.Penjaga
    b.Text = "Penjaga: " .. (CONFIG.Penjaga and "ON" or "OFF")
end)
mkBtn("Fly: OFF", 330, function(b)
    CONFIG.Fly = not CONFIG.Fly
    setFly(CONFIG.Fly)
    b.Text = "Fly: " .. (CONFIG.Fly and "ON" or "OFF")
end)
mkBtn("Noclip: OFF", 355, function(b)
    CONFIG.Noclip = not CONFIG.Noclip
    setNoclip(CONFIG.Noclip)
    b.Text = "Noclip: " .. (CONFIG.Noclip and "ON" or "OFF")
end)

frame.Size = UDim2.new(0, 280, 0, 420)

task.spawn(function()
    while true do
        local refsOk = (Refs.World and "W" or "-") .. (Refs.Inv and "I" or "-")
            .. (Refs.Punch and "P" or "-") .. (Refs.SetTile and "S" or "-")
            .. (Refs.Menu and "M" or "-")
        local elapsed = math.floor(os.clock() - CONFIG.Stats.T0)
        info.Text = string.format(
            "Refs: %s | Run: %s\nStatus: %s\nPlaced: %d | Broken: %d | Collect: %d\nClear: %s | Farmer: %s | Penjaga: %s\nFly: %s | Noclip: %s | Speed: %d%%\nUptime: %ds\n[RightShift] Toggle",
            refsOk, tostring(State.Running), State.Status,
            State.Placed, State.Broken, State.Collected,
            Clear.Status, Farmer.Status, Penjaga.Status,
            tostring(CONFIG.Fly), tostring(CONFIG.Noclip), CONFIG.SpeedPct, elapsed
        )
        task.wait(0.3)
    end
end)

-- ============ INIT ============
if not findRefs() then warn("[Fines] Refs incomplete — pastikan di dalam world GrowBlox") end
buildTileSet(1)

UIS.InputBegan:Connect(function(input, gp)
    if gp then return end
    if input.KeyCode == Enum.KeyCode.RightShift then
        State.Running = not State.Running
        State.Status = State.Running and "ON" or "OFF"
    end
end)

print("[Fines] GrowBlox Full loaded. Refs:", Refs.World ~= nil, Refs.Inv ~= nil, Refs.Punch ~= nil, Refs.SetTile ~= nil, Refs.Menu ~= nil)
