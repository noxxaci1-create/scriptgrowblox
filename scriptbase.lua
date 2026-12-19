--[[
    Fines | GrowBlox AutoFarm — DEBUG BUILD
    Tujuan: kasih tahu PERSIS di mana gagal
--]]

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local LP = Players.LocalPlayer
local PG = LP:WaitForChild("PlayerGui")

-- ============ STEP 1: CEK EXECUTOR ============
print("[Fines] === STEP 1: Executor Check ===")
print("[Fines] getgc:", type(getgc))
print("[Fines] getconsts:", type(debug and debug.getconstants))
print("[Fines] islclosure:", type(islclosure))
print("[Fines] writefile:", type(writefile))

if type(getgc) ~= "function" then
    warn("[Fines] FATAL: getgc tidak ada — Delta versi lama? Update Delta.")
    return
end
if not (debug and debug.getconstants) then
    warn("[Fines] FATAL: debug.getconstants tidak ada — Delta outdated?")
    return
end

-- ============ STEP 2: CEK GAME ============
print("[Fines] === STEP 2: Game Check ===")
local okShared, Shared = pcall(function()
    return RS:WaitForChild("Shared", 5)
end)
print("[Fines] Shared:", okShared, Shared ~= nil)

if not okShared or not Shared then
    warn("[Fines] FATAL: Shared tidak ada — Bos BELUM MASUK WORLD GrowBlox?")
    warn("[Fines] Solusi: masuk world dulu, baru execute script.")
    return
end

local okDB, ItemDB = pcall(require, Shared:WaitForChild("ItemDB", 3))
local okInv, InventoryModule = pcall(require, Shared:WaitForChild("Inventory", 3))
local okNet, Net = pcall(require, Shared:WaitForChild("Net", 3))
print("[Fines] ItemDB:", okDB, "| Inventory:", okInv, "| Net:", okNet)

if not okDB then
    warn("[Fines] FATAL: ItemDB gagal di-require — game update?")
    return
end

-- ============ STEP 3: CARI REFS ============
print("[Fines] === STEP 3: Find Refs ===")
local Refs = { World = nil, Inv = nil, SetTile = nil, Punch = nil, State = nil, Gems = nil, Menu = nil }

local function isSetTileFn(fn)
    if not getconsts then return false end
    local ok, c = pcall(debug.getconstants, fn)
    if not ok or type(c) ~= "table" then return false end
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
    local ok, c = pcall(debug.getconstants, fn)
    if not ok or type(c) ~= "table" then return false end
    local a, b = false, false
    for _, v in pairs(c) do
        if v == "Empty the Vending Machine first!" then a = true
        elseif v == "newCrack" or v == "HarvestProvider" then b = true end
    end
    return a and b
end

local function isStateHolder(v)
    local fn = rawget(v, "state")
    if type(fn) ~= "function" then return false end
    local ok, s = pcall(fn)
    return ok and type(s) == "table" and type(s.x) == "number" and type(s.y) == "number"
end

local gcCount, tableCount, fnCount = 0, 0, 0
local okGC, gcList = pcall(getgc, true)
if not okGC or type(gcList) ~= "table" then
    warn("[Fines] FATAL: getgc(true) gagal:", gcList)
    return
end

for _, v in ipairs(gcList) do
    gcCount += 1
    local t = type(v)
    if t == "table" then
        tableCount += 1
        if not Refs.World then
            local ok = pcall(function()
                return type(rawget(v, "fg")) == "table" and type(rawget(v, "bg")) == "table"
                    and type(rawget(v, "w")) == "number" and rawget(v, "spawn") ~= nil
            end)
            if ok then Refs.World = v; print("[Fines] World FOUND") end
        end
        if not Refs.Inv and okInv then
            local ok = pcall(function()
                return getmetatable(v) == InventoryModule and type(rawget(v, "slots")) == "table"
            end)
            if ok then Refs.Inv = v; print("[Fines] Inv FOUND") end
        end
        if not Refs.State then
            local ok, r = pcall(isStateHolder, v)
            if ok and r then Refs.State = rawget(v, "state"); print("[Fines] State FOUND") end
        end
        if not Refs.Gems then
            local ok = pcall(function() return type(rawget(v, "addGems")) == "function" end)
            if ok then Refs.Gems = v; print("[Fines] Gems FOUND") end
        end
        if not Refs.Menu then
            local ok = pcall(function()
                return type(rawget(v, "openBackpack")) == "function" and type(rawget(v, "ui")) == "table"
            end)
            if ok then Refs.Menu = v; print("[Fines] Menu FOUND") end
        end
    elseif t == "function" then
        fnCount += 1
        if not Refs.SetTile and isSetTileFn(v) then Refs.SetTile = v; print("[Fines] SetTile FOUND") end
        if not Refs.Punch and isPunchFn(v) then Refs.Punch = v; print("[Fines] Punch FOUND") end
    end
