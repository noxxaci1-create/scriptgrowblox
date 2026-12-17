--[[
    GrowBlox Standalone — Compact Tab GUI
    Delta Executor | Auto Farm, Auto Clear, Auto Dirt, Auto Place & Break
    Tab-based (no scroll bug), 300x320, drag, minimize, close
]]

local G = (getgenv and getgenv()) or _G
for _, key in ipairs({ "__GrowBloxNative" }) do
    if G[key] and G[key].Cleanup then pcall(G[key].Cleanup) end
    G[key] = nil
end

local Session = {}
G.__GrowBloxNative = Session
local function alive() return G.__GrowBloxNative == Session end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local LocalPlayer = Players.LocalPlayer

local State = {
    Running = false, Mode = "Place + Break",
    PlaceMs = 250, BreakMs = 220, AfterBreakMs = 300,
    SelectedId = nil, Offsets = {}, CalibX = 0, CalibY = 0,
    AutoCollect = true, CollectRadius = 3,
    Cycles = 0, Placed = 0, Broken = 0, Collected = 0, LastAction = "-",
}
local Clear = { Running = false, IncludeBg = true, Collect = true, Broken = 0, Radius = 8 }
local Dirt = { Running = false, BlockId = nil, RowCount = 5, RowGap = 2, Placed = 0 }

local Refs = {
    World = nil, Inv = nil, SetTile = nil, State = nil, Punch = nil, Drops = nil,
    ItemDB = nil, InventoryModule = nil, Net = nil, SetTileRemote = nil, TakeDropRemote = nil,
    Ready = false,
}

local function loadGameModules()
    pcall(function()
        local Shared = ReplicatedStorage:FindFirstChild("Shared")
        if Shared then
            if Shared:FindFirstChild("ItemDB") then
                local ok1, res = pcall(require, Shared.ItemDB)
                if ok1 then Refs.ItemDB = res end
            end
            if Shared:FindFirstChild("Inventory") then
                local ok2, res = pcall(require, Shared.Inventory)
                if ok2 then Refs.InventoryModule = res end
            end
            if Shared:FindFirstChild("Net") then
                local ok3, res = pcall(require, Shared.Net)
                if ok3 then Refs.Net = res end
            end
        end
        local wr = ReplicatedStorage:FindFirstChild("WorldRemotes")
        if wr then
            Refs.SetTileRemote = wr:FindFirstChild("SetTile")
            Refs.TakeDropRemote = wr:FindFirstChild("TakeDrop")
        end
    end)
end

local getconsts = (debug and debug.getconstants) or getconstants

local function getUpvalues(fn)
    if debug and debug.getupvalues then
        local ok, ups = pcall(debug.getupvalues, fn)
        if ok and type(ups) == "table" then return ups end
    end
    local out = {}
    local gu = (debug and debug.getupvalue) or getupvalue
    if gu then
        for i = 1, 80 do
            local ok, v = pcall(gu, fn, i)
            if not ok then break end
            out[i] = v
        end
    end
    return out
end

local function isWorldTable(v)
    return type(v) == "table" and type(rawget(v, "fg")) == "table" and type(rawget(v, "bg")) == "table"
        and type(rawget(v, "w")) == "number" and type(rawget(v, "h")) == "number"
end
local function isInvTable(v)
    return type(v) == "table" and type(rawget(v, "slots")) == "table" and rawget(v, "capacity") ~= nil
end
local function isDropList(t)
    if type(t) ~= "table" or t == Refs.World then return false end
    local first = rawget(t, 1)
    if first == nil then return next(t) == nil end
    return type(first) == "table" and rawget(first, "uid") ~= nil and rawget(first, "frame") ~= nil
end

local function isSetTileFn(fn)
    if not getconsts then return false end
    if islclosure and not islclosure(fn) then return false end
    local ok, consts = pcall(getconsts, fn)
    if not ok or type(consts) ~= "table" then return false end
    local a, b, c = false, false, false
    for _, x in pairs(consts) do
        if x == "tile" or x == "SetTile" then a = true
        elseif x == "placedAt" then b = true
        elseif x == "flips" then c = true end
    end
    return a and b and c
end

