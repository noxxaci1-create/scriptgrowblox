--[[
    GrowBlox Standalone — Native GUI (No external dependency)
    Delta Executor | Auto Farm, Auto Clear, Auto Dirt, Auto Place & Break
    Semua GUI dibuat pakai Instance.new — nggak ada HttpGet, nggak ada WindUI
]]

-- ============================================================
-- 0. SESSION & IDENTITY
-- ============================================================
local G = (getgenv and getgenv()) or _G
for _, key in ipairs({ "__GrowBloxNative" }) do
    if G[key] and G[key].Cleanup then pcall(G[key].Cleanup) end
    G[key] = nil
end

local Session = {}
G.__GrowBloxNative = Session
local function alive() return G.__GrowBloxNative == Session end

local getIdent = getthreadidentity or get_thread_identity or getidentity or (syn and syn.get_thread_identity)
local setIdent = setthreadidentity or set_thread_identity or setidentity or (syn and syn.set_thread_identity)
local Ident = nil
if type(getIdent) == "function" then pcall(function() Ident = getIdent() end) end

local function exec(fn)
    if Ident and type(setIdent) == "function" then pcall(setIdent, Ident) end
    local ok, err = pcall(fn)
    if not ok then warn("[GrowBlox] " .. tostring(err)) end
    return ok
end

-- ============================================================
-- 1. SERVICES
-- ============================================================
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local WorldRemotes = ReplicatedStorage:WaitForChild("WorldRemotes")
local SetTileRemote = WorldRemotes:FindFirstChild("SetTile")
local TakeDropRemote = WorldRemotes:FindFirstChild("TakeDrop")

local ItemDB = require(Shared.ItemDB)
local InventoryModule = require(Shared.Inventory)
local NetOk, Net = pcall(require, Shared.Net)

-- ============================================================
-- 2. STATE
-- ============================================================
local State = {
    Running = false,
    Mode = "Place + Break",
    PlaceMs = 250,
    BreakMs = 220,
    AfterBreakMs = 300,
    SelectedId = nil,
    Offsets = {},
    CalibX = 0, CalibY = 0,
    AutoCollect = true,
    CollectRadius = 3,
    Visual = true,
    Cycles = 0, Placed = 0, Broken = 0, Collected = 0,
    LastAction = "-",
}

local Clear = {
    Running = false,
    IncludeBg = true,
    Collect = true,
    Broken = 0,
    Status = "-",
    Radius = 8,
}

local Dirt = {
    Running = false,
    BlockId = nil,
    RowCount = 5,
    RowGap = 2,
    Placed = 0,
    Status = "-",
}

-- ============================================================
-- 3. REFS & FINDERS
-- ============================================================
local getconsts = (debug and debug.getconstants) or getconstants
local getups = (debug and debug.getupvalues) or getupvalues

local Refs = {
    World = nil, Inv = nil, SetTile = nil, State = nil, Punch = nil, Drops = nil,
    Ready = false,
}

local function isSetTileFn(fn)
    if not getconsts then return false end
    if islclosure and not islclosure(fn) then return false end
    local ok, consts = pcall(getconsts, fn)
    if not ok or type(consts) ~= "table" then return false end
    local hasSend, hasPlaced, hasFlips = false, false, false
    for _, c in pairs(consts) do
        if c == "tile" or c == "SetTile" then hasSend = true
        elseif c == "placedAt" then hasPlaced = true
        elseif c == "flips" then hasFlips = true end
    end
    return hasSend and hasPlaced and hasFlips
end

local function isPunchFn(fn)
    if not getconsts then return false end
    if islclosure and not islclosure(fn) then return false end
    local ok, consts = pcall(getconsts, fn)
    if not ok or type(consts) ~= "table" then return false end
    local hasVend, hasMark = false, false
    for _, c in pairs(consts) do
        if c == "Empty the Vending Machine first!" then hasVend = true
        elseif c == "newCrack" or c == "HarvestProvider" then hasMark = true end
    end
    return hasVend and hasMark
end

local function isStateHolder(v)
    local fn = rawget(v, "state")
    if type(fn) ~= "function" then return false end
    local ok, s = pcall(fn)
    return ok and type(s) == "table" and type(s.x) == "number" and type(s.y) == "number"
end