end

print("[Fines] GC scanned:", gcCount, "| tables:", tableCount, "| functions:", fnCount)
print("[Fines] Refs: World=", Refs.World ~= nil, "Inv=", Refs.Inv ~= nil,
    "State=", Refs.State ~= nil, "SetTile=", Refs.SetTile ~= nil,
    "Punch=", Refs.Punch ~= nil, "Gems=", Refs.Gems ~= nil, "Menu=", Refs.Menu ~= nil)

if not Refs.World then
    warn("[Fines] FATAL: World tidak ketemu. Pastikan sudah di DALAM world (bukan lobby).")
    return
end
if not Refs.Punch then
    warn("[Fines] WARNING: Punch tidak ketemu — auto harvest gak jalan.")
end
if not Refs.SetTile then
    warn("[Fines] WARNING: SetTile tidak ketemu — auto plant gak jalan.")
end

-- ============ STEP 4: BUILD TILE SET ============
print("[Fines] === STEP 4: Build Tile Set ===")
local CONFIG = {
    AutoPlant = true, AutoHarvest = true, AutoCollect = true,
    SeedId = nil, PlaceMs = 250, BreakMs = 220, CollectRadius = 3,
    Tiles = {}, AutoPickTile = true,
}
local State = { Running = true, Placed = 0, Broken = 0, Collected = 0, Status = "Init" }

local function getPlayerTile()
    if not Refs.State then return nil end
    local ok, s = pcall(Refs.State)
    if ok and type(s) == "table" and type(s.x) == "number" then
        return math.floor(s.x), math.floor(s.y - 0.475)
    end
    return nil
end

local pt = getPlayerTile()
if pt then
    for dy = -1, 1 do
        for dx = -1, 1 do
            CONFIG.Tiles[dx .. "," .. dy] = true
        end
    end
    print("[Fines] Tile set 3x3 built around", pt.x, pt.y)
else
    warn("[Fines] State belum siap — tile set kosong. Tunggu karakter spawn.")
end

-- ============ STEP 5: SIMPLE LOOP (paling aman) ============
print("[Fines] === STEP 5: Start Loop ===")

local function itemName(id)
    local it = ItemDB[id]
    return (it and it.name) or ("Item#" .. tostring(id))
end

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

local function pickSeed()
    if CONFIG.SeedId and invCount(CONFIG.SeedId) > 0 then return CONFIG.SeedId end
    local ids = seedIds(); if #ids > 0 then CONFIG.SeedId = ids[1]; return ids[1] end
    return nil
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

-- Plant loop
task.spawn(function()
    while State.Running do
        if CONFIG.AutoPlant then
            local pt2 = getPlayerTile(); local seed = pickSeed()
            if pt2 and seed then
                for key in pairs(CONFIG.Tiles) do
                    local dx, dy = string.match(key, "^(-?%d+),(-?%d+)$")
                    if dx then
                        local x, y = pt2.x + tonumber(dx), pt2.y + tonumber(dy)
                        if tileAt("fg", x, y) == 0 and invCount(seed) > 0 then
                            sendSetTile("fg", x, y, seed)
                            pcall(function() Refs.Inv:remove(seed, 1) end)
                            State.Placed += 1
                            State.Status = "Placed " .. x .. "," .. y
                        end
                    end
                    task.wait(0.1)
                end
            end
        end
        task.wait(CONFIG.PlaceMs / 1000)
    end
end)