local function isPunchFn(fn)
    if not getconsts then return false end
    if islclosure and not islclosure(fn) then return false end
    local ok, consts = pcall(getconsts, fn)
    if not ok or type(consts) ~= "table" then return false end
    local a, b = false, false
    for _, x in pairs(consts) do
        if x == "Empty the Vending Machine first!" then a = true
        elseif x == "newCrack" or x == "HarvestProvider" then b = true end
    end
    return a and b
end

local function isStateHolder(v)
    local fn = rawget(v, "state")
    if type(fn) ~= "function" then return false end
    local ok, s = pcall(fn)
    return ok and type(s) == "table" and type(s.x) == "number" and type(s.y) == "number"
end

local function findRefs(deep)
    if not getgc then return false, "getgc tidak ada" end
    if (not Refs.World or not Refs.Inv) and getconnections then
        local queue, seen, n = {}, {}, 0
        for _, name in ipairs({ "RenderStepped", "Heartbeat", "Stepped" }) do
            local okS, sig = pcall(function() return RunService[name] end)
            if okS and sig then
                local okC, conns = pcall(getconnections, sig)
                if okC and type(conns) == "table" then
                    for _, c in ipairs(conns) do
                        local okF, fn = pcall(function() return c.Function end)
                        if okF and type(fn) == "function" then queue[#queue + 1] = fn end
                    end
                end
            end
        end
        local i = 1
        while i <= #queue and n < 500 and not (Refs.World and Refs.Inv) do
            local fn = queue[i]; i += 1
            if not seen[fn] then
                seen[fn] = true; n += 1
                for _, u in pairs(getUpvalues(fn)) do
                    local tu = type(u)
                    if tu == "table" then
                        if not Refs.World and isWorldTable(u) then Refs.World = u end
                        if not Refs.Inv and isInvTable(u) then Refs.Inv = u end
                        if not Refs.Drops and isDropList(u) then Refs.Drops = u end
                    elseif tu == "function" and not seen[u] then
                        queue[#queue + 1] = u
                    end
                end
            end
        end
    end
    if not (Refs.World and Refs.Inv and Refs.State and Refs.Punch) then
        local okGc, gc = pcall(getgc, true)
        if okGc and type(gc) == "table" then
            local lim = deep and #gc or math.min(#gc, 25000)
            for i = 1, lim do
                local v = gc[i]
                local tv = type(v)
                if tv == "table" then
                    if not Refs.World and isWorldTable(v) then Refs.World = v end
                    if not Refs.Inv and isInvTable(v) then Refs.Inv = v end
                    if not Refs.Drops and isDropList(v) then Refs.Drops = v end
                    if not Refs.State then
                        local ok, isS = pcall(isStateHolder, v)
                        if ok and isS then Refs.State = rawget(v, "state") end
                    end
                    if Refs.World and Refs.Inv and Refs.Drops and Refs.State then break end
                elseif tv == "function" and (not Refs.SetTile or not Refs.Punch) then
                    if not Refs.SetTile and isSetTileFn(v) then Refs.SetTile = v
                    elseif not Refs.Punch and isPunchFn(v) then Refs.Punch = v end
                end
            end
        end
    end
    if not Refs.Drops and Refs.World then
        local dl = rawget(Refs.World, "dropList")
        if type(dl) == "function" then
            local ok, list = pcall(dl)
            if ok and isDropList(list) then Refs.Drops = list end
        end
        local wd = rawget(Refs.World, "dropTaken")
        if type(wd) == "function" then
            for _, u in pairs(getUpvalues(wd)) do
                if not Refs.Drops and isDropList(u) then Refs.Drops = u end
            end
        end
    end
    Refs.Ready = Refs.World ~= nil
    if Refs.Ready then return true end
    return false, "World tidak ketemu"
end

local function itemName(id)
    local it = Refs.ItemDB and Refs.ItemDB[id]
    return (it and it.name) or ("Item #" .. tostring(id))
end
local function invCount(id)
    if not Refs.Inv then return 0 end
    local ok, n = pcall(function() return Refs.Inv:count(id) end)
    return ok and n or 0
end
local function isPlaceable(id)
    local it = Refs.ItemDB and Refs.ItemDB[id]
    if not it then return false end
    if it.kind == "tool" or it.kind == "cloth" or it.kind == "clothes" or it.kind == "consumable" then return false end
    if it.lock or it.area then return false end
    return true
end
local function placeableIds()
    local ids = {}
    if Refs.Inv then
        for _, slot in ipairs(Refs.Inv.slots) do
            if slot.id and (slot.n or 0) > 0 and isPlaceable(slot.id) then ids[#ids + 1] = slot.id end
        end
    end
    table.sort(ids)
    return ids
end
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

local HitCount = {}
local PlacedAt = {}
local function sendSetTile(layer, x, y, id)
    if Refs.SetTile then
        local ok = pcall(Refs.SetTile, layer, x, y, id, false, false)
        if ok then return true end
    end
    if Refs.Net and type(Refs.Net.tile) == "table" then
        local ok = pcall(Refs.Net.tile.send, {
            layer = (layer == "bg") and 2 or 1, x = x, y = y, id = id, flip = false,
        })
        if ok then return true end
    end
    if Refs.SetTileRemote then
        pcall(function() Refs.SetTileRemote:FireServer(layer, x, y, id, false) end)
        return true
    end
    return false
end
local function canBreak(id)
    if id == 0 then return false end
    local it = Refs.ItemDB and Refs.ItemDB[id]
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
    local it = Refs.ItemDB and Refs.ItemDB[sel]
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
    State.LastAction = "Place " .. itemName(sel)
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
        local ok = pcall(Refs.Punch, x, y, nil, nil)
        if not ok then State.LastAction = "Error pukul"; return nil end
        if tileAt(layer, x, y) ~= id then
            State.Broken += 1
            State.LastAction = "Break " .. itemName(id)
            return "broke"
        end
        State.LastAction = "Pukul " .. itemName(id)
        return "hit"
    end
    local hc = HitCount[key]
    if not hc or hc.id ~= id or hc.layer ~= layer then
        hc = { id = id, layer = layer, n = 0 }
        HitCount[key] = hc
    end
    hc.n += 1
    local it = Refs.ItemDB and Refs.ItemDB[id]
    local need = (it and ((it.kind == "seed") and 20 or it.hits)) or 4
    if hc.n >= need then
        sendSetTile(layer, x, y, 0)
        HitCount[key] = nil
        State.Broken += 1
        State.LastAction = "Break " .. itemName(id)
        return "broke"
    end
    State.LastAction = "Pukul " .. itemName(id) .. " " .. hc.n .. "/" .. need
    return "hit"
end

local function takeDrop(d)
    if type(d) ~= "table" then return false end
    local worldTake = Refs.World and rawget(Refs.World, "takeDrop")
    if type(worldTake) ~= "function" and not Refs.TakeDropRemote then return false end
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
    if type(worldTake) == "function" then ok, taken = pcall(worldTake, d.uid, amount)
    else ok, taken = pcall(Refs.TakeDropRemote.InvokeServer, Refs.TakeDropRemote, d.uid, amount) end
    d.taking = false
    if not (ok and type(taken) == "number" and taken > 0) then
        d.refused = os.clock()
        if typeof(d.frame) == "Instance" then pcall(function() d.frame.Visible = not d.culled end) end
        return false
    end
    if d.id ~= 112 and Refs.Inv then pcall(function() Refs.Inv:add(d.id, taken) end) end
    d.n = math.max(0, (d.n or 0) - taken)
    if d.n <= 0 then
        local list = Refs.Drops
        if list then local i = table.find(list, d); if i then table.remove(list, i) end end
        if typeof(d.frame) == "Instance" then pcall(function() d.frame:Destroy() end) end
    else
        if typeof(d.frame) == "Instance" then pcall(function() d.frame.Visible = true end) end
    end
    State.Collected += taken
    State.LastAction = "Collect " .. itemName(d.id)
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
                    if res == "habis" then State.Running = false; break end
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
                    task.wait(0.15)
                end
            end
        end
    end
    Clear.Running = false
end

local function dirtTick()
    if not Dirt.Running then return end
    local sel = Dirt.BlockId
    if not sel then Dirt.Running = false; return end
    local ptx, pty = getPlayerTile()
    if not ptx then return end
    for row = 0, Dirt.RowCount - 1 do
        if not Dirt.Running then break end
        local y = pty - 1 - row * Dirt.RowGap
        for x = ptx - 4, ptx + 4 do
            if not Dirt.Running then break end
            if invCount(sel) <= 0 then Dirt.Running = false; break end
            local fg = tileAt("fg", x, y)
            if fg == 0 then
                sendSetTile("fg", x, y, sel)
                if Refs.Inv then pcall(function() Refs.Inv:remove(sel, 1) end) end
                Dirt.Placed += 1
                task.wait(0.15)
            end
        end
    end
    Dirt.Running = false
end

-- ============================================================
-- GUI TAB-BASED (no scroll)
-- ============================================================
local ScreenGui, Main, MinFloat, statusLabel, FarmBlockDD, DirtBlockDD
local Pages = {}
local TabBtns = {}

local function selectTab(name)
    for k, p in pairs(Pages) do
        p.Visible = (k == name)
    end
    for k, b in pairs(TabBtns) do
        b.BackgroundColor3 = (k == name) and Color3.fromRGB(70, 120, 180) or Color3.fromRGB(40, 40, 56)
    end
end

local function makeDraggable(frame, handle)
    local dragging, dragStart, startPos
    handle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos = frame.Position
        end
    end)
    UserInputService.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            local delta = input.Position - dragStart
            frame.Position = UDim2.new(
                startPos.X.Scale, startPos.X.Offset + delta.X,
                startPos.Y.Scale, startPos.Y.Offset + delta.Y
            )
        end
    end)
    UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end)