-- Scan getgc dibatasi biar HP low-end nggak freeze
local function findRefs()
    Refs.World, Refs.Inv, Refs.SetTile, Refs.State, Refs.Punch, Refs.Drops = nil, nil, nil, nil, nil, nil
    Refs.Ready = false
    if not getgc then return false, "getgc tidak ada" end

    local gc = getgc(true)
    if type(gc) ~= "table" then return false, "getgc gagal" end

    local limit = math.min(#gc, 6000)
    for i = 1, limit do
        local v = gc[i]
        local tv = type(v)
        if tv == "table" then
            if not Refs.World then
                local ok, isW = pcall(function()
                    return type(rawget(v, "fg")) == "table" and type(rawget(v, "bg")) == "table"
                        and type(rawget(v, "w")) == "number" and type(rawget(v, "h")) == "number"
                        and rawget(v, "spawn") ~= nil
                end)
                if ok and isW then Refs.World = v end
            end
            if not Refs.Inv then
                local ok, isI = pcall(function()
                    return getmetatable(v) == InventoryModule and type(rawget(v, "slots")) == "table"
                        and rawget(v, "capacity") ~= nil
                end)
                if ok and isI then Refs.Inv = v end
            end
            if not Refs.State then
                local ok, isS = pcall(isStateHolder, v)
                if ok and isS then Refs.State = rawget(v, "state") end
            end
            if not Refs.Drops then
                local e = rawget(v, 1)
                if type(e) == "table" and rawget(e, "uid") ~= nil and rawget(e, "frame") ~= nil then
                    Refs.Drops = v
                end
            end
        elseif tv == "function" and (not Refs.SetTile or not Refs.Punch) then
            if not Refs.SetTile and isSetTileFn(v) then Refs.SetTile = v
            elseif not Refs.Punch and isPunchFn(v) then Refs.Punch = v end
        end
        if Refs.World and Refs.Inv and Refs.SetTile and Refs.State and Refs.Punch then break end
    end

    -- Coba ambil drop list dari World.dropList
    if not Refs.Drops and Refs.World then
        local dl = rawget(Refs.World, "dropList")
        if type(dl) == "function" then
            local ok, list = pcall(dl)
            if ok and type(list) == "table" then Refs.Drops = list end
        end
    end

    Refs.Ready = Refs.World ~= nil
    return Refs.Ready
end

-- ============================================================
-- 4. ITEM & INVENTORY
-- ============================================================
local function itemName(id)
    local it = ItemDB[id]
    return (it and it.name) or ("Item #" .. tostring(id))
end

local function invCount(id)
    if not Refs.Inv then return 0 end
    local ok, n = pcall(function() return Refs.Inv:count(id) end)
    return ok and n or 0
end

local function isPlaceable(id)
    local it = ItemDB[id]
    if not it then return false end
    if it.kind == "tool" or it.kind == "cloth" or it.kind == "clothes" or it.kind == "consumable" then return false end
    if it.lock or it.area then return false end
    return true
end

local function placeableIds()
    local ids = {}
    if Refs.Inv then
        for _, slot in ipairs(Refs.Inv.slots) do
            if slot.id and (slot.n or 0) > 0 and isPlaceable(slot.id) then
                ids[#ids + 1] = slot.id
            end
        end
    end
    table.sort(ids)
    return ids
end

-- ============================================================
-- 5. WORLD & TILE
-- ============================================================
local function tileAt(layer, x, y)
    local w = Refs.World
    if not w or x < 0 or y < 0 or x >= w.w or y >= w.h then return nil end
    local grid = w[layer]
    local row = grid and grid[y]
    return row and (row[x] or 0) or nil
end

local function getPlayerTile()
    if Refs.State then
        local ok, s = pcall(Refs.State)
        if ok and type(s) == "table" and type(s.x) == "number" then
            if s.active == false then return nil end
            return math.floor(s.x) + State.CalibX, math.floor(s.y - 0.475) + State.CalibY
        end
    end
    return nil
end

-- ============================================================
-- 6. PLACE & BREAK
-- ============================================================
local HitCount = {}
local PlacedAt = {}

local function sendSetTile(layer, x, y, id)
    if Refs.SetTile then
        local ok, err = pcall(Refs.SetTile, layer, x, y, id, false, false)
        if ok then return true end
        warn("[GrowBlox] setTile gagal: " .. tostring(err))
    end
    if NetOk and type(Net) == "table" and type(Net.tile) == "table" then
        local ok = pcall(Net.tile.send, {
            layer = (layer == "bg") and 2 or 1, x = x, y = y, id = id, flip = false,
        })
        if ok then return true end
    end
    if SetTileRemote then
        pcall(function() SetTileRemote:FireServer(layer, x, y, id, false) end)
        return true
    end
    return false
end

local function canBreak(id)
    if id == 0 then return false end
    local it = ItemDB[id]
    if not it then return true end
    if it.lock or it.area or it.vend or it.display then return false end
    local h = (it.kind == "seed") and 20 or it.hits
    return h == nil or h > 0
end

local function tryPlace(x, y)
    local sel = State.SelectedId
    if not sel then return nil end
    local fg = tileAt("fg", x, y)
    if fg == nil then return nil end
    local bg = tileAt("bg", x, y)
    local it = ItemDB[sel]
    local layer = (it and it.background) and "bg" or "fg"
    local cur = (layer == "bg") and bg or fg
    if not (cur == 0 and (layer == "bg" or fg == 0)) then return nil end
    if invCount(sel) <= 0 then return "habis" end

    sendSetTile(layer, x, y, sel)
    if Refs.Inv then pcall(function() Refs.Inv:remove(sel, 1) end) end
    local key = x .. "," .. y
    HitCount[key] = nil
    PlacedAt[key] = os.clock()
    State.Placed += 1
    State.LastAction = "Place " .. itemName(sel) .. " (" .. x .. "," .. y .. ")"
    return "place"
end

local function tryBreak(x, y, includeBg)
    if includeBg == nil then includeBg = true end
    local key = x .. "," .. y
    local fg = tileAt("fg", x, y)
    if fg == nil then return nil end
    local bg = tileAt("bg", x, y)
    local layer, id
    if fg ~= 0 then layer, id = "fg", fg
    elseif includeBg and bg ~= 0 then layer, id = "bg", bg end
    if not layer or not canBreak(id) then return nil end

    local t = PlacedAt[key]
    if t then
        local age = os.clock() - t
        if age < 0.32 then task.wait(0.32 - age) end
        PlacedAt[key] = nil
    end

    if Refs.Punch then
        local ok, err = pcall(Refs.Punch, x, y, nil, nil)
        if not ok then
            State.LastAction = "Error pukul: " .. tostring(err)
            return nil
        end
        if tileAt(layer, x, y) ~= id then
            State.Broken += 1
            State.LastAction = "Break " .. itemName(id) .. " (" .. x .. "," .. y .. ")"
            return "broke"
        end
        State.LastAction = "Pukul " .. itemName(id) .. " (" .. x .. "," .. y .. ")"
        return "hit"
    end

    -- Fallback: hitung pukulan manual
    local hc = HitCount[key]
    if not hc or hc.id ~= id or hc.layer ~= layer then
        hc = { id = id, layer = layer, n = 0 }
        HitCount[key] = hc
    end
    hc.n += 1
    local it = ItemDB[id]
    local need = (it and ((it.kind == "seed") and 20 or it.hits)) or 4
    if hc.n >= need then
        sendSetTile(layer, x, y, 0)
        HitCount[key] = nil
        State.Broken += 1
        State.LastAction = "Break " .. itemName(id) .. " (" .. x .. "," .. y .. ")"
        return "broke"
    end
    State.LastAction = "Pukul " .. itemName(id) .. " " .. hc.n .. "/" .. need
    return "hit"
end

-- ============================================================
-- 7. AUTO COLLECT
-- ============================================================
local function takeDrop(d)
    if type(d) ~= "table" then return false end
    local worldTake = Refs.World and rawget(Refs.World, "takeDrop")
    if type(worldTake) ~= "function" and not TakeDropRemote then return false end
    if d.taking or d.pending or d.display or (d.n or 0) <= 0 then return false end
    if d.armed == false and d.id ~= 112 then return false end

    local amount = d.n
    if d.id ~= 112 and Refs.Inv then
        local okr, room = pcall(function() return Refs.Inv:room(d.id) end)
        if okr and type(room) == "number" then amount = math.min(amount, room) end
    end
    if amount <= 0 then return false end

    d.taking = true
    if typeof(d.frame) == "Instance" then pcall(function() d.frame.Visible = false end) end
    local ok, taken
    if type(worldTake) == "function" then
        ok, taken = pcall(worldTake, d.uid, amount)
    else
        ok, taken = pcall(TakeDropRemote.InvokeServer, TakeDropRemote, d.uid, amount)
    end
    d.taking = false

    if not (ok and type(taken) == "number" and taken > 0) then
        d.refused = os.clock()
        if typeof(d.frame) == "Instance" then pcall(function() d.frame.Visible = not d.culled end) end
        return false
    end

    if d.id ~= 112 and Refs.Inv then
        pcall(function() Refs.Inv:add(d.id, taken) end)
    end
    d.n = math.max(0, (d.n or 0) - taken)
    if d.n <= 0 then
        local list = Refs.Drops
        if list then
            local i = table.find(list, d)
            if i then table.remove(list, i) end
        end
        if typeof(d.frame) == "Instance" then pcall(function() d.frame:Destroy() end) end
    else
        if typeof(d.frame) == "Instance" then pcall(function() d.frame.Visible = true end) end
    end
    State.Collected += taken
    State.LastAction = "Collect " .. itemName(d.id) .. " x" .. taken
    return true
end

local lastCollect = 0
local function collectTick()
    if not (State.Running or Clear.Running or Dirt.Running) then return end
    if not State.AutoCollect then return end
    local now = os.clock()
    if now - lastCollect < 0.15 then return end
    lastCollect = now

    local list = Refs.Drops
    if not list then return end
    local ok, s = false, nil
    if Refs.State then ok, s = pcall(Refs.State) end
    if not (ok and type(s) == "table" and type(s.x) == "number") then return end
    local cx, cy = s.x, s.y - 0.475
    local R = (State.CollectRadius or 3) + 0.5
    for i = #list, 1, -1 do
        local d = list[i]
        if type(d) == "table" and type(d.x) == "number" and (d.n or 0) > 0
            and math.abs(d.x - cx) <= R and math.abs(d.y - cy) <= R then
            task.spawn(takeDrop, d)
        end
    end
end

-- ============================================================
-- 8. AUTO FARM LOOP
-- ============================================================
local MAX_HITS = 20

local function farmTick()
    if not State.Running then return end
    local ptx, pty = getPlayerTile()
    if not ptx then return end

    local offsets = {}
    for key in pairs(State.Offsets) do
        local dx, dy = string.match(key, "^(-?%d+),(-?%d+)$")
        if dx then offsets[#offsets + 1] = { dx = tonumber(dx), dy = tonumber(dy) } end
    end
    if #offsets == 0 then return end
    table.sort(offsets, function(a, b)
        if a.dy ~= b.dy then return a.dy < b.dy end
        return a.dx < b.dx
    end)

    for _, o in ipairs(offsets) do
        if not State.Running then break end
        local tx, ty = ptx + o.dx, pty + o.dy
        local fg = tileAt("fg", tx, ty)
        if fg ~= nil then
            if State.Mode == "Place + Break" or State.Mode == "Place saja" then
                if fg == 0 then
                    local res = tryPlace(tx, ty)
                    if res == "habis" then
                        State.Running = false
                        State.LastAction = "Block habis"
                        break
                    end
                    task.wait(State.PlaceMs / 1000)
                end
            end

            if State.Mode == "Place + Break" or State.Mode == "Break saja" then
                local fg2 = tileAt("fg", tx, ty)
                if fg2 and fg2 ~= 0 then
                    local hitN = 0
                    while State.Running and hitN < MAX_HITS do
                        local res = tryBreak(tx, ty, true)
                        if res == "broke" or res == nil then break end
                        hitN += 1
                        task.wait(State.BreakMs / 1000)
                    end
                    task.wait(State.AfterBreakMs / 1000)
                end
            end
        end
    end
    State.Cycles += 1
end

-- ============================================================
-- 9. AUTO CLEAR WORLD LOOP
-- ============================================================
local function clearTick()
    if not Clear.Running then return end
    local w = Refs.World
    if not w then return end
    local ptx, pty = getPlayerTile()
    if not ptx then return end

    for y = 0, w.h - 1 do
        if not Clear.Running then break end
        for x = 0, w.w - 1 do
            if not Clear.Running then break end
            local fg = tileAt("fg", x, y)
            if fg and fg ~= 0 and canBreak(fg) then
                if math.abs(x - ptx) <= Clear.Radius and math.abs(y - pty) <= Clear.Radius then
                    local hitN = 0
                    while Clear.Running and hitN < MAX_HITS do
                        local res = tryBreak(x, y, Clear.IncludeBg)
                        if res == "broke" or res == nil then break end
                        hitN += 1
                        task.wait(State.BreakMs / 1000)
                    end
                    Clear.Broken += 1
                    Clear.Status = "Break (" .. x .. "," .. y .. ")"
                    task.wait(0.15)
                end
            end
        end
    end
    Clear.Status = "Selesai"
    Clear.Running = false
end

-- ============================================================
-- 10. AUTO DIRT FARM LOOP
-- ============================================================
local function dirtTick()
    if not Dirt.Running then return end
    local sel = Dirt.BlockId
    if not sel then
        Dirt.Status = "Pilih block dulu"
        Dirt.Running = false
        return
    end
    local ptx, pty = getPlayerTile()
    if not ptx then return end

    local placed = 0
    for row = 0, Dirt.RowCount - 1 do
        if not Dirt.Running then break end
        local y = pty - 1 - row * Dirt.RowGap
        for x = ptx - 4, ptx + 4 do
            if not Dirt.Running then break end
            if invCount(sel) <= 0 then
                Dirt.Status = "Block habis"
                Dirt.Running = false
                break
            end
            local fg = tileAt("fg", x, y)
            if fg == 0 then
                sendSetTile("fg", x, y, sel)
                if Refs.Inv then pcall(function() Refs.Inv:remove(sel, 1) end) end
                placed += 1
                Dirt.Placed += 1
                Dirt.Status = "Place (" .. x .. "," .. y .. ")"
                task.wait(0.15)
            end
        end
    end
    Dirt.Status = "Selesai (" .. placed .. " block)"
    Dirt.Running = false
end

-- ============================================================
-- 11. HEARTBEAT + LOOP
-- ============================================================
local HBConn = RunService.Heartbeat:Connect(function()
    if alive() then pcall(collectTick) end
end)

task.spawn(function()
    while alive() do
        task.wait(0.1)
        if State.Running then pcall(farmTick) end
        if Clear.Running then pcall(clearTick) end
        if Dirt.Running then pcall(dirtTick) end
    end
end)

-- ============================================================
-- 12. NATIVE GUI (Instance.new — tanpa WindUI)
-- ============================================================
local function makeGui()
    local ScreenGui = Instance.new("ScreenGui")
    ScreenGui.Name = "GrowBloxNative"
    ScreenGui.ResetOnSpawn = false
    ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    ScreenGui.Parent = PlayerGui

    local Main = Instance.new("Frame")
    Main.Name = "Main"
    Main.Size = UDim2.new(0, 420, 0, 520)
    Main.Position = UDim2.new(0.5, -210, 0.5, -260)
    Main.BackgroundColor3 = Color3.fromRGB(20, 20, 28)
    Main.BorderSizePixel = 0
    Main.Parent = ScreenGui
    Main.Active = true
    Main.Draggable = true

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 10)
    corner.Parent = Main

    local titleBar = Instance.new("Frame")
    titleBar.Size = UDim2.new(1, 0, 0, 36)
    titleBar.BackgroundColor3 = Color3.fromRGB(30, 30, 42)
    titleBar.BorderSizePixel = 0
    titleBar.Parent = Main
    local tc = Instance.new("UICorner")
    tc.CornerRadius = UDim.new(0, 10)
    tc.Parent = titleBar

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, -40, 1, 0)
    title.Position = UDim2.new(0, 12, 0, 0)
    title.BackgroundTransparency = 1
    title.Text = "GrowBlox Native — Vero"
    title.TextColor3 = Color3.fromRGB(255, 200, 80)
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.Font = Enum.Font.GothamBold
    title.TextSize = 15
    title.Parent = titleBar

    local closeBtn = Instance.new("TextButton")
    closeBtn.Size = UDim2.new(0, 28, 0, 28)
    closeBtn.Position = UDim2.new(1, -34, 0, 4)
    closeBtn.BackgroundColor3 = Color3.fromRGB(180, 50, 50)
    closeBtn.Text = "X"
    closeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    closeBtn.Font = Enum.Font.GothamBold
    closeBtn.TextSize = 14
    closeBtn.BorderSizePixel = 0
    closeBtn.Parent = titleBar
    local cc = Instance.new("UICorner")
    cc.CornerRadius = UDim.new(0, 6)
    cc.Parent = closeBtn
    closeBtn.MouseButton1Click:Connect(function()
        Session.Cleanup()
        ScreenGui:Destroy()
    end)

    local scroll = Instance.new("ScrollingFrame")
    scroll.Size = UDim2.new(1, -16, 1, -48)
    scroll.Position = UDim2.new(0, 8, 0, 40)
    scroll.BackgroundTransparency = 1
    scroll.BorderSizePixel = 0
    scroll.ScrollBarThickness = 4
    scroll.CanvasSize = UDim2.new(0, 0, 0, 0)
    scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
    scroll.Parent = Main

    local list = Instance.new("UIListLayout")
    list.Padding = UDim.new(0, 6)
    list.SortOrder = Enum.SortOrder.LayoutOrder
    list.Parent = scroll

    local yOff = 0
    local function addRow(inst, height)
        inst.Size = UDim2.new(1, -8, 0, height or 32)
        inst.LayoutOrder = yOff
        yOff += 1
        inst.Parent = scroll
        return inst
    end

    -- Header kecil
    local function addLabel(text, color)
        local l = Instance.new("TextLabel")
        l.BackgroundTransparency = 1
        l.Text = text
        l.TextColor3 = color or Color3.fromRGB(200, 200, 210)
        l.Font = Enum.Font.GothamBold
        l.TextSize = 13
        l.TextXAlignment = Enum.TextXAlignment.Left
        return addRow(l, 24)
    end

    local function addButton(text, color, cb)
        local b = Instance.new("TextButton")
        b.BackgroundColor3 = color or Color3.fromRGB(50, 50, 70)
        b.Text = text
        b.TextColor3 = Color3.fromRGB(255, 255, 255)
        b.Font = Enum.Font.Gotham
        b.TextSize = 13
        b.BorderSizePixel = 0
        local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 6); c.Parent = b
        b.MouseButton1Click:Connect(function()
            if cb then pcall(cb) end
        end)
        return addRow(b, 34)
    end

    local function addToggle(text, default, cb)
        local f = Instance.new("Frame")
        f.BackgroundColor3 = Color3.fromRGB(32, 32, 46)
        f.BorderSizePixel = 0
        local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 6); c.Parent = f
        local l = Instance.new("TextLabel")
        l.Size = UDim2.new(1, -60, 1, 0)
        l.Position = UDim2.new(0, 10, 0, 0)
        l.BackgroundTransparency = 1
        l.Text = text
        l.TextColor3 = Color3.fromRGB(230, 230, 240)
        l.Font = Enum.Font.Gotham
        l.TextSize = 13
        l.TextXAlignment = Enum.TextXAlignment.Left
        l.Parent = f
        local btn = Instance.new("TextButton")
        btn.Size = UDim2.new(0, 44, 0, 22)
        btn.Position = UDim2.new(1, -52, 0.5, -11)
        btn.BackgroundColor3 = default and Color3.fromRGB(70, 160, 90) or Color3.fromRGB(70, 70, 90)
        btn.Text = default and "ON" or "OFF"
        btn.TextColor3 = Color3.fromRGB(255, 255, 255)
        btn.Font = Enum.Font.GothamBold
        btn.TextSize = 11
        btn.BorderSizePixel = 0
        btn.Parent = f
        local bc = Instance.new("UICorner"); bc.CornerRadius = UDim.new(0, 5); bc.Parent = btn
        local state = default
        btn.MouseButton1Click:Connect(function()
            state = not state
            btn.BackgroundColor3 = state and Color3.fromRGB(70, 160, 90) or Color3.fromRGB(70, 70, 90)
            btn.Text = state and "ON" or "OFF"
            if cb then pcall(cb, state) end
        end)
        return addRow(f, 34)
    end

    local function addSlider(text, min, max, default, cb)
        local f = Instance.new("Frame")
        f.BackgroundColor3 = Color3.fromRGB(32, 32, 46)
        f.BorderSizePixel = 0
        local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 6); c.Parent = f
        local l = Instance.new("TextLabel")
        l.Size = UDim2.new(1, -70, 0, 16)
        l.Position = UDim2.new(0, 10, 0, 2)
        l.BackgroundTransparency = 1
        l.Text = text
        l.TextColor3 = Color3.fromRGB(230, 230, 240)
        l.Font = Enum.Font.Gotham
        l.TextSize = 12
        l.TextXAlignment = Enum.TextXAlignment.Left
        l.Parent = f
        local val = Instance.new("TextLabel")
        val.Size = UDim2.new(0, 50, 0, 16)
        val.Position = UDim2.new(1, -60, 0, 2)
        val.BackgroundTransparency = 1
        val.Text = tostring(default)
        val.TextColor3 = Color3.fromRGB(255, 200, 80)
        val.Font = Enum.Font.GothamBold
        val.TextSize = 12
        val.TextXAlignment = Enum.TextXAlignment.Right
        val.Parent = f

        local track = Instance.new("Frame")
        track.Size = UDim2.new(1, -20, 0, 6)
        track.Position = UDim2.new(0, 10, 0, 22)
        track.BackgroundColor3 = Color3.fromRGB(60, 60, 80)
        track.BorderSizePixel = 0
        track.Parent = f
        local tc = Instance.new("UICorner"); tc.CornerRadius = UDim.new(0, 3); tc.Parent = track

        local fill = Instance.new("Frame")
        fill.Size = UDim2.new((default - min) / (max - min), 0, 1, 0)
        fill.BackgroundColor3 = Color3.fromRGB(255, 200, 80)
        fill.BorderSizePixel = 0
        fill.Parent = track
        local fc = Instance.new("UICorner"); fc.CornerRadius = UDim.new(0, 3); fc.Parent = fill

        local dragging = false
        local function update(input)
            local rel = math.clamp((input.Position.X - track.AbsolutePosition.X) / track.AbsoluteSize.X, 0, 1)
            local v = math.floor(min + (max - min) * rel + 0.5)
            fill.Size = UDim2.new(rel, 0, 1, 0)
            val.Text = tostring(v)
            if cb then pcall(cb, v) end
        end
        track.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                dragging = true
                update(input)
            end
        end)
        track.InputEnded:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                dragging = false
            end
        end)
        UserInputService.InputChanged:Connect(function(input)
            if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
                update(input)
            end
        end)
        return addRow(f, 40)
    end

    local function addDropdown(text, values, cb)
        local f = Instance.new("Frame")
        f.BackgroundColor3 = Color3.fromRGB(32, 32, 46)
        f.BorderSizePixel = 0
        local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 6); c.Parent = f
        local l = Instance.new("TextLabel")
        l.Size = UDim2.new(1, -20, 0, 14)
        l.Position = UDim2.new(0, 10, 0, 2)
        l.BackgroundTransparency = 1
        l.Text = text
        l.TextColor3 = Color3.fromRGB(200, 200, 210)
        l.Font = Enum.Font.Gotham
        l.TextSize = 11
        l.TextXAlignment = Enum.TextXAlignment.Left
        l.Parent = f

        local btn = Instance.new("TextButton")
        btn.Size = UDim2.new(1, -20, 0, 22)
        btn.Position = UDim2.new(0, 10, 0, 18)
        btn.BackgroundColor3 = Color3.fromRGB(50, 50, 70)
        btn.Text = values[1] or "-"
        btn.TextColor3 = Color3.fromRGB(255, 255, 255)
        btn.Font = Enum.Font.Gotham
        btn.TextSize = 12
        btn.BorderSizePixel = 0
        btn.Parent = f
        local bc = Instance.new("UICorner"); bc.CornerRadius = UDim.new(0, 4); bc.Parent = btn

        local currentIndex = 1
        btn.MouseButton1Click:Connect(function()
            currentIndex += 1
            if currentIndex > #values then currentIndex = 1 end
            btn.Text = values[currentIndex]
            if cb then pcall(cb, values[currentIndex]) end
        end)
        return addRow(f, 44)
    end

    -- ===== BUILD UI =====
    addLabel("— SETUP —")
    addButton("Hubungkan ke Game (Scan getgc)", Color3.fromRGB(70, 120, 180), function()
        local ok, err = findRefs()
        if ok then
            addLabel("Terhubung: World OK | Inv " .. (Refs.Inv and "OK" or "NO")
                .. " | Punch " .. (Refs.Punch and "OK" or "NO") .. " | Drops " .. (Refs.Drops and "OK" or "NO"),
                Color3.fromRGB(100, 220, 120))
        else
            addLabel("Gagal: " .. tostring(err), Color3.fromRGB(230, 100, 100))
        end
    end)

    addButton("Refresh Daftar Block", Color3.fromRGB(80, 90, 140), function()
        local ids = placeableIds()
        if #ids == 0 then
            addLabel("Inventori kosong / belum kebaca", Color3.fromRGB(230, 100, 100))
            return
        end
        -- dropdown block farm & dirt
        local labels = {}
        for _, id in ipairs(ids) do
            labels[#labels + 1] = string.format("%s [%d]", itemName(id), id)
        end
        -- bikin dropdown baru (ganti yang lama)
        if FarmBlockDD then FarmBlockDD:Destroy() end
        FarmBlockDD = addDropdown("Block Auto Farm", labels, function(opt)
            local id = tonumber(string.match(opt or "", "%[(%d+)%]"))
            if id then State.SelectedId = id end
        end)
        if DirtBlockDD then DirtBlockDD:Destroy() end
        DirtBlockDD = addDropdown("Block Dirt Farm", labels, function(opt)
            local id = tonumber(string.match(opt or "", "%[(%d+)%]"))
            if id then Dirt.BlockId = id end
        end)
        State.SelectedId = State.SelectedId or ids[1]
        Dirt.BlockId = Dirt.BlockId or ids[1]
    end)

    addLabel("— AUTO FARM —")
    FarmBlockDD = addDropdown("Block Auto Farm", { "(refresh dulu)" }, function(opt)
        local id = tonumber(string.match(opt or "", "%[(%d+)%]"))
        if id then State.SelectedId = id end
    end)
    addDropdown("Mode", { "Place + Break", "Place saja", "Break saja" }, function(opt) State.Mode = opt end)
    addToggle("Auto Farm", false, function(v)
        State.Running = v
        if v and not Refs.World then findRefs() end
        if v and not State.SelectedId then
            addLabel("Pilih block dulu!", Color3.fromRGB(230, 100, 100))
            State.Running = false
        end
    end)
    addSlider("Jeda Place (ms)", 140, 600, State.PlaceMs, function(v) State.PlaceMs = v end)
    addSlider("Jeda Break (ms)", 200, 600, State.BreakMs, function(v) State.BreakMs = v end)
    addToggle("Auto Collect", true, function(v) State.AutoCollect = v end)
    addButton("Set Grid 5x5 (tengah = karakter)", Color3.fromRGB(80, 130, 80), function()
        State.Offsets = {}
        for dx = -2, 2 do
            for dy = -2, 2 do
                State.Offsets[dx .. "," .. dy] = true
            end
        end
        addLabel("Grid 5x5 aktif (25 tile)", Color3.fromRGB(100, 220, 120))
    end)
    addButton("Clear Grid", Color3.fromRGB(140, 80, 80), function()
        State.Offsets = {}
        addLabel("Grid dibersihkan", Color3.fromRGB(200, 200, 200))
    end)

    addLabel("— AUTO CLEAR WORLD —")
    addToggle("Clear World", false, function(v)
        Clear.Running = v
        if v and not Refs.World then findRefs() end
    end)
    addToggle("Ikut pecah background", true, function(v) Clear.IncludeBg = v end)
    addSlider("Radius Clear (tile)", 4, 20, Clear.Radius, function(v) Clear.Radius = v end)

    addLabel("— AUTO DIRT FARM —")
    DirtBlockDD = addDropdown("Block Dirt Farm", { "(refresh dulu)" }, function(opt)
        local id = tonumber(string.match(opt or "", "%[(%d+)%]"))
        if id then Dirt.BlockId = id end
    end)
    addSlider("Jumlah Baris", 1, 15, Dirt.RowCount, function(v) Dirt.RowCount = v end)
    addSlider("Jarak Antar Baris", 2, 4, Dirt.RowGap, function(v) Dirt.RowGap = v end)
    addToggle("Bangun Dirt Farm", false, function(v)
        Dirt.Running = v
        if v and not Refs.World then findRefs() end
    end)

    addLabel("— STATUS —")
    local statusLabel = addLabel("Idle", Color3.fromRGB(180, 180, 200))
    task.spawn(function()
        while alive() and statusLabel.Parent do
            task.wait(0.5)
            local parts = {}
            if State.Running then parts[#parts + 1] = "Farm ON" end
            if Clear.Running then parts[#parts + 1] = "Clear ON" end
            if Dirt.Running then parts[#parts + 1] = "Dirt ON" end
            if #parts == 0 then parts[#parts + 1] = "Idle" end
            parts[#parts + 1] = "| P:" .. State.Placed .. " B:" .. State.Broken .. " C:" .. State.Collected
            parts[#parts + 1] = State.LastAction
            statusLabel.Text = table.concat(parts, " ")
        end
    end)

    return ScreenGui
end

-- Coba bikin GUI — kalau gagal karena PlayerGui belum siap, tunggu
local okGui, errGui = pcall(makeGui)
if not okGui then
    warn("[GrowBlox] GUI gagal dibuat: " .. tostring(errGui))
    task.spawn(function()
        task.wait(2)
        pcall(makeGui)
    end)
end

-- Auto scan refs di awal (di-thread terpisah biar UI tetap muncul)
task.spawn(function()
    task.wait(0.5)
    if alive() then pcall(findRefs) end
end)

-- Cleanup
Session.Cleanup = function()
    State.Running = false
    Clear.Running = false
    Dirt.Running = false
    if HBConn then pcall(function() HBConn:Disconnect() end) end
end