-- Harvest loop
task.spawn(function()
    while State.Running do
        if CONFIG.AutoHarvest and Refs.Punch then
            local pt2 = getPlayerTile()
            if pt2 then
                for key in pairs(CONFIG.Tiles) do
                    local dx, dy = string.match(key, "^(-?%d+),(-?%d+)$")
                    if dx then
                        local x, y = pt2.x + tonumber(dx), pt2.y + tonumber(dy)
                        if breakableAt(x, y) then
                            local ok = pcall(Refs.Punch, x, y, true, nil)
                            if ok then
                                State.Broken += 1
                                State.Status = "Punch " .. x .. "," .. y
                            end
                            task.wait(CONFIG.BreakMs / 1000)
                        end
                    end
                end
            end
        end
        task.wait(0.1)
    end
end)

-- Collect loop
task.spawn(function()
    while State.Running do
        if CONFIG.AutoCollect and Refs.World then
            local dl = rawget(Refs.World, "dropList")
            if type(dl) == "function" then
                local ok, list = pcall(dl)
                if ok and type(list) == "table" and Refs.State then
                    local okS, s = pcall(Refs.State)
                    if okS and type(s) == "table" and type(s.x) == "number" then
                        local cx, cy = s.x, s.y - 0.475
                        local wt = rawget(Refs.World, "takeDrop")
                        if type(wt) == "function" then
                            for _, d in ipairs(list) do
                                if type(d) == "table" and type(d.x) == "number"
                                    and math.abs(d.x - cx) <= CONFIG.CollectRadius
                                    and math.abs(d.y - cy) <= CONFIG.CollectRadius
                                    and not d.taking and (d.n or 0) > 0 then
                                    d.taking = true
                                    local okT, taken = pcall(wt, d.uid, d.n)
                                    d.taking = false
                                    if okT and type(taken) == "number" and taken > 0 then
                                        if d.id == 112 and Refs.Gems then pcall(Refs.Gems.addGems, taken)
                                        elseif Refs.Inv then pcall(function() Refs.Inv:add(d.id, taken) end) end
                                        State.Collected += taken
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        task.wait(0.15)
    end
end)

-- ============ STEP 6: GUI ============
local gui = Instance.new("ScreenGui")
gui.Name = "FinesDebug"; gui.ResetOnSpawn = false; gui.Parent = PG

local frame = Instance.new("Frame")
frame.Size = UDim2.new(0, 280, 0, 180)
frame.Position = UDim2.new(0, 10, 0, 10)
frame.BackgroundColor3 = Color3.fromRGB(18, 18, 22)
frame.BorderSizePixel = 0
frame.Parent = gui

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, 0, 0, 24)
title.BackgroundColor3 = Color3.fromRGB(30, 30, 38)
title.Text = "FINES DEBUG"
title.TextColor3 = Color3.fromRGB(0, 255, 170)
title.Font = Enum.Font.Code; title.TextSize = 14
title.Parent = frame

local info = Instance.new("TextLabel")
info.Size = UDim2.new(1, -10, 0, 150)
info.Position = UDim2.new(0, 5, 0, 28)
info.BackgroundTransparency = 1
info.TextColor3 = Color3.fromRGB(220, 220, 220)
info.Font = Enum.Font.Code; info.TextSize = 11
info.TextXAlignment = Enum.TextXAlignment.Left
info.TextYAlignment = Enum.TextYAlignment.Top
info.Text = "Loading..."
info.Parent = frame

task.spawn(function()
    while true do
        info.Text = string.format(
            "Refs: W=%s I=%s P=%s S=%s\nStatus: %s\nPlaced: %d | Broken: %d | Collect: %d\n[RightShift] Toggle",
            tostring(Refs.World ~= nil), tostring(Refs.Inv ~= nil),
            tostring(Refs.Punch ~= nil), tostring(Refs.SetTile ~= nil),
            State.Status, State.Placed, State.Broken, State.Collected
        )
        task.wait(0.3)
    end
end)

game:GetService("UserInputService").InputBegan:Connect(function(input, gp)
    if gp then return end
    if input.KeyCode == Enum.KeyCode.RightShift then
        State.Running = not State.Running
        State.Status = State.Running and "ON" or "OFF"
    end
end)

print("[Fines] === LOADED === Semua langkah selesai. Cek output di atas.")