end

local function buildGui()
    local ok, err = pcall(function()
        local pg = LocalPlayer:WaitForChild("PlayerGui", 5)
        if not pg then error("PlayerGui tidak ada") end

        ScreenGui = Instance.new("ScreenGui")
        ScreenGui.Name = "GrowBloxNative_" .. tostring(os.clock())
        ScreenGui.ResetOnSpawn = false
        ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
        ScreenGui.Parent = pg

        Main = Instance.new("Frame")
        Main.Size = UDim2.new(0, 300, 0, 320)
        Main.Position = UDim2.new(0, 16, 0, 90)
        Main.BackgroundColor3 = Color3.fromRGB(20, 20, 28)
        Main.BorderSizePixel = 0
        Main.Active = true
        Main.Parent = ScreenGui
        local corner = Instance.new("UICorner"); corner.CornerRadius = UDim.new(0, 10); corner.Parent = Main

        -- Title
        local titleBar = Instance.new("Frame")
        titleBar.Size = UDim2.new(1, 0, 0, 32)
        titleBar.BackgroundColor3 = Color3.fromRGB(30, 30, 42)
        titleBar.BorderSizePixel = 0
        titleBar.Parent = Main
        local tc = Instance.new("UICorner"); tc.CornerRadius = UDim.new(0, 10); tc.Parent = titleBar

        local title = Instance.new("TextLabel")
        title.Size = UDim2.new(1, -70, 1, 0); title.Position = UDim2.new(0, 8, 0, 0)
        title.BackgroundTransparency = 1; title.Text = "GrowBlox — Vero"
        title.TextColor3 = Color3.fromRGB(255, 200, 80)
        title.TextXAlignment = Enum.TextXAlignment.Left
        title.Font = Enum.Font.GothamBold; title.TextSize = 12; title.Parent = titleBar

        local MinBtn = Instance.new("TextButton")
        MinBtn.Size = UDim2.new(0, 22, 0, 22); MinBtn.Position = UDim2.new(1, -54, 0, 5)
        MinBtn.BackgroundColor3 = Color3.fromRGB(60, 100, 160)
        MinBtn.Text = "—"; MinBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
        MinBtn.Font = Enum.Font.GothamBold; MinBtn.TextSize = 13; MinBtn.BorderSizePixel = 0
        MinBtn.Parent = titleBar
        local mc = Instance.new("UICorner"); mc.CornerRadius = UDim.new(0, 5); mc.Parent = MinBtn

        local CloseBtn = Instance.new("TextButton")
        CloseBtn.Size = UDim2.new(0, 22, 0, 22); CloseBtn.Position = UDim2.new(1, -28, 0, 5)
        CloseBtn.BackgroundColor3 = Color3.fromRGB(180, 50, 50)
        CloseBtn.Text = "X"; CloseBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
        CloseBtn.Font = Enum.Font.GothamBold; CloseBtn.TextSize = 11; CloseBtn.BorderSizePixel = 0
        CloseBtn.Parent = titleBar
        local cc = Instance.new("UICorner"); cc.CornerRadius = UDim.new(0, 5); cc.Parent = CloseBtn
        CloseBtn.MouseButton1Click:Connect(function()
            if Session.Cleanup then Session.Cleanup() end
            ScreenGui:Destroy()
        end)

        MinFloat = Instance.new("TextButton")
        MinFloat.Size = UDim2.new(0, 44, 0, 44)
        MinFloat.Position = UDim2.new(0, 16, 0, 90)
        MinFloat.BackgroundColor3 = Color3.fromRGB(30, 30, 42)
        MinFloat.Text = "GB"
        MinFloat.TextColor3 = Color3.fromRGB(255, 200, 80)
        MinFloat.Font = Enum.Font.GothamBold
        MinFloat.TextSize = 15
        MinFloat.BorderSizePixel = 0
        MinFloat.Active = true
        MinFloat.Parent = ScreenGui
        MinFloat.Visible = false
        local mfc = Instance.new("UICorner"); mfc.CornerRadius = UDim.new(1, 0); mfc.Parent = MinFloat

        MinBtn.MouseButton1Click:Connect(function() Main.Visible = false; MinFloat.Visible = true end)
        MinFloat.MouseButton1Click:Connect(function() Main.Visible = true; MinFloat.Visible = false end)

        makeDraggable(Main, titleBar)
        makeDraggable(MinFloat, MinFloat)

        -- Status label
        statusLabel = Instance.new("TextLabel")
        statusLabel.Size = UDim2.new(1, -12, 0, 20)
        statusLabel.Position = UDim2.new(0, 6, 0, 36)
        statusLabel.BackgroundColor3 = Color3.fromRGB(26, 26, 38)
        statusLabel.BorderSizePixel = 0
        statusLabel.Text = "Idle — tekan Hubungkan"
        statusLabel.TextColor3 = Color3.fromRGB(200, 200, 220)
        statusLabel.Font = Enum.Font.Gotham
        statusLabel.TextSize = 9
        statusLabel.TextXAlignment = Enum.TextXAlignment.Left
        statusLabel.Parent = Main
        local slc = Instance.new("UICorner"); slc.CornerRadius = UDim.new(0, 5); slc.Parent = statusLabel

        -- Tab buttons bar (4 tab: Setup, Farm, Clear, Dirt)
        local tabBar = Instance.new("Frame")
        tabBar.Size = UDim2.new(1, -12, 0, 24)
        tabBar.Position = UDim2.new(0, 6, 0, 60)
        tabBar.BackgroundTransparency = 1
        tabBar.Parent = Main
        local tabLayout = Instance.new("UIListLayout")
        tabLayout.FillDirection = Enum.FillDirection.Horizontal
        tabLayout.Padding = UDim.new(0, 4)
        tabLayout.Parent = tabBar

        -- Content area (placeholder, each page fill)
        local content = Instance.new("Frame")
        content.Size = UDim2.new(1, -12, 1, -90)
        content.Position = UDim2.new(0, 6, 0, 86)
        content.BackgroundTransparency = 1
        content.Parent = Main

        local function makePage(name)
            local p = Instance.new("Frame")
            p.Size = UDim2.new(1, 0, 1, 0)
            p.BackgroundTransparency = 1
            p.Visible = false
            p.Parent = content
            local l = Instance.new("UIListLayout")
            l.Padding = UDim.new(0, 4); l.SortOrder = Enum.SortOrder.LayoutOrder
            l.Parent = p
            Pages[name] = p
            return p
        end

        local function makeTabBtn(name, text, cb)
            local b = Instance.new("TextButton")
            b.Size = UDim2.new(0.25, -3, 1, 0)
            b.BackgroundColor3 = Color3.fromRGB(40, 40, 56)
            b.Text = text; b.TextColor3 = Color3.fromRGB(255, 255, 255)
            b.Font = Enum.Font.GothamBold; b.TextSize = 10; b.BorderSizePixel = 0
            b.Parent = tabBar
            local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 5); c.Parent = b
            b.MouseButton1Click:Connect(function()
                selectTab(name)
                if cb then pcall(cb) end
            end)
            TabBtns[name] = b
        end

        local function addRow(parent, inst, height)
            inst.Size = UDim2.new(1, 0, 0, height or 28)
            local n = #parent:GetChildren()
            inst.LayoutOrder = n
            inst.Parent = parent
            return inst
        end

        local function addButton(parent, text, color, cb)
            local b = Instance.new("TextButton")
            b.BackgroundColor3 = color or Color3.fromRGB(50, 50, 70)
            b.Text = text; b.TextColor3 = Color3.fromRGB(255, 255, 255)
            b.Font = Enum.Font.Gotham; b.TextSize = 11; b.BorderSizePixel = 0
            local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 5); c.Parent = b
            b.MouseButton1Click:Connect(function() if cb then pcall(cb) end end)
            return addRow(parent, b, 28)
        end

        local function addToggle(parent, text, default, cb)
            local f = Instance.new("Frame")
            f.BackgroundColor3 = Color3.fromRGB(32, 32, 46); f.BorderSizePixel = 0
            local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 5); c.Parent = f
            local l = Instance.new("TextLabel")
            l.Size = UDim2.new(1, -50, 1, 0); l.Position = UDim2.new(0, 8, 0, 0)
            l.BackgroundTransparency = 1; l.Text = text
            l.TextColor3 = Color3.fromRGB(230, 230, 240); l.Font = Enum.Font.Gotham
            l.TextSize = 11; l.TextXAlignment = Enum.TextXAlignment.Left; l.Parent = f
            local btn = Instance.new("TextButton")
            btn.Size = UDim2.new(0, 36, 0, 18); btn.Position = UDim2.new(1, -42, 0.5, -9)
            btn.BackgroundColor3 = default and Color3.fromRGB(70, 160, 90) or Color3.fromRGB(70, 70, 90)
            btn.Text = default and "ON" or "OFF"; btn.TextColor3 = Color3.fromRGB(255, 255, 255)
            btn.Font = Enum.Font.GothamBold; btn.TextSize = 9; btn.BorderSizePixel = 0; btn.Parent = f
            local bc = Instance.new("UICorner"); bc.CornerRadius = UDim.new(0, 4); bc.Parent = btn
            local state = default
            btn.MouseButton1Click:Connect(function()
                state = not state
                btn.BackgroundColor3 = state and Color3.fromRGB(70, 160, 90) or Color3.fromRGB(70, 70, 90)
                btn.Text = state and "ON" or "OFF"
                if cb then pcall(cb, state) end
            end)
            return addRow(parent, f, 28)
        end

        local function addSlider(parent, text, min, max, default, cb)
            local f = Instance.new("Frame")
            f.BackgroundColor3 = Color3.fromRGB(32, 32, 46); f.BorderSizePixel = 0
            local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 5); c.Parent = f
            local l = Instance.new("TextLabel")
            l.Size = UDim2.new(1, -60, 0, 14); l.Position = UDim2.new(0, 8, 0, 2)
            l.BackgroundTransparency = 1; l.Text = text
            l.TextColor3 = Color3.fromRGB(230, 230, 240); l.Font = Enum.Font.Gotham
            l.TextSize = 10; l.TextXAlignment = Enum.TextXAlignment.Left; l.Parent = f
            local val = Instance.new("TextLabel")
            val.Size = UDim2.new(0, 44, 0, 14); val.Position = UDim2.new(1, -50, 0, 2)
            val.BackgroundTransparency = 1; val.Text = tostring(default)
            val.TextColor3 = Color3.fromRGB(255, 200, 80); val.Font = Enum.Font.GothamBold
            val.TextSize = 10; val.TextXAlignment = Enum.TextXAlignment.Right; val.Parent = f
            local track = Instance.new("Frame")
            track.Size = UDim2.new(1, -16, 0, 5); track.Position = UDim2.new(0, 8, 0, 18)
            track.BackgroundColor3 = Color3.fromRGB(60, 60, 80); track.BorderSizePixel = 0; track.Parent = f
            local tc = Instance.new("UICorner"); tc.CornerRadius = UDim.new(0, 3); tc.Parent = track
            local fill = Instance.new("Frame")
            fill.Size = UDim2.new((default - min) / (max - min), 0, 1, 0)
            fill.BackgroundColor3 = Color3.fromRGB(255, 200, 80); fill.BorderSizePixel = 0; fill.Parent = track
            local fc = Instance.new("UICorner"); fc.CornerRadius = UDim.new(0, 3); fc.Parent = fill
            local draggingS = false
            local function update(input)
                local rel = math.clamp((input.Position.X - track.AbsolutePosition.X) / track.AbsoluteSize.X, 0, 1)
                local v = math.floor(min + (max - min) * rel + 0.5)
                fill.Size = UDim2.new(rel, 0, 1, 0); val.Text = tostring(v)
                if cb then pcall(cb, v) end
            end
            track.InputBegan:Connect(function(input)
                if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                    draggingS = true; update(input)
                end
            end)
            track.InputEnded:Connect(function(input)
                if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                    draggingS = false
                end
            end)
            UserInputService.InputChanged:Connect(function(input)
                if draggingS and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
                    update(input)
                end
            end)
            return addRow(parent, f, 30)
        end

        local function addDropdown(parent, text, values, cb)
            local f = Instance.new("Frame")
            f.BackgroundColor3 = Color3.fromRGB(32, 32, 46); f.BorderSizePixel = 0
            local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 5); c.Parent = f
            local l = Instance.new("TextLabel")
            l.Size = UDim2.new(1, -16, 0, 12); l.Position = UDim2.new(0, 8, 0, 2)
            l.BackgroundTransparency = 1; l.Text = text
            l.TextColor3 = Color3.fromRGB(200, 200, 210); l.Font = Enum.Font.Gotham
            l.TextSize = 9; l.TextXAlignment = Enum.TextXAlignment.Left; l.Parent = f
            local btn = Instance.new("TextButton")
            btn.Size = UDim2.new(1, -16, 0, 18); btn.Position = UDim2.new(0, 8, 0, 14)
            btn.BackgroundColor3 = Color3.fromRGB(50, 50, 70); btn.Text = values[1] or "-"
            btn.TextColor3 = Color3.fromRGB(255, 255, 255); btn.Font = Enum.Font.Gotham
            btn.TextSize = 10; btn.BorderSizePixel = 0; btn.Parent = f
            local bc = Instance.new("UICorner"); bc.CornerRadius = UDim.new(0, 4); bc.Parent = btn
            local currentIndex = 1
            local currentValues = values
            btn.MouseButton1Click:Connect(function()
                currentIndex += 1
                if currentIndex > #currentValues then currentIndex = 1 end
                btn.Text = currentValues[currentIndex]
                if cb then pcall(cb, currentValues[currentIndex]) end
            end)
            f.Refresh = function(newValues)
                currentValues = newValues or currentValues
                currentIndex = 1
                btn.Text = currentValues[1] or "-"
                if cb then pcall(cb, currentValues[1]) end
            end
            return addRow(parent, f, 36)
        end

        -- Pages
        local setupPage = makePage("setup")
        local farmPage = makePage("farm")
        local clearPage = makePage("clear")
        local dirtPage = makePage("dirt")

        -- Tab buttons
        makeTabBtn("setup", "Setup")
        makeTabBtn("farm", "Farm")
        makeTabBtn("clear", "Clear")
        makeTabBtn("dirt", "Dirt")

        -- Setup page
        addButton(setupPage, "Hubungkan ke Game (Scan getgc)", Color3.fromRGB(70, 120, 180), function()
            loadGameModules()
            local ok, err = findRefs(true)
            if ok then
                statusLabel.Text = "OK: W|I|P|D " .. (Refs.World and "✓" or "x") .. (Refs.Inv and "✓" or "x")
                    .. (Refs.Punch and "✓" or "x") .. (Refs.Drops and "✓" or "x")
            else
                statusLabel.Text = "Gagal: " .. tostring(err or "World tidak ketemu")
            end
        end)
        addButton(setupPage, "Refresh Daftar Block", Color3.fromRGB(80, 90, 140), function()
            loadGameModules()
            if not Refs.Inv then findRefs(false) end
            local ids = placeableIds()
            if #ids == 0 then statusLabel.Text = "Inventori kosong"; return end
            local labels = {}
            for _, id in ipairs(ids) do labels[#labels + 1] = string.format("%s [%d]", itemName(id), id) end
            if FarmBlockDD and FarmBlockDD.Refresh then FarmBlockDD.Refresh(labels) end
            if DirtBlockDD and DirtBlockDD.Refresh then DirtBlockDD.Refresh(labels) end
            State.SelectedId = ids[1]; Dirt.BlockId = ids[1]
            statusLabel.Text = "Block: " .. #labels .. " item"
        end)
        addButton(setupPage, "Set Grid 5x5 (tengah = karakter)", Color3.fromRGB(80, 130, 80), function()
            State.Offsets = {}
            for dx = -2, 2 do
                for dy = -2, 2 do State.Offsets[dx .. "," .. dy] = true end
            end
            statusLabel.Text = "Grid 5x5 aktif"
        end)
        addButton(setupPage, "Clear Grid", Color3.fromRGB(140, 80, 80), function()
            State.Offsets = {}
            statusLabel.Text = "Grid dibersihkan"
        end)

        -- Farm page
        FarmBlockDD = addDropdown(farmPage, "Block Auto Farm", { "(refresh dulu)" }, function(opt)
            local id = tonumber(string.match(opt or "", "%[(%d+)%]"))
            if id then State.SelectedId = id end
        end)
        addDropdown(farmPage, "Mode", { "Place + Break", "Place saja", "Break saja" }, function(opt) State.Mode = opt end)
        addToggle(farmPage, "Auto Farm", false, function(v)
            State.Running = v
            if v and not Refs.World then findRefs(false) end
            if v and not State.SelectedId then
                statusLabel.Text = "Pilih block dulu!"
                State.Running = false
            end
        end)
        addSlider(farmPage, "Jeda Place (ms)", 140, 600, State.PlaceMs, function(v) State.PlaceMs = v end)
        addSlider(farmPage, "Jeda Break (ms)", 200, 600, State.BreakMs, function(v) State.BreakMs = v end)
        addToggle(farmPage, "Auto Collect", true, function(v) State.AutoCollect = v end)

        -- Clear page
        addToggle(clearPage, "Clear World", false, function(v)
            Clear.Running = v
            if v and not Refs.World then findRefs(false) end
        end)
        addToggle(clearPage, "Ikut pecah background", true, function(v) Clear.IncludeBg = v end)
        addSlider(clearPage, "Radius Clear (tile)", 4, 20, Clear.Radius, function(v) Clear.Radius = v end)
        addButton(clearPage, "Clear Grid", Color3.fromRGB(140, 80, 80), function()
            State.Offsets = {}
            statusLabel.Text = "Grid dibersihkan"
        end)

        -- Dirt page
        DirtBlockDD = addDropdown(dirtPage, "Block Dirt Farm", { "(refresh dulu)" }, function(opt)
            local id = tonumber(string.match(opt or "", "%[(%d+)%]"))
            if id then Dirt.BlockId = id end
        end)
        addSlider(dirtPage, "Jumlah Baris", 1, 15, Dirt.RowCount, function(v) Dirt.RowCount = v end)
        addSlider(dirtPage, "Jarak Antar Baris", 2, 4, Dirt.RowGap, function(v) Dirt.RowGap = v end)
        addToggle(dirtPage, "Bangun Dirt Farm", false, function(v)
            Dirt.Running = v
            if v and not Refs.World then findRefs(false) end
        end)

        selectTab("setup")

        task.spawn(function()
            while alive() and statusLabel and statusLabel.Parent do
                task.wait(0.5)
                if statusLabel.Text:sub(1, 2) ~= "Id" and statusLabel.Text:sub(1, 2) ~= "OK"
                    and statusLabel.Text:sub(1, 5) ~= "Gagal" and statusLabel.Text:sub(1, 5) ~= "Block" then
                    local parts = {}
                    if State.Running then parts[#parts + 1] = "Farm" end
                    if Clear.Running then parts[#parts + 1] = "Clear" end
                    if Dirt.Running then parts[#parts + 1] = "Dirt" end
                    if #parts == 0 then parts[#parts + 1] = "Idle" end
                    parts[#parts + 1] = "P:" .. State.Placed .. " B:" .. State.Broken .. " C:" .. State.Collected
                    statusLabel.Text = table.concat(parts, " ")
                end
            end
        end)
    end)
    if not ok then warn("[GrowBlox] buildGui error: " .. tostring(err)) end
    return ok
end

if not buildGui() then
    task.spawn(function() task.wait(1); buildGui() end)
end

loadGameModules()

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

task.spawn(function()
    task.wait(1)
    if alive() then pcall(findRefs) end
end)

Session.Cleanup = function()
    State.Running = false
    Clear.Running = false
    Dirt.Running = false
    if HBConn then pcall(function() HBConn:Disconnect() end) end
end
