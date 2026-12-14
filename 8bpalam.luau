--[[
    BILLIARD EXTENDED LINE v20.0  —  "ZERO FLICKER + LONG BOUNCE"
    
    ✅ ANTI-KEDIP TOTAL: Garis hanya hilang jika bola putih bergerak.
    ✅ BOUNCE JAUH: LINE_SECONDS = 6.0 (bisa sampai 10 bounce).
    ✅ CACHE STICKY: Garis lama tetap tampil saat geser aim, tidak pernah blank.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players           = game:GetService("Players")
local RunService        = game:GetService("RunService")

local BilliardConfig = require(ReplicatedStorage.MiniGames.Billiard.Config)
local Physics        = require(ReplicatedStorage.MiniGames.Billiard.Physics)

local LocalPlayer = Players.LocalPlayer
local pScripts = LocalPlayer
    :WaitForChild("PlayerScripts")
    :WaitForChild("MiniGames")
    :WaitForChild("Billiard")
local TableView = require(pScripts:WaitForChild("TableView"))

task.wait(2)

-- ══════════════════════════════════════════════════════
-- ⚙️  TUNABLE (PERBAIKAN UTAMA)
-- ══════════════════════════════════════════════════════
local ASSUMED_POWER    = 0.5
local SPIN_X, SPIN_Y   = 0, 0
local LINE_SECONDS     = 6.0   -- Dinaikkan dari 3.0 agar bounce 2-3 terlihat
local MAX_RAIL_BOUNCES = 10    -- Dinaikkan dari 6
local RT_MIN_INTERVAL  = 0.016
local RT_CPU_SHARE     = 0.25
local CUE_MOVE_THRESH  = 0.25  -- Jarak bola putih (0.5 studs)
local DETECT_INTERVAL  = 0.5
local SHOW_HUD         = true
local SLIDE_SAMPLES    = 4
-- ══════════════════════════════════════════════════════

local CFG       = BilliardConfig.Physics
local RollDrag  = CFG.RollDrag
local u146      = CFG.RollFriction / CFG.RollDrag
local Radius    = Physics.Radius
local Pockets   = Physics.Pockets

local origSimulate = Physics.Simulate
assert(type(origSimulate) == "function", "[Line v20] Physics.Simulate tidak ditemukan")

local ORIG_MAXTIME = CFG.MaxTime
local CAN_MUTATE   = pcall(function() CFG.MaxTime = ORIG_MAXTIME end)

local function runSync(map, dx, dy, horizon)
    local t0 = os.clock()
    pcall(function() CFG.MaxTime = horizon end)
    local ok, res = pcall(origSimulate, map, {
        DirX = dx, DirY = dy, Power = ASSUMED_POWER, SpinX = SPIN_X, SpinY = SPIN_Y,
    })
    pcall(function() CFG.MaxTime = ORIG_MAXTIME end)
    return ok, res, os.clock() - t0
end

local manualMode, manualGroup = nil, nil

_G.SetAssumedPower = function(p)
    ASSUMED_POWER = math.clamp(tonumber(p) or 0.5, 0, 1)
    print(string.format("[Line v20] Power=%.2f", ASSUMED_POWER))
end

_G.SetSpin = function(x, y)
    SPIN_X = math.clamp(tonumber(x) or 0, -1, 1)
    SPIN_Y = math.clamp(tonumber(y) or 0, -1, 1)
    print(string.format("[Line v20] Spin x=%.2f y=%.2f", SPIN_X, SPIN_Y))
end

_G.SetMode = function(m)
    m = tonumber(m)
    if m == 8 or m == 9 then manualMode = m else manualMode = nil end
    print("[Line v20] Mode manual:", tostring(manualMode or "AUTO"))
end

_G.SetGroup = function(g)
    local s = string.lower(tostring(g or ""))
    if s == "solid" or s == "kecil" or s == "penuh" then manualGroup = "Solid"
    elseif s == "stripe" or s == "besar" or s == "belang" then manualGroup = "Stripe"
    elseif s == "open" or s == "bebas" then manualGroup = "Open"
    else manualGroup = nil end
    print("[Line v20] Grup manual:", tostring(manualGroup or "AUTO"))
end

local function getBallGroup(id)
    if id == 0 then return "Cue" end
    if id == 8 then return "Eight" end
    if id >= 1 and id <= 7 then return "Solid" end
    if id >= 9 and id <= 15 then return "Stripe" end
    return "Unknown"
end

local function t2w(view, tx, ty)
    local ok, cf = pcall(function() return view:ToWorld(tx, ty) end)
    if ok and cf then
        if typeof(cf) == "Vector3" then return cf + Vector3.new(0, 0.5, 0) end
        return cf.Position + Vector3.new(0, 0.5, 0)
    end
    return Vector3.new(tx, 0.8, ty)
end

local lastWarn = nil
local function warnOnce(msg)
    msg = tostring(msg)
    if msg ~= lastWarn then lastWarn = msg; warn("[Line v20] " .. msg) end
end

-- ══════════════════════════════════════════════════════
-- SUMBER POSISI BOLA
-- ══════════════════════════════════════════════════════
local capturedBalls, tableState, scannedBalls = nil, nil, nil
local lastScan = 0
local sourceName = nil

local function readXY(b)
    if type(b) ~= "table" then return nil end
    local x, y = b.x or b.X, b.y or b.Y
    if type(x) == "number" and type(y) == "number" then return x, y end
    return nil
end

local function looksLikeBalls(t)
    if type(t) ~= "table" then return false end
    local n = 0
    for k, b in pairs(t) do
        if type(k) == "number" and k >= 0 and k <= 15 and readXY(b) then
            n = n + 1
            if n >= 2 then return true end
        end
    end
    return false
end

local hookedPhysics, hookedView = {}, {}

for _, name in ipairs({ "Predict", "IsFree", "NearestFree", "FreeSpot" }) do
    local f = Physics[name]
    if type(f) == "function" then
        local ok = pcall(function()
            Physics[name] = function(balls, ...)
                if type(balls) == "table" and balls ~= capturedBalls and looksLikeBalls(balls) then
                    capturedBalls = balls
                end
                return f(balls, ...)
            end
        end)
        if ok then hookedPhysics[name] = f end
    end
end

for _, name in ipairs({ "Render", "Update", "SetState", "Sync", "Apply", "Refresh" }) do
    local f = TableView[name]
    if type(f) == "function" then
        local ok = pcall(function()
            TableView[name] = function(self, state, ...)
                if type(state) == "table" then
                    local b = state.balls or state.Balls or state.Bola
                    if looksLikeBalls(b) or looksLikeBalls(state) then tableState = state end
                end
                return f(self, state, ...)
            end
        end)
        if ok then hookedView[name] = f end
    end
end

local function findInView(view)
    local best, bestScore = nil, 0
    local seen = {}
    local function scan(t, depth)
        if seen[t] or depth > 3 then return end
        seen[t] = true
        if depth > 0 and looksLikeBalls(t) then
            local score = 0
            for _ in pairs(t) do score = score + 1 end
            if t[0] then score = score + 5 end
            if score > bestScore then best, bestScore = t, score end
        end
        for _, v in pairs(t) do
            if type(v) == "table" and not seen[v] then scan(v, depth + 1) end
        end
    end
    pcall(scan, view, 0)
    return best
end

local function currentBallSource(view, now)
    if capturedBalls then return capturedBalls, "predict-hook" end
    if tableState then
        local b = tableState.balls or tableState.Balls or tableState.Bola
        if looksLikeBalls(b) then return b, "state.balls" end
        if looksLikeBalls(tableState) then return tableState, "state" end
    end
    if now - lastScan > 1 then
        lastScan = now
        scannedBalls = findInView(view)
    end
    if scannedBalls then return scannedBalls, "view-scan" end
    return nil, nil
end

local function snapshot(src, cueX, cueY, pred)
    local map = {}
    if src then
        for k, b in pairs(src) do
            if type(k) == "number" and k >= 1 and k <= 15 then
                local x, y = readXY(b)
                if x then map[k] = { x = x, y = y } end
            end
        end
    end
    map[0] = { x = cueX, y = cueY }
    if pred and pred.Ball and not map[pred.Ball] and pred.ObjectX then
        map[pred.Ball] = {
            x = pred.X + pred.ObjectX * Radius * 2,
            y = pred.Y + pred.ObjectY * Radius * 2,
        }
    end
    return map
end

-- ══════════════════════════════════════════════════════
-- WARNA
-- ══════════════════════════════════════════════════════
local C_CUE    = Color3.fromRGB(255, 255, 255)
local C_AFTER  = Color3.fromRGB(0,   210, 255)
local C_OBJ    = Color3.fromRGB(255, 170,  40)
local C_RING   = Color3.fromRGB(160, 160, 160)
local C_RING_A = Color3.fromRGB(50,  255,  90)
local C_TARGET = Color3.fromRGB(90,  200,  80)
local C_BAD    = Color3.fromRGB(235, 60,   60)

local W_MAIN, W_AFTER, W_OBJ = 0.15, 0.12, 0.15

-- ══════════════════════════════════════════════════════
-- DETEKSI MODE & GRUP
-- ══════════════════════════════════════════════════════
local S  = BilliardConfig.Strings or {}
local GC = BilliardConfig.Gui or {}
local SG = S.Groups or {}

local function up(x) return string.upper(tostring(x or "")) end

local W_SOLID  = up(SG.Solid  or "PENUH")
local W_STRIPE = up(SG.Stripe or "BELANG")

local function groupOfWord(u)
    if u:find(W_SOLID, 1, true) then return "Solid" end
    if u:find(W_STRIPE, 1, true) then return "Stripe" end
    return nil
end

local function otherGroup(g)
    if g == "Solid" then return "Stripe" end
    if g == "Stripe" then return "Solid" end
    return nil
end

local function fmtToPattern(fmt)
    local out, i = {}, 1
    while i <= #fmt do
        local two = fmt:sub(i, i + 1)
        if two == "%s" then out[#out + 1] = "(.-)"; i = i + 2
        elseif two == "%d" then out[#out + 1] = "(%d+)"; i = i + 2
        else
            local ch = string.upper(fmt:sub(i, i))
            if ch:find("[%^%$%(%)%.%[%]%*%+%-%?%%]") then ch = "%" .. ch end
            out[#out + 1] = ch
            i = i + 1
        end
    end
    return "^" .. table.concat(out) .. "$"
end

local P_ASSIGNED = fmtToPattern(S.Assigned or "%s dapat bola %s")
local P_TARGET   = fmtToPattern(S.TargetBall or "TARGET: BOLA %d")
local W_MODE8    = up(S.Mode or "8-BALL")
local W_MODE9    = up(S.Mode9 or "9-BALL")

local myNames = {}
do
    local n1, n2 = up(LocalPlayer.DisplayName), up(LocalPlayer.Name)
    if #n1 >= 2 then myNames[#myNames + 1] = n1 end
    if #n2 >= 2 and n2 ~= n1 then myNames[#myNames + 1] = n2 end
end

local function isMine(u)
    for _, n in ipairs(myNames) do
        if u:find(n, 1, true) then return true end
    end
    return false
end

local function guiRoot()
    local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if not pg then return nil end
    local sg = pg:FindFirstChild(GC.ScreenGui or "MiniGames")
    return sg and sg:FindFirstChild(GC.Root or "Billiard")
end

local function visibleTexts(root)
    local out = {}
    for _, o in ipairs(root:GetDescendants()) do
        if o:IsA("TextLabel") or o:IsA("TextButton") then
            local t = o.Text
            if type(t) == "string" and t ~= "" then
                local vis, cur = true, o
                while cur and cur ~= root do
                    if cur:IsA("GuiObject") and not cur.Visible then vis = false; break end
                    cur = cur.Parent
                end
                if vis then out[#out + 1] = { o = o, up = up(t), raw = t } end
            end
        end
    end
    return out
end

local function cardGroup(entry, root)
    local A = entry.o.Parent
    for _ = 1, 4 do
        if not A or A == root then return nil end
        local found, n = nil, 0
        local seen = {}
        for _, d in ipairs(A:GetDescendants()) do
            if d:IsA("TextLabel") or d:IsA("TextButton") then
                local g = groupOfWord(up(d.Text))
                if g and not seen[g] then seen[g] = true; found = g; n = n + 1 end
            end
        end
        if n == 1 then return found end
        if n >= 2 then return nil end
        A = A.Parent
    end
    return nil
end

local function scanGui()
    local root = guiRoot()
    if not root then return nil end
    local res = {}
    local texts = visibleTexts(root)

    local h8, h9 = false, false
    for _, t in ipairs(texts) do
        if t.up:find(W_MODE9, 1, true) or t.up:match(P_TARGET) then h9 = true end
        if t.up:find(W_MODE8, 1, true) then h8 = true end
        local who, what = t.up:match(P_ASSIGNED)
        if who and what then
            local g = groupOfWord(what)
            if g then res.group = isMine(who) and g or otherGroup(g) end
        end
    end
    if h9 and not h8 then res.mode = 9 elseif h8 and not h9 then res.mode = 8 end

    if not res.group and #myNames > 0 then
        local top = root:FindFirstChild(GC.Top or "Top")
        local cards = top and visibleTexts(top) or texts
        local cardRoot = top or root
        for _, t in ipairs(cards) do
            if isMine(t.up) and not t.up:match(P_ASSIGNED) then
                local g = cardGroup(t, cardRoot)
                if g then res.group = g; break end
            end
        end
    end
    return res
end

local R = { mode = 8, modeSrc = "default", group = "Open", groupSrc = "default", set = {}, count = 0, key = "8|Open" }
local guiMode, guiGroup, inferMode = nil, nil, nil
local prevCount = 0

local function updateRules(src)
    local set, count, maxId = {}, 0, 0
    for id = 1, 15 do
        local b = src and src[id]
        if b and readXY(b) then set[id] = true; count = count + 1; maxId = id end
    end
    local all9 = true
    for id = 1, 9 do if not set[id] then all9 = false end end

    if count == 15 and prevCount ~= 15 then
        guiGroup, guiMode, inferMode = nil, nil, 8
    elseif count == 9 and maxId == 9 and all9 and prevCount ~= 9 then
        guiGroup, guiMode, inferMode = nil, nil, 9
    end
    if maxId >= 10 then inferMode = 8
    elseif inferMode == nil and set[9] then inferMode = 9 end
    prevCount = count

    local g = scanGui()
    if g then
        if g.mode then guiMode = g.mode end
        if g.group then guiGroup = g.group end
    end

    local mode, msrc
    if manualMode then mode, msrc = manualMode, "manual"
    elseif guiMode then mode, msrc = guiMode, "gui"
    elseif inferMode then mode, msrc = inferMode, "bola"
    else mode, msrc = 8, "default" end

    local group, gsrc = "Open", "default"
    if mode == 8 then
        if manualGroup then group, gsrc = manualGroup, "manual"
        elseif guiGroup then group, gsrc = guiGroup, "gui" end
    end

    R.mode, R.modeSrc, R.group, R.groupSrc = mode, msrc, group, gsrc
    R.set, R.count = set, count
    R.key = mode .. "|" .. group
end

local function makeCtx(map)
    local set, count = {}, 0
    for id = 1, 15 do if map[id] then set[id] = true; count = count + 1 end end
    return { mode = R.mode, group = R.group, set = set, count = count }
end

local function makeLegal(ctx)
    local isBreak = (ctx.group == "Open") and (
        (ctx.mode == 8 and ctx.count >= 15) or (ctx.mode == 9 and ctx.count >= 9)
    )
    local low
    if ctx.mode == 9 then
        for id = 1, 15 do if ctx.set[id] then low = id; break end end
    end
    local remaining = 0
    if ctx.mode == 8 and ctx.group ~= "Open" then
        for id = 1, 15 do
            if ctx.set[id] and getBallGroup(id) == ctx.group then remaining = remaining + 1 end
        end
    end
    return function(id)
        if isBreak then return C_TARGET end
        if ctx.mode == 9 then return (id == low) and C_TARGET or C_BAD end
        local g = getBallGroup(id)
        if ctx.group == "Open" then return (g ~= "Eight") and C_TARGET or C_BAD end
        local target = (remaining > 0) and ctx.group or "Eight"
        return (g == target) and C_TARGET or C_BAD
    end
end

local function hudText()
    local head = (R.mode == 9) and "9-BALL" or "8-BALL"
    local body
    if R.mode == 9 then
        local low
        for id = 1, 15 do if R.set[id] then low = id; break end end
        body = low and ("TARGET: BOLA " .. low) or "-"
    elseif R.group == "Solid" then
        body = "KECIL / " .. W_SOLID .. " (1-7)"
    elseif R.group == "Stripe" then
        body = "BESAR / " .. W_STRIPE .. " (9-15)"
    else
        body = up(SG.Open or "MEJA BEBAS")
    end
    return head .. "  •  " .. body
end

-- ══════════════════════════════════════════════════════
-- HUD
-- ══════════════════════════════════════════════════════
local hudGui, hudLabel, hudShown, hudLast = nil, nil, false, nil
if SHOW_HUD then
    pcall(function()
        local parent = (gethui and gethui()) or LocalPlayer:FindFirstChildOfClass("PlayerGui")
        hudGui = Instance.new("ScreenGui")
        hudGui.Name = "BilliardLineHud"
        hudGui.ResetOnSpawn = false
        hudGui.DisplayOrder = 50
        hudGui.Parent = parent
        hudLabel = Instance.new("TextLabel")
        hudLabel.AnchorPoint = Vector2.new(0.5, 0)
        hudLabel.Position = UDim2.new(0.5, 0, 0, 52)
        hudLabel.Size = UDim2.new(0, 330, 0, 22)
        hudLabel.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
        hudLabel.BackgroundTransparency = 0.45
        hudLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
        hudLabel.TextSize = 14
        hudLabel.TextStrokeTransparency = 0.6
        hudLabel.Visible = false
        hudLabel.Parent = hudGui
    end)
end

local function setHud(visible)
    if not hudLabel then return end
    if visible then
        local t = hudText()
        if t ~= hudLast then hudLast = t; hudLabel.Text = t end
    end
    if visible ~= hudShown then hudShown = visible; hudLabel.Visible = visible end
end

-- ══════════════════════════════════════════════════════
-- POOL BEAM & DOT
-- ══════════════════════════════════════════════════════
local folder = Instance.new("Folder")
folder.Name   = "BilliardLines"
folder.Parent = workspace.Terrain

local MAX_SEGS = 200  -- Dinaikkan agar cukup untuk 10 bounce
local MAX_DOTS = 100
local segs, dots = {}, {}

for i = 1, MAX_SEGS do
    local a0 = Instance.new("Attachment"); a0.Parent = workspace.Terrain
    local a1 = Instance.new("Attachment"); a1.Parent = workspace.Terrain
    local b  = Instance.new("Beam")
    b.Attachment0 = a0; b.Attachment1 = a1
    b.FaceCamera = true; b.Segments = 1
    b.CurveSize0 = 0; b.CurveSize1 = 0
    b.LightEmission = 0; b.LightInfluence = 0; b.ZOffset = 0
    b.TextureLength = 999; b.Enabled = false
    b.Parent = workspace.Terrain
    segs[i] = { a0 = a0, a1 = a1, beam = b }
end

for i = 1, MAX_DOTS do
    local p = Instance.new("Part")
    p.Size = Vector3.new(0.1, 0.1, 0.1)
    p.Shape = Enum.PartType.Ball
    p.Material = Enum.Material.Neon
    p.Anchored = true; p.CanCollide = false; p.CastShadow = false
    p.Transparency = 1; p.Parent = folder
    dots[i] = p
end

local si, di = 0, 0
local prevSi, prevDi = 0, 0

local function hideAll()
    for i = 1, MAX_SEGS do segs[i].beam.Enabled = false end
    for i = 1, MAX_DOTS do dots[i].Transparency = 1 end
    si, di, prevSi, prevDi = 0, 0, 0, 0
end

local function beginFrame()
    prevSi, prevDi = math.min(si, MAX_SEGS), math.min(di, MAX_DOTS)
    si, di = 0, 0
end

local function endFrame()
    local usedS, usedD = math.min(si, MAX_SEGS), math.min(di, MAX_DOTS)
    for i = usedS + 1, prevSi do segs[i].beam.Enabled = false end
    for i = usedD + 1, prevDi do dots[i].Transparency = 1 end
end

local function useSeg(wp1, wp2, color, alpha, width)
    si = si + 1
    if si > MAX_SEGS then return end
    if (wp1 - wp2).Magnitude < 0.05 then si = si - 1; return end
    local s = segs[si]
    s.a0.WorldPosition = wp1
    s.a1.WorldPosition = wp2
    s.beam.Color = ColorSequence.new(color)
    s.beam.Transparency = NumberSequence.new(alpha)
    s.beam.Width0 = math.max(0.1, width)
    s.beam.Width1 = math.max(0.1, width)
    s.beam.Enabled = true
end

local function useDot(wp, color, size, alpha)
    di = di + 1
    if di > MAX_DOTS then return end
    local d = dots[di]
    local s = math.max(0.15, size)
    d.Size = Vector3.new(s, s, s)
    d.Color = color
    d.Transparency = alpha or 0.1
    d.Position = wp
end

-- ══════════════════════════════════════════════════════
-- DECODE HASIL SIMULASI
-- ══════════════════════════════════════════════════════
local function keyPos(k, t)
    local dt = t - k[1]
    if dt < 0 then dt = 0 end
    local vx, vy, ax, ay = k[4], k[5], k[6], k[7]
    if ax == 0 and ay == 0 then
        local sp = math.sqrt(vx * vx + vy * vy)
        if sp <= 0 then return k[2], k[3] end
        local tstop = math.log((sp + u146) / u146) / RollDrag
        if dt > tstop then dt = tstop end
        local d = (sp + u146) * (1 - math.exp(-RollDrag * dt)) / RollDrag - u146 * dt
        return k[2] + vx / sp * d, k[3] + vy / sp * d
    end
    return k[2] + vx * dt + 0.5 * ax * dt * dt, k[3] + vy * dt + 0.5 * ay * dt * dt
end

local function addSegments(out, k, tEnd, endX, endY, color, alpha, width)
    local n = 1
    if not (k[6] == 0 and k[7] == 0) then
        local sp = math.sqrt(k[4] * k[4] + k[5] * k[5])
        local ac = math.sqrt(k[6] * k[6] + k[7] * k[7])
        if sp * ac > 1e-6 then
            local cross = math.abs(k[4] * k[7] - k[5] * k[6]) / (sp * ac)
            if cross > 0.02 then n = SLIDE_SAMPLES end
        end
    end
    local dur = tEnd - k[1]
    local px, py = k[2], k[3]
    for s = 1, n do
        local x, y
        if s == n and endX then
            x, y = endX, endY
        else
            x, y = keyPos(k, k[1] + dur * s / n)
        end
        local dx, dy = x - px, y - py
        if dx * dx + dy * dy > 0.0016 then
            out[#out + 1] = { px, py, x, y, color, alpha, width }
            px, py = x, y
        end
    end
    return px, py
end

local function buildDraw(res, ctx, truncated)
    local D = { segs = {}, dots = {}, pockets = {} }
    local outS, outD = D.segs, D.dots
    local keys = res.Keys or {}
    local legal = makeLegal(ctx)

    local tracks, order = {}, 0
    for i = 1, #keys, 11 do
        local id = keys[i]
        order = order + 1
        local list = tracks[id]
        if not list then list = {}; tracks[id] = list end
        list[#list + 1] = {
            keys[i + 1], keys[i + 2], keys[i + 3], keys[i + 4], keys[i + 5],
            keys[i + 6], keys[i + 7], keys[i + 8], keys[i + 9], keys[i + 10], order,
        }
    end

    local potT = {}
    for _, p in ipairs(res.Pots or {}) do
        if potT[p.Ball] == nil then
            potT[p.Ball] = p.T
            if p.Ball ~= 0 then D.pockets[p.Pocket] = C_RING_A end
        end
    end
    for _, p in ipairs(res.Pots or {}) do
        if p.Ball == 0 then D.pockets[p.Pocket] = C_BAD end
    end

    local firstId = res.First
    local firstColor = firstId and legal(firstId) or C_OBJ

    for id, list in pairs(tracks) do
        table.sort(list, function(a, b)
            if a[1] ~= b[1] then return a[1] < b[1] end
            return a[11] < b[11]
        end)

        local bounces, hitBall, moved = 0, false, false
        local tPot = potT[id]
        local lastX, lastY = list[1][2], list[1][3]

        if id == firstId then
            outD[#outD + 1] = { list[1][2], list[1][3], firstColor, 0.85, 0.6 }
        end

        for i = 1, #list do
            local k = list[i]
            local imp = k[10]

            if imp < 0 then
                bounces = bounces + 1
            elseif imp > 0 and id == 0 and not hitBall then
                hitBall = true
                outD[#outD + 1] = { k[2], k[3], C_CUE, Radius * 2, 0.5 }
            end
            if bounces > MAX_RAIL_BOUNCES then break end

            local color, width
            if id == 0 then
                if hitBall then color, width = C_AFTER, W_AFTER else color, width = C_CUE, W_MAIN end
            elseif id == firstId then
                color, width = firstColor, W_OBJ
            else
                color, width = C_OBJ, W_OBJ
            end
            local alpha = math.min(0.7, 0.05 + bounces * 0.13)
            width = width * math.max(0.45, 1 - bounces * 0.12)

            if imp < 0 then
                outD[#outD + 1] = { k[2], k[3], color, math.max(0.14, width * 1.4), alpha + 0.1 }
            end

            local nextK = list[i + 1]
            local tEnd = nextK and nextK[1] or nil
            if tPot and (not tEnd or tEnd > tPot) then tEnd = tPot end
            if tEnd and tEnd > k[1] then
                local ex, ey
                if nextK and tEnd == nextK[1] then ex, ey = nextK[2], nextK[3] end
                lastX, lastY = addSegments(outS, k, tEnd, ex, ey, color, alpha, width)
                moved = true
            end
        end

        if moved and not tPot then
            local f = res.Final and res.Final[id]
            local ex = (f and f.x) or lastX
            local ey = (f and f.y) or lastY
            local fade = truncated and 0.2 or 0
            if id == 0 then
                outD[#outD + 1] = { ex, ey, C_CUE, Radius * 2, 0.55 + fade }
            else
                outD[#outD + 1] = { ex, ey, (id == firstId) and firstColor or C_OBJ, 0.3, 0.25 + fade }
            end
        end
    end

    return D
end

-- ══════════════════════════════════════════════════════
-- DRAW
-- ══════════════════════════════════════════════════════
local function drawRings(view, active)
    for i, p in ipairs(Pockets) do
        local c = active and active[i]
        useDot(t2w(view, p[1], p[2]), c or C_RING, p[3] * 2, c and 0.25 or 0.45)
    end
end

local function drawPaths(view, D)
    for i = 1, #D.segs do
        local s = D.segs[i]
        useSeg(t2w(view, s[1], s[2]), t2w(view, s[3], s[4]), s[5], s[6], s[7])
    end
    for i = 1, #D.dots do
        local d = D.dots[i]
        useDot(t2w(view, d[1], d[2]), d[3], d[4], d[5])
    end
end

-- ══════════════════════════════════════════════════════
-- SIMULASI
-- ══════════════════════════════════════════════════════
local simToken, runningSig, failedSig = 0, nil, nil
local good, goodSig, goodTime, drawnD = nil, nil, 0, nil

local function startSim(sig, d, srcTbl, dx, dy)
    local map = snapshot(srcTbl, d.cueX, d.cueY, d.pred)
    local ctx = makeCtx(map)
    local token = simToken
    runningSig = sig

    task.spawn(function()
        local params = {
            DirX = dx, DirY = dy,
            Power = ASSUMED_POWER, SpinX = SPIN_X, SpinY = SPIN_Y,
            Yield = function()
                if token ~= simToken then error("line:stale", 0) end
                task.wait()
                if token ~= simToken then error("line:stale", 0) end
            end,
        }
        local ok, res = pcall(origSimulate, map, params)
        if token ~= simToken then return end
        if ok and type(res) == "table" then
            local ok2, D = pcall(buildDraw, res, ctx, false)
            if ok2 then
                good, goodSig, goodTime = D, sig, os.clock()
            else
                failedSig = sig
                warnOnce("buildDraw gagal: " .. tostring(D))
            end
        else
            failedSig = sig
            warnOnce("Physics.Simulate gagal: " .. tostring(res))
        end
    end)
end

local function computeSig(d, src)
    if not d.pred or not d.pred.X or not d.pred.Y then return nil end
    local dx, dy = d.pred.X - d.cueX, d.pred.Y - d.cueY
    local l = math.sqrt(dx * dx + dy * dy)
    if l < 1e-4 then return nil end
    dx, dy = dx / l, dy / l
    local h = 0
    if src then
        for id, b in pairs(src) do
            if type(id) == "number" and id >= 1 and id <= 15 then
                local x, y = readXY(b)
                if x then h = h + (id + 1) * (x * 12.9898 + y * 78.233) end
            end
        end
    end
    local sig = string.format("%.3f|%.3f|%.2f|%.2f|%.1f|%.2f|%.2f|%.2f|%s",
        dx, dy, d.cueX, d.cueY, h, ASSUMED_POWER, SPIN_X, SPIN_Y, R.key)
    return sig, dx, dy
end

-- ══════════════════════════════════════════════════════
-- HOOK ShowGuide / HideGuide (MURNI STICKY)
-- ══════════════════════════════════════════════════════
local lastData, guideOn = nil, false
local origShow = TableView.ShowGuide
local origHide = TableView.HideGuide

TableView.ShowGuide = function(self, cueX, cueY, pred, myTurn, bad)
    -- Kita HANYA update data jika ini giliran kita dan pred valid.
    -- Jika game kirim myTurn=false sesaat, kita ABAIKAN (garis tetap tampil).
    if myTurn and pred and pred.X and pred.Y then
        lastData = { view = self, cueX = cueX, cueY = cueY, pred = pred }
        guideOn = true
    end
end

TableView.HideGuide = function(self, ...)
    -- Diabaikan total. Garis hanya hilang jika bola putih bergerak (deteksi di RenderStepped).
    return
end

-- ══════════════════════════════════════════════════════
-- RENDER LOOP
-- ══════════════════════════════════════════════════════
local active = true
local curSig, sigTime = nil, 0
local failSig = nil
local lastRT, rtInterval, rtEma, rtHorizon, lastAdj = 0, RT_MIN_INTERVAL, 0, LINE_SECONDS, 0
local lastDetect = 0
local drawn = false

local function hideOnly()
    if drawn then hideAll(); drawn = false end
    setHud(false)
end

local function resetSim()
    good, goodSig, drawnD, curSig, failSig = nil, nil, nil, nil, nil
    simToken = simToken + 1
    runningSig = nil
end

local frameConn = RunService.RenderStepped:Connect(function()
    if not active then return end
    local now = os.clock()

    if not guideOn or not lastData then
        hideOnly()
        return
    end

    local d = lastData
    local src, srcName = currentBallSource(d.view, now)
    if srcName ~= sourceName then
        sourceName = srcName
        if not srcName then
            warnOnce("posisi bola TIDAK terbaca")
        end
    end

    -- [SATU-SATUNYA LOGIKA HIDE]: Bola putih bergerak jauh (tembakan terjadi / giliran lawan)
    do
        local cx, cy = readXY(src and src[0])
        if cx then
            local dx0 = cx - d.cueX
            local dy0 = cy - d.cueY
            if dx0 * dx0 + dy0 * dy0 > CUE_MOVE_THRESH then
                guideOn = false
                hideOnly()
                resetSim() -- Hapus cache karena bola sudah pindah
                return
            end
        end
    end

    -- deteksi mode & grup berkala
    if now - lastDetect >= DETECT_INTERVAL then
        lastDetect = now
        local ok, err = pcall(updateRules, src)
        if not ok then warnOnce("deteksi aturan gagal: " .. tostring(err)) end
    end
    
    setHud(true)

    local sig, dx, dy = computeSig(d, src)
    if not sig then 
        hideOnly()
        return 
    end

    if sig ~= curSig then
        curSig, sigTime = sig, now
        simToken = simToken + 1
        runningSig = nil
        -- JANGAN hapus `good` di sini! Biarkan garis lama tampil sampai hasil baru siap.
    end

    -- SIMULASI
    if CAN_MUTATE then
        if goodSig ~= sig and failSig ~= sig and now - lastRT >= rtInterval then
            lastRT = now
            local map = snapshot(src, d.cueX, d.cueY, d.pred)
            local ok, res, took = runSync(map, dx, dy, rtHorizon)
            if ok and type(res) == "table" then
                local truncated = (res.Time or 0) >= rtHorizon - 0.02
                local ok2, D = pcall(buildDraw, res, makeCtx(map), truncated)
                if ok2 then
                    good, goodSig, goodTime = D, sig, now
                else
                    failSig = sig
                    warnOnce("buildDraw gagal: " .. tostring(D))
                end
            else
                failSig = sig
                warnOnce("Physics.Simulate (realtime) gagal: " .. tostring(res))
            end
            rtEma = (rtEma == 0) and took or (rtEma * 0.7 + took * 0.3)
            rtInterval = math.clamp(rtEma / RT_CPU_SHARE, RT_MIN_INTERVAL, 0.25)
        end
    else
        if goodSig ~= sig and runningSig ~= sig and failedSig ~= sig then
            startSim(sig, d, src, dx, dy)
        end
    end

    -- GAMBAR (STICKY)
    if good then
        if good ~= drawnD then
            beginFrame()
            local ok, err = pcall(function()
                drawRings(d.view, good.pockets)
                drawPaths(d.view, good)
            end)
            endFrame()
            drawn = true
            if ok then drawnD = good else drawnD = nil; warnOnce(err) end
        end
    else
        -- JIKA good nil (baru start / async belum selesai), JANGAN gambar drawQuick.
        -- Cukup biarkan layar kosong atau tetap tampilkan garis lama (jika ada).
        -- Karena kita tidak menghapus drawnD, garis lama tetap di layar.
    end
end)

-- ══════════════════════════════════════════════════════
-- DEBUG & CLEANUP
-- ══════════════════════════════════════════════════════
_G.LineRules = function()
    print(string.format("[Line v20] MODE=%s (sumber: %s) | GRUP=%s (sumber: %s)",
        R.mode == 9 and "9-BALL" or "8-BALL", R.modeSrc, R.group, R.groupSrc))
end

_G.LineGui = function()
    local root = guiRoot()
    if not root then print("[Line v20] GUI Billiard tidak ditemukan"); return end
    print("[Line v20] teks GUI yang sedang terlihat:")
    for _, t in ipairs(visibleTexts(root)) do
        local path = t.o.Name
        pcall(function() path = t.o:GetFullName() end)
        print(string.format("   %s = %q", path, t.raw))
    end
end

_G.LineInfo = function()
    local count = 0
    local src = capturedBalls or scannedBalls
    if src then for _, b in pairs(src) do if readXY(b) then count = count + 1 end end end
    local names = {}
    for n in pairs(hookedPhysics) do names[#names + 1] = n end
    print(string.format("[Line v20] sumber=%s | bola=%d | hook={%s} | power=%.2f | realtime=%s",
        tostring(sourceName), count, table.concat(names, ","), ASSUMED_POWER, tostring(CAN_MUTATE)))
    
    -- Print field pred untuk melihat apakah ada Power/Spin dari game
    if lastData and lastData.pred then
        print("[Line v20] field pred:")
        for k, v in pairs(lastData.pred) do
            print(string.format("   pred.%s = %s", tostring(k), tostring(v)))
        end
    end
end

_G.StopLine = function()
    active = false
    simToken = simToken + 1
    frameConn:Disconnect()
    pcall(function() CFG.MaxTime = ORIG_MAXTIME end)
    TableView.ShowGuide = origShow
    TableView.HideGuide = origHide
    for n, f in pairs(hookedPhysics) do pcall(function() Physics[n] = f end) end
    for n, f in pairs(hookedView) do pcall(function() TableView[n] = f end) end
    hideAll()
    for _, s in ipairs(segs) do pcall(function() s.a0:Destroy(); s.a1:Destroy(); s.beam:Destroy() end) end
    for _, p in ipairs(dots) do pcall(function() p:Destroy() end) end
    pcall(function() folder:Destroy() end)
    pcall(function() if hudGui then hudGui:Destroy() end end)
    print("[Line v20] Stopped.")
end

print("[Line v20] Ready. ZERO FLICKER + LONG BOUNCE.")
